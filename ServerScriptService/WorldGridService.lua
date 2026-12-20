--!strict
-- WorldGridService: original Mapes RoWorld World 2000x1000 land mask, cell-level grid.
local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MapConfig"))
local Corrections = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("WorldLandCorrections"))

local WorldGridService = {}
local SIZE = Config.TileSize
local WIDTH = Config.Width
local HEIGHT = Config.Height
local TILE_COUNT = Config.TileCount
local MASKS = {Config.WestMaskImage, Config.EastMaskImage}
local Tiles: {[number]: {Raw: buffer}} = {}
local LandPixels = 0
local Initialized = false

local function writeLand(raw: buffer, x: number, y: number, isLand: boolean)
	-- Keep corrections in the same RGB format as the source mask:
	-- white (255,255,255) = land; black (0,0,0) = water.
	local offset = (y * SIZE + x) * 4
	local value = isLand and 255 or 0
	buffer.writeu8(raw, offset, value)
	buffer.writeu8(raw, offset + 1, value)
	buffer.writeu8(raw, offset + 2, value)
	buffer.writeu8(raw, offset + 3, 255)
end

local function applyCorrections(tileIndex: number, raw: buffer)
	local function apply(ids: {number}, isLand: boolean)
		for _, cellId in ipairs(ids) do
			local zero = cellId - 1
			local gx = zero % WIDTH
			local y = math.floor(zero / WIDTH)
			local tile = math.floor(gx / SIZE) + 1
			if tile == tileIndex and y < HEIGHT then
				writeLand(raw, gx % SIZE, y, isLand)
			end
		end
	end
	apply(Corrections.RemovedLandIds, false)
	apply(Corrections.FilledWaterIds, true)
end

local function isLandRaw(raw: buffer, x: number, y: number): boolean
	if x < 0 or y < 0 or x >= SIZE or y >= HEIGHT then return false end
	local offset = (y * SIZE + x) * 4
	-- Mapes mask PNGs are RGB masks: white land (>127), black water.
	-- Read the red channel consistently for source pixels and corrections.
	return buffer.readu8(raw, offset) > 127
end

local function getCellId(tileIndex: number, x: number, y: number): number
	local globalX = (tileIndex - 1) * SIZE + x
	return y * WIDTH + globalX + 1
end

local function decodeCellId(cellId: number)
	if type(cellId) ~= "number" or cellId % 1 ~= 0 or cellId < 1 or cellId > WIDTH * HEIGHT then return nil end
	local zero = cellId - 1
	local globalX = zero % WIDTH
	local y = math.floor(zero / WIDTH)
	local tile = math.floor(globalX / SIZE) + 1
	return tile, globalX % SIZE, y
end

function WorldGridService.Initialize()
	if Initialized then return true end
	print("[WorldGrid] Loading original Mapes RoWorld World land masks...")
	for tileIndex, assetId in ipairs(MASKS) do
		local ok, editable = pcall(function()
			return AssetService:CreateEditableImageAsync(Content.fromUri(assetId))
		end)
		if not ok or not editable then error("[WorldGrid] Mask load failed " .. tileIndex .. ": " .. tostring(editable)) end
		if editable.Size.X ~= SIZE or editable.Size.Y ~= HEIGHT then
			editable:Destroy()
			error("[WorldGrid] Mask " .. tileIndex .. " must be 1000x1000")
		end
		local raw = editable:ReadPixelsBuffer(Vector2.zero, Vector2.new(SIZE, HEIGHT))
		editable:Destroy()
		applyCorrections(tileIndex, raw)
		Tiles[tileIndex] = {Raw = raw}
		print("[WorldGrid] Mask loaded and filtered:", tileIndex)
	end

	LandPixels = 0
	for tileIndex = 1, TILE_COUNT do
		local raw = Tiles[tileIndex].Raw
		for y = 0, HEIGHT - 1 do
			local offset = y * SIZE * 4
			for x = 0, SIZE - 1 do
				if isLandRaw(raw, x, y) then LandPixels += 1 end
			end
			if y % 64 == 0 then task.wait() end
		end
	end
	if LandPixels == 0 then
		error("[WorldGrid] Land mask decoded as zero land cells. Check that the uploaded Mask West/East assets are the original black-and-white Mapes masks and that their asset IDs are correct.")
	end
	if Config.LandPixelCount and math.abs(LandPixels - Config.LandPixelCount) > 5000 then
		warn("[WorldGrid] Decoded land count differs significantly from expected Mapes count:", LandPixels, "expected:", Config.LandPixelCount)
	end
	Initialized = true
	print("----------------------------------")
	print("[WorldGrid] MAPES ROWORLD GRID READY")
	print("[WorldGrid] Dimensions:", WIDTH, "x", HEIGHT)
	print("[WorldGrid] Tiles:", TILE_COUNT, "x", SIZE, "x", HEIGHT)
	print("[WorldGrid] Land cells:", LandPixels, "(expected:", Config.LandPixelCount, ")")
	print("[WorldGrid] Adjacency: 4-way orthogonal")
	print("----------------------------------")
	return true
end

function WorldGridService.IsInitialized() return Initialized end
function WorldGridService.GetProvinceCount() return LandPixels end
function WorldGridService.GetProvincePixelCount(cellId: number) return WorldGridService.GetProvinceAtId(cellId) and 1 or 0 end
function WorldGridService.GetProvinceAtId(cellId: number)
	local tile, x, y = decodeCellId(cellId)
	if not tile or not Initialized then return nil end
	if isLandRaw(Tiles[tile].Raw, x, y) then return cellId end
	return nil
end
function WorldGridService.GetProvinceAt(tileIndex: number, x: number, y: number)
	if not Initialized or tileIndex < 1 or tileIndex > TILE_COUNT or x < 0 or x >= SIZE or y < 0 or y >= HEIGHT then return nil end
	if not isLandRaw(Tiles[tileIndex].Raw, x, y) then return nil end
	return getCellId(tileIndex, x, y)
end
function WorldGridService.IsLandAt(tileIndex: number, x: number, y: number)
	return WorldGridService.GetProvinceAt(tileIndex, x, y) ~= nil
end
function WorldGridService.GetCellCoordinates(cellId: number)
	local tile, x, y = decodeCellId(cellId)
	if not tile or not WorldGridService.GetProvinceAt(tile, x, y) then return nil end
	return tile, x, y
end
function WorldGridService.GetNeighbors(cellId: number)
	local tile, x, y = decodeCellId(cellId)
	if not tile or not WorldGridService.GetProvinceAt(tile, x, y) then return {} end
	local gx = (tile - 1) * SIZE + x
	local result = {}
	for _, d in ipairs({{0,-1},{0,1},{-1,0},{1,0}}) do
		local nx, ny = gx + d[1], y + d[2]
		if nx >= 0 and nx < WIDTH and ny >= 0 and ny < HEIGHT then
			local nt = math.floor(nx / SIZE) + 1
			local localX = nx % SIZE
			local id = WorldGridService.GetProvinceAt(nt, localX, ny)
			if id then table.insert(result, id) end
		end
	end
	return result
end
function WorldGridService.AreNeighbors(a: number, b: number)
	for _, id in ipairs(WorldGridService.GetNeighbors(a)) do if id == b then return true end end
	return false
end
function WorldGridService.GetProvinceIds()
	local ids = {}
	for tile = 1, TILE_COUNT do
		local raw = Tiles[tile].Raw
		for y = 0, HEIGHT - 1 do
			for x = 0, SIZE - 1 do
				if isLandRaw(raw, x, y) then table.insert(ids, getCellId(tile, x, y)) end
			end
		end
	end
	return ids
end
function WorldGridService.GetStats()
	return {ProvinceCount = LandPixels, LandPixels = LandPixels, Width = WIDTH, Height = HEIGHT, Initialized = Initialized}
end
return WorldGridService
