--!strict
-- RoWorld-inspired bottom HUD. Expansion remains triggered by clicking free land on the map.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local ExpansionResult = Remotes:WaitForChild("ExpansionResult")
local PopulationUpdated = Remotes:WaitForChild("PopulationUpdated")
local GamePhaseUpdated = Remotes:WaitForChild("GamePhaseUpdated")
local selectedPercent = 25
local population, capacity, growthPerSecond = 2470, 12200, 339
local safePhaseRemaining = 0
local matchState = ReplicatedStorage:GetAttribute("MatchState") or "Waiting"
local oldGui = playerGui:FindFirstChild("ExpansionHUD")
if oldGui then oldGui:Destroy() end
local function make(className, properties, parent)
	local object = Instance.new(className)
	for key, value in pairs(properties) do object[key] = value end
	object.Parent = parent
	return object
end
local gui = make("ScreenGui", {Name="ExpansionHUD", ResetOnSpawn=false, Enabled=matchState=="InGame", DisplayOrder=20, IgnoreGuiInset=true, ZIndexBehavior=Enum.ZIndexBehavior.Sibling}, playerGui)
local panel = make("Frame", {Name="ArmyBar", AnchorPoint=Vector2.new(0.5,1), Position=UDim2.new(0.5,0,1,-12), Size=UDim2.fromOffset(1040,82), BackgroundColor3=Color3.fromRGB(17,24,38), BackgroundTransparency=0.04, BorderSizePixel=0}, gui)
make("UICorner", {CornerRadius=UDim.new(0,22)}, panel)
make("UIStroke", {Color=Color3.fromRGB(45,58,78), Thickness=1.2, Transparency=0.1}, panel)
local populationValue = make("TextLabel", {Position=UDim2.fromOffset(28,11), Size=UDim2.fromOffset(135,30), BackgroundTransparency=1, Font=Enum.Font.GothamBlack, Text="2.47K", TextColor3=Color3.fromRGB(245,248,255), TextSize=24, TextXAlignment=Enum.TextXAlignment.Left}, panel)
local growthLabel = make("TextLabel", {Position=UDim2.fromOffset(164,16), Size=UDim2.fromOffset(115,24), BackgroundTransparency=1, Font=Enum.Font.GothamBold, Text="+339/s", TextColor3=Color3.fromRGB(75,218,145), TextSize=18, TextXAlignment=Enum.TextXAlignment.Left}, panel)
local capacityBack = make("Frame", {Position=UDim2.fromOffset(28,54), Size=UDim2.fromOffset(250,7), BackgroundColor3=Color3.fromRGB(52,62,82), BorderSizePixel=0}, panel)
make("UICorner", {CornerRadius=UDim.new(1,0)}, capacityBack)
local capacityFill = make("Frame", {Size=UDim2.fromScale(population/capacity,1), BackgroundColor3=Color3.fromRGB(181,203,91), BorderSizePixel=0}, capacityBack)
make("UICorner", {CornerRadius=UDim.new(1,0)}, capacityFill)
local armyGroup = make("Frame", {Position=UDim2.fromOffset(315,10), Size=UDim2.fromOffset(460,62), BackgroundColor3=Color3.fromRGB(29,38,58), BorderSizePixel=0}, panel)
make("UICorner", {CornerRadius=UDim.new(0,18)}, armyGroup)
local buttons = {}
local armyLabel = make("TextLabel", {Position=UDim2.fromOffset(790,12), Size=UDim2.fromOffset(125,54), BackgroundTransparency=1, Font=Enum.Font.GothamBlack, Text="1.52K", TextColor3=Color3.fromRGB(245,248,255), TextSize=22, TextXAlignment=Enum.TextXAlignment.Center}, panel)
local clickHint = make("TextLabel", {Position=UDim2.fromOffset(915,10), Size=UDim2.fromOffset(112,62), BackgroundColor3=Color3.fromRGB(36,48,69), BorderSizePixel=0, Font=Enum.Font.GothamBold, Text="КЛИК ПО\nКАРТЕ", TextColor3=Color3.fromRGB(240,244,250), TextSize=13, TextWrapped=true}, panel)
make("UICorner", {CornerRadius=UDim.new(0,14)}, clickHint)
local function formatNumber(value)
	if value >= 1000000 then return string.format("%.2fM", value/1000000) end
	if value >= 1000 then return string.format("%.2fK", value/1000) end
	local s=tostring(math.floor(value)); local formatted=s:reverse():gsub("(%d%d%d)","%1 "):reverse(); return formatted:gsub("^ ","")
end
local function updatePhase()
	if safePhaseRemaining > 0 then growthLabel.Text = "+"..formatNumber(growthPerSecond).."/s · SAFE" else growthLabel.Text = "+"..formatNumber(growthPerSecond).."/s" end
end
local function updateArmy()
	armyLabel.Text = formatNumber(math.floor(population * selectedPercent / 100))
end
local function updatePopulation()
	populationValue.Text = formatNumber(population)
	capacityFill.Size = UDim2.fromScale(math.clamp(population/math.max(1,capacity),0,1),1)
	updateArmy(); updatePhase()
end
local function updateSelection()
	player:SetAttribute("SelectedArmyPercentage", selectedPercent)
	for percent, button in pairs(buttons) do
		local selected = percent == selectedPercent
		button.BackgroundColor3 = selected and Color3.fromRGB(255,190,61) or Color3.fromRGB(29,38,58)
		button.TextColor3 = selected and Color3.fromRGB(25,29,38) or Color3.fromRGB(194,205,221)
	end
	updateArmy()
end
for index, percent in ipairs({10,25,35,50,75}) do
	local button=make("TextButton", {Name="Percent"..percent, Position=UDim2.fromOffset(10+(index-1)*90,9), Size=UDim2.fromOffset(82,44), BackgroundColor3=Color3.fromRGB(29,38,58), BorderSizePixel=0, Font=Enum.Font.GothamBlack, Text=percent.."%", TextColor3=Color3.fromRGB(194,205,221), TextSize=17, AutoButtonColor=false}, armyGroup)
	make("UICorner", {CornerRadius=UDim.new(0,12)}, button)
	buttons[percent]=button
	button.Activated:Connect(function() selectedPercent=percent; updateSelection() end)
end
PopulationUpdated.OnClientEvent:Connect(function(data)
	if typeof(data)~="table" then return end
	population=tonumber(data.Population) or population
	capacity=tonumber(data.Capacity) or capacity
	growthPerSecond=tonumber(data.GrowthPerSecond) or growthPerSecond
	updatePopulation()
end)
ExpansionResult.OnClientEvent:Connect(function(data)
	if typeof(data)~="table" then return end
	if data.Success then print("[ExpansionUI] Захвачено пикселей:",data.Claimed or 0) else warn("[ExpansionUI] Расширение не выполнено:",data.Message or "Ошибка") end
end)
GamePhaseUpdated.OnClientEvent:Connect(function(data)
	if typeof(data)~="table" then return end
	safePhaseRemaining=data.Phase=="Safe" and (tonumber(data.Remaining) or 0) or 0
	updatePhase()
end)
local function updateMatchState()
	matchState=ReplicatedStorage:GetAttribute("MatchState") or "Waiting"
	gui.Enabled=matchState=="InGame"
end
ReplicatedStorage:GetAttributeChangedSignal("MatchState"):Connect(updateMatchState)
updatePopulation(); updateSelection(); updateMatchState()
print("[ExpansionUI] RoWorld-style bottom bar loaded; expansion is triggered by map clicks")
