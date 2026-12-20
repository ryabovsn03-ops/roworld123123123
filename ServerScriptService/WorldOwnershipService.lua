--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MapConfig"))
local WorldGrid = require(ServerScriptService:WaitForChild("WorldGridService"))
local WorldOwnership = {}
local SIZE, TILE_COUNT = Config.TileSize, Config.TileCount
local MAX_OWNER_ID = 65535
local OwnershipBuffers: {[number]: buffer} = {}
local Initialized = false
local function isInteger(v) return typeof(v) == "number" and v == math.floor(v) end
function WorldOwnership.Initialize()
	if Initialized then return true end
	if not WorldGrid.IsInitialized() then return false, "WorldGridService ещё не инициализирован" end
	for tile = 1, TILE_COUNT do OwnershipBuffers[tile] = buffer.create(SIZE * SIZE * 2) end
	Initialized = true
	print("[WorldOwnership] Ready: 2 tiles, 1000x1000, 16-bit owner IDs")
	return true
end
function WorldOwnership.IsInitialized() return Initialized end
local function validPixel(tile, x, y)
	if not Initialized or not isInteger(tile) or not isInteger(x) or not isInteger(y) then return nil end
	if tile < 1 or tile > TILE_COUNT or x < 0 or x >= SIZE or y < 0 or y >= SIZE then return nil end
	return WorldGrid.GetProvinceAt(tile, x, y)
end
function WorldOwnership.GetPixelOwner(tile, x, y)
	local cellId = validPixel(tile, x, y)
	if not cellId then return nil end
	local offset = (y * SIZE + x) * 2
	return buffer.readu16(OwnershipBuffers[tile], offset), cellId
end
function WorldOwnership.SetPixelOwner(tile, x, y, ownerId)
	if not Initialized then return false, "WorldOwnershipService не инициализирован" end
	if not isInteger(ownerId) or ownerId < 0 or ownerId > MAX_OWNER_ID then return false, "Некорректный ownerId" end
	local cellId = validPixel(tile, x, y)
	if not cellId then return false, "Нельзя назначить владельца воде или некорректной клетке" end
	local offset = (y * SIZE + x) * 2
	buffer.writeu16(OwnershipBuffers[tile], offset, ownerId)
	return true, cellId
end
function WorldOwnership.SetPixelsOwner(tile, pixels, ownerId)
	if not Initialized or typeof(pixels) ~= "table" or not isInteger(ownerId) or ownerId < 0 or ownerId > MAX_OWNER_ID or not isInteger(tile) or tile < 1 or tile > TILE_COUNT then return false, 0, "Некорректные аргументы" end
	local changed = 0
	for _, p in ipairs(pixels) do
		if typeof(p) == "table" and isInteger(p.x) and isInteger(p.y) and validPixel(tile, p.x, p.y) then
			buffer.writeu16(OwnershipBuffers[tile], (p.y * SIZE + p.x) * 2, ownerId)
			changed += 1
		end
	end
	return true, changed
end
return WorldOwnership
