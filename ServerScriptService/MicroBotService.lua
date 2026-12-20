--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Config = require(
	ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ExpansionConfig")
)

local WorldGrid = require(
	ServerScriptService:WaitForChild("WorldGridService")
)

local WorldOwnership = require(
	ServerScriptService:WaitForChild("WorldOwnershipService")
)

local TerritoryState = require(
	ServerScriptService:WaitForChild("TerritoryState")
)

local PopulationService = require(
	ServerScriptService:WaitForChild("PopulationService")
)
local CountryBotService = require(
	ServerScriptService:WaitForChild("CountryBotService")
)

local MicroBotService = {}

local MAP_SIZE = 1000
local TILE_COUNT = 2

local Bots = {}
local Initialized = false
local GameStartedAt = 0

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

local function getBotName(index: number): string
	if index <= #BotNames then
		return BotNames[index]
	end

	local generatedIndex = index - #BotNames - 1
	local adjectiveIndex = math.floor(generatedIndex / #BotNouns) + 1
	local nounIndex = (generatedIndex % #BotNouns) + 1

	return BotAdjectives[adjectiveIndex] .. BotNouns[nounIndex]
end

local BotColor = Color3.fromRGB(137, 143, 148)

local function getRemote(name: string): RemoteEvent
	local folder = ReplicatedStorage:FindFirstChild("Remotes")

	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "Remotes"
		folder.Parent = ReplicatedStorage
	end

	local remote = folder:FindFirstChild(name)

	if not remote then
		remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = folder
	end

	return remote :: RemoteEvent
end

local TerritoryUpdated = getRemote("TerritoryUpdated")
local TerritoryPixelsUpdated = getRemote("TerritoryPixelsUpdated")

local function getNeighbors(tile: number, x: number, y: number)
	local result = {}
	local globalX = (tile - 1) * MAP_SIZE + x
	local offsets = {{0,-1},{0,1},{-1,0},{1,0}}
	for _, offset in ipairs(offsets) do
		local nx, ny = globalX + offset[1], y + offset[2]
		if nx >= 0 and nx < MAP_SIZE * TILE_COUNT and ny >= 0 and ny < MAP_SIZE then
			table.insert(result, {Tile=math.floor(nx / MAP_SIZE) + 1, X=nx % MAP_SIZE, Y=ny})
		end
	end

	return result
end

local function broadcastPixel(ownerId: number, pixel)
	local packet = {
		{
			Tile = pixel.Tile,
			X = pixel.X,
			Y = pixel.Y,
			OwnerId = ownerId,
		},
	}

	TerritoryUpdated:FireAllClients({
		Pixels = packet,
	})

	TerritoryPixelsUpdated:FireAllClients(
		ownerId,
		BotColor,
		packet
	)
end

local function getPlayerByOwnerId(ownerId: number): Player?
	for _, player in ipairs(Players:GetPlayers()) do
		if player:GetAttribute("ParticipantId") == ownerId then
			return player
		end
	end

	return nil
end

local function getDefenderPopulation(ownerId: number): number
	local bot = Bots[ownerId]
	if bot then return bot.Population end
	local countryBot = CountryBotService.GetBotInfo(ownerId)
	if countryBot then return countryBot.Population end

	local player = getPlayerByOwnerId(ownerId)

	if player then
		local population = PopulationService.Get(player)
		return population
	end

	return 0
end

local function damageDefender(ownerId: number, damage: number)
	local bot = Bots[ownerId]
	if bot then
		bot.Population = math.max(0, bot.Population - damage)
		return
	end
	if CountryBotService.ApplyDamage(ownerId, damage) then return end

	local player = getPlayerByOwnerId(ownerId)

	if player then
		local population, capacity = PopulationService.Get(player)

		PopulationService.Set(
			player,
			math.max(0, population - damage),
			capacity
		)
	end
end

local function trySpawnPixel(ownerId: number): boolean
	for _ = 1, 1500 do
		local tile = math.random(1, TILE_COUNT)
		local x = math.random(0, MAP_SIZE - 1)
		local y = math.random(0, MAP_SIZE - 1)

		local provinceId = WorldGrid.GetProvinceAt(tile, x, y)

		if provinceId ~= nil then
			local currentOwner = WorldOwnership.GetPixelOwner(
				tile,
				x,
				y
			)

			if currentOwner == 0 then
				local changed = WorldOwnership.SetPixelOwner(
					tile,
					x,
					y,
					ownerId
				)

				if changed then
					local added = TerritoryState.AddPixel(
						ownerId,
						tile,
						x,
						y
					)

					if added then
						broadcastPixel(ownerId, {
							Tile = tile,
							X = x,
							Y = y,
						})

						return true
					else
						WorldOwnership.SetPixelOwner(tile, x, y, 0)
					end
				end
			end
		end
	end

	return false
end

local function findNeutralFrontier(ownerId: number)
	local ownedPixels = TerritoryState.GetOwnerPixels(ownerId)
	local candidates = {}
	local seen = {}

	for _, pixel in ipairs(ownedPixels) do
		for _, neighbor in ipairs(
			getNeighbors(pixel.Tile, pixel.X, pixel.Y)
			) do
			local key = neighbor.Tile .. ":" .. neighbor.X .. ":" .. neighbor.Y

			if not seen[key] then
				seen[key] = true

				local owner, provinceId = WorldOwnership.GetPixelOwner(
					neighbor.Tile,
					neighbor.X,
					neighbor.Y
				)

				if owner == 0 and provinceId ~= nil then
					table.insert(candidates, neighbor)
				end
			end
		end
	end

	return candidates
end

local function findEnemyFrontier(ownerId: number)
	local ownedPixels = TerritoryState.GetOwnerPixels(ownerId)
	local candidates = {}
	local seen = {}

	for _, pixel in ipairs(ownedPixels) do
		for _, neighbor in ipairs(
			getNeighbors(pixel.Tile, pixel.X, pixel.Y)
			) do
			local key = neighbor.Tile .. ":" .. neighbor.X .. ":" .. neighbor.Y

			if not seen[key] then
				seen[key] = true

				local owner = WorldOwnership.GetPixelOwner(
					neighbor.Tile,
					neighbor.X,
					neighbor.Y
				)

				if owner ~= 0 and owner ~= ownerId then
					table.insert(candidates, {
						Tile = neighbor.Tile,
						X = neighbor.X,
						Y = neighbor.Y,
						OwnerId = owner,
					})
				end
			end
		end
	end

	return candidates
end

local function transferPixel(oldOwnerId: number, newOwnerId: number, pixel): boolean
	local changed = WorldOwnership.SetPixelOwner(
		pixel.Tile,
		pixel.X,
		pixel.Y,
		newOwnerId
	)

	if not changed then
		return false
	end

	local transferred = TerritoryState.TransferPixel(
		oldOwnerId,
		newOwnerId,
		pixel.Tile,
		pixel.X,
		pixel.Y
	)

	if not transferred then
		WorldOwnership.SetPixelOwner(
			pixel.Tile,
			pixel.X,
			pixel.Y,
			oldOwnerId
		)

		return false
	end

	return true
end

local function expandBot(bot)
	if bot.Population < Config.MicroBotExpansionCost then
		return
	end

	local candidates = findNeutralFrontier(bot.OwnerId)

	if #candidates == 0 then
		return
	end

	local selected = candidates[math.random(1, #candidates)]

	local changed = WorldOwnership.SetPixelOwner(
		selected.Tile,
		selected.X,
		selected.Y,
		bot.OwnerId
	)

	if not changed then
		return
	end

	local added = TerritoryState.AddPixel(
		bot.OwnerId,
		selected.Tile,
		selected.X,
		selected.Y
	)

	if not added then
		WorldOwnership.SetPixelOwner(
			selected.Tile,
			selected.X,
			selected.Y,
			0
		)

		return
	end

	bot.Population -= Config.MicroBotExpansionCost
	bot.Capacity = math.min(Config.MicroBotCapacity, bot.Capacity + Config.MicroBotExpansionCapacity)

	broadcastPixel(bot.OwnerId, selected)
end

local function attackBot(bot)
	if os.clock() - GameStartedAt < Config.SafePhaseSeconds then
		return
	end

	local candidates = findEnemyFrontier(bot.OwnerId)

	if #candidates == 0 then
		return
	end

	local selected = candidates[math.random(1, #candidates)]
	local defenderId = selected.OwnerId

	local defenderPopulation = getDefenderPopulation(defenderId)
	local defenderPixels = TerritoryState.GetOwnerPixelCount(defenderId)

	if defenderPixels <= 0 then
		return
	end

	local density = math.ceil(
		defenderPopulation / defenderPixels
	)

	local requiredPower =
		Config.CombatBaseCost
		+ math.ceil(
			density * Config.DefenseDensityMultiplier
		)

	if bot.Population < requiredPower then
		return
	end

	if not transferPixel(defenderId, bot.OwnerId, selected) then
		return
	end

	local attackerLoss = math.max(
		1,
		math.ceil(requiredPower * Config.AttackerLossFactor)
	)

	local defenderLoss = math.min(
		defenderPopulation,
		math.max(
			1,
			math.ceil(density * Config.DefenderLossFactor)
		)
	)

	bot.Population = math.max(0, bot.Population - attackerLoss)
	bot.Capacity = math.min(Config.MicroBotCapacity, bot.Capacity + Config.MicroBotExpansionCapacity)

	damageDefender(defenderId, defenderLoss)

	broadcastPixel(bot.OwnerId, selected)
end

local function updateBotPopulation(bot, elapsed: number)
	local population = bot.Population
	local capacity = bot.Capacity

	if population <= 0 or population >= capacity then
		return
	end

	local ratio = math.clamp(population / capacity, 0, 1)

	local growthPerMinute =
		Config.GrowthCoefficient
		* ((population / Config.GrowthPopulationScale) ^ Config.GrowthExponent)
		* ((1 - ratio) ^ Config.CapacityExponent)
		* Config.MicroBotGrowthMultiplier

	local accrued = growthPerMinute * elapsed / 60

	if accrued >= 1 then
		bot.Population = math.min(
			capacity,
			population + math.floor(accrued)
		)
	end
end

local function createBots()
	local usedIds = {}

	for _, player in ipairs(Players:GetPlayers()) do
		local id = player:GetAttribute("ParticipantId")

		if type(id) == "number" then
			usedIds[id] = true
		end
	end

	local nextId = 60000

	for index = 1, Config.MicroBotCount do
		while usedIds[nextId] do
			nextId -= 1
		end

		if nextId < 50000 then
			warn("[MicroBots] No free owner IDs")
			break
		end

		local ownerId = nextId
		usedIds[ownerId] = true
		nextId -= 1

		local bot = {
			OwnerId = ownerId,
			Name = getBotName(index),
			Population = Config.MicroBotStartingPopulation,
			Capacity = Config.MicroBotCapacity,
		}

		Bots[ownerId] = bot

		if not trySpawnPixel(ownerId) then
			Bots[ownerId] = nil
			warn("[MicroBots] Could not find spawn for", bot.Name)
		else
			print(
				"[MicroBots] Spawned:",
				bot.Name,
				"Owner:",
				ownerId
			)
		end
	end
end

function MicroBotService.GetBotInfo(ownerId: number)
	return Bots[ownerId]
end

function MicroBotService.ApplyDamage(ownerId: number, amount: number)
	local bot = Bots[ownerId]
	if not bot then return false end
	bot.Population = math.max(0, bot.Population - math.max(0, math.floor(amount)))
	return true
end

function MicroBotService.Initialize()
	if Initialized then
		return
	end

	Initialized = true

	task.spawn(function()
		-- Create microbots during spawn selection so their starting areas are
		-- already visible while players are choosing their own locations.
		while true do
			local state = ReplicatedStorage:GetAttribute("MatchState")
			if state == "Starting" or state == "ChoosingSpawn" or state == "InGame" then break end
			task.wait(0.25)
		end

		while not WorldGrid.IsInitialized() or not WorldOwnership.IsInitialized() do
			task.wait(0.5)
		end
		-- Reserve the 44 named country starting regions before random microbot spawns.
		while ReplicatedStorage:GetAttribute("CountryBotsReady") ~= true do
			task.wait(0.25)
		end

		createBots()
		print("[MicroBots] Spawn records initialized:", Config.MicroBotCount)

		while ReplicatedStorage:GetAttribute("MatchState") ~= "InGame" do
			task.wait(0.25)
		end
		GameStartedAt = os.clock()
		local lastUpdate = os.clock()

		while ReplicatedStorage:GetAttribute("MatchState") == "InGame" do
			local now = os.clock()
			local elapsed = math.max(0, now - lastUpdate)

			lastUpdate = now

			for _, bot in pairs(Bots) do
				updateBotPopulation(bot, elapsed)
				expandBot(bot)
				attackBot(bot)
			end

			task.wait(Config.MicroBotThinkInterval)
		end
	end)
end

return MicroBotService