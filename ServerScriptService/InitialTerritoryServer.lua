--!strict
-- Assigns a connected 25-pixel starting territory and relocates it during spawn selection.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ExpansionConfig"))
local WorldOwnership = require(ServerScriptService:WaitForChild("WorldOwnershipService"))
local TerritoryState = require(ServerScriptService:WaitForChild("TerritoryState"))

local TILE_SIZE, TILE_COUNT = 1000, 2
local TARGET_PIXELS = tonumber(Config.PlayerStartingPixels) or 25
local Remotes = ReplicatedStorage:WaitForChild("Remotes")

local function getRemote(name: string): RemoteEvent
    local remote = Remotes:FindFirstChild(name)
    if not remote then
        remote = Instance.new("RemoteEvent")
        remote.Name = name
        remote.Parent = Remotes
    end
    return remote :: RemoteEvent
end

local TerritoryUpdated = getRemote("TerritoryUpdated")
local TerritoryPixelsUpdated = getRemote("TerritoryPixelsUpdated")
local RegisterSpawnTerritory = Remotes:WaitForChild("RegisterSpawnTerritory") :: BindableEvent

local assignedSpawn: {[number]: string} = {}
local processing: {[number]: boolean} = {}

local function ownerColor(ownerId: number): Color3
    local hue = (ownerId * 0.618033988749895) % 1
    return Color3.fromHSV(hue, 0.68, 0.92)
end

local function toCoords(globalX: number, y: number)
    if globalX < 0 or globalX >= TILE_SIZE * TILE_COUNT or y < 0 or y >= TILE_SIZE then
        return nil
    end
    return math.floor(globalX / TILE_SIZE) + 1, globalX % TILE_SIZE, y
end

local function broadcast(ownerId: number, pixels: {any})
    if #pixels == 0 then return end
    local color = ownerColor(ownerId)
    TerritoryUpdated:FireAllClients({OwnerId = ownerId, Color = color, Pixels = pixels})
    TerritoryPixelsUpdated:FireAllClients(ownerId, color, pixels)
end

-- MatchManager reserves/releases the exact selected spawn pixel through this event.
RegisterSpawnTerritory.Event:Connect(function(action, ownerId, tile, x, y)
    if type(ownerId) ~= "number" or type(tile) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then
        return
    end
    if action == "Add" then
        TerritoryState.AddPixel(ownerId, tile, x, y)
    elseif action == "Remove" then
        TerritoryState.RemovePixel(ownerId, tile, x, y)
    end
end)

local function clearOldStartingArea(ownerId: number, keepTile: number, keepX: number, keepY: number)
    local oldPixels = TerritoryState.GetOwnerPixels(ownerId)
    local released = {}

    for _, pixel in ipairs(oldPixels) do
        local tile = pixel.Tile or pixel.TileIndex
        local x = pixel.X
        local y = pixel.Y
        if type(tile) == "number" and type(x) == "number" and type(y) == "number"
            and not (tile == keepTile and x == keepX and y == keepY) then
            local currentOwner = WorldOwnership.GetPixelOwner(tile, x, y)
            if currentOwner == ownerId then
                local success = WorldOwnership.SetPixelOwner(tile, x, y, 0)
                if success then
                    table.insert(released, {Tile = tile, X = x, Y = y})
                end
            end
            TerritoryState.RemovePixel(ownerId, tile, x, y)
        end
    end

    -- OwnerId=0 removes the previous overlay from clients.
    broadcast(0, released)
end

local function claimForPlayerInternal(player: Player)
    local ownerId = player:GetAttribute("ParticipantId")
    local tile = player:GetAttribute("SpawnTile")
    local startX = player:GetAttribute("SpawnX")
    local startY = player:GetAttribute("SpawnY")
    if type(ownerId) ~= "number" or type(tile) ~= "number" or type(startX) ~= "number" or type(startY) ~= "number" then
        return
    end

    local spawnKey = table.concat({tostring(tile), tostring(startX), tostring(startY)}, ":")
    local previousKey = assignedSpawn[player.UserId]
    if previousKey == spawnKey then return end

    -- A player may change the selected point only during the spawn-selection phase.
    -- Move every old starting pixel, not just the one-pixel spawn marker.
    if previousKey ~= nil and ReplicatedStorage:GetAttribute("MatchState") == "ChoosingSpawn" then
        clearOldStartingArea(ownerId, tile, startX, startY)
    end

    local startOwner, province = WorldOwnership.GetPixelOwner(tile, startX, startY)
    if province == nil or (startOwner ~= ownerId and startOwner ~= 0) then
        warn("[InitialTerritory] Invalid spawn pixel for", player.Name)
        return
    end
    if startOwner == 0 then
        local setOk = WorldOwnership.SetPixelOwner(tile, startX, startY, ownerId)
        if not setOk then
            warn("[InitialTerritory] Could not claim spawn pixel for", player.Name)
            return
        end
    end
    TerritoryState.AddPixel(ownerId, tile, startX, startY)

    local globalStartX = (tile - 1) * TILE_SIZE + startX
    local queue = {{X = globalStartX, Y = startY}}
    local head = 1
    local visited = {[globalStartX .. ":" .. startY] = true}
    local batch = {}
    local total = TerritoryState.GetOwnerPixelCount(ownerId)

    while head <= #queue and total < TARGET_PIXELS do
        local node = queue[head]
        head += 1
        for _, offset in ipairs({{0, -1}, {0, 1}, {-1, 0}, {1, 0}}) do
            if total >= TARGET_PIXELS then break end
            local nx, ny = node.X + offset[1], node.Y + offset[2]
            local key = nx .. ":" .. ny
            if not visited[key] then
                visited[key] = true
                local nextTile, localX, localY = toCoords(nx, ny)
                if nextTile then
                    local currentOwner, provinceId = WorldOwnership.GetPixelOwner(nextTile, localX, localY)
                    if provinceId ~= nil and currentOwner == 0 then
                        local changed = WorldOwnership.SetPixelOwner(nextTile, localX, localY, ownerId)
                        if changed and TerritoryState.AddPixel(ownerId, nextTile, localX, localY) then
                            total += 1
                            table.insert(batch, {Tile = nextTile, X = localX, Y = localY, OwnerId = ownerId})
                            table.insert(queue, {X = nx, Y = ny})
                            if #batch >= 20 then
                                broadcast(ownerId, batch)
                                batch = {}
                                task.wait(0.01)
                            end
                        end
                    elseif provinceId ~= nil and currentOwner == ownerId then
                        table.insert(queue, {X = nx, Y = ny})
                    end
                end
            end
        end
    end

    broadcast(ownerId, batch)
    assignedSpawn[player.UserId] = spawnKey
    print(string.format(
        "[InitialTerritory] %s: %d/%d starting pixels; spawn %d:%d,%d",
        player.Name,
        TerritoryState.GetOwnerPixelCount(ownerId),
        TARGET_PIXELS,
        tile,
        startX,
        startY
    ))
end

local function claimForPlayer(player: Player)
    if processing[player.UserId] then return end
    processing[player.UserId] = true
    local ok, err = pcall(claimForPlayerInternal, player)
    processing[player.UserId] = nil
    if not ok then
        warn("[InitialTerritory] Failed to assign territory for", player.Name, err)
    end
end

local function watchPlayer(player: Player)
    for _, attributeName in ipairs({"SpawnTile", "SpawnX", "SpawnY"}) do
        player:GetAttributeChangedSignal(attributeName):Connect(function()
            task.delay(0.2, function()
                if player.Parent then claimForPlayer(player) end
            end)
        end)
    end
    if player:GetAttribute("SpawnTile") ~= nil then
        task.delay(0.25, function()
            if player.Parent then claimForPlayer(player) end
        end)
    end
end

for _, player in ipairs(Players:GetPlayers()) do watchPlayer(player) end
Players.PlayerAdded:Connect(watchPlayer)

task.spawn(function()
    while true do
        for _, player in ipairs(Players:GetPlayers()) do
            if player:GetAttribute("SpawnTile") ~= nil then claimForPlayer(player) end
        end
        task.wait(1)
    end
end)

print("[InitialTerritory] Ready: 25-pixel player starting territory relocates with selected spawn")
