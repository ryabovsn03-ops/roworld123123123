-- ServerScriptService > ServerMain
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Remotes = ReplicatedStorage:FindFirstChild("Remotes") or Instance.new("Folder")
Remotes.Name = "Remotes"; Remotes.Parent = ReplicatedStorage
local WorldGrid = require(ServerScriptService:WaitForChild("WorldGridService"))
local WorldOwnership = require(ServerScriptService:WaitForChild("WorldOwnershipService"))
local GetProvinceInfo = Remotes:FindFirstChild("GetProvinceInfo") or Instance.new("RemoteFunction")
GetProvinceInfo.Name = "GetProvinceInfo"; GetProvinceInfo.Parent = Remotes
GetProvinceInfo.OnServerInvoke = function(player, cellId)
	if typeof(cellId) ~= "number" or cellId % 1 ~= 0 then return nil end
	local tile, x, y = WorldGrid.GetCellCoordinates(cellId)
	if not tile then return nil end
	local ownerId = WorldOwnership.GetPixelOwner(tile, x, y) or 0
	return {Id=cellId, Name="Клетка #" .. tostring(cellId), OwnerUserId=ownerId, IsNeutral=ownerId == 0, Tile=tile, X=x, Y=y}
end
print("[WorldConquest] Cell-level map selection initialized")
