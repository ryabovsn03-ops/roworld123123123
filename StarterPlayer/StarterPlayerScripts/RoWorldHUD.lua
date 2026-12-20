--!strict
-- RoWorld-inspired top HUD. Icon chips are visual shortcuts only; gameplay actions remain in their dedicated panels.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
while not playerGui:FindFirstChild("WorldMapGui") do task.wait(0.1) end
local mapGui = playerGui:FindFirstChild("WorldMapGui")
local legacyTop = mapGui and mapGui:FindFirstChild("LegacyTopBar")
if legacyTop then legacyTop.Visible = false end
local old = playerGui:FindFirstChild("RoWorldHUD")
if old then old:Destroy() end
local gui = Instance.new("ScreenGui")
gui.Name="RoWorldHUD"; gui.ResetOnSpawn=false; gui.IgnoreGuiInset=true; gui.DisplayOrder=18; gui.ZIndexBehavior=Enum.ZIndexBehavior.Sibling; gui.Parent=playerGui
local function make(className, props, parent)
	local obj=Instance.new(className); for k,v in pairs(props) do obj[k]=v end; obj.Parent=parent; return obj
end
local function rounded(parent, name, pos, size, radius)
	local frame=make("Frame",{Name=name,Position=pos,Size=size,BackgroundColor3=Color3.fromRGB(8,12,22),BackgroundTransparency=0.05,BorderSizePixel=0},parent)
	make("UICorner",{CornerRadius=UDim.new(1,0)},frame)
	return frame
end
local left=rounded(gui,"TopLeft",UDim2.fromOffset(18,16),UDim2.fromOffset(650,76),38)
local function chip(parent, x, width, symbol, pill)
	local frame=rounded(parent,"IconChip",UDim2.fromOffset(x,0),UDim2.fromOffset(width,76),38)
	local label=make("TextLabel",{Size=UDim2.fromScale(1,1),BackgroundTransparency=1,Font=Enum.Font.GothamBlack,Text=symbol,TextColor3=Color3.fromRGB(248,249,252),TextSize=31},frame)
	return frame
end
chip(left,0,76,"◆")
chip(left,92,168,"☰   ▤")
chip(left,276,76,"?")
chip(left,368,76,"◎")
chip(left,460,76,"⚙")
chip(left,552,76,"↪")
local right=rounded(gui,"TopRight",UDim2.new(1,-360,0,16),UDim2.fromOffset(342,54),27)
local timerLabel=make("TextLabel",{Position=UDim2.fromOffset(18,0),Size=UDim2.fromOffset(100,54),BackgroundTransparency=1,Font=Enum.Font.GothamBlack,Text="0:00",TextColor3=Color3.fromRGB(235,245,255),TextSize=19,TextXAlignment=Enum.TextXAlignment.Left},right)
local rankLabel=make("TextLabel",{Position=UDim2.fromOffset(120,0),Size=UDim2.fromOffset(205,54),BackgroundTransparency=1,Font=Enum.Font.GothamBold,Text="#— · 0.00%",TextColor3=Color3.fromRGB(238,241,248),TextSize=18,TextXAlignment=Enum.TextXAlignment.Left},right)
local event=rounded(gui,"EventNotification",UDim2.fromOffset(70,108),UDim2.fromOffset(370,44),22)
event.Visible=false
local eventText=make("TextLabel",{Position=UDim2.fromOffset(16,0),Size=UDim2.new(1,-32,1,0),BackgroundTransparency=1,Font=Enum.Font.GothamBold,Text="",TextColor3=Color3.fromRGB(245,245,250),TextSize=14,TextXAlignment=Enum.TextXAlignment.Left,TextTruncate=Enum.TextTruncate.AtEnd},event)
local function formatTime(seconds)
	seconds=math.max(0,math.floor(seconds)); local minutes=math.floor(seconds/60); local secs=seconds%60
	return string.format("%d:%02d",minutes,secs)
end
local function updateRank()
	local rank=tonumber(player:GetAttribute("TerritoryRank")) or 0
	local percent=tonumber(player:GetAttribute("TerritoryPercent")) or 0
	rankLabel.Text=string.format("#%s · %.2f%%",rank>0 and tostring(rank) or "—",percent)
end
for _, attr in ipairs({"TerritoryRank","TerritoryPercent","OwnedPixelCount"}) do player:GetAttributeChangedSignal(attr):Connect(updateRank) end
updateRank()
local startedAt=tonumber(ReplicatedStorage:GetAttribute("MatchStartedAt")) or 0
ReplicatedStorage:GetAttributeChangedSignal("MatchStartedAt"):Connect(function() startedAt=tonumber(ReplicatedStorage:GetAttribute("MatchStartedAt")) or 0 end)
RunService.RenderStepped:Connect(function()
	if startedAt > 0 and ReplicatedStorage:GetAttribute("MatchState")=="InGame" then
		timerLabel.Text=formatTime(workspace:GetServerTimeNow()-startedAt)
	else
		timerLabel.Text="0:00"
	end
end)
local function showEvent(message)
	eventText.Text=tostring(message or "")
	event.Visible=eventText.Text~=""
	task.delay(4,function() if event.Parent then event.Visible=false end end)
end
local remotes=ReplicatedStorage:WaitForChild("Remotes")
local combatResult=remotes:FindFirstChild("CombatResult")
if combatResult then combatResult.OnClientEvent:Connect(function(data) if typeof(data)=="table" then showEvent(data.Message or "Сражение завершено") end end) end
local expansionResult=remotes:FindFirstChild("ExpansionResult")
if expansionResult then expansionResult.OnClientEvent:Connect(function(data) if typeof(data)=="table" and data.Success then showEvent("Территория расширена: +"..tostring(data.Claimed or 0).." пикс.") end end) end
