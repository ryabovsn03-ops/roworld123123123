--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Config = require(
	ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ExpansionConfig")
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

local FrontlineService = {}

local MAP_SIZE = 1000
local TILE_COUNT = 2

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

local function getOwnerColor(ownerId: number): Color3
	local hue = (ownerId * 0.618033988749895) % 1
	return Color3.fromHSV(hue, 0.68, 0.92)
end

local function findFrontier(attackerId: number, defenderId: number)
	local defenderPixels = TerritoryState.GetOwnerPixels(defenderId)
	local candidates = {}
	local seen = {}

	for _, pixel in ipairs(defenderPixels) do
		local isAdjacent = false

		for _, neighbor in ipairs(
			getNeighbors(pixel.Tile, pixel.X, pixel.Y)
			) do
			local owner = WorldOwnership.GetPixelOwner(
				neighbor.Tile,
				neighbor.X,
				neighbor.Y
			)

			if owner == attackerId then
				isAdjacent = true
				break
			end
		end

		if isAdjacent then
			local key = pixel.Tile .. ":" .. pixel.X .. ":" .. pixel.Y

			if not seen[key] then
				seen[key] = true
				table.insert(candidates, pixel)
			end
		end
	end

	return candidates, defenderPixels
end

local function transferPixel(
	oldOwnerId: number,
	newOwnerId: number,
	pixel
): boolean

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
		getOwnerColor(ownerId),
		packet
	)
end

function FrontlineService.Attack(
	attacker: Player,
	defender: Player,
	percentage: number
)
	local attackerId = attacker:GetAttribute("ParticipantId")
	local defenderId = defender:GetAttribute("ParticipantId")

	if type(attackerId) ~= "number"
		or type(defenderId) ~= "number"
		or attackerId == defenderId then

		return {
			Success = false,
			Message = "Некорректные участники боя",
		}
	end

	if ReplicatedStorage:GetAttribute("MatchState") ~= "InGame" then
		return {
			Success = false,
			Message = "Матч ещё не начался",
		}
	end

	if type(percentage) ~= "number"
		or percentage < 1
		or percentage > 75 then

		return {
			Success = false,
			Message = "Некорректный размер армии",
		}
	end

	local attackerPopulation, attackerCapacity =
		PopulationService.Get(attacker)

	local defenderPopulation, defenderCapacity =
		PopulationService.Get(defender)

	if attackerPopulation <= 0 then
		return {
			Success = false,
			Message = "Недостаточно населения",
		}
	end

	local army = math.floor(attackerPopulation * percentage / 100)

	if army < Config.CombatBaseCost then
		return {
			Success = false,
			Message = "Армия слишком мала",
		}
	end

	local initialDefenderPixels =
		TerritoryState.GetOwnerPixelCount(defenderId)

	if initialDefenderPixels == 0 then
		return {
			Success = false,
			Message = "У противника нет территории",
		}
	end

	local frontier = findFrontier(attackerId, defenderId)

	if #frontier == 0 then
		return {
			Success = false,
			Message = "Нет общей границы с противником",
		}
	end

	-- Резервируем отправленную армию.
	PopulationService.Set(
		attacker,
		attackerPopulation - army,
		attackerCapacity
	)

	local remainingArmy = army
	local capturedPixels = {}
	local attackerLosses = 0
	local defenderLosses = 0

	while remainingArmy >= Config.CombatBaseCost do
		if not attacker.Parent or not defender.Parent then
			break
		end

		if ReplicatedStorage:GetAttribute("MatchState") ~= "InGame" then
			break
		end

		local candidates, defenderPixels =
			findFrontier(attackerId, defenderId)

		if #candidates == 0 then
			break
		end

		local selected = candidates[math.random(1, #candidates)]

		local currentDefenderPopulation =
			PopulationService.Get(defender)

		local density = math.ceil(
			currentDefenderPopulation / math.max(1, #defenderPixels)
		)

		local requiredPower =
			Config.CombatBaseCost
			+ math.ceil(
				density * Config.DefenseDensityMultiplier
			)

		if remainingArmy < requiredPower then
			break
		end

		if transferPixel(defenderId, attackerId, selected) then
			local attackerLoss = math.max(
				1,
				math.ceil(requiredPower * Config.AttackerLossFactor)
			)

			local defenderLoss = math.min(
				currentDefenderPopulation,
				math.max(
					1,
					math.ceil(density * Config.DefenderLossFactor)
				)
			)

			remainingArmy = math.max(0, remainingArmy - attackerLoss)

			attackerLosses += attackerLoss
			defenderLosses += defenderLoss

			local newDefenderPopulation =
				math.max(0, currentDefenderPopulation - defenderLoss)

			PopulationService.Set(
				defender,
				newDefenderPopulation,
				defenderCapacity
			)

			table.insert(capturedPixels, {
				Tile = selected.Tile,
				X = selected.X,
				Y = selected.Y,
				OwnerId = attackerId,
			})

			broadcastPixel(attackerId, selected)

			task.wait(Config.FrontlineStepInterval)
		else
			task.wait(0.05)
		end
	end

	-- Выжившая армия возвращается в население страны.
	if attacker.Parent then
		local currentPopulation = PopulationService.Get(attacker)

		PopulationService.Set(
			attacker,
			currentPopulation + remainingArmy,
			attackerCapacity
		)
	end

	return {
		Success = #capturedPixels > 0,
		Message = if #capturedPixels > 0
			then "Бой завершён"
			else "Атака остановлена",
		Captured = #capturedPixels,
		Pixels = capturedPixels,
		AttackerLosses = attackerLosses,
		DefenderLosses = defenderLosses,
		RemainingArmy = remainingArmy,
		AttackerCapacity = attackerCapacity,
		DefenderCapacity = defenderCapacity,
	}
end

return FrontlineService