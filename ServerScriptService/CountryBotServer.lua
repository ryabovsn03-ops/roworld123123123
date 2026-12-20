-- ServerScriptService > CountryBotServer
local ServerScriptService = game:GetService("ServerScriptService")
local CountryBotService = require(ServerScriptService:WaitForChild("CountryBotService"))
CountryBotService.Initialize()
