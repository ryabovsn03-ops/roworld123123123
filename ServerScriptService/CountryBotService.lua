--!strict
-- Creates the 44 named country groups from OpenFront World info.json.
-- Each country receives a connected 25-cell starting area around its real map coordinate.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("ExpansionConfig"))
local CountryConfig = require(Shared:WaitForChild("CountryBotConfig"))
local WorldGrid = require(ServerScriptService:WaitForChild("WorldGridService"))
local WorldOwnership = require(ServerScriptService:WaitForChild("WorldOwnershipService"))
local TerritoryState = require(ServerScriptService:WaitForChild("TerritoryState"))
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local TerritoryUpdated = Remotes:WaitForChild("TerritoryUpdated") :: RemoteEvent
local TerritoryPixelsUpdated = Remotes:WaitForChild("TerritoryPixelsUpdated") :: RemoteEvent
local countryPopulationRemote = Remotes:FindFirstChild("CountryBotPopulationUpdated")
if not countryPopulationRemote then
	countryPopulationRemote = Instance.new("RemoteEvent")
	countryPopulationRemote.Name = "CountryBotPopulationUpdated"
	countryPopulationRemote.Parent = Remotes
end
local CountryBotPopulationUpdated = countryPopulationRemote :: RemoteEvent

local Service = {}
local Initialized = false
local Bots: {[number]: any} = {}
local SIZE = 1000
local WIDTH = 2000
local TARGET = tonumber(Config.CountryBotStartingPixels) or CountryConfig.StartingPixels or 25
local THINK_INTERVAL = 2
local GROWTH_MULTIPLIER = 0.375
local MAX_POPULATION = tonumber(CountryConfig.MaxPopulation) or 25000

local function ownerColor(ownerId: number): Color3
	local hue = (ownerId * 0.618033988749895) % 1
	return Color3.fromHSV(hue, 0.68, 0.92)
end

local function toTile(globalX: number, y: number)
	if globalX < 0 or globalX >= WIDTH or y < 0 or y >= SIZE then return nil end
	return math.floor(globalX / SIZE) + 1, globalX % SIZE, y
end

local function neighbors(tile: number, x: number, y: number)
	local result = {}
	local gx = (tile - 1) * SIZE + x
	for _, d in ipairs({{0,-1},{0,1},{-1,0},{1,0}}) do
		local nx, ny = gx + d[1], y + d[2]
		local nt, lx, ly = toTile(nx, ny)
		if nt then table.insert(result, {Tile=nt, X=lx, Y=ly, GlobalX=nx}) end
	end
	return result
end

local function broadcast(ownerId: number, pixels: {any})
	if #pixels == 0 then return end
	local color = ownerColor(ownerId)
	TerritoryUpdated:FireAllClients({OwnerId=ownerId, Color=color, Pixels=pixels})
	TerritoryPixelsUpdated:FireAllClients(ownerId, color, pixels)
end

local function broadcastPopulation(bot: any)
	CountryBotPopulationUpdated:FireAllClients(bot.OwnerId, bot.Population, bot.Capacity)
end

local function getNeutralFrontier(ownerId: number)
	local candidates, seen = {}, {}
	for _, pixel in ipairs(TerritoryState.GetOwnerPixels(ownerId)) do
		for _, nextPixel in ipairs(neighbors(pixel.Tile, pixel.X, pixel.Y)) do
			local key = nextPixel.Tile .. ":" .. nextPixel.X .. ":" .. nextPixel.Y
			if not seen[key] then
				seen[key] = true
				local owner, cellId = WorldOwnership.GetPixelOwner(nextPixel.Tile, nextPixel.X, nextPixel.Y)
				if cellId ~= nil and owner == 0 then table.insert(candidates, nextPixel) end
			end
		end
	end
	return candidates
end

local function expandCountry(bot: any)
	if bot.Population < (Config.CitizensPerPixel or 100) then return end
	local candidates = getNeutralFrontier(bot.OwnerId)
	if #candidates == 0 then return end
	local chosen = candidates[math.random(1, #candidates)]
	local changed = WorldOwnership.SetPixelOwner(chosen.Tile, chosen.X, chosen.Y, bot.OwnerId)
	if not changed then return end
	if not TerritoryState.AddPixel(bot.OwnerId, chosen.Tile, chosen.X, chosen.Y) then
		WorldOwnership.SetPixelOwner(chosen.Tile, chosen.X, chosen.Y, 0)
		return
	end
	bot.Population = bot.Population - (Config.CitizensPerPixel or 100)
	bot.Capacity = math.min(MAX_POPULATION, bot.Capacity + (Config.CapacityPerPixel or 200))
	broadcast(bot.OwnerId, {{Tile=chosen.Tile, X=chosen.X, Y=chosen.Y, OwnerId=bot.OwnerId}})
	broadcastPopulation(bot)
end

local function updateBot(bot: any, elapsed: number)
	if bot.Population < bot.Capacity then
		local ratio = math.clamp(bot.Population / math.max(1, bot.Capacity), 0, 1)
		local growth = Config.GrowthCoefficient
			* ((bot.Population / Config.GrowthPopulationScale) ^ Config.GrowthExponent)
			* ((1 - ratio) ^ Config.CapacityExponent)
			* GROWTH_MULTIPLIER
		local accrued = growth * elapsed
		if accrued >= 1 then
			bot.Population = math.min(bot.Capacity, bot.Population + math.floor(accrued))
			broadcastPopulation(bot)
		end
	end
	expandCountry(bot)
end

local function claimCountry(index: number, nation: any): number
	local ownerId = CountryConfig.OwnerIdBase + index
	local globalX, startY = nation.X, nation.Y
	local tile, localX, localY = toTile(globalX, startY)
	if not tile then return 0 end
	local seedOwner, seedCell = WorldOwnership.GetPixelOwner(tile, localX, localY)
	if seedCell == nil or seedOwner ~= 0 then
		warn("[CountryBots] Start coordinate is not free:", nation.Name, globalX, startY, seedOwner)
		return 0
	end

	local bot = {
		OwnerId = ownerId,
		Name = nation.Name,
		Strength = tonumber(nation.Strength) or 1,
		Population = math.floor((CountryConfig.StartingPopulationBase or 2470) * (tonumber(nation.Strength) or 1)),
		Capacity = math.min(MAX_POPULATION, CountryConfig.StartingCapacity or MAX_POPULATION),
		Flag = nation.Flag,
		Color = ownerColor(ownerId),
	}
	Bots[ownerId] = bot
	broadcastPopulation(bot)

	local changed = WorldOwnership.SetPixelOwner(tile, localX, localY, ownerId)
	if not changed or not TerritoryState.AddPixel(ownerId, tile, localX, localY) then
		WorldOwnership.SetPixelOwner(tile, localX, localY, 0)
		Bots[ownerId] = nil
		return 0
	end

	local queue = {{Tile=tile, X=localX, Y=localY, GlobalX=globalX}}
	local head = 1
	local visited = {[globalX .. ":" .. startY]=true}
	local total = 1
	local batch = {{Tile=tile, X=localX, Y=localY, OwnerId=ownerId}}

	while head <= #queue and total < TARGET do
		local current = queue[head]
		head += 1
		for _, nextPixel in ipairs(neighbors(current.Tile, current.X, current.Y)) do
			if total >= TARGET then break end
			local key = nextPixel.GlobalX .. ":" .. nextPixel.Y
			if not visited[key] then
				visited[key] = true
				local currentOwner, cellId = WorldOwnership.GetPixelOwner(nextPixel.Tile, nextPixel.X, nextPixel.Y)
				if cellId ~= nil and currentOwner == 0 then
					local setOk = WorldOwnership.SetPixelOwner(nextPixel.Tile, nextPixel.X, nextPixel.Y, ownerId)
					if setOk and TerritoryState.AddPixel(ownerId, nextPixel.Tile, nextPixel.X, nextPixel.Y) then
						total += 1
						table.insert(queue, nextPixel)
						table.insert(batch, {Tile=nextPixel.Tile, X=nextPixel.X, Y=nextPixel.Y, OwnerId=ownerId})
						if #batch >= 100 then broadcast(ownerId, batch); batch = {}; task.wait(0.01) end
					end
				elseif cellId ~= nil and currentOwner == ownerId then
					table.insert(queue, nextPixel)
				end
			end
		end
	end
	broadcast(ownerId, batch)
	print(string.format("[CountryBots] %s (%d): %d/%d starting cells", nation.Name, ownerId, total, TARGET))
	return total
end

function Service.GetName(ownerId: number): string?
	local bot = Bots[ownerId]
	if bot then return bot.Name end
	local index = ownerId - CountryConfig.OwnerIdBase
	local nation = CountryConfig.Nations[index]
	return nation and nation.Name or nil
end

function Service.GetBotInfo(ownerId: number)
	return Bots[ownerId]
end

function Service.ApplyDamage(ownerId: number, amount: number)
	local bot = Bots[ownerId]
	if not bot then return false end
	bot.Population = math.max(0, bot.Population - math.max(0, math.floor(amount)))
	broadcastPopulation(bot)
	return true
end

function Service.Initialize()
	if Initialized then return end
	Initialized = true
	ReplicatedStorage:SetAttribute("CountryBotsReady", false)
	while true do
		local state = ReplicatedStorage:GetAttribute("MatchState")
		if state == "Starting" or state == "ChoosingSpawn" or state == "InGame" then break end
		task.wait(0.25)
	end
	while not WorldGrid.IsInitialized() or not WorldOwnership.IsInitialized() do task.wait(0.25) end
	local totalCells, ready = 0, 0
	for index, nation in ipairs(CountryConfig.Nations) do
		local count = claimCountry(index, nation)
		if count > 0 then ready += 1; totalCells += count end
	end
	ReplicatedStorage:SetAttribute("CountryBotsReady", true)
	print(string.format("[CountryBots] Starting countries ready: %d/%d; cells: %d", ready, #CountryConfig.Nations, totalCells))
	task.spawn(function()
		while ReplicatedStorage:GetAttribute("MatchState") ~= "InGame" do task.wait(0.25) end
		local lastUpdate = os.clock()
		while ReplicatedStorage:GetAttribute("MatchState") == "InGame" do
			local now = os.clock()
			local elapsed = math.max(0, now - lastUpdate)
			lastUpdate = now
			for _, bot in pairs(Bots) do updateBot(bot, elapsed) end
			task.wait(THINK_INTERVAL)
		end
	end)
end

return Service
