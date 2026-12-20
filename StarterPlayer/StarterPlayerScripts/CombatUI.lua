--!strict
-- Combat panel for player and bot targets. Opens only after clicking an enemy territory.
local Players=game:GetService("Players")
local ReplicatedStorage=game:GetService("ReplicatedStorage")
local player=Players.LocalPlayer
local playerGui=player:WaitForChild("PlayerGui")
local Remotes=ReplicatedStorage:WaitForChild("Remotes")
local AttackPlayer=Remotes:WaitForChild("AttackPlayer")
local AttackBot=Remotes:WaitForChild("AttackBot")
local old=playerGui:FindFirstChild("CombatHUD"); if old then old:Destroy() end
local function make(className,props,parent)
	local o=Instance.new(className); for k,v in pairs(props) do o[k]=v end; o.Parent=parent; return o
end
local gui=make("ScreenGui",{Name="CombatHUD",ResetOnSpawn=false,Enabled=false,DisplayOrder=25,IgnoreGuiInset=true},playerGui)
local panel=make("Frame",{Name="CombatPanel",AnchorPoint=Vector2.new(1,0.5),Position=UDim2.new(1,-18,0.5,0),Size=UDim2.fromOffset(290,170),BackgroundColor3=Color3.fromRGB(12,18,31),BackgroundTransparency=0.03,BorderSizePixel=0},gui)
make("UICorner",{CornerRadius=UDim.new(0,20)},panel)
make("UIStroke",{Color=Color3.fromRGB(64,76,101),Thickness=1.2},panel)
local title=make("TextLabel",{Position=UDim2.fromOffset(16,12),Size=UDim2.new(1,-32,0,24),BackgroundTransparency=1,Font=Enum.Font.GothamBlack,Text="СРАЖЕНИЕ",TextColor3=Color3.fromRGB(245,247,252),TextSize=15,TextXAlignment=Enum.TextXAlignment.Left},panel)
local targetLabel=make("TextLabel",{Position=UDim2.fromOffset(16,43),Size=UDim2.new(1,-32,0,24),BackgroundTransparency=1,Font=Enum.Font.GothamBold,Text="Цель не выбрана",TextColor3=Color3.fromRGB(220,226,237),TextSize=14,TextXAlignment=Enum.TextXAlignment.Left},panel)
local armyLabel=make("TextLabel",{Position=UDim2.fromOffset(16,72),Size=UDim2.new(1,-32,0,20),BackgroundTransparency=1,Font=Enum.Font.Gotham,Text="Армия: 25%",TextColor3=Color3.fromRGB(165,180,202),TextSize=12,TextXAlignment=Enum.TextXAlignment.Left},panel)
local attackButton=make("TextButton",{Name="AttackButton",Position=UDim2.fromOffset(16,105),Size=UDim2.new(1,-32,0,48),BackgroundColor3=Color3.fromRGB(188,68,68),BorderSizePixel=0,Font=Enum.Font.GothamBlack,Text="АТАКОВАТЬ",TextColor3=Color3.new(1,1,1),TextSize=14,AutoButtonColor=true},panel)
make("UICorner",{CornerRadius=UDim.new(0,13)},attackButton)
local targetOwnerId=nil
local targetUserId=nil
local targetIsBot=false
local matchState=ReplicatedStorage:GetAttribute("MatchState") or "Waiting"
local attacking=false
local function closePanel()
	targetOwnerId=nil; targetUserId=nil; targetIsBot=false; gui.Enabled=false
end
local function updateTarget()
	local ownerId=ReplicatedStorage:GetAttribute("SelectedCombatOwnerId")
	local ownerName=ReplicatedStorage:GetAttribute("SelectedCombatTargetName")
	local ownerUserId=ReplicatedStorage:GetAttribute("SelectedCombatUserId")
	if matchState~="InGame" or typeof(ownerId)~="number" or ownerId<=0 or ownerId==player:GetAttribute("ParticipantId") then closePanel(); return end
	if typeof(ownerUserId)=="number" and ownerUserId>0 then
		targetUserId=ownerUserId; targetOwnerId=ownerId; targetIsBot=false
	elseif (ownerId>=50001 and ownerId<=50044) or (ownerId>=59801 and ownerId<=60000) then
		targetOwnerId=ownerId; targetUserId=nil; targetIsBot=true
	else closePanel(); return end
	targetLabel.Text="Цель: "..tostring(ownerName or "Противник")
	gui.Enabled=true
end
local function updateArmy()
	local percent=tonumber(player:GetAttribute("SelectedArmyPercentage")) or 25
	armyLabel.Text="Армия: "..tostring(percent).."%"
end
attackButton.Activated:Connect(function()
	if attacking or matchState~="InGame" or not targetOwnerId then return end
	local percent=tonumber(player:GetAttribute("SelectedArmyPercentage")) or 25
	attacking=true; attackButton.Text="АТАКА..."
	if targetIsBot then AttackBot:FireServer(targetOwnerId,percent) else AttackPlayer:FireServer(targetUserId,percent) end
	task.delay(2,function() attacking=false; attackButton.Text="АТАКОВАТЬ" end)
end)
for _,attribute in ipairs({"SelectedCombatOwnerId","SelectedCombatTargetName","SelectedCombatUserId"}) do ReplicatedStorage:GetAttributeChangedSignal(attribute):Connect(updateTarget) end
player:GetAttributeChangedSignal("SelectedArmyPercentage"):Connect(updateArmy)
ReplicatedStorage:GetAttributeChangedSignal("MatchState"):Connect(function() matchState=ReplicatedStorage:GetAttribute("MatchState") or "Waiting"; updateTarget() end)
updateArmy(); updateTarget()
print("[CombatUI] Player and bot combat panel loaded")
