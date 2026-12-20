--!strict
-- Clicking ANY free land pixel starts a balanced expansion from the player's
-- existing frontier. The clicked pixel is only a trigger; it is NOT the target.
-- New pixels are claimed gradually, round-robin across eight directions.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ExpansionConfig"))
local WorldOwnership = require(ServerScriptService:WaitForChild("WorldOwnershipService"))
local TerritoryState = require(ServerScriptService:WaitForChild("TerritoryState"))
local PopulationService = require(ServerScriptService:WaitForChild("PopulationService"))

local ExpansionService = {}
local Busy: {[number]: boolean} = {}
local MAP_SIZE = 1000
local TILE_COUNT = 2
local SECTOR_COUNT = 8
local TAU = math.pi * 2

local function getNeighbors(tile: number, x: number, y: number)
	local result = {}
	local globalX = (tile - 1) * MAP_SIZE + x
	for _, offset in ipairs({{0,-1},{0,1},{-1,0},{1,0}}) do
		local nx, ny = globalX + offset[1], y + offset[2]
		if nx >= 0 and nx < MAP_SIZE * TILE_COUNT and ny >= 0 and ny < MAP_SIZE then
			local nt = math.floor(nx / MAP_SIZE) + 1
			table.insert(result, {Tile=nt, X=nx % MAP_SIZE, Y=ny})
		end
	end
	return result
end

local function isAllowedPercentage(value: number): boolean
	for _, allowed in ipairs(Config.SendPercentages) do
		if allowed == value then return true end
	end
	return false
end

local function pixelKey(tile: number, x: number, y: number): string
	return tostring(tile) .. ":" .. tostring(x) .. ":" .. tostring(y)
end

local function globalX(tile: number, x: number): number
	return (tile - 1) * MAP_SIZE + x
end

local function getSector(tile: number, x: number, y: number, centerX: number, centerY: number): number
	local dx = globalX(tile, x) - centerX
	local dy = y - centerY
	local angle = math.atan2(dy, dx)
	if angle < 0 then angle += TAU end
	return math.floor(angle / (TAU / SECTOR_COUNT)) + 1
end

function ExpansionService.Expand(player: Player, percentage: number, triggerTile: number?, triggerX: number?, triggerY: number?, onPixel: ((any) -> ())?)
	local ownerId = player:GetAttribute("ParticipantId")
	if type(ownerId) ~= "number" or ownerId < 1 then
		return {Success=false, Message="Не найден ID страны"}
	end
	if ReplicatedStorage:GetAttribute("MatchState") ~= "InGame" then
		return {Success=false, Message="Матч ещё не начался"}
	end
	if not isAllowedPercentage(percentage) then
		return {Success=false, Message="Недопустимый процент"}
	end
	if Busy[ownerId] then return {Success=false, Message="Подожди завершения расширения"} end
	if type(triggerTile) ~= "number" or type(triggerX) ~= "number" or type(triggerY) ~= "number"
		or triggerTile % 1 ~= 0 or triggerX % 1 ~= 0 or triggerY % 1 ~= 0
		or triggerTile < 1 or triggerTile > TILE_COUNT or triggerX < 0 or triggerX >= MAP_SIZE or triggerY < 0 or triggerY >= MAP_SIZE then
		return {Success=false, Message="Не удалось определить выбранный пиксель"}
	end

	-- The clicked pixel only confirms that the user clicked free land.
	-- It is deliberately NOT required to touch the player's current territory.
	local clickedOwner, clickedProvince = WorldOwnership.GetPixelOwner(triggerTile, triggerX, triggerY)
	if clickedProvince == nil or clickedOwner ~= 0 then
		return {Success=false, Message="Нажми на любую свободную сушу"}
	end

	Busy[ownerId] = true
	local success, result = pcall(function()
		local population, capacity = PopulationService.Get(player)
		local sendAmount = math.floor(population * percentage / 100)
		local maxPixels = math.floor(sendAmount / Config.CitizensPerPixel)
		if maxPixels <= 0 then return {Success=false, Message="Недостаточно населения"} end

		local ownedPixels = TerritoryState.GetOwnerPixels(ownerId)
		if #ownedPixels == 0 then return {Success=false, Message="У страны нет территории"} end

		-- Use the territory centroid as the origin for eight directional sectors.
		local sumX, sumY = 0, 0
		for _, ownPixel in ipairs(ownedPixels) do
			sumX += globalX(ownPixel.Tile, ownPixel.X)
			sumY += ownPixel.Y
		end
		local centerX, centerY = sumX / #ownedPixels, sumY / #ownedPixels

		local buckets: {{any}} = {{},{},{},{},{},{},{},{}}
		local heads = {1,1,1,1,1,1,1,1}
		local queued: {[string]: boolean} = {}

		local function addFrontier(tile: number, x: number, y: number)
			local key = pixelKey(tile, x, y)
			if queued[key] then return end
			local currentOwner, provinceId = WorldOwnership.GetPixelOwner(tile, x, y)
			if currentOwner ~= 0 or provinceId == nil then return end
			queued[key] = true
			local sector = getSector(tile, x, y, centerX, centerY)
			table.insert(buckets[sector], {Tile=tile, X=x, Y=y})
		end

		for _, ownPixel in ipairs(ownedPixels) do
			for _, neighbor in ipairs(getNeighbors(ownPixel.Tile, ownPixel.X, ownPixel.Y)) do
				addFrontier(neighbor.Tile, neighbor.X, neighbor.Y)
			end
		end

		local claimed = {}
		local nextSector = 1
		local interval = tonumber(Config.ExpansionStepInterval) or 0.035
		while #claimed < maxPixels do
			local selected: any = nil
			local selectedSector = nextSector

			-- Pick one available frontier pixel from the next non-empty sector.
			for offset = 0, SECTOR_COUNT - 1 do
				local sector = ((nextSector + offset - 1) % SECTOR_COUNT) + 1
				local bucket = buckets[sector]
				while heads[sector] <= #bucket do
					local candidate = bucket[heads[sector]]
					heads[sector] += 1
					local currentOwner, provinceId = WorldOwnership.GetPixelOwner(candidate.Tile, candidate.X, candidate.Y)
					if currentOwner == 0 and provinceId ~= nil then
						selected = candidate
						selectedSector = sector
						break
					end
				end
				if selected then break end
			end

			if not selected then break end
			local changed = WorldOwnership.SetPixelOwner(selected.Tile, selected.X, selected.Y, ownerId)
			if changed and TerritoryState.AddPixel(ownerId, selected.Tile, selected.X, selected.Y) then
				local item = {Tile=selected.Tile, X=selected.X, Y=selected.Y, OwnerId=ownerId}
				table.insert(claimed, item)
				if onPixel then onPixel(item) end
				-- Newly claimed pixels immediately contribute to the moving frontier.
				for _, neighbor in ipairs(getNeighbors(selected.Tile, selected.X, selected.Y)) do
					addFrontier(neighbor.Tile, neighbor.X, neighbor.Y)
				end
				nextSector = (selectedSector % SECTOR_COUNT) + 1
				if interval > 0 then task.wait(interval) end
			else
				if changed then WorldOwnership.SetPixelOwner(selected.Tile, selected.X, selected.Y, 0) end
			end
		end

		if #claimed == 0 then return {Success=false, Message="У вашей территории нет доступных свободных пикселей для расширения"} end
		local spent = #claimed * Config.CitizensPerPixel
		local newCapacity = capacity + #claimed * Config.CapacityPerPixel
		PopulationService.Set(player, population - spent, newCapacity)
		return {Success=true, Message="Территория постепенно расширена во все доступные стороны", Claimed=#claimed, Spent=spent, Remaining=population-spent, Capacity=newCapacity, Pixels=claimed, OwnerId=ownerId}
	end)
	Busy[ownerId] = nil
	if not success then
		warn("[Expansion] Error:", result)
		return {Success=false, Message="Внутренняя ошибка расширения"}
	end
	return result
end

return ExpansionService
