-- Maintainer-verified dungeon and raid entrance locations for WoW Forever.
local _, ns = ...

ns.InstanceEntrances = {
	{ id = 1, type = "Dungeon", name = "The Hall of Thanes", zone = "Ironforge", mapID = 1455, x = 27.7, y = 47.9, minLevel = 13, maxLevel = 18, isAvailable = true, zoneIDs = { 16919 } },
	{ id = 2, type = "Dungeon", name = "Ragefire Chasm", zone = "Orgrimmar", mapID = 1454, x = 52.6, y = 49.0, minLevel = 13, maxLevel = 18, isAvailable = true, zoneIDs = { 2437 } },
	{ id = 3, type = "Dungeon", name = "The Ruins of Lordaeron", zone = "Tirisfal Glades", mapID = 1420, x = 64.3, y = 67.2, minLevel = 15, maxLevel = 20, isAvailable = true, notes = "Above Undercity ruins", zoneIDs = { 16611 }, aliases = { "Ruins of Lordaeron" } },
	{ id = 4, type = "Dungeon", name = "Wailing Caverns", zone = "The Barrens", mapID = 1413, x = 46.0, y = 36.4, minLevel = 17, maxLevel = 24, isAvailable = true, zoneIDs = { 718 } },
	{ id = 5, type = "Dungeon", name = "The Deadmines", zone = "Westfall", mapID = 1436, x = 42.5, y = 71.7, minLevel = 17, maxLevel = 26, isAvailable = true, zoneIDs = { 1581 } },
	{ id = 6, type = "Dungeon", name = "Shadowfang Keep", zone = "Silverpine Forest", mapID = 1421, x = 44.8, y = 67.8, minLevel = 22, maxLevel = 30, isAvailable = true, zoneIDs = { 209 } },
	{ id = 7, type = "Dungeon", name = "Excavation Site: Wetlands", zone = "Wetlands", mapID = 1437, x = 47.8, y = 56.2, minLevel = 24, maxLevel = 29, isAvailable = true, zoneIDs = { 16732 } },
	{ id = 8, type = "Dungeon", name = "Blackfathom Deeps", zone = "Ashenvale", mapID = 1440, x = 14.5, y = 13.8, minLevel = 24, maxLevel = 32, isAvailable = true, zoneIDs = { 719 } },
	{ id = 9, type = "Dungeon", name = "The Stockade", zone = "Stormwind City", mapID = 1453, x = 52.4, y = 70.0, minLevel = 24, maxLevel = 32, isAvailable = true, zoneIDs = { 717 } },
	{ id = 10, type = "Dungeon", name = "City of Dalaran", zone = "Alterac Mountains", mapID = 1416, x = 8.5, y = 59.3, minLevel = 28, maxLevel = 33, isAvailable = true, zoneIDs = { 16544 } },
	{ id = 11, type = "Dungeon", name = "Gnomeregan", zone = "Dun Morogh", mapID = 1426, x = 24.3, y = 39.8, minLevel = 29, maxLevel = 38, isAvailable = true, zoneIDs = { 721 } },
	{ id = 12, type = "Dungeon", name = "Razorfen Kraul", zone = "The Barrens", mapID = 1413, x = 40.6, y = 89.6, minLevel = 29, maxLevel = 38, isAvailable = true, zoneIDs = { 491 } },
	{ id = 13, type = "Dungeon", name = "Scarlet Monastery", zone = "Tirisfal Glades", mapID = 1420, x = 82.6, y = 33.8, minLevel = 30, maxLevel = 46, isAvailable = true, notes = "All wings", zoneIDs = { 796 } },
	{ id = 14, type = "Dungeon", name = "The Drowned City", zone = "Stranglethorn Vale", mapID = 1434, x = 21.3, y = 27.8, minLevel = 35, maxLevel = 40, isAvailable = true, zoneIDs = { 16550 } },
	{ id = 15, type = "Dungeon", name = "Razorfen Downs", zone = "The Barrens", mapID = 1413, x = 48.9, y = 94.0, minLevel = 37, maxLevel = 46, isAvailable = true, zoneIDs = { 722 } },
	{ id = 16, type = "Dungeon", name = "Krol'dok Stronghold", zone = "Riverglades", mapID = 2548, x = 37.5, y = 37.3, minLevel = 40, maxLevel = 45, isAvailable = true, zoneIDs = { 16842 } },
	{ id = 17, type = "Dungeon", name = "Uldaman", zone = "Badlands", mapID = 1418, x = 42.7, y = 13.4, minLevel = 41, maxLevel = 51, isAvailable = true, zoneIDs = { 1337 } },
	{ id = 18, type = "Dungeon", name = "Zul'Farrak", zone = "Tanaris", mapID = 1446, x = 38.7, y = 20.0, minLevel = 44, maxLevel = 54, isAvailable = true, zoneIDs = { 1176 } },
	{ id = 19, type = "Dungeon", name = "Maraudon", zone = "Desolace", mapID = 1443, x = 29.0, y = 62.6, minLevel = 46, maxLevel = 55, isAvailable = true, zoneIDs = { 2100 } },
	{ id = 20, type = "Dungeon", name = "Alcaz Prison", zone = "Dustwallow Marsh", mapID = 1445, x = 75.3, y = 14.1, minLevel = 48, maxLevel = 53, isAvailable = true, zoneIDs = { 16620 } },
	{ id = 21, type = "Dungeon", name = "Temple of Atal'Hakkar", zone = "Swamp of Sorrows", mapID = 1435, x = 69.9, y = 53.6, minLevel = 50, maxLevel = 60, isAvailable = true, zoneIDs = { 1477 }, aliases = { "The Temple of Atal'Hakkar" } },
	{ id = 22, type = "Dungeon", name = "Blackrock Mountain (North)", zone = "Searing Gorge", mapID = 1427, x = 34.8, y = 85.3, minLevel = 52, maxLevel = 60, isAvailable = true, secondary = true, notes = "BRD, LBRS, UBRS" },
	{ id = 23, type = "Dungeon", name = "Blackrock Mountain (South)", zone = "Burning Steppes", mapID = 1428, x = 29.4, y = 38.3, minLevel = 52, maxLevel = 60, isAvailable = true, notes = "BRD, LBRS, UBRS", zoneIDs = { 1583, 1584 }, aliases = { "Blackrock Depths", "Blackrock Spire", "Lower Blackrock Spire", "Upper Blackrock Spire" } },
	{ id = 24, type = "Dungeon", name = "Dire Maul (East)", zone = "Feralas", mapID = 1444, x = 64.8, y = 30.2, minLevel = 54, maxLevel = 60, isAvailable = true },
	{ id = 25, type = "Dungeon", name = "Dire Maul (East, Back)", zone = "Feralas", mapID = 1444, x = 77.1, y = 36.9, minLevel = 54, maxLevel = 60, isAvailable = true, secondary = true, notes = "The Hidden Reach (Crescent Key)" },
	{ id = 26, type = "Dungeon", name = "Blackmaw Hold", zone = "Azshara", mapID = 1447, x = 35.0, y = 23.4, minLevel = 55, maxLevel = 60, isAvailable = true, notes = "Inner portal (Outer tunnel at 38.6, 33.2)", zoneIDs = { 16554 } },
	{ id = 27, type = "Dungeon", name = "Dire Maul (North)", zone = "Feralas", mapID = 1444, x = 62.5, y = 24.9, minLevel = 56, maxLevel = 60, isAvailable = true },
	{ id = 28, type = "Dungeon", name = "Dire Maul (West)", zone = "Feralas", mapID = 1444, x = 60.4, y = 30.2, minLevel = 56, maxLevel = 60, isAvailable = true, zoneIDs = { 2557 }, aliases = { "Dire Maul" } },
	{ id = 29, type = "Dungeon", name = "Scholomance", zone = "Western Plaguelands", mapID = 1422, x = 69.0, y = 72.9, minLevel = 58, maxLevel = 60, isAvailable = true, zoneIDs = { 2057 } },
	{ id = 30, type = "Dungeon", name = "Shaper's Terrace", zone = "Un'Goro Crater", mapID = 1449, x = 48.1, y = 6.1, minLevel = 58, maxLevel = 60, isAvailable = true, zoneIDs = { 16667 }, aliases = { "The Shaper's Terrace" } },
	{ id = 31, type = "Dungeon", name = "Stratholme (Main Gate)", zone = "Eastern Plaguelands", mapID = 1423, x = 30.8, y = 14.3, minLevel = 58, maxLevel = 60, isAvailable = true, zoneIDs = { 2017 }, aliases = { "Stratholme" } },
	{ id = 32, type = "Dungeon", name = "Stratholme (Service Gate)", zone = "Eastern Plaguelands", mapID = 1423, x = 43.6, y = 19.5, minLevel = 58, maxLevel = 60, isAvailable = true, secondary = true },
	{ id = 33, type = "Raid", name = "Barrow Deeps (Hyjal)", zone = "Mount Hyjal", mapID = 2482, x = 68.9, y = 62.5, minLevel = 60, maxLevel = 60, isAvailable = true, notes = "10-player raid", aliases = { "Barrow Deeps", "The Barrow Deeps" } },
	{ id = 34, type = "Raid", name = "Barrow Deeps (Winterspring)", zone = "Winterspring", mapID = 1452, x = 52.8, y = 40.4, minLevel = 60, maxLevel = 60, isAvailable = true, secondary = true, notes = "10-player raid (Also accessible via Blackmaw Hold)" },
	{ id = 35, type = "Raid", name = "Hyjal Summit", zone = "Mount Hyjal", mapID = 2482, x = 89.8, y = 32.7, minLevel = 60, maxLevel = 60, isAvailable = true, notes = "20-player raid" },
	{ id = 36, type = "Raid", name = "Onyxia's Lair", zone = "Dustwallow Marsh", mapID = 1445, x = 52.6, y = 76.8, minLevel = 60, maxLevel = 60, isAvailable = true, notes = "40-player raid", zoneIDs = { 2159 } },
	{ id = 37, type = "Raid", name = "Molten Core & Blackwing Lair (North)", zone = "Searing Gorge", mapID = 1427, x = 34.8, y = 85.3, minLevel = 60, maxLevel = 60, isAvailable = false, secondary = true, notes = "40-player raids" },
	{ id = 38, type = "Raid", name = "Molten Core & Blackwing Lair (South)", zone = "Burning Steppes", mapID = 1428, x = 29.4, y = 38.3, minLevel = 60, maxLevel = 60, isAvailable = false, notes = "40-player raids", zoneIDs = { 2677, 2717 }, aliases = { "Molten Core", "Blackwing Lair" } },
	{ id = 39, type = "Raid", name = "Zul'Gurub", zone = "Stranglethorn Vale", mapID = 1434, x = 53.9, y = 17.6, minLevel = 60, maxLevel = 60, isAvailable = false, notes = "20-player raid", zoneIDs = { 1977 } },
	{ id = 40, type = "Raid", name = "Ahn'Qiraj", zone = "Silithus", mapID = 1451, x = 28.6, y = 92.4, minLevel = 60, maxLevel = 60, isAvailable = false, notes = "Ruins of Ahn'Qiraj / Temple of Ahn'Qiraj", zoneIDs = { 3428, 3429 }, aliases = { "Ruins of Ahn'Qiraj", "Temple of Ahn'Qiraj", "Ahn'Qiraj Temple" } },
	{ id = 41, type = "Raid", name = "Naxxramas", zone = "Eastern Plaguelands", mapID = 1423, x = 33.7, y = 20.7, minLevel = 60, maxLevel = 60, isAvailable = false, notes = "40-player raid", zoneIDs = { 3456 } },
}

ns.InstanceEntranceByZone = {}
ns.InstanceEntranceByName = {}
for _, entry in ipairs(ns.InstanceEntrances) do
	if not entry.secondary then
		if entry.zoneIDs then
			for _, zoneID in ipairs(entry.zoneIDs) do
				ns.InstanceEntranceByZone[zoneID] = entry
			end
		end
		ns.InstanceEntranceByName[entry.name:lower()] = entry
		if entry.aliases then
			for _, alias in ipairs(entry.aliases) do
				ns.InstanceEntranceByName[alias:lower()] = entry
			end
		end
	end
end

function ns.FindInstanceEntrance(zoneName)
	if type(zoneName) ~= "string" or zoneName == "" then return nil end
	local key = zoneName:lower()
	local hit = ns.InstanceEntranceByName[key]
	if hit then return hit end
	key = key:gsub("^inside ", ""):gsub(" %(entrance%)$", ""):gsub(" entrance$", "")
	return ns.InstanceEntranceByName[key]
end
