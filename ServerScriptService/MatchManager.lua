
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

-- REMOTES
local Remotes = ReplicatedStorage:FindFirstChild("Remotes")

if not Remotes then
	Remotes = Instance.new("Folder")
	Remotes.Name = "Remotes"
	Remotes.Parent = ReplicatedStorage
end

local WorldGrid = require(ServerScriptService:WaitForChild("WorldGridService"))
local WorldOwnership = require(ServerScriptService:WaitForChild("WorldOwnershipService"))
local SafePhase = require(ServerScriptService:WaitForChild("SafePhaseService"))

local RegisterSpawnTerritory = Remotes:WaitForChild("RegisterSpawnTerritory", 30)

if not RegisterSpawnTerritory then
	error("[Match] RegisterSpawnTerritory не создан. Проверь ExpansionServer.")
end

assert(
	RegisterSpawnTerritory:IsA("BindableEvent"),
	"RegisterSpawnTerritory должен быть BindableEvent"
)

local RegisterSpawnTerritory = Remotes:WaitForChild("RegisterSpawnTerritory")
-- НАСТРОЙКИ
local MAX_PLAYERS = 50
local VOTE_PERCENT = 0.70

local AUTO_START_SECONDS = 90
local VOTE_START_SECONDS = 10
local SPAWN_SELECTION_SECONDS = 15

local MAP_SIZE = 1000
local TILE_COUNT = 2
local RANDOM_SPAWN_ATTEMPTS = 10000
local MAX_OWNER_ID = 65535

-- REMOTES
local Remotes = ReplicatedStorage:FindFirstChild("Remotes")
if not Remotes then
	Remotes = Instance.new("Folder")
	Remotes.Name = "Remotes"
	Remotes.Parent = ReplicatedStorage
end

local function getRemote(name, className)
	local remote = Remotes:FindFirstChild(name)

	if remote then
		assert(remote.ClassName == className, name .. " должен иметь тип " .. className)
		return remote
	end

	remote = Instance.new(className)
	remote.Name = name
	remote.Parent = Remotes
	return remote
end

local VoteToStart = getRemote("VoteToStart", "RemoteEvent")
local MatchStateUpdated = getRemote("MatchStateUpdated", "RemoteEvent")
local GetMatchStatus = getRemote("GetMatchStatus", "RemoteFunction")

local ChooseSpawnPoint = getRemote("ChooseSpawnPoint", "RemoteEvent")
local SpawnPointResult = getRemote("SpawnPointResult", "RemoteEvent")
local SpawnPointUpdated = getRemote("SpawnPointUpdated", "RemoteEvent")
local GetSpawnPoints = getRemote("GetSpawnPoints", "RemoteFunction")

-- СОСТОЯНИЕ МАТЧА
local MatchState = "Waiting"
ReplicatedStorage:SetAttribute("MatchState", MatchState)
local Votes = {}

local Countdown = AUTO_START_SECONDS
local MatchStartedAt = 0
local AutoStartDeadline = os.clock() + AUTO_START_SECONDS

-- СТАРТОВЫЕ ТОЧКИ
local SelectedSpawns = {}
local PlayerOwnerIds = {}
local NextOwnerId = 1

local SpawnColors = {
	Color3.fromRGB(235, 75, 75),
	Color3.fromRGB(65, 145, 245),
	Color3.fromRGB(70, 200, 125),
	Color3.fromRGB(245, 190, 65),
	Color3.fromRGB(175, 105, 235),
	Color3.fromRGB(50, 205, 210),
	Color3.fromRGB(245, 125, 195),
	Color3.fromRGB(230, 230, 230),
	Color3.fromRGB(235, 145, 65),
	Color3.fromRGB(135, 190, 90),
}

local function getPlayerCount()
	return #Players:GetPlayers()
end

local function getVoteCount()
	local count = 0

	for userId in pairs(Votes) do
		if Players:GetPlayerByUserId(userId) then
			count += 1
		end
	end

	return count
end

local function getRequiredVotes()
	return math.ceil(getPlayerCount() * VOTE_PERCENT)
end

local function getSpawnCount()
	local count = 0

	for userId in pairs(SelectedSpawns) do
		if Players:GetPlayerByUserId(userId) then
			count += 1
		end
	end

	return count
end

local function getStatus()
	return {
		State = MatchState,
		PlayerCount = getPlayerCount(),
		MaxPlayers = MAX_PLAYERS,
		VoteCount = getVoteCount(),
		RequiredVotes = getRequiredVotes(),
		VotePercent = VOTE_PERCENT,
		Countdown = Countdown,
		AutoStartCountdown = math.max(0, math.ceil(AutoStartDeadline - os.clock())),
		SpawnCount = getSpawnCount(),
	}
end

local function broadcastStatus()
	ReplicatedStorage:SetAttribute("MatchState", MatchState)
	MatchStateUpdated:FireAllClients(getStatus())
end

-- ВНУТРЕННИЙ ID УЧАСТНИКА
local function getPlayerOwnerId(player)
	local existing = PlayerOwnerIds[player.UserId]

	if existing then
		return existing
	end

	if NextOwnerId > MAX_OWNER_ID then
		return nil
	end

	local ownerId = NextOwnerId
	NextOwnerId += 1

	PlayerOwnerIds[player.UserId] = ownerId
	player:SetAttribute("ParticipantId", ownerId)

	return ownerId
end

local function getOwnerColor(ownerId)
	local index = ((ownerId - 1) % #SpawnColors) + 1
	return SpawnColors[index]
end

-- ПРОВЕРКА КООРДИНАТ
local function isInteger(value)
	return typeof(value) == "number" and value == math.floor(value)
end

local function isValidCoordinates(tileIndex, x, y)
	return isInteger(tileIndex)
		and isInteger(x)
		and isInteger(y)
		and tileIndex >= 1
		and tileIndex <= TILE_COUNT
		and x >= 0
		and x < MAP_SIZE
		and y >= 0
		and y < MAP_SIZE
end

-- ПОЛУЧЕНИЕ ДАННЫХ МАРКЕРА
local function makeSpawnPacket(player, spawnData)
	return {
		UserId = player.UserId,
		PlayerName = player.Name,
		TileIndex = spawnData.TileIndex,
		X = spawnData.X,
		Y = spawnData.Y,
		ProvinceId = spawnData.ProvinceId,
		OwnerId = spawnData.OwnerId,
		Automatic = spawnData.Automatic,
		Color = getOwnerColor(spawnData.OwnerId),
	}
end

-- НАЗНАЧЕНИЕ СТАРТОВОЙ ТОЧКИ

local function assignSpawnPoint(player, tileIndex, x, y, isAutomatic)
	if not isValidCoordinates(tileIndex, x, y) then
		return false, "Некорректные координаты"
	end

	local provinceId = WorldGrid.GetProvinceAt(tileIndex, x, y)

	if typeof(provinceId) ~= "number" or provinceId <= 0 then
		return false, "Нельзя выбрать воду"
	end

	local ownerId = getPlayerOwnerId(player)

	if not ownerId then
		return false, "Не удалось назначить ID участника"
	end

	local currentOwner = WorldOwnership.GetPixelOwner(tileIndex, x, y)

	if currentOwner == nil then
		return false, "Не удалось проверить пиксель"
	end

	-- Можно выбрать свободный пиксель
	-- или собственную текущую стартовую точку.
	if currentOwner ~= 0 and currentOwner ~= ownerId then
		return false, "Эта точка уже занята"
	end


	local previousSpawn = SelectedSpawns[player.UserId]

	-- Закрепляем новую точку.
	local success, result = WorldOwnership.SetPixelOwner(
		tileIndex,
		x,
		y,
		ownerId
	)

	if not success then
		return false, tostring(result)
	end

	-- Регистрируем новую точку в системе отображения территории.
	RegisterSpawnTerritory:Fire(
		"Add",
		ownerId,
		tileIndex,
		x,
		y
	)

	-- Освобождаем предыдущую точку, если игрок переместился.
	if previousSpawn then
		local samePixel =
			previousSpawn.TileIndex == tileIndex
			and previousSpawn.X == x
			and previousSpawn.Y == y

		if not samePixel then
			local previousOwner = WorldOwnership.GetPixelOwner(
				previousSpawn.TileIndex,
				previousSpawn.X,
				previousSpawn.Y
			)

			if previousOwner == ownerId then
				local releaseSuccess, releaseError =
					WorldOwnership.SetPixelOwner(
						previousSpawn.TileIndex,
						previousSpawn.X,
						previousSpawn.Y,
						0
					)

				if releaseSuccess then
					RegisterSpawnTerritory:Fire(
						"Remove",
						ownerId,
						previousSpawn.TileIndex,
						previousSpawn.X,
						previousSpawn.Y
					)
				else
					warn(
						"[Match] Failed to release previous spawn:",
						player.Name,
						releaseError
					)
				end
			end
		end
	end


	local spawnData = {
		TileIndex = tileIndex,
		X = x,
		Y = y,
		ProvinceId = provinceId,
		OwnerId = ownerId,
		Automatic = isAutomatic == true,
	}

	SelectedSpawns[player.UserId] = spawnData

	player:SetAttribute("SpawnTile", tileIndex)
	player:SetAttribute("SpawnX", x)
	player:SetAttribute("SpawnY", y)
	player:SetAttribute("SpawnProvinceId", provinceId)

	print(
		"[Match] Spawn assigned:",
		player.Name,
		"Tile:", tileIndex,
		"X:", x,
		"Y:", y,
		"Province:", provinceId,
		"Owner:", ownerId,
		"Automatic:", isAutomatic == true,
		"Changed:", previousSpawn ~= nil
	)

	-- Обновляем маркер у всех игроков.
	-- Старый маркер с таким UserId заменится новым.
	SpawnPointUpdated:FireAllClients(
		"Added",
		makeSpawnPacket(player, spawnData)
	)
	
	SpawnPointResult:FireClient(player, {
		Success = true,
		TileIndex = tileIndex,
		X = x,
		Y = y,
		ProvinceId = provinceId,
		Automatic = isAutomatic == true,
	})

	broadcastStatus()

	return true, spawnData
end


-- СЛУЧАЙНАЯ СВОБОДНАЯ ТОЧКА
local function assignRandomSpawnPoint(player)
	if SelectedSpawns[player.UserId] then
		return true
	end

	for attempt = 1, RANDOM_SPAWN_ATTEMPTS do
		local tileIndex = math.random(1, TILE_COUNT)
		local x = math.random(0, MAP_SIZE - 1)
		local y = math.random(0, MAP_SIZE - 1)

		local provinceId = WorldGrid.GetProvinceAt(tileIndex, x, y)

		if typeof(provinceId) == "number" and provinceId > 0 then
			local ownerId = WorldOwnership.GetPixelOwner(tileIndex, x, y)

			if ownerId == 0 then
				local success = assignSpawnPoint(
					player,
					tileIndex,
					x,
					y,
					true
				)

				if success then
					return true
				end
			end
		end
	end

	warn("[Match] Could not find random spawn for:", player.Name)
	return false
end

local function assignMissingSpawnPoints()
	print("[Match] Assigning automatic spawn points...")

	for _, player in ipairs(Players:GetPlayers()) do
		if not SelectedSpawns[player.UserId] then
			assignRandomSpawnPoint(player)
		end
	end

	print("[Match] Spawn assignment finished:", getSpawnCount(), "/", getPlayerCount())
end

-- ПОЛУЧЕНИЕ ВСЕХ УЖЕ НАЗНАЧЕННЫХ ТОЧЕК
GetSpawnPoints.OnServerInvoke = function(player)
	local result = {}

	for userId, spawnData in pairs(SelectedSpawns) do
		local ownerPlayer = Players:GetPlayerByUserId(userId)

		if ownerPlayer then
			table.insert(result, makeSpawnPacket(ownerPlayer, spawnData))
		end
	end

	return result
end

-- ПРИЁМ ВЫБОРА ОТ КЛИЕНТА

ChooseSpawnPoint.OnServerEvent:Connect(function(player, tileIndex, x, y)
	if MatchState ~= "ChoosingSpawn" then
		SpawnPointResult:FireClient(player, {
			Success = false,
			Reason = "Сейчас нельзя выбирать стартовую точку",
		})
		return
	end

	local success, result = assignSpawnPoint(
		player,
		tileIndex,
		x,
		y,
		false
	)

	if not success then
		SpawnPointResult:FireClient(player, {
			Success = false,
			Reason = result,
		})
	end
end)

-- ОЖИДАНИЕ ГОТОВНОСТИ КАРТЫ И ХРАНИЛИЩА
local function waitForWorldServices()
	local timeout = 60
	local elapsed = 0

	while elapsed < timeout do
		if WorldGrid.IsInitialized() and WorldOwnership.IsInitialized() then
			return true
		end

		task.wait(0.1)
		elapsed += 0.1
	end

	warn("[Match] World services initialization timeout")
	return false
end

-- ОБРАТНЫЙ ОТСЧЁТ
local function runCountdown(duration, expectedState, nextFunction)
	for seconds = duration, 1, -1 do
		if MatchState ~= expectedState then
			return
		end

		Countdown = seconds
		broadcastStatus()
		task.wait(1)
	end

	if MatchState ~= expectedState then
		return
	end

	Countdown = 0
	broadcastStatus()
	nextFunction()
end

-- ВЫБОР СТАРТОВЫХ ТОЧЕК
local function startSpawnSelection()
	if not waitForWorldServices() then
		warn("[Match] Cannot start without world services")
		return
	end

	MatchState = "ChoosingSpawn"
	Countdown = SPAWN_SELECTION_SECONDS
	SelectedSpawns = {}

	print("----------------------------------")
	print("[Match] SPAWN SELECTION STARTED")
	print("[Match] Players:", getPlayerCount())
	print("[Match] Selection time:", SPAWN_SELECTION_SECONDS)
	print("----------------------------------")

	broadcastStatus()

	task.spawn(function()
		runCountdown(
			SPAWN_SELECTION_SECONDS,
			"ChoosingSpawn",
			function()
				assignMissingSpawnPoints()

				MatchState = "InGame"
				SafePhase.Start()
				Countdown = 0
				MatchStartedAt = workspace:GetServerTimeNow()
				ReplicatedStorage:SetAttribute("MatchStartedAt", MatchStartedAt)

				print("----------------------------------")
				print("[Match] GAME STARTED")
				print("[Match] Players:", getPlayerCount())
				print("[Match] Spawn points:", getSpawnCount())
				print("[Match] Started at:", MatchStartedAt)
				print("----------------------------------")

				broadcastStatus()
			end
		)
	end)
end

-- ПОДГОТОВКА К ЗАПУСКУ
local function startMatchPreparation(reason)
	if MatchState ~= "Waiting" then
		return
	end

	MatchState = "Starting"
	Countdown = VOTE_START_SECONDS

	print("----------------------------------")
	print("[Match] START COUNTDOWN STARTED")
	print("[Match] Reason:", reason)
	print("[Match] Players:", getPlayerCount())
	print("[Match] Votes:", getVoteCount(), "/", getRequiredVotes())
	print("[Match] Countdown:", VOTE_START_SECONDS)
	print("----------------------------------")

	broadcastStatus()

	task.spawn(function()
		runCountdown(VOTE_START_SECONDS, "Starting", startSpawnSelection)
	end)
end

-- ПРОВЕРКА УСЛОВИЙ ЗАПУСКА
local function checkStartConditions()
	if MatchState ~= "Waiting" then
		return
	end

	local playerCount = getPlayerCount()

	if playerCount <= 0 then
		return
	end

	if playerCount >= MAX_PLAYERS then
		startMatchPreparation("Server is full")
		return
	end

	if getVoteCount() >= getRequiredVotes() then
		startMatchPreparation("Vote threshold reached")
	end
end

-- АВТОМАТИЧЕСКИЙ ЗАПУСК
task.spawn(function()
	local lastCountdown = -1

	while MatchState == "Waiting" do
		local remaining = math.max(0, math.ceil(AutoStartDeadline - os.clock()))

		if remaining ~= lastCountdown then
			lastCountdown = remaining
			Countdown = remaining
			broadcastStatus()
		end

		if remaining <= 0 then
			startMatchPreparation("Automatic 90-second timer")
			return
		end

		task.wait(0.2)
	end
end)

-- ГОЛОСОВАНИЕ
VoteToStart.OnServerEvent:Connect(function(player)
	if MatchState ~= "Waiting" then
		return
	end

	if Votes[player.UserId] then
		return
	end

	Votes[player.UserId] = true

	print(
		"[Match] Vote:",
		player.Name,
		"(" .. getVoteCount() .. "/" .. getRequiredVotes() .. ")"
	)

	checkStartConditions()
	broadcastStatus()
end)

-- ПОДКЛЮЧЕНИЕ ИГРОКА
Players.PlayerAdded:Connect(function(player)
	print("[Match] Player connected:", player.Name)

	player:SetAttribute("Population", 2470)

	task.defer(function()
		broadcastStatus()
		checkStartConditions()
	end)
end)

-- ОТКЛЮЧЕНИЕ ИГРОКА
Players.PlayerRemoving:Connect(function(player)
	Votes[player.UserId] = nil

	local spawnData = SelectedSpawns[player.UserId]

	if spawnData and MatchState == "ChoosingSpawn" then
		WorldOwnership.SetPixelOwner(
			spawnData.TileIndex,
			spawnData.X,
			spawnData.Y,
			0
		)
		RegisterSpawnTerritory:Fire(
			"Remove",
			spawnData.OwnerId,
			spawnData.TileIndex,
			spawnData.X,
			spawnData.Y
		)
		SelectedSpawns[player.UserId] = nil
		SpawnPointUpdated:FireAllClients("Removed", player.UserId)

		print("[Match] Released spawn of disconnected player:", player.Name)
	end

	print("[Match] Player disconnected:", player.Name)

	task.defer(function()
		broadcastStatus()
		checkStartConditions()
	end)
end)

-- ТЕКУЩИЙ СТАТУС МАТЧА
GetMatchStatus.OnServerInvoke = function(player)
	return getStatus()
end

-- ПЕРВИЧНЫЙ СТАТУС
task.defer(function()
	broadcastStatus()
	checkStartConditions()
end)

print("----------------------------------")
print("[Match] MatchManager initialized")
print("[Match] Maximum players:", MAX_PLAYERS)
print("[Match] Vote threshold:", VOTE_PERCENT * 100 .. "%")
print("[Match] Automatic start:", AUTO_START_SECONDS, "seconds")
print("[Match] Vote countdown:", VOTE_START_SECONDS, "seconds")
print("[Match] Spawn selection:", SPAWN_SELECTION_SECONDS, "seconds")
print("[Match] Spawn synchronization: ready")
print("----------------------------------")
