-- ServerScriptService > BotCombatServer
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local BotCombatService = require(ServerScriptService:WaitForChild("BotCombatService"))
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local AttackBot = Remotes:FindFirstChild("AttackBot") or Instance.new("RemoteEvent")
AttackBot.Name = "AttackBot"; AttackBot.Parent = Remotes
local CombatResult = Remotes:FindFirstChild("CombatResult") or Instance.new("RemoteEvent")
CombatResult.Name = "CombatResult"; CombatResult.Parent = Remotes
local cooldowns = {}
AttackBot.OnServerEvent:Connect(function(player, ownerId, percentage)
	if typeof(ownerId) ~= "number" or typeof(percentage) ~= "number" then return end
	local now = os.clock()
	if now - (cooldowns[player] or 0) < 2 then return end
	cooldowns[player] = now
	local result = BotCombatService.Attack(player, ownerId, percentage)
	CombatResult:FireClient(player, result)
end)
Players.PlayerRemoving:Connect(function(player) cooldowns[player] = nil end)
print("[BotCombat] Player-vs-bot combat server ready")
