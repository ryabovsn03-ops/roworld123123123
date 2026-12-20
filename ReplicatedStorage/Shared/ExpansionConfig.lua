--!strict
local Config = {}

-- Население
Config.StartingPopulation = 2470
Config.StartingCapacity = 12200

-- Рост населения
Config.GrowthCoefficient = 229.63
Config.GrowthPopulationScale = 1000
Config.GrowthExponent = 0.675
Config.CapacityExponent = 0.977
Config.GrowthUpdateInterval = 1

-- Стартовые территории
Config.PlayerStartingPixels = 25
Config.CountryBotStartingPixels = 25
Config.MicroBotStartingPixels = 25

-- Player expansion cost; bot cost remains Config.CitizensPerPixel.
Config.PlayerCitizensPerPixel = 25

-- Расширение
Config.CitizensPerPixel = 100
Config.CapacityPerPixel = 200
Config.SendPercentages = {10, 25, 35, 50, 75}
Config.ExpansionCooldown = 0.2
Config.ExpansionStepInterval = 0.035

-- Защита и война
Config.SafePhaseSeconds = 60
Config.CombatCooldown = 2
Config.FrontlineStepInterval = 0.3

-- Военная формула
Config.CombatBaseCost = 100
Config.DefenseDensityMultiplier = 1.5
Config.AttackerLossFactor = 0.35
Config.DefenderLossFactor = 0.25

-- Микроботы
Config.MicroBotCount = 200
Config.MicroBotStartingPopulation = 1000
Config.MicroBotCapacity = 6100
Config.MicroBotGrowthMultiplier = 0.25
Config.MicroBotThinkInterval = 2
Config.MicroBotExpansionCost = 100
Config.MicroBotExpansionCapacity = 200

return Config