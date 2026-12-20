--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(
	ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ExpansionConfig")
)

local PopulationService = {}

local Initialized = false
local LastUpdate = os.clock()

local function getRemote(): RemoteEvent
	local folder = ReplicatedStorage:FindFirstChild("Remotes")

	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "Remotes"
		folder.Parent = ReplicatedStorage
	end

	local remote = folder:FindFirstChild("PopulationUpdated")

	if not remote then
		remote = Instance.new("RemoteEvent")
		remote.Name = "PopulationUpdated"
		remote.Parent = folder
	end

	return remote :: RemoteEvent
end

local PopulationUpdated = getRemote()

local function send(player: Player)
	local population = player:GetAttribute("Population") or Config.StartingPopulation
	local capacity = player:GetAttribute("PopulationCapacity") or Config.StartingCapacity
	local ratio = math.clamp(population / math.max(1, capacity), 0, 1)
	local growth = Config.GrowthCoefficient * ((population / Config.GrowthPopulationScale) ^ Config.GrowthExponent) * ((1 - ratio) ^ Config.CapacityExponent)
	PopulationUpdated:FireClient(player, {Population=population, Capacity=capacity, GrowthPerSecond=math.floor(growth + 0.5)})
end

function PopulationService.InitializePlayer(player: Player)
	if player:GetAttribute("Population") == nil then
		player:SetAttribute("Population", Config.StartingPopulation)
	end

	if player:GetAttribute("PopulationCapacity") == nil then
		player:SetAttribute("PopulationCapacity", Config.StartingCapacity)
	end

	send(player)
end

function PopulationService.Get(player: Player): (number, number)
	local population = player:GetAttribute("Population")
	local capacity = player:GetAttribute("PopulationCapacity")

	return
		if type(population) == "number" then population else Config.StartingPopulation,
		if type(capacity) == "number" then capacity else Config.StartingCapacity
end

function PopulationService.Set(
	player: Player,
	population: number,
	capacity: number?
)
	local _, oldCapacity = PopulationService.Get(player)

	local newPopulation = math.max(0, math.floor(population))
	local newCapacity = oldCapacity

	if capacity ~= nil then
		newCapacity = math.max(1, math.floor(capacity))
	end

	player:SetAttribute("Population", newPopulation)
	player:SetAttribute("PopulationCapacity", newCapacity)

	send(player)
end

function PopulationService.AddCapacity(player: Player, amount: number)
	local population, capacity = PopulationService.Get(player)

	PopulationService.Set(
		player,
		population,
		capacity + amount
	)
end

function PopulationService.AddPopulation(player: Player, amount: number)
	local population, capacity = PopulationService.Get(player)

	PopulationService.Set(
		player,
		math.min(capacity, population + amount),
		capacity
	)
end

function PopulationService.Initialize()
	if Initialized then
		return
	end

	Initialized = true

	for _, player in ipairs(Players:GetPlayers()) do
		PopulationService.InitializePlayer(player)
	end

	Players.PlayerAdded:Connect(PopulationService.InitializePlayer)

	task.spawn(function()
		while true do
			local now = os.clock()
			local elapsed = math.max(0, now - LastUpdate)

			LastUpdate = now

			local matchState = ReplicatedStorage:GetAttribute("MatchState")

			if matchState == "InGame" then
				for _, player in ipairs(Players:GetPlayers()) do
					local population, capacity = PopulationService.Get(player)

					if population > 0 and population < capacity then
						local ratio = math.clamp(population / capacity, 0, 1)

						local growthPerSecond =
							Config.GrowthCoefficient
							* ((population / Config.GrowthPopulationScale) ^ Config.GrowthExponent)
							* ((1 - ratio) ^ Config.CapacityExponent)

						local accrued = growthPerSecond * elapsed

						if accrued >= 1 then
							PopulationService.Set(
								player,
								math.min(
									capacity,
									population + math.floor(accrued)
								),
								capacity
							)
						end
					end
				end
			end

			task.wait(Config.GrowthUpdateInterval)
		end
	end)

	print("[Population] Service initialized")
end

return PopulationService