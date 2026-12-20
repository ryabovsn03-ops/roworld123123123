
local Players = game:GetService("Players")
local AssetService = game:GetService("AssetService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local RunService = game:GetService("RunService")
local Player = Players.LocalPlayer
local PlayerGui = Player:WaitForChild("PlayerGui")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("MapConfig"))
-- Mapes World mask is authoritative; no legacy OpenFront land corrections.
local CountryBotConfig = require(Shared:WaitForChild("CountryBotConfig"))

local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local GetProvinceInfo = Remotes:WaitForChild("GetProvinceInfo")
local ChooseSpawnPoint = Remotes:WaitForChild("ChooseSpawnPoint")
local SpawnPointResult = Remotes:WaitForChild("SpawnPointResult")
local SpawnPointUpdated = Remotes:WaitForChild("SpawnPointUpdated")
local GetSpawnPoints = Remotes:WaitForChild("GetSpawnPoints")
local MatchStateUpdated = Remotes:WaitForChild("MatchStateUpdated")
local GetMatchStatus = Remotes:WaitForChild("GetMatchStatus")
local TerritoryPixelsUpdated = Remotes:WaitForChild("TerritoryPixelsUpdated")
local TerritoryUpdated = Remotes:WaitForChild("TerritoryUpdated")
local TerritorySyncReady = Remotes:WaitForChild("TerritorySyncReady")
local GetTerritorySnapshot = Remotes:WaitForChild("GetTerritorySnapshot")
local ExpandTerritory = Remotes:WaitForChild("ExpandTerritory")
local SIZE = 1000
local function getGuiPosition(screenPosition)
	local inset = GuiService:GetGuiInset()
	return screenPosition - inset
end
local Zoom = 1
local Pan = Vector2.zero

local Dragging = false
local PressPosition = nil
local StartPan = nil
local Touches = {}

local SelectedProvince = nil
local MapCanvas
local MapViewport
local InfoPanel
local ZoomLabel

local Tiles = {}
local PixelOwners = {}
local OwnerCounts = {}
local OwnerColors = {}
local CountryLabels = {}
local CountryLabelsByOwnerId = {}

local function pixelOwnerKey(tile, x, y)
	return tostring(tile) .. ":" .. tostring(x) .. ":" .. tostring(y)
end

local MatchState = "Waiting"
local SpawnRequestPending = false

local SpawnMarkers = {}
local OwnSpawnData = nil
local AutoFocusToken = 0
local AutoFocusRunning = false
local AutoFocusCompleted = false
local tryAutoFocus

local function make(className, properties, parent)
	local object = Instance.new(className)

	for key, value in pairs(properties) do
		object[key] = value
	end

	object.Parent = parent
	return object
end

-- ИНТЕРФЕЙС
local old = PlayerGui:FindFirstChild("WorldMapGui")
if old then
	old:Destroy()
end

local Gui = make("ScreenGui", {
	Name = "WorldMapGui",
	ResetOnSpawn = false,
	IgnoreGuiInset = true,
	DisplayOrder = 5
}, PlayerGui)

make("Frame", {
	Name = "Background",
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.fromRGB(12, 18, 25),
	BorderSizePixel = 0
}, Gui)

local Top = make("Frame", {
	Name = "LegacyTopBar",
	Visible = false,
	Size = UDim2.new(1, 0, 0, 64),
	BackgroundColor3 = Color3.fromRGB(17, 26, 36),
	BorderSizePixel = 0
}, Gui)

make("TextLabel", {
	Position = UDim2.fromOffset(22, 8),
	Size = UDim2.fromOffset(300, 28),
	BackgroundTransparency = 1,
	Font = Enum.Font.GothamBold,
	Text = "WORLD CONQUEST",
	TextColor3 = Color3.fromRGB(240, 245, 250),
	TextSize = 19,
	TextXAlignment = Enum.TextXAlignment.Left
}, Top)

make("TextLabel", {
	Position = UDim2.fromOffset(23, 35),
	Size = UDim2.fromOffset(300, 18),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	Text = "GLOBAL STRATEGY",
	TextColor3 = Color3.fromRGB(135, 155, 175),
	TextSize = 10,
	TextXAlignment = Enum.TextXAlignment.Left
}, Top)

ZoomLabel = make("TextLabel", {
	AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -22, 0.5, 0),
	Size = UDim2.fromOffset(100, 25),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	Text = "100%",
	TextColor3 = Color3.new(1, 1, 1),
	TextSize = 13
}, Top)

MapViewport = make("Frame", {
	Name = "MapViewport",
	Position = UDim2.fromScale(0, 0),
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Config.Ocean,
	BorderSizePixel = 0,
	ClipsDescendants = true,
	Active = true
}, Gui)

MapCanvas = make("Frame", {
	Name = "MapCanvas",
	BackgroundTransparency = 1,
	BorderSizePixel = 0
}, MapViewport)

-- ПАНЕЛЬ ПРОВИНЦИИ
local function createInfoPanel()
	local panel = make("Frame", {
		Name = "ProvinceInfo",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, 88),
		Size = UDim2.fromOffset(270, 180),
		BackgroundColor3 = Color3.fromRGB(17, 26, 36),
		BorderSizePixel = 0,
		ZIndex = 20
	}, MapViewport)

	make("UICorner", {
		CornerRadius = UDim.new(0, 9)
	}, panel)

	local name = make("TextLabel", {
		Name = "ProvinceName",
		Position = UDim2.fromOffset(16, 16),
		Size = UDim2.new(1, -32, 0, 32),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		Text = "Выбери клетку",
		TextColor3 = Color3.new(1, 1, 1),
		TextSize = 16,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 21
	}, panel)

	local country = make("TextLabel", {
		Name = "Country",
		Position = UDim2.fromOffset(16, 53),
		Size = UDim2.new(1, -32, 0, 25),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = "Нажми на территорию",
		TextColor3 = Color3.fromRGB(155, 175, 190),
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 21
	}, panel)

	local owner = make("TextLabel", {
		Name = "Owner",
		Position = UDim2.fromOffset(16, 87),
		Size = UDim2.new(1, -32, 0, 25),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = "Владелец: отсутствует",
		TextColor3 = Color3.fromRGB(155, 175, 190),
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 21
	}, panel)

	local status = make("TextLabel", {
		Name = "Status",
		Position = UDim2.fromOffset(16, 120),
		Size = UDim2.new(1, -32, 0, 25),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium,
		Text = "НЕЙТРАЛЬНАЯ ТЕРРИТОРИЯ",
		TextColor3 = Color3.fromRGB(110, 190, 145),
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 21
	}, panel)

	return {
		Frame = panel,
		Name = name,
		Country = country,
		Owner = owner,
		Status = status
	}
end

InfoPanel = createInfoPanel()
InfoPanel.Frame.Visible = false

-- ЗАГРУЗКА МАСОК И ОТДЕЛЬНОГО ПРИРОДНОГО ФОНА
-- Маски остаются только для определения суши и ID провинций.
-- Их EditableImage используется как прозрачный слой владений.
local function createTile(maskAssetId, terrainAssetId, tileIndex)
	local success, editable = pcall(function()
		return AssetService:CreateEditableImageAsync(
			Content.fromUri(maskAssetId)
		)
	end)

	if not success or not editable then
		error(
			"[WorldConquest] Не удалось загрузить маску EditableImage: "
				.. tostring(editable)
		)
	end

	if editable.Size.X ~= SIZE or editable.Size.Y ~= SIZE then
		error("[WorldConquest] Маска должна быть 1000x1000")
	end

	-- Сохраняем исходные пиксели маски в памяти до очистки EditableImage.
	local raw = editable:ReadPixelsBuffer(
		Vector2.zero,
		Vector2.new(SIZE, SIZE)
	)
	-- Mapes mask is authoritative; do not apply OpenFront-specific cell corrections.

	-- Обнуляем RGBA: прозрачный слой, на котором будут только владения.
	-- Это позволяет не создавать дополнительные EditableImage и не менять
	-- исходные данные маски, нужные для кликов и определения провинций.
	local transparent = buffer.create(SIZE * SIZE * 4)
	editable:WritePixelsBuffer(
		Vector2.zero,
		Vector2.new(SIZE, SIZE),
		transparent
	)

	local terrainImage = make("ImageLabel", {
		Name = "TerrainTile" .. tileIndex,
		Position = UDim2.new((tileIndex - 1) * 0.5, 0, 0, 0),
		Size = UDim2.new(0.5, 0, 1, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScaleType = Enum.ScaleType.Stretch,
		Image = terrainAssetId,
		ZIndex = 1
	}, MapCanvas)

	local ownershipImage = make("ImageLabel", {
		Name = "OwnershipTile" .. tileIndex,
		Position = UDim2.new((tileIndex - 1) * 0.5, 0, 0, 0),
		Size = UDim2.new(0.5, 0, 1, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScaleType = Enum.ScaleType.Stretch,
		ImageContent = Content.fromObject(editable),
		ZIndex = 2
	}, MapCanvas)

	Tiles[tileIndex] = {
		Editable = editable,
		Raw = raw,
		Image = ownershipImage,
		TerrainImage = terrainImage
	}
end

createTile(Config.WestMaskImage, Config.WestTerrainImage, 1)
createTile(Config.EastMaskImage, Config.EastTerrainImage, 2)

local function formatCompactNumber(value)
	if value >= 1000000 then return string.format("%.2fM", value / 1000000) end
	if value >= 1000 then return string.format("%.2fK", value / 1000) end
	return tostring(math.floor(value))
end

for index, nation in ipairs(CountryBotConfig.Nations) do
	local startPopulation = math.floor(2470 * (tonumber(nation.Strength) or 1))
	local label = make("TextLabel", {
		Name = "CountryLabel_" .. tostring(index),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale((nation.X + 0.5) / Config.Width, (nation.Y + 0.5) / Config.Height),
		Size = UDim2.fromOffset(164, 38),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamBold,
		Text = tostring(nation.FlagEmoji or "") .. " " .. nation.Name .. "\n" .. formatCompactNumber(startPopulation),
		TextColor3 = Color3.fromRGB(40, 40, 40),
		TextStrokeColor3 = Color3.fromRGB(245, 242, 230),
		TextStrokeTransparency = 0.25,
		TextSize = 12,
		TextWrapped = true,
		ZIndex = 5,
	}, MapCanvas)
	table.insert(CountryLabels, label)
	CountryLabelsByOwnerId[CountryBotConfig.OwnerIdBase + index] = label
end

local countryPopulationEvent = Remotes:FindFirstChild("CountryBotPopulationUpdated") or Remotes:WaitForChild("CountryBotPopulationUpdated", 30)
if countryPopulationEvent then
	countryPopulationEvent.OnClientEvent:Connect(function(ownerId, population)
		local label = CountryLabelsByOwnerId[tonumber(ownerId)]
		if label then
			local index = tonumber(ownerId) - CountryBotConfig.OwnerIdBase
			local nation = CountryBotConfig.Nations[index]
			label.Text = tostring(nation and nation.FlagEmoji or "") .. " " .. tostring(nation and nation.Name or "Страна") .. "\n" .. formatCompactNumber(tonumber(population) or 0)
		end
	end)
end

local function updateCountryLabelVisibility()
	local visible = Zoom >= 1.25
	for _, label in ipairs(CountryLabels) do label.Visible = visible end
end

-- РАСКРАСКА ЗАХВАЧЕННЫХ ТЕРРИТОРИЙ

local function getProvincePixelId(tileIndex, x, y)
	if x < 0 or x >= SIZE or y < 0 or y >= SIZE then
		return -1
	end

	local raw = Tiles[tileIndex].Raw
	local offset = (y * SIZE + x) * 4

	local r = buffer.readu8(raw, offset)
	local g = buffer.readu8(raw, offset + 1)
	local b = buffer.readu8(raw, offset + 2)

	return r * 65536 + g * 256 + b
end

local function getOwnerColor(ownerId)
	if typeof(ownerId) == "number" and ownerId >= 59801 and ownerId <= 60000 then
		return Color3.fromRGB(137, 143, 148)
	end
	local numericId = math.abs(tonumber(ownerId) or 1)
	local hue = (numericId * 0.618033988749895) % 1
	return Color3.fromHSV(hue, 0.68, 0.92)
end

local function getOwnerAtGlobal(globalX, y)
	if globalX < 0 or globalX >= Config.Width or y < 0 or y >= Config.Height then return 0 end
	local tile = math.floor(globalX / SIZE) + 1
	local x = globalX % SIZE
	return PixelOwners[pixelOwnerKey(tile, x, y)] or 0
end

local function writeOverlayPixel(tileIndex, x, y, ownerId)
	if not Tiles[tileIndex] then return end
	local color = Color3.new(0, 0, 0)
	local alpha = 0
	if ownerId and ownerId > 0 then
		local base = OwnerColors[ownerId] or getOwnerColor(ownerId)
		local globalX = (tileIndex - 1) * SIZE + x
		local isBorder = false
		for _, d in ipairs({{0,-1},{0,1},{-1,0},{1,0}}) do
			if getOwnerAtGlobal(globalX + d[1], y + d[2]) ~= ownerId then
				isBorder = true
				break
			end
		end
		if isBorder then
			color = base:Lerp(Color3.fromRGB(18, 22, 27), 0.55)
			alpha = 235
		else
			color = base:Lerp(Color3.fromRGB(255, 255, 255), 0.28)
			alpha = 145
		end
	end
	local pixelBuffer = buffer.create(4)
	buffer.writeu8(pixelBuffer, 0, math.floor(color.R * 255))
	buffer.writeu8(pixelBuffer, 1, math.floor(color.G * 255))
	buffer.writeu8(pixelBuffer, 2, math.floor(color.B * 255))
	buffer.writeu8(pixelBuffer, 3, alpha)
	Tiles[tileIndex].Editable:WritePixelsBuffer(Vector2.new(x, y), Vector2.new(1, 1), pixelBuffer)
end

local function refreshPixelAndNeighbors(tileIndex, x, y)
	local ownerId = PixelOwners[pixelOwnerKey(tileIndex, x, y)] or 0
	writeOverlayPixel(tileIndex, x, y, ownerId)
	local globalX = (tileIndex - 1) * SIZE + x
	for _, d in ipairs({{0,-1},{0,1},{-1,0},{1,0}}) do
		local nx, ny = globalX + d[1], y + d[2]
		if nx >= 0 and nx < Config.Width and ny >= 0 and ny < Config.Height then
			local neighborTile = math.floor(nx / SIZE) + 1
			local neighborX = nx % SIZE
			local neighborOwner = PixelOwners[pixelOwnerKey(neighborTile, neighborX, ny)] or 0
			if neighborOwner > 0 then writeOverlayPixel(neighborTile, neighborX, ny, neighborOwner) end
		end
	end
end

local function updateLocalTerritoryStats()
	local myOwnerId = tonumber(Player:GetAttribute("ParticipantId"))
	if not myOwnerId then return end
	local myCount = OwnerCounts[myOwnerId] or 0
	local rank = 1
	for ownerId, count in pairs(OwnerCounts) do
		if ownerId ~= myOwnerId and count > myCount then rank += 1 end
	end
	Player:SetAttribute("OwnedPixelCount", myCount)
	Player:SetAttribute("TerritoryRank", rank)
	Player:SetAttribute("TerritoryPercent", (myCount / math.max(1, Config.LandPixelCount)) * 100)
end

Player:GetAttributeChangedSignal("ParticipantId"):Connect(updateLocalTerritoryStats)

local function applyTerritoryPixel(tileIndex, x, y, ownerColor, ownerId, refresh)
	if not Tiles[tileIndex] or x < 0 or x >= SIZE or y < 0 or y >= SIZE then return end
	if getProvincePixelId(tileIndex, x, y) <= 0 then return end
	local key = pixelOwnerKey(tileIndex, x, y)
	local previousOwner = PixelOwners[key] or 0
	local newOwner = tonumber(ownerId) or 0
	if previousOwner ~= newOwner then
		if previousOwner > 0 then OwnerCounts[previousOwner] = math.max(0, (OwnerCounts[previousOwner] or 1) - 1) end
		if newOwner > 0 then OwnerCounts[newOwner] = (OwnerCounts[newOwner] or 0) + 1 end
	end
	if newOwner > 0 then
		PixelOwners[key] = newOwner
		if typeof(ownerColor) == "Color3" then OwnerColors[newOwner] = ownerColor end
	else
		PixelOwners[key] = nil
	end
	if refresh then
		refreshPixelAndNeighbors(tileIndex, x, y)
	else
		writeOverlayPixel(tileIndex, x, y, newOwner)
	end
end

local function applyTerritoryPixels(pixels, ownerColor, ownerId, refresh)
	if typeof(pixels) ~= "table" then return 0 end
	local applied = 0
	for _, pixel in ipairs(pixels) do
		if typeof(pixel) == "table" then
			local tile = pixel.Tile or pixel.TileIndex or pixel.tile
			local x = pixel.X or pixel.x
			local y = pixel.Y or pixel.y
			local pixelOwnerId = pixel.OwnerId or ownerId
			if typeof(tile) == "number" and typeof(x) == "number" and typeof(y) == "number" then
				applyTerritoryPixel(tile, x, y, ownerColor, pixelOwnerId, false)
				if refresh then refreshPixelAndNeighbors(tile, x, y) end
				applied += 1
			end
		end
	end
	updateLocalTerritoryStats()
	return applied
end

local function rebuildTerritoryBorders()
	for key, ownerId in pairs(PixelOwners) do
		if ownerId and ownerId > 0 then
			local tileText, xText, yText = string.match(key, "^(%d+):(%d+):(%d+)$")
			if tileText then writeOverlayPixel(tonumber(tileText), tonumber(xText), tonumber(yText), ownerId) end
		end
	end
end

local function applyTerritoryUpdate(ownerId, color, pixels)
	-- Новая форма: (ownerId, Color3, pixelArray).
	if typeof(ownerId) == "table" then
		local payload = ownerId
		ownerId = payload.OwnerId or payload.Owner or payload.ownerId
		color = payload.Color or payload.color
		pixels = payload.Pixels or payload.pixels
	end

	-- Совместимость с вариантом (ownerId, pixelArray, Color3).
	if typeof(color) == "table" and typeof(pixels) == "Color3" then
		color, pixels = pixels, color
	end

	if typeof(color) ~= "Color3" then
		color = getOwnerColor(ownerId)
	end

	applyTerritoryPixels(pixels, color, ownerId, true)
end

local function loadTerritorySnapshot()
	local success, snapshot = pcall(function()
		return GetTerritorySnapshot:InvokeServer()
	end)

	if not success then
		warn("[WorldConquest] Не удалось загрузить территории:", snapshot)
		return false
	end

	if typeof(snapshot) ~= "table" then
		return false
	end

	local territories = snapshot.Territories or snapshot.territories or snapshot
	if typeof(territories) ~= "table" then
		return false
	end

	local ownerCount = 0
	local pixelCount = 0
	for _, territory in pairs(territories) do
		if typeof(territory) == "table" then
			local color = territory.Color or territory.color
			local pixels = territory.Pixels or territory.pixels
			local ownerId = territory.OwnerId or territory.Owner or territory.ownerId
			if typeof(color) ~= "Color3" then
				color = getOwnerColor(ownerId)
			end
			local applied = applyTerritoryPixels(pixels, color, ownerId, false)
			if applied > 0 then
				ownerCount += 1
				pixelCount += applied
			end
		end
	end

	if pixelCount > 0 then
		print("[WorldConquest] Территории загружены:", ownerCount, "владельцев, пикселей:", pixelCount)
		return true
	end

	return false
end

TerritoryPixelsUpdated.OnClientEvent:Connect(applyTerritoryUpdate)
TerritoryUpdated.OnClientEvent:Connect(applyTerritoryUpdate)

TerritorySyncReady.OnClientEvent:Connect(function()
	task.delay(0.2, loadTerritorySnapshot)
end)

-- Снимок нельзя запрашивать только один раз при запуске: карта и ownership
-- инициализируются асинхронно. Повторяем запрос, пока сервер не вернёт пиксели.
task.spawn(function()
	for attempt = 1, 30 do
		if loadTerritorySnapshot() then
			return
		end
		task.wait(1)
	end
	warn("[WorldConquest] Снимок территорий пока пуст. Ожидаю серверные обновления.")
end)

-- МАСШТАБИРОВАНИЕ И ПЕРЕМЕЩЕНИЕ
local function updateMap()
	local viewport = MapViewport.AbsoluteSize

	local baseHeight = math.min(
		viewport.Y,
		viewport.X / 2
	)

	local baseWidth = baseHeight * 2

	local width = baseWidth * Zoom
	local height = baseHeight * Zoom

	local maxX = math.max(0, (width - viewport.X) / 2)
	local maxY = math.max(0, (height - viewport.Y) / 2)

	Pan = Vector2.new(
		math.clamp(Pan.X, -maxX, maxX),
		math.clamp(Pan.Y, -maxY, maxY)
	)

	MapCanvas.Size = UDim2.fromOffset(width, height)

	MapCanvas.Position = UDim2.fromOffset(
		(viewport.X - width) / 2 + Pan.X,
		(viewport.Y - height) / 2 + Pan.Y
	)

	ZoomLabel.Text = tostring(math.floor(Zoom * 100)) .. "%"
	updateCountryLabelVisibility()
end

-- Плавно приближаем карту к собственной стартовой точке после начала матча.
local function cancelAutoFocus()
	if AutoFocusRunning then
		AutoFocusToken += 1
		AutoFocusRunning = false
		AutoFocusCompleted = true
	end
end

tryAutoFocus = function()
	if MatchState ~= "InGame"
		or not OwnSpawnData
		or AutoFocusCompleted
		or AutoFocusRunning then
		return
	end

	local viewport = MapViewport.AbsoluteSize
	if viewport.X <= 0 or viewport.Y <= 0 then
		return
	end

	local spawn = OwnSpawnData
	local globalX = (spawn.TileIndex - 1) * SIZE + spawn.X
	local normalizedX = (globalX + 0.5) / Config.Width
	local normalizedY = (spawn.Y + 0.5) / Config.Height

	local baseHeight = math.min(viewport.Y, viewport.X / 2)
	local baseWidth = baseHeight * 2
	local targetZoom = math.clamp(4, Config.MinZoom, Config.MaxZoom)
	local targetWidth = baseWidth * targetZoom
	local targetHeight = baseHeight * targetZoom

	-- Pan рассчитан так, чтобы стартовый пиксель оказался в центре экрана.
	local targetPan = Vector2.new(
		targetWidth / 2 - normalizedX * targetWidth,
		targetHeight / 2 - normalizedY * targetHeight
	)

	local startZoom = Zoom
	local startPan = Pan
	local duration = 1.25
	local startedAt = os.clock()
	AutoFocusToken += 1
	local myToken = AutoFocusToken
	AutoFocusRunning = true

	while true do
		if myToken ~= AutoFocusToken then
			return
		end

		local alpha = math.clamp((os.clock() - startedAt) / duration, 0, 1)
		local eased = 1 - (1 - alpha) ^ 3

		Zoom = startZoom + (targetZoom - startZoom) * eased
		Pan = startPan:Lerp(targetPan, eased)
		updateMap()

		if alpha >= 1 then
			break
		end

		RunService.RenderStepped:Wait()
	end

	if myToken == AutoFocusToken then
		Zoom = targetZoom
		Pan = targetPan
		updateMap()
		AutoFocusRunning = false
		AutoFocusCompleted = true
		print("[WorldConquest] Камера сфокусирована на стартовой точке")
	end
end

local function setZoom(newZoom, point)
	cancelAutoFocus()
	newZoom = math.clamp(
		newZoom,
		Config.MinZoom,
		Config.MaxZoom
	)

	local center = MapViewport.AbsoluteSize / 2

	local relative = point - center - Pan
	local mapPoint = relative / Zoom

	Zoom = newZoom
	Pan = point - center - mapPoint * Zoom

	updateMap()
end

-- ПРЕОБРАЗОВАНИЕ ЭКРАННЫХ КООРДИНАТ В ПИКСЕЛЬ КАРТЫ
local function getMapPixel(screenPosition)
	local canvasPosition = MapCanvas.AbsolutePosition
	local canvasSize = MapCanvas.AbsoluteSize

	local x = screenPosition.X - canvasPosition.X
	local y = screenPosition.Y - canvasPosition.Y

	if x < 0 or y < 0 or x >= canvasSize.X or y >= canvasSize.Y then
		return nil
	end

	local normalizedX = x / canvasSize.X
	local normalizedY = y / canvasSize.Y

	local pixelX = math.clamp(
		math.floor(normalizedX * Config.Width),
		0,
		Config.Width - 1
	)

	local pixelY = math.clamp(
		math.floor(normalizedY * Config.Height),
		0,
		Config.Height - 1
	)

	local tileIndex = pixelX < SIZE and 1 or 2
	local localX = pixelX % SIZE

	local raw = Tiles[tileIndex].Raw
	local offset = (pixelY * SIZE + localX) * 4

	local r = buffer.readu8(raw, offset)
	local g = buffer.readu8(raw, offset + 1)
	local b = buffer.readu8(raw, offset + 2)

	-- Mapes PNG mask uses white RGB (>127) for land and black RGB for water.
	-- Keep this identical to WorldGridService.isLandRaw; comparing the packed
	-- RGB value with 1 incorrectly classified every land click as water.
	if r <= 127 then return nil end
	local cellId = pixelY * Config.Width + pixelX + 1
	if cellId < 1 or cellId > Config.CellCount then return nil end
	return {TileIndex=tileIndex, X=localX, Y=pixelY, ProvinceId=cellId, GlobalX=pixelX}
end

local function getProvinceId(screenPosition)
	local pixel = getMapPixel(screenPosition)

	if not pixel then
		return nil
	end

	return pixel.ProvinceId
end

-- МАРКЕРЫ СТАРТОВЫХ ТОЧЕК
local function createSpawnMarker(data)
	if typeof(data) ~= "table" then
		return
	end

	if typeof(data.UserId) ~= "number"
		or typeof(data.TileIndex) ~= "number"
		or typeof(data.X) ~= "number"
		or typeof(data.Y) ~= "number" then
		return
	end

	local userId = data.UserId

	if SpawnMarkers[userId] then
		SpawnMarkers[userId]:Destroy()
		SpawnMarkers[userId] = nil
	end

	local globalX = (data.TileIndex - 1) * SIZE + data.X
	local color = data.Color or Color3.fromRGB(235, 190, 65)

	if userId == Player.UserId then
		OwnSpawnData = {
			TileIndex = data.TileIndex,
			X = data.X,
			Y = data.Y
		}

		if tryAutoFocus then
			task.defer(tryAutoFocus)
		end
	end

	-- Прозрачная группа привязана к координате спавна.
	-- Аватар находится слева от точки, имя — справа от аватара.
	local marker = make("Frame", {
		Name = "Spawn_" .. tostring(userId),
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(
			(globalX + 0.5) / Config.Width,
			(data.Y + 0.5) / Config.Height
		),
		Size = UDim2.fromOffset(190, 32),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 20
	}, MapCanvas)

	local avatar = make("ImageLabel", {
		Name = "PlayerAvatar",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, -20, 0.5, 0),
		Size = UDim2.fromOffset(26, 26),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Image = "",
		ScaleType = Enum.ScaleType.Crop,
		ZIndex = 22
	}, marker)

	make("UICorner", {
		CornerRadius = UDim.new(1, 0)
	}, avatar)

	make("UIStroke", {
		Color = Color3.fromRGB(245, 245, 245),
		Thickness = 1.5,
		Transparency = 0.05
	}, avatar)

	-- Небольшая точка остаётся на точной координате выбранного спавна.
	local spawnDot = make("Frame", {
		Name = "SpawnCoordinate",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.fromOffset(6, 6),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		ZIndex = 23
	}, marker)

	make("UICorner", {
		CornerRadius = UDim.new(1, 0)
	}, spawnDot)

	make("UIStroke", {
		Color = Color3.new(1, 1, 1),
		Thickness = 1,
		Transparency = 0
	}, spawnDot)

	local displayName = data.DisplayName
	if typeof(displayName) ~= "string" or displayName == "" then
		local player = Players:GetPlayerByUserId(userId)
		displayName = player and player.DisplayName or data.PlayerName or "Игрок"
	end

	local labelText = tostring(displayName)
	if data.Automatic then
		labelText ..= " • AUTO"
	end

	make("TextLabel", {
		Name = "PlayerLabel",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 10, 0.5, 0),
		Size = UDim2.fromOffset(175, 26),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamBold,
		Text = labelText,
		TextColor3 = Color3.new(1, 1, 1),
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextStrokeColor3 = Color3.fromRGB(12, 18, 25),
		TextStrokeTransparency = 0.2,
		ZIndex = 21
	}, marker)

	SpawnMarkers[userId] = marker

	task.spawn(function()
		local success, image = pcall(function()
			local content, _isReady = Players:GetUserThumbnailAsync(
				userId,
				Enum.ThumbnailType.HeadShot,
				Enum.ThumbnailSize.Size100x100
			)
			return content
		end)

		if success and marker.Parent and avatar.Parent then
			avatar.Image = image
		end
	end)
end

local function removeSpawnMarker(userId)
	local marker = SpawnMarkers[userId]

	if userId == Player.UserId then
		OwnSpawnData = nil
	end

	if marker then
		marker:Destroy()
		SpawnMarkers[userId] = nil
	end
end

local function loadExistingSpawnMarkers()
	local success, result = pcall(function()
		return GetSpawnPoints:InvokeServer()
	end)

	if not success then
		warn("[WorldConquest] Не удалось получить стартовые точки:", result)
		return
	end

	if typeof(result) ~= "table" then
		return
	end

	for _, data in ipairs(result) do
		createSpawnMarker(data)
	end

	print("[WorldConquest] Загружено стартовых точек:", #result)
end

-- ВЫБОР ПРОВИНЦИИ И ЦЕЛИ ДЛЯ БОЯ
local function clearCombatTarget()
	ReplicatedStorage:SetAttribute("SelectedCombatOwnerId", nil)
	ReplicatedStorage:SetAttribute("SelectedCombatTargetName", nil)
	ReplicatedStorage:SetAttribute("SelectedCombatUserId", nil)
end

clearCombatTarget()

local MICRO_BOT_MIN_OWNER_ID = 59801
local MICRO_BOT_MAX_OWNER_ID = 60000

local MICRO_BOT_NAMES = {
	"GrayFox", "TinyState", "PixelOne", "NorthBot",
	"MicroLand", "SmallNation", "StoneFox", "LittleKing",
	"MiniState", "DustLand", "GrayWolf", "PixelFox",
	"SmallWorld", "MicroFox", "TinyKing", "GrayBear",
	"MiniLand", "LittleState", "NorthFox", "MicroWolf",
	"SmallBear", "PixelState", "DustFox", "TinyWorld",
}

local MICRO_BOT_ADJECTIVES = {
	"Ash", "Blue", "Bright", "Calm", "Cold",
	"Copper", "Crystal", "Dark", "Dawn", "Deep",
	"Distant", "Ember", "Frost", "Golden", "Iron",
	"Lunar", "Misty", "Night", "Quiet", "Rapid",
}

local MICRO_BOT_NOUNS = {
	"Badger", "Beacon", "Birch", "Comet", "Crown",
	"Delta", "Falcon", "Field", "Flame", "Forest",
	"Harbor", "Hawk", "Island", "Marble", "Meteor",
	"Mountain", "Orbit", "Otter", "River", "Sparrow",
}

local COUNTRY_BOT_NAMES = {}
for index, nation in ipairs(CountryBotConfig.Nations) do
	COUNTRY_BOT_NAMES[CountryBotConfig.OwnerIdBase + index] = nation.Name
end

local function getCountryBotName(ownerId)
	return COUNTRY_BOT_NAMES[ownerId]
end

local function getMicroBotName(ownerId)
	if typeof(ownerId) ~= "number"
		or ownerId < MICRO_BOT_MIN_OWNER_ID
		or ownerId > MICRO_BOT_MAX_OWNER_ID then
		return nil
	end

	local index = MICRO_BOT_MAX_OWNER_ID - ownerId + 1
	if index <= #MICRO_BOT_NAMES then
		return MICRO_BOT_NAMES[index]
	end

	local generatedIndex = index - #MICRO_BOT_NAMES - 1
	local adjectiveIndex = math.floor(generatedIndex / #MICRO_BOT_NOUNS) + 1
	local nounIndex = (generatedIndex % #MICRO_BOT_NOUNS) + 1
	return MICRO_BOT_ADJECTIVES[adjectiveIndex] .. MICRO_BOT_NOUNS[nounIndex]
end

local function findPlayerByOwnerId(ownerId)
	if typeof(ownerId) ~= "number" then
		return nil
	end

	for _, candidate in ipairs(Players:GetPlayers()) do
		local participantId = candidate:GetAttribute("ParticipantId")
		if participantId == ownerId or candidate.UserId == ownerId then
			return candidate
		end
	end

	return nil
end

local function selectProvince(screenPosition)
	local clickedPixel = getMapPixel(screenPosition)
	local id = clickedPixel and clickedPixel.ProvinceId or nil
	if not id then
		clearCombatTarget()
		return
	end

	local success, info = pcall(function()
		return GetProvinceInfo:InvokeServer(id)
	end)

	if not success or typeof(info) ~= "table" then
		clearCombatTarget()
		warn("[WorldConquest] Не удалось получить клетку")
		return
	end

	SelectedProvince = id
	InfoPanel.Frame.Visible = true
	InfoPanel.Name.Text = tostring(info.Name or ("Клетка " .. tostring(id)))
	InfoPanel.Country.Text = "ID территории: " .. tostring(info.Id or id)
	clearCombatTarget()

	local ownerId = tonumber(info.OwnerUserId) or 0
	if clickedPixel then
		local pixelOwner = PixelOwners[pixelOwnerKey(clickedPixel.TileIndex, clickedPixel.X, clickedPixel.Y)]
		if pixelOwner ~= nil then ownerId = pixelOwner end
	end

	if ownerId == 0 then
		InfoPanel.Owner.Text = "Владелец: отсутствует"
		InfoPanel.Status.Text = "НЕЙТРАЛЬНАЯ ТЕРРИТОРИЯ"
		InfoPanel.Status.TextColor3 = Color3.fromRGB(110, 190, 145)
	else
		local ownerPlayer = findPlayerByOwnerId(ownerId)
		local localParticipantId = Player:GetAttribute("ParticipantId")
		local isOwnTerritory = ownerId == localParticipantId or ownerId == Player.UserId

		if ownerPlayer then
			InfoPanel.Owner.Text = "Владелец: " .. ownerPlayer.DisplayName
		elseif getCountryBotName(ownerId) then
			InfoPanel.Owner.Text = "Страна: " .. getCountryBotName(ownerId)
		elseif getMicroBotName(ownerId) then
			InfoPanel.Owner.Text = "Микробот: " .. getMicroBotName(ownerId)
		elseif info.OwnerName then
			InfoPanel.Owner.Text = "Владелец: " .. tostring(info.OwnerName)
		else
			InfoPanel.Owner.Text = "Владелец ID: " .. tostring(ownerId)
		end

		InfoPanel.Status.Text = isOwnTerritory and "ВАША ТЕРРИТОРИЯ" or "ЗАНЯТА"
		InfoPanel.Status.TextColor3 = isOwnTerritory and Color3.fromRGB(105, 175, 235) or Color3.fromRGB(230, 180, 90)

		-- CombatServer принимает UserId игрока, а карта хранит ParticipantId.
		-- Поэтому переводим ID владельца в реального игрока до открытия CombatUI.
		if MatchState == "InGame" and not isOwnTerritory and ownerPlayer then
			ReplicatedStorage:SetAttribute("SelectedCombatOwnerId", ownerId)
			ReplicatedStorage:SetAttribute("SelectedCombatTargetName", ownerPlayer.DisplayName)
			ReplicatedStorage:SetAttribute("SelectedCombatUserId", ownerPlayer.UserId)
		elseif MatchState == "InGame" and not isOwnTerritory and (getCountryBotName(ownerId) or getMicroBotName(ownerId)) then
			local botName = getCountryBotName(ownerId) or getMicroBotName(ownerId)
			ReplicatedStorage:SetAttribute("SelectedCombatOwnerId", ownerId)
			ReplicatedStorage:SetAttribute("SelectedCombatTargetName", botName)
			ReplicatedStorage:SetAttribute("SelectedCombatUserId", nil)
			InfoPanel.Status.Text = getCountryBotName(ownerId) and "СТРАНОВОЙ БОТ" or "МИКРОБОТ"
		elseif MatchState == "InGame" and not isOwnTerritory then
			InfoPanel.Status.Text = "ТЕРРИТОРИЯ БОТА"
		end
	end

	print("[WorldConquest] Выбрана клетка:", id)
end

-- ОТПРАВКА ВЫБРАННОГО ПИКСЕЛЯ СЕРВЕРУ
local function requestSpawnSelection(screenPosition)
	if SpawnRequestPending then
		return
	end

	local pixel = getMapPixel(screenPosition)

	if not pixel then
		warn("[WorldConquest] Выбери сушу, а не воду")
		return
	end

	SpawnRequestPending = true

	ChooseSpawnPoint:FireServer(
		pixel.TileIndex,
		pixel.X,
		pixel.Y
	)

	print(
		"[WorldConquest] Отправлен запрос стартовой точки:",
		pixel.TileIndex,
		pixel.X,
		pixel.Y
	)
end

-- ПРОВЕРКА ПОЗИЦИИ ВНУТРИ КАРТЫ
local function positionInsideMap(position)
	local p = MapViewport.AbsolutePosition
	local s = MapViewport.AbsoluteSize

	return position.X >= p.X
		and position.Y >= p.Y
		and position.X <= p.X + s.X
		and position.Y <= p.Y + s.Y
end

local function handleGameMapTap(screenPosition)
	local pixel = getMapPixel(screenPosition)
	if not pixel then return end
	local ownerId = PixelOwners[pixelOwnerKey(pixel.TileIndex, pixel.X, pixel.Y)] or 0
	if ownerId == 0 then
		clearCombatTarget()
		local percent = tonumber(Player:GetAttribute("SelectedArmyPercentage")) or 25
		ExpandTerritory:FireServer(percent, pixel.TileIndex, pixel.X, pixel.Y)
		print("[WorldConquest] Запрошено расширение по клику:", pixel.TileIndex, pixel.X, pixel.Y, "Армия:", percent .. "%")
	else
		selectProvince(screenPosition)
	end
end

local function canChooseSpawn()
	-- MatchManager accepts manual spawn requests only during ChoosingSpawn.
	return MatchState == "ChoosingSpawn"
end

-- ОБРАБОТКА СОСТОЯНИЯ МАТЧА
MatchStateUpdated.OnClientEvent:Connect(function(data)
	if typeof(data) == "table" and data.State then
		MatchState = data.State

		if MatchState ~= "InGame" then
			clearCombatTarget()
		end

		if not canChooseSpawn() then
			SpawnRequestPending = false
		end

		if MatchState == "InGame" then
			task.defer(loadTerritorySnapshot)
			task.defer(function()
				if tryAutoFocus then
					tryAutoFocus()
				end
			end)
		end
	end
end)

local statusSuccess, statusData = pcall(function()
	return GetMatchStatus:InvokeServer()
end)

if statusSuccess and typeof(statusData) == "table" then
	MatchState = statusData.State or "Waiting"
end

if MatchState ~= "InGame" then
	clearCombatTarget()
end

-- РЕЗУЛЬТАТ ВЫБОРА
SpawnPointResult.OnClientEvent:Connect(function(result)
	SpawnRequestPending = false

	if typeof(result) ~= "table" then
		return
	end

	if result.Success then
		print("[WorldConquest] Стартовая точка успешно выбрана")
	else
		warn(
			"[WorldConquest] Точка не выбрана:",
			result.Reason or "Неизвестная ошибка"
		)
	end
end)

-- НОВЫЕ И УДАЛЁННЫЕ МАРКЕРЫ
SpawnPointUpdated.OnClientEvent:Connect(function(action, data)
	if action == "Added" then
		createSpawnMarker(data)

	elseif action == "Removed" then
		removeSpawnMarker(data)
	end
end)

-- ЗАГРУЖАЕМ УЖЕ НАЗНАЧЕННЫЕ ТОЧКИ
task.defer(loadExistingSpawnMarkers)

-- ВВОД МЫШЬЮ И КАСАНИЯМИ
local PressTime = 0
local PressMoved = false

MapViewport.InputBegan:Connect(function(input)
	cancelAutoFocus()

	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		Dragging = true
		PressPosition = UserInputService:GetMouseLocation()
		StartPan = Pan
		PressTime = os.clock()
		PressMoved = false

	elseif input.UserInputType == Enum.UserInputType.Touch then
		Touches[input] = input.Position

		if not Dragging then
			Dragging = true
			PressPosition = input.Position
			StartPan = Pan
			PressTime = os.clock()
			PressMoved = false
		end
	end
end)

UserInputService.InputChanged:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseMovement
		and Dragging
		and PressPosition then

		local current = UserInputService:GetMouseLocation()
		local delta = current - PressPosition

		if delta.Magnitude > 7 then
			PressMoved = true
		end

		Pan = StartPan + delta
		updateMap()

	elseif input.UserInputType == Enum.UserInputType.MouseWheel then
		cancelAutoFocus()
		local mouse = getGuiPosition(UserInputService:GetMouseLocation())
		local point = mouse - MapViewport.AbsolutePosition

		setZoom(
			Zoom * (1 + input.Position.Z * Config.ZoomStep),
			point
		)

	elseif input.UserInputType == Enum.UserInputType.Touch
		and Touches[input] then

		local previous = Touches[input]
		Touches[input] = input.Position

		if PressPosition then
			local delta = input.Position - previous

			if delta.Magnitude > 7 then
				PressMoved = true
			end

			if Dragging then
				Pan = Pan + delta
				updateMap()
			end
		end
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		local position = getGuiPosition(
			UserInputService:GetMouseLocation()
		)

		if not PressMoved and positionInsideMap(position) then
			if canChooseSpawn() then
				requestSpawnSelection(position)
			elseif MatchState == "InGame" then
				handleGameMapTap(position)
			else
				selectProvince(position)
			end
		end

		Dragging = false
		PressPosition = nil

	elseif input.UserInputType == Enum.UserInputType.Touch then
		local position = getGuiPosition(input.Position)
		Touches[input] = nil

		if not PressMoved and positionInsideMap(position) then
			if canChooseSpawn() then
				requestSpawnSelection(position)
			elseif MatchState == "InGame" then
				handleGameMapTap(position)
			else
				selectProvince(position)
			end
		end

		Dragging = false
		PressPosition = nil
	end
end)

MapViewport:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateMap)

task.defer(updateMap)

print("[WorldConquest] Interactive map loaded")
