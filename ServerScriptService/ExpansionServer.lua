--!strict
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ExpansionService = require(ServerScriptService:WaitForChild("ExpansionService"))

local function getRemote(name: string): RemoteEvent
	local folder = ReplicatedStorage:FindFirstChild("Remotes")
	if not folder then folder = Instance.new("Folder"); folder.Name = "Remotes"; folder.Parent = ReplicatedStorage end
	local remote = folder:FindFirstChild(name)
	if not remote then remote = Instance.new("RemoteEvent"); remote.Name = name; remote.Parent = folder end
	return remote :: RemoteEvent
end

local function getOwnerColor(ownerId: number): Color3
	local hue = (ownerId * 0.618033988749895) % 1
	return Color3.fromHSV(hue, 0.68, 0.92)
end

local ExpandTerritory = getRemote("ExpandTerritory")
local ExpansionResult = getRemote("ExpansionResult")
local TerritoryUpdated = getRemote("TerritoryUpdated")
local TerritoryPixelsUpdated = getRemote("TerritoryPixelsUpdated")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local RegisterSpawnTerritory = Remotes:FindFirstChild("RegisterSpawnTerritory")
if not RegisterSpawnTerritory then
	RegisterSpawnTerritory = Instance.new("BindableEvent")
	RegisterSpawnTerritory.Name = "RegisterSpawnTerritory"
	RegisterSpawnTerritory.Parent = Remotes
end

local lastRequest: {[Player]: number} = {}
ExpandTerritory.OnServerEvent:Connect(function(player, percentage, tile, x, y)
	if typeof(percentage) ~= "number" then return end
	local now = os.clock()
	if now - (lastRequest[player] or 0) < 0.2 then
		ExpansionResult:FireClient(player, {Success=false, Message="Подожди завершения текущего действия"})
		return
	end
	lastRequest[player] = now
	local ownerId = player:GetAttribute("ParticipantId")
	local color = typeof(ownerId) == "number" and getOwnerColor(ownerId) or Color3.fromRGB(100,160,210)
	local result = ExpansionService.Expand(player, percentage, tile, x, y, function(pixel)
		local packet = {pixel}
		TerritoryUpdated:FireAllClients({OwnerId=ownerId, Color=color, Pixels=packet})
		TerritoryPixelsUpdated:FireAllClients(ownerId, color, packet)
	end)
	ExpansionResult:FireClient(player, result)
end)

Players.PlayerRemoving:Connect(function(player) lastRequest[player] = nil end)
print("[Expansion] Click-to-expand server ready; pixel-by-pixel replication enabled")
