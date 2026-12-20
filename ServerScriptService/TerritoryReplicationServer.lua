-- World Conquest - territory replication bridge
-- Path: ServerScriptService > TerritoryReplicationServer (Script)
--
-- Bridges TerritoryState to both client naming conventions:
--   GetTerritorySnapshot / GetTerritoryData
--   TerritoryPixelsUpdated / TerritoryUpdated
-- The bridge does not own gameplay logic. It only mirrors the current owner
-- registry to clients and sends pixel deltas when ownership changes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local CountryBotConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("CountryBotConfig"))

local MAP_CONFIG = nil
pcall(function()
	MAP_CONFIG = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MapConfig"))
end)

local BOT_MIN_OWNER_ID = 59801
local BOT_MAX_OWNER_ID = 60000

local BotNames = {
	"GrayFox", "TinyState", "PixelOne", "NorthBot",
	"MicroLand", "SmallNation", "StoneFox", "LittleKing",
	"MiniState", "DustLand", "GrayWolf", "PixelFox",
	"SmallWorld", "MicroFox", "TinyKing", "GrayBear",
	"MiniLand", "LittleState", "NorthFox", "MicroWolf",
	"SmallBear", "PixelState", "DustFox", "TinyWorld",
}

local BotAdjectives = {
	"Ash", "Blue", "Bright", "Calm", "Cold",
	"Copper", "Crystal", "Dark", "Dawn", "Deep",
	"Distant", "Ember", "Frost", "Golden", "Iron",
	"Lunar", "Misty", "Night", "Quiet", "Rapid",
}

local BotNouns = {
	"Badger", "Beacon", "Birch", "Comet", "Crown",
	"Delta", "Falcon", "Field", "Flame", "Forest",
	"Harbor", "Hawk", "Island", "Marble", "Meteor",
	"Mountain", "Orbit", "Otter", "River", "Sparrow",
}

local function getMicroBotName(ownerId: number): string?
	if ownerId < BOT_MIN_OWNER_ID or ownerId > BOT_MAX_OWNER_ID then
		return nil
	end

	local index = BOT_MAX_OWNER_ID - ownerId + 1
	if index <= #BotNames then
		return BotNames[index]
	end

	local generatedIndex = index - #BotNames - 1
	local adjectiveIndex = math.floor(generatedIndex / #BotNouns) + 1
	local nounIndex = (generatedIndex % #BotNouns) + 1
	return BotAdjectives[adjectiveIndex] .. BotNouns[nounIndex]
end

local function findModule(moduleName: string): ModuleScript?
	for _, root in ipairs({ ServerScriptService, ReplicatedStorage }) do
		local found = root:FindFirstChild(moduleName, true)
		if found and found:IsA("ModuleScript") then
			return found
		end
	end
	return nil
end

local function waitForModule(moduleName: string): any
	while true do
		local moduleScript = findModule(moduleName)
		if moduleScript then
			local ok, result = pcall(require, moduleScript)
			if ok then
				return result
			end
			warn("[TerritorySync] Не удалось загрузить " .. moduleName .. ": " .. tostring(result))
		end
		task.wait(1)
	end
end

local TerritoryState = waitForModule("TerritoryState")
local WorldOwnership = waitForModule("WorldOwnershipService")
local WorldGrid = waitForModule("WorldGridService")

local Remotes = ReplicatedStorage:FindFirstChild("Remotes")
if not Remotes then
	Remotes = Instance.new("Folder")
	Remotes.Name = "Remotes"
	Remotes.Parent = ReplicatedStorage
end

local function getRemote(className: string, name: string): Instance
	local existing = Remotes:FindFirstChild(name)
	if existing then
		if existing.ClassName ~= className then
			error("[TerritorySync] " .. name .. " должен быть " .. className .. ", сейчас " .. existing.ClassName)
		end
		return existing
	end

	local remote = Instance.new(className)
	remote.Name = name
	remote.Parent = Remotes
	return remote
end

local GetTerritorySnapshot = getRemote("RemoteFunction", "GetTerritorySnapshot") :: RemoteFunction
local GetTerritoryData = getRemote("RemoteFunction", "GetTerritoryData") :: RemoteFunction
local TerritoryPixelsUpdated = getRemote("RemoteEvent", "TerritoryPixelsUpdated") :: RemoteEvent
local TerritoryUpdated = getRemote("RemoteEvent", "TerritoryUpdated") :: RemoteEvent
local TerritorySyncReady = getRemote("RemoteEvent", "TerritorySyncReady") :: RemoteEvent

local function safeCall(moduleTable: any, functionName: string, ...): (boolean, any, any)
	local fn = moduleTable and moduleTable[functionName]
	if type(fn) ~= "function" then
		return false, nil, nil
	end

	local args = table.pack(...)
	local ok, first, second = pcall(function()
		return fn(table.unpack(args, 1, args.n))
	end)
	if ok then
		return true, first, second
	end

	-- Supports modules whose public methods are declared with colon syntax.
	local retryOk, retryFirst, retrySecond = pcall(function()
		return fn(moduleTable, table.unpack(args, 1, args.n))
	end)
	return retryOk, retryFirst, retrySecond
end

local function waitForWorldReady()
	while true do
		local countOk, provinceCount = safeCall(WorldGrid, "GetProvinceCount")
		if countOk and type(provinceCount) == "number" and provinceCount > 0 then
			local ownerOk = safeCall(WorldOwnership, "GetPixelOwner", 1, 0, 0)
			if ownerOk then
				return
			end
		end
		task.wait(0.5)
	end
end

local function findPlayerForOwner(ownerId: number): Player?
	for _, player in ipairs(Players:GetPlayers()) do
		if player:GetAttribute("ParticipantId") == ownerId or player.UserId == ownerId then
			return player
		end
	end
	return nil
end

local function getOwnerName(ownerId: number): string
	local countryIndex = ownerId - CountryBotConfig.OwnerIdBase
	local country = CountryBotConfig.Nations[countryIndex]
	if country then return country.Name end
	local botName = getMicroBotName(ownerId)
	if botName then
		return botName
	end
	local player = findPlayerForOwner(ownerId)
	if player then
		return player.DisplayName
	end
	return "Владелец " .. tostring(ownerId)
end

local function getOwnerColor(ownerId: number): Color3
	-- Единая формула цвета для всех сервисов (ExpansionServer,
	-- InitialTerritoryServer, WorldMapClient): золотое сечение даёт
	-- каждому ID устойчивый контрастный цвет. Раньше боты красились
	-- в серый (137,143,148), а игроки в TeamColor (тоже серый) — оба
	-- цвета почти совпадали с нейтральной сушей, поэтому территории
	-- не были видны на карте.
	if ownerId >= BOT_MIN_OWNER_ID and ownerId <= BOT_MAX_OWNER_ID then
		return Color3.fromRGB(137, 143, 148)
	end

	if ownerId == 0 then
		if MAP_CONFIG and typeof(MAP_CONFIG.NeutralLand) == "Color3" then
			return MAP_CONFIG.NeutralLand
		end
		return Color3.fromRGB(111, 119, 126)
	end

	local hue = (ownerId * 0.618033988749895) % 1
	return Color3.fromHSV(hue, 0.68, 0.92)
end

local function normalizePixel(pixel: any): (number?, number?, number?)
	if type(pixel) ~= "table" then
		return nil, nil, nil
	end
	local tile = pixel.Tile or pixel.TileIndex or pixel.tile
	local x = pixel.X or pixel.x
	local y = pixel.Y or pixel.y
	if type(tile) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then
		return nil, nil, nil
	end
	if tile < 1 or tile > 2 or x < 0 or x >= 1000 or y < 0 or y >= 1000 then
		return nil, nil, nil
	end
	return math.floor(tile), math.floor(x), math.floor(y)
end

local function getCandidateOwnerIds(): {number}
	local seen = {}
	local ids = {}
	local function add(ownerId: any)
		if type(ownerId) == "number" and ownerId > 0 and ownerId <= 65535 and not seen[ownerId] then
			seen[ownerId] = true
			table.insert(ids, ownerId)
		end
	end

	for _, player in ipairs(Players:GetPlayers()) do
		add(player:GetAttribute("ParticipantId"))
		add(player.UserId)
	end
	for index = 1, #CountryBotConfig.Nations do
		add(CountryBotConfig.OwnerIdBase + index)
	end
	for ownerId = BOT_MIN_OWNER_ID, BOT_MAX_OWNER_ID do
		add(ownerId)
	end
	return ids
end

local function collectFromGetAllPixels(groups: {[number]: {any}}): boolean
	local ok, allPixels = safeCall(TerritoryState, "GetAllPixels")
	if not ok or type(allPixels) ~= "table" then
		return false
	end

	local found = false
	for key, value in pairs(allPixels) do
		if type(value) == "table" then
			local directTile, directX, directY = normalizePixel(value)
			if directTile then
				local ownerId = value.OwnerId or value.Owner or value.ownerId or tonumber(key)
				if type(ownerId) == "number" and ownerId > 0 then
					groups[ownerId] = groups[ownerId] or {}
					table.insert(groups[ownerId], { Tile = directTile, X = directX, Y = directY })
					found = true
				end
			else
				local ownerId = tonumber(key)
				if ownerId and ownerId > 0 then
					for _, pixel in pairs(value) do
						local tile, x, y = normalizePixel(pixel)
						if tile then
							groups[ownerId] = groups[ownerId] or {}
							table.insert(groups[ownerId], { Tile = tile, X = x, Y = y })
							found = true
						end
					end
				end
			end
		end
	end
	return found
end

local function collectOwnerPixels(ownerId: number): {any}
	local ok, pixels = safeCall(TerritoryState, "GetOwnerPixels", ownerId)
	if not ok or type(pixels) ~= "table" then
		return {}
	end

	local result = {}
	for _, pixel in pairs(pixels) do
		local tile, x, y = normalizePixel(pixel)
		if tile then
			table.insert(result, { Tile = tile, X = x, Y = y })
		end
	end
	return result
end

local function buildGroups(): {[number]: {any}}
	local groups: {[number]: {any}} = {}
	local foundAll = collectFromGetAllPixels(groups)

	-- A fallback is important for versions of TerritoryState where GetAllPixels
	-- is not populated, but GetOwnerPixels is the stable public API.
	for _, ownerId in ipairs(getCandidateOwnerIds()) do
		if not groups[ownerId] or #groups[ownerId] == 0 then
			local pixels = collectOwnerPixels(ownerId)
			if #pixels > 0 then
				groups[ownerId] = pixels
			end
		end
	end

	return groups
end

local function pixelKey(tile: number, x: number, y: number): string
	return tostring(tile) .. ":" .. tostring(x) .. ":" .. tostring(y)
end

local function sortPixels(pixels: {any})
	table.sort(pixels, function(a, b)
		if a.Tile ~= b.Tile then return a.Tile < b.Tile end
		if a.X ~= b.X then return a.X < b.X end
		return a.Y < b.Y
	end)
end

local function buildSnapshot(): {any}
	local groups = buildGroups()
	local snapshot = {}
	for ownerId, pixels in pairs(groups) do
		if #pixels > 0 then
			sortPixels(pixels)
			table.insert(snapshot, {
				OwnerId = ownerId,
				OwnerName = getOwnerName(ownerId),
				Color = getOwnerColor(ownerId),
				Pixels = pixels,
			})
		end
	end
	table.sort(snapshot, function(a, b)
		return a.OwnerId < b.OwnerId
	end)
	return snapshot
end

local function makeCurrentPixelMap(snapshot: {any}): {[string]: any}
	local result = {}
	for _, territory in ipairs(snapshot) do
		for _, pixel in ipairs(territory.Pixels) do
			local key = pixelKey(pixel.Tile, pixel.X, pixel.Y)
			result[key] = {
				OwnerId = territory.OwnerId,
				Tile = pixel.Tile,
				X = pixel.X,
				Y = pixel.Y,
			}
		end
	end
	return result
end

local previousPixelMap: {[string]: any} = {}
local hasInitialDiff = false

local function broadcastDiff(snapshot: {any})
	local currentPixelMap = makeCurrentPixelMap(snapshot)
	local changes: {[number]: {any}} = {}

	for key, current in pairs(currentPixelMap) do
		local previous = previousPixelMap[key]
		if not previous or previous.OwnerId ~= current.OwnerId then
			local ownerId = current.OwnerId
			changes[ownerId] = changes[ownerId] or {}
			table.insert(changes[ownerId], { Tile = current.Tile, X = current.X, Y = current.Y })
		end
	end

	-- A pixel that vanished from TerritoryState is neutral again.
	for key, previous in pairs(previousPixelMap) do
		if not currentPixelMap[key] then
			changes[0] = changes[0] or {}
			table.insert(changes[0], { Tile = previous.Tile, X = previous.X, Y = previous.Y })
		end
	end

	for ownerId, pixels in pairs(changes) do
		local color = getOwnerColor(ownerId)
		TerritoryPixelsUpdated:FireAllClients(ownerId, color, pixels)
		TerritoryUpdated:FireAllClients(ownerId, color, pixels)
	end

	previousPixelMap = currentPixelMap
	if not hasInitialDiff then
		hasInitialDiff = true
		TerritorySyncReady:FireAllClients(true)
	end
end

local function handleSnapshot(_player: Player)
	return buildSnapshot()
end

GetTerritorySnapshot.OnServerInvoke = handleSnapshot
GetTerritoryData.OnServerInvoke = handleSnapshot

waitForWorldReady()
print("[TerritorySync] WorldGrid и WorldOwnership готовы; мост синхронизации запущен")
TerritorySyncReady:FireAllClients(true)

while true do
	local ok, snapshot = pcall(buildSnapshot)
	if ok and type(snapshot) == "table" then
		local broadcastOk, err = pcall(broadcastDiff, snapshot)
		if not broadcastOk then
			warn("[TerritorySync] Ошибка отправки изменений: " .. tostring(err))
		end
	else
		warn("[TerritorySync] Не удалось собрать снимок: " .. tostring(snapshot))
	end
	task.wait(1)
end
