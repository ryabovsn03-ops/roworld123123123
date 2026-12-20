local ServerScriptService = game:GetService("ServerScriptService")
local WorldGrid = require(ServerScriptService:WaitForChild("WorldGridService"))
local ok, result = pcall(WorldGrid.Initialize)
if not ok then warn("[WorldGrid] INITIALIZATION FAILED:", result); return end
local stats = WorldGrid.GetStats()
print("[WorldGrid] Ready for gameplay")
print("[WorldGrid] Land cells:", stats.LandPixels)
print("[WorldGrid] Grid:", stats.Width, "x", stats.Height)
