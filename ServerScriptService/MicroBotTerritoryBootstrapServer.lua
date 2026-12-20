--!strict
-- Expands each microbot spawn pixel into a connected 25-pixel
-- starting territory during spawn selection, before the match begins.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ExpansionConfig"))
local WorldOwnership = require(ServerScriptService:WaitForChild("WorldOwnershipService"))
local TerritoryState = require(ServerScriptService:WaitForChild("TerritoryState"))
local WorldGrid = require(ServerScriptService:WaitForChild("WorldGridService"))
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local TerritoryUpdated = Remotes:WaitForChild("TerritoryUpdated") :: RemoteEvent
local TerritoryPixelsUpdated = Remotes:WaitForChild("TerritoryPixelsUpdated") :: RemoteEvent

local MIN_OWNER_ID, MAX_OWNER_ID = 59801, 60000
local MAP_SIZE, TILE_COUNT = 1000, 2
local TARGET = tonumber(Config.MicroBotStartingPixels) or 25
local GRAY = Color3.fromRGB(137,143,148)

local function neighbors(tile: number, x: number, y: number)
	local result = {}
	local gx = (tile-1)*MAP_SIZE+x
	for _, d in ipairs({{0,-1},{0,1},{-1,0},{1,0}}) do
		local nx, ny = gx+d[1], y+d[2]
		if nx>=0 and nx<MAP_SIZE*TILE_COUNT and ny>=0 and ny<MAP_SIZE then
			table.insert(result,{Tile=math.floor(nx/MAP_SIZE)+1,X=nx%MAP_SIZE,Y=ny})
		end
	end
	return result
end

local function broadcast(ownerId: number, pixels: {any})
	if #pixels==0 then return end
	TerritoryUpdated:FireAllClients({OwnerId=ownerId, Color=GRAY, Pixels=pixels})
	TerritoryPixelsUpdated:FireAllClients(ownerId,GRAY,pixels)
end

local function waitForSpawnPhase()
	while true do
		local state=ReplicatedStorage:GetAttribute("MatchState")
		if state=="Starting" or state=="ChoosingSpawn" or state=="InGame" then return end
		task.wait(0.25)
	end
end

local function waitForMicroBots()
	local deadline=os.clock()+35
	while os.clock()<deadline do
		local ready=0
		for ownerId=MIN_OWNER_ID,MAX_OWNER_ID do
			if TerritoryState.GetOwnerPixelCount(ownerId)>0 then ready+=1 end
		end
		if ready>=Config.MicroBotCount then
			print("[MicroBotTerritory] All microbot spawn pixels are ready:",ready)
			return
		end
		task.wait(0.25)
	end
	warn("[MicroBotTerritory] Timed out waiting for all microbot spawn pixels; expanding those already spawned")
end

local function expandBot(ownerId: number): number
	local owned=TerritoryState.GetOwnerPixels(ownerId)
	if #owned==0 then return 0 end
	if #owned>=TARGET then return #owned end
	local queue, head, seen = {}, 1, {}
	for _, pixel in ipairs(owned) do
		local key=pixel.Tile..":"..pixel.X..":"..pixel.Y
		if not seen[key] then seen[key]=true; table.insert(queue,{Tile=pixel.Tile,X=pixel.X,Y=pixel.Y}) end
	end
	local total=#owned
	local batch={}
	while head<=#queue and total<TARGET do
		local node=queue[head]; head+=1
		for _, nextPixel in ipairs(neighbors(node.Tile,node.X,node.Y)) do
			if total>=TARGET then break end
			local key=nextPixel.Tile..":"..nextPixel.X..":"..nextPixel.Y
			if not seen[key] then
				seen[key]=true
				local currentOwner, provinceId=WorldOwnership.GetPixelOwner(nextPixel.Tile,nextPixel.X,nextPixel.Y)
				if provinceId~=nil and currentOwner==0 then
					local changed=WorldOwnership.SetPixelOwner(nextPixel.Tile,nextPixel.X,nextPixel.Y,ownerId)
					if changed and TerritoryState.AddPixel(ownerId,nextPixel.Tile,nextPixel.X,nextPixel.Y) then
						total+=1
						local item={Tile=nextPixel.Tile,X=nextPixel.X,Y=nextPixel.Y,OwnerId=ownerId}
						table.insert(batch,item)
						table.insert(queue,{Tile=nextPixel.Tile,X=nextPixel.X,Y=nextPixel.Y})
						if #batch>=100 then broadcast(ownerId,batch); batch={}; task.wait(0.01) end
					end
				elseif provinceId~=nil and currentOwner==ownerId then
					table.insert(queue,{Tile=nextPixel.Tile,X=nextPixel.X,Y=nextPixel.Y})
				end
			end
		end
	end
	broadcast(ownerId,batch)
	return total
end

waitForSpawnPhase()
while not WorldGrid.IsInitialized() or not WorldOwnership.IsInitialized() do task.wait(0.25) end
waitForMicroBots()

local ready, totalPixels = 0, 0
for ownerId=MAX_OWNER_ID,MIN_OWNER_ID,-1 do
	local count=expandBot(ownerId)
	if count>0 then ready+=1; totalPixels+=count end
end
print(string.format("[MicroBotTerritory] Стартовые территории микроботов готовы: %d/%d; пикселей: %d; цель на каждого: %d",ready,Config.MicroBotCount,totalPixels,TARGET))
