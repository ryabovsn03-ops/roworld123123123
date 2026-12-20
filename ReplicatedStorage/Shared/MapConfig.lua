local MapConfig = {}

-- Original Mapes RoWorld World map, split into two 1000x1000 tiles.
MapConfig.WestMaskImage = "rbxassetid://110870491502734"
MapConfig.EastMaskImage = "rbxassetid://84492988519537"
MapConfig.WestTerrainImage = "rbxassetid://108304965121424"
MapConfig.EastTerrainImage = "rbxassetid://94378417227326"

MapConfig.TileSize = 1000
MapConfig.TileCount = 2
MapConfig.Width = 2000
MapConfig.Height = 1000
MapConfig.CellCount = 2000000
MapConfig.LandPixelCount = 651761
MapConfig.RawLandPixelCount = 651761

MapConfig.MinZoom = 1
MapConfig.MaxZoom = 12
MapConfig.ZoomStep = 0.18
MapConfig.ProvinceCount = MapConfig.CellCount -- legacy field: IDs are now individual map cells

MapConfig.NeutralLand = Color3.fromRGB(178, 185, 190)
MapConfig.Ocean = Color3.fromRGB(25, 43, 56)
MapConfig.Border = Color3.fromRGB(105, 115, 122)
MapConfig.Selected = Color3.fromRGB(245, 190, 75)

return MapConfig
