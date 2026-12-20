--!strict
-- Legacy renderer from the old 1024x1024 province-map system.
-- The current OpenFront World map is rendered entirely by WorldMapClient
-- as two 1000x1000 tiles. Running the old overlay causes the mask-size error
-- and can conflict with the current ownership renderer, so this script is
-- intentionally disabled. Keep this replacement at the same Explorer path.

warn("[InitialTerritoryMap] Legacy 1024x1024 province renderer disabled; WorldMapClient handles the 2x1000x1000 World map.")
script.Disabled = true
