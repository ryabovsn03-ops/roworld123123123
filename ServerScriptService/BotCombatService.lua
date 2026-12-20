--!strict
-- Progressive player attacks against country bots and microbots.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ExpansionConfig"))
local CountryConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("CountryBotConfig"))
local WorldOwnership = require(ServerScriptService:WaitForChild("WorldOwnershipService"))
local TerritoryState = require(ServerScriptService:WaitForChild("TerritoryState"))
local PopulationService = require(ServerScriptService:WaitForChild("PopulationService"))
local CountryBotService = require(ServerScriptService:WaitForChild("CountryBotService"))
local MicroBotService = require(ServerScriptService:WaitForChild("MicroBotService"))
local SafePhase = require(ServerScriptService:WaitForChild("SafePhaseService"))
local BotCombatService = {}
local Busy: {[number]: boolean} = {}
local SIZE, TILE_COUNT = 1000, 2
local function getRemote(name: string): RemoteEvent
	local folder = ReplicatedStorage:FindFirstChild("Remotes") or Instance.new("Folder")
	folder.Name="Remotes"; folder.Parent=ReplicatedStorage
	local remote=folder:FindFirstChild(name)
	if not remote then remote=Instance.new("RemoteEvent"); remote.Name=name; remote.Parent=folder end
	return remote :: RemoteEvent
end
local TerritoryUpdated=getRemote("TerritoryUpdated")
local TerritoryPixelsUpdated=getRemote("TerritoryPixelsUpdated")
local function ownerColor(ownerId: number): Color3
	if ownerId>=59801 and ownerId<=60000 then return Color3.fromRGB(137,143,148) end
	local hue=(ownerId*0.618033988749895)%1
	return Color3.fromHSV(hue,0.68,0.92)
end
local function neighbors(tile: number,x: number,y: number)
	local result={}; local gx=(tile-1)*SIZE+x
	for _,d in ipairs({{0,-1},{0,1},{-1,0},{1,0}}) do
		local nx,ny=gx+d[1],y+d[2]
		if nx>=0 and nx<SIZE*TILE_COUNT and ny>=0 and ny<SIZE then
			table.insert(result,{Tile=math.floor(nx/SIZE)+1,X=nx%SIZE,Y=ny})
		end
	end
	return result
end
local function getBotType(ownerId: number): string?
	if ownerId>=CountryConfig.OwnerIdBase+1 and ownerId<=CountryConfig.OwnerIdBase+#CountryConfig.Nations then return "CountryBot" end
	if ownerId>=59801 and ownerId<=60000 then return "Microbot" end
	return nil
end
local function getBotInfo(ownerId: number)
	return CountryBotService.GetBotInfo(ownerId) or MicroBotService.GetBotInfo(ownerId)
end
local function getBotPopulation(ownerId: number): number
	local bot=getBotInfo(ownerId)
	return bot and bot.Population or 0
end
local function damageBot(ownerId: number, amount: number)
	if CountryBotService.ApplyDamage(ownerId,amount) then return end
	MicroBotService.ApplyDamage(ownerId,amount)
end
local function findFrontier(attackerId: number, defenderId: number)
	local candidates,seen={},{}
	for _,pixel in ipairs(TerritoryState.GetOwnerPixels(defenderId)) do
		for _,neighbor in ipairs(neighbors(pixel.Tile,pixel.X,pixel.Y)) do
			local owner=WorldOwnership.GetPixelOwner(neighbor.Tile,neighbor.X,neighbor.Y)
			if owner==attackerId then
				local key=pixel.Tile..":"..pixel.X..":"..pixel.Y
				if not seen[key] then seen[key]=true; table.insert(candidates,pixel) end
				break
			end
		end
	end
	return candidates
end
local function transferPixel(oldOwnerId: number,newOwnerId: number,pixel): boolean
	local ok=WorldOwnership.SetPixelOwner(pixel.Tile,pixel.X,pixel.Y,newOwnerId)
	if not ok then return false end
	if not TerritoryState.TransferPixel(oldOwnerId,newOwnerId,pixel.Tile,pixel.X,pixel.Y) then
		WorldOwnership.SetPixelOwner(pixel.Tile,pixel.X,pixel.Y,oldOwnerId)
		return false
	end
	return true
end
local function broadcast(ownerId: number,pixel)
	local packet={{Tile=pixel.Tile,X=pixel.X,Y=pixel.Y,OwnerId=ownerId}}
	local color=ownerColor(ownerId)
	TerritoryUpdated:FireAllClients({OwnerId=ownerId,Color=color,Pixels=packet})
	TerritoryPixelsUpdated:FireAllClients(ownerId,color,packet)
end
local function allowedPercent(value: number)
	for _,p in ipairs(Config.SendPercentages) do if p==value then return true end end
	return false
end
function BotCombatService.Attack(attacker: Player,targetOwnerId: number,percentage: number)
	local attackerId=attacker:GetAttribute("ParticipantId")
	if type(attackerId)~="number" or type(targetOwnerId)~="number" or targetOwnerId<=0 or targetOwnerId==attackerId then return {Success=false,Message="Некорректная цель"} end
	if ReplicatedStorage:GetAttribute("MatchState")~="InGame" then return {Success=false,Message="Матч ещё не начался"} end
	if not allowedPercent(percentage) then return {Success=false,Message="Недопустимый процент армии"} end
	local targetType=getBotType(targetOwnerId)
	if not targetType or not getBotInfo(targetOwnerId) then return {Success=false,Message="Эта цель недоступна"} end
	if not SafePhase.CanAttack("Player",targetType) then return {Success=false,Message="Во время защиты можно атаковать только микроботов"} end
	if Busy[attackerId] then return {Success=false,Message="Подожди завершения предыдущей атаки"} end
	Busy[attackerId]=true
	local ok,result=pcall(function()
		local population,capacity=PopulationService.Get(attacker)
		local army=math.floor(population*percentage/100)
		if army<(Config.CombatBaseCost or 100) then return {Success=false,Message="Армия слишком мала"} end
		local defenderPixels=TerritoryState.GetOwnerPixels(targetOwnerId)
		if #defenderPixels==0 then return {Success=false,Message="У противника больше нет территории"} end
		local candidates=findFrontier(attackerId,targetOwnerId)
		if #candidates==0 then return {Success=false,Message="Нужно соприкасаться с территорией противника"} end
		local defenderPopulation=getBotPopulation(targetOwnerId)
		local density=math.max(1,math.ceil(defenderPopulation/math.max(1,#defenderPixels)))
		local required=(Config.CombatBaseCost or 100)+math.ceil(density*(Config.DefenseDensityMultiplier or 1.5))
		if army<required then return {Success=false,Message="Недостаточно силы для прорыва обороны"} end
		local targetCount=math.min(#candidates,math.max(1,math.floor(army/(Config.CombatBaseCost or 100))))
		local captured=0
		for index=1,targetCount do
			local pixel=candidates[index]
			local currentOwner=WorldOwnership.GetPixelOwner(pixel.Tile,pixel.X,pixel.Y)
			if currentOwner==targetOwnerId and transferPixel(targetOwnerId,attackerId,pixel) then
				captured+=1
				broadcast(attackerId,pixel)
				task.wait(Config.FrontlineStepInterval or 0.3)
			end
		end
		if captured==0 then return {Success=false,Message="Не удалось захватить клетки"} end
		local attackerLoss=math.max(1,math.ceil(army*(Config.AttackerLossFactor or 0.35)))
		local defenderLoss=math.min(defenderPopulation,math.max(1,math.ceil(density*captured*(Config.DefenderLossFactor or 0.25))))
		PopulationService.Set(attacker,math.max(0,population-attackerLoss),capacity+captured*(Config.CapacityPerPixel or 200))
		damageBot(targetOwnerId,defenderLoss)
		return {Success=true,Message="Захвачено пикселей: "..captured,Captured=captured,Remaining=math.max(0,army-attackerLoss),Capacity=capacity+captured*(Config.CapacityPerPixel or 200),AttackerLosses=attackerLoss,DefenderLosses=defenderLoss}
	end)
	Busy[attackerId]=nil
	if not ok then warn("[BotCombat] Error:",result); return {Success=false,Message="Внутренняя ошибка сражения"} end
	return result
end
return BotCombatService
