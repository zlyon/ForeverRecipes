-- ForeverRecipes | Sources/Locations.lua
-- NPC lookup, zone/coordinate formatting, specialization & faction checks, read-only Questie
-- quest lookup, proximity calculations, and combat-safe waypoint/map navigation.

local ADDON, ns = ...
local L = ns.L
local FR, S, F = ns.FR, ns.state, ns.internal

function F.SpecializationName(data, trainerSpec)
	local meta = data and data.meta
	local id = trainerSpec or (meta and meta.requiredSpecialization)
	if not id then return end
	local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
	if trainerSpec then return name end
	return name or meta.requiredSpecializationName
end

function FR.SpecializationRequirement(data, color, trainerSpec)
	if not (trainerSpec or (data and data.meta and data.meta.requiredSpecialization)) then return end
	local name = F.SpecializationName(data, trainerSpec)
	if not name then return L["Requires a profession specialization"] end
	local value = name .. L[" specialization"]
	return L["Requires "] .. (color and F.Colored(value, color) or value)
end


F.MAX_NPC_ROWS = 8

local mapInfo = {}
local function MapInfo(id)
	if mapInfo[id] then return mapInfo[id] end
	if C_Map and type(C_Map.GetMapInfo) == "function" then
		local ok, info = pcall(C_Map.GetMapInfo, id)
		if ok and type(info) == "table" then mapInfo[id] = info; return info end
	end
end

-- Location work is requested by destination clicks, never by routine refreshes.
F.Proximity = {}
do
	local coordinates, mapWorlds = {}, {}
	local function Number(value)
		return type(value) == "number" and value == value and math.abs(value) < math.huge
	end
	local function XY(point)
		if not point or type(point.GetXY) ~= "function" then return end
		local ok, x, y = pcall(point.GetXY, point)
		if ok and Number(x) and Number(y) then return x, y end
	end
	local function World(id, x, y)
		if not (C_Map and type(C_Map.GetWorldPosFromMapPos) == "function" and CreateVector2D) then return end
		local ok, world, position = pcall(C_Map.GetWorldPosFromMapPos, id, CreateVector2D(x, y))
		if not ok or not Number(world) then return end
		local wx, wy = XY(position)
		if wx then return world, wx, wy end
	end
	local function Areas(id)
		local areas, seen = {}, {}
		local types = Enum and Enum.UIMapType or {}
		for _ = 1, 16 do
			if not id or id == 0 or seen[id] then break end
			seen[id] = true
			local info = MapInfo(id)
			if info and (info.mapType == (types.Continent or 2) or info.mapType == (types.World or 1)) then break end
			areas[#areas + 1] = id
			id = info and info.parentMapID
		end
		return areas
	end
	function F.Proximity:Snapshot()
		if not (C_Map and type(C_Map.GetBestMapForUnit) == "function") then return end
		local ok, id = pcall(C_Map.GetBestMapForUnit, "player")
		if not ok or not id then return end
		local x, y
		if type(C_Map.GetPlayerMapPosition) == "function" then
			local loaded, position = pcall(C_Map.GetPlayerMapPosition, id, "player")
			if loaded then x, y = XY(position) end
		end
		local positioned = x and not (x == 0 and y == 0)
		local world, wx, wy = World(id, positioned and x or 0.5, positioned and y or 0.5)
		if world == nil then return end
		return { mapID = id, world = world, x = positioned and wx or nil, y = positioned and wy or nil,
			positionKnown = not not positioned, areas = positioned and Areas(id) or {} }
	end
	local function Location(loc)
		if not loc or not loc.mapID then return end
		if Number(loc.x) and Number(loc.y) and loc.x >= 0 and loc.x <= 100 and loc.y >= 0 and loc.y <= 100 then
			local key = loc.mapID .. ":" .. loc.x .. ":" .. loc.y
			if coordinates[key] then return unpack(coordinates[key]) end
			local world, x, y = World(loc.mapID, loc.x / 100, loc.y / 100)
			if world ~= nil then
				coordinates[key] = { world, x, y }
				mapWorlds[loc.mapID] = world
				return world, x, y
			end
		end
		local world = mapWorlds[loc.mapID]
		if world == nil then
			world = World(loc.mapID, 0.5, 0.5)
			if world ~= nil then mapWorlds[loc.mapID] = world end
		end
		return world
	end
	function F.Proximity:Summary(count, singular, snapshot)
		local text
		if singular == "trainer" then
			text = count == 1 and ns.Format("%d trainer", count) or ns.Format("%d trainers", count)
		elseif singular == "location" then
			text = count == 1 and ns.Format("%d location", count) or ns.Format("%d locations", count)
		else
			text = count == 1 and ns.Format("%d vendor", count) or ns.Format("%d vendors", count)
		end
		if snapshot then
			text = ns.Format("%s in your region", text)
			if snapshot.positionKnown then
				text = ns.Format(singular == "location" and "%s; closest locations first" or "%s; closest areas first", text)
			end
		end
		return text
	end
	function F.Proximity:Regions(rows, snapshot, includeUnavailable)
		local regions, byWorld = {}, {}
		local types = Enum and Enum.UIMapType or {}
		for _, row in ipairs(rows) do
			if (row.kind == "go" and row.loc) or (includeUnavailable and row.name and not row.text) then
				local world = Location(row.loc)
				local key = world == nil and "unknown" or world
				local region = byWorld[key]
				if not region then
					region = { world = world, name = L["Region unavailable"], lines = {} }
					byWorld[key] = region
					regions[#regions + 1] = region
				end
				local id, name, seen, identified = row.loc and row.loc.mapID, nil, {}, false
				for _ = 1, 16 do
					if not id or id == 0 or seen[id] then break end
					seen[id] = true
					local info = MapInfo(id)
					if not info then break end
					if info.mapType == (types.World or 1) then identified = true; break end
					name = info.name or name
					if info.mapType == (types.Continent or 2) then name = info.name; identified = true; break end
					if info.parentMapID == 0 then identified = true end
					id = info.parentMapID
				end
				if world ~= nil and identified and type(name) == "string" and name ~= "" then region.name = name end
				region.lines[#region.lines + 1] = row
			end
		end
		for _, region in ipairs(regions) do
			region.current = snapshot and region.world ~= nil and region.world == snapshot.world or false
			region.note = region.current and snapshot.positionKnown and L["closest areas first"] or L["distance unavailable"]
		end
		table.sort(regions, function(a, b)
			if a.current ~= b.current then return a.current end
			if (a.world == nil) ~= (b.world == nil) then return b.world == nil end
			if a.name ~= b.name then return a.name < b.name end
			return (a.world or -1) < (b.world or -1)
		end)
		return regions
	end
	function F.Proximity:Order(rows, snapshot, regionOnly, distinct, distanceOnly)
		local ranked = {}
		for index, row in ipairs(rows) do
			local loc = row.loc
			local world, x, y
			if snapshot then world, x, y = Location(loc) end
			if not regionOnly or not snapshot or world == snapshot.world then
				local distance, tier = math.huge, math.huge
				if snapshot and snapshot.positionKnown and world == snapshot.world then
				if not distanceOnly then
					local areas = loc and loc.mapID and Areas(loc.mapID) or {}
					tier = #snapshot.areas + 1
					for i, area in ipairs(snapshot.areas) do
						for _, candidate in ipairs(areas) do if area == candidate then tier = math.min(tier, i) end end
					end
					end
					if x then distance = (x - snapshot.x) ^ 2 + (y - snapshot.y) ^ 2 end
				end
				ranked[#ranked + 1] = { row = row, tier = tier, distance = distance, index = index,
					zone = row.zone or (loc and loc.zone) or "", mapped = row.kind == "go" }
			end
		end
		table.sort(ranked, function(a, b)
			if a.tier ~= b.tier then return a.tier < b.tier end
			if a.distance ~= b.distance then return a.distance < b.distance end
			if a.mapped ~= b.mapped then return a.mapped end
			if a.zone ~= b.zone then return a.zone < b.zone end
			if a.row.name ~= b.row.name then
				if distanceOnly and strcmputf8i then
					local names = strcmputf8i(a.row.name, b.row.name)
					if names ~= 0 then return names < 0 end
				end
				return a.row.name < b.row.name
			end
			if (a.row.npcID or 0) ~= (b.row.npcID or 0) then return (a.row.npcID or 0) < (b.row.npcID or 0) end
			return a.index < b.index
		end)
		local result, seen = {}, {}
		for _, entry in ipairs(ranked) do
			local id = entry.row.npcID
			if not distinct or not id or not seen[id] then
				result[#result + 1] = entry.row
				if id then seen[id] = true end
			end
		end
		return result
	end
end

-- Bundled NPC record: ns.Npcs[id] = { name, faction, { zone, mapID, x, y }, ... }; x/y are percent.
-- Returns name, location ({ zone, mapID, x, y }; mapID is nil for zone-only data), or nil when
-- the NPC is unknown or belongs to the other faction.
local lastQuestieGetter, cachedQuestieLib
local function NoopQuestieWarning() end
local function GetQuestieLib()
	local getter = _G.GetLibQuestieDB
	if type(getter) == "function" then
		if getter ~= lastQuestieGetter then
			lastQuestieGetter = getter
			local ok, lib = pcall(getter, 5, ADDON, NoopQuestieWarning)
			cachedQuestieLib = ok and type(lib) == "table" and lib or nil
		end
		if cachedQuestieLib then return cachedQuestieLib end
	end
	local global = _G.LibQuestieDB
	if type(global) == "table" then return global end
end

local function QuestieModule(name)
	if not QuestieLoader or type(QuestieLoader.ImportModule) ~= "function" then return end
	local ok, value = pcall(QuestieLoader.ImportModule, QuestieLoader, name)
	if ok and type(value) == "table" then return value end
end

local function QuestieRead(kind, id, field)
	local lib = GetQuestieLib()
	local entity = lib and lib[kind]
	local getter = entity and entity.Get
	if type(getter) ~= "function" then
		local db = QuestieModule("QuestieDB")
		getter = db and db["Query" .. (kind == "Npc" and "NPC" or kind) .. "Single"]
	end
	if type(getter) ~= "function" then return end
	local ok, value = pcall(getter, id, field)
	if ok then return value end
end

do
	local entityCache, entityCacheKey = {}, nil
	local areaCache, zoneIndex = {}, nil

	local SPECIAL_ZONE_LABELS = {
		["World boss"] = "World boss",
		["Engineering summon"] = "Engineering summon",
		["Location not recorded"] = "Location not recorded",
	}

	local EXPLICIT_AREA_IDS = {
		["ahn'qiraj"] = 3428,
		["ahn'qiraj temple"] = 16076,
		["alterac valley"] = 2597,
		["arathi basin"] = 3358,
		["blackrock depths"] = 1584,
		["blackrock spire"] = 1583,
		["blackwing lair"] = 2677,
		["molten core"] = 2717,
		["ruins of ahn'qiraj"] = 3429,
		["shen'dralas"] = 16651,
		["storm cliffs"] = 15532,
		["temple of ahn'qiraj"] = 16076,
	}

	local function ActiveNonEnglishClientLocale()
		local client = GetLocale and GetLocale()
		if not client or client == "enUS" or client == "enGB" then return nil end
		if ns.locale and ns.locale ~= client then return nil end
		return client
	end

	local function QuestieL10nLocale()
		local client = ActiveNonEnglishClientLocale()
		if not client then return nil end
		local lib = GetQuestieLib()
		if lib then
			if type(lib.l10n) == "table" then
				if lib.l10n.currentLocale ~= client then return nil end
				if type(lib.l10n.IsAvailable) == "function" then
					local ok, available = pcall(lib.l10n.IsAvailable)
					if ok and available == false then return nil end
				end
			end
			return client, lib
		end
		local db = QuestieModule("QuestieDB")
		if db then return client, db end
	end

	local function LocalizedEntity(kind, id, fallback)
		if type(id) ~= "number" then return fallback end
		local client, provider = QuestieL10nLocale()
		if not client then return fallback end
		local key = client .. ":" .. tostring(provider)
		if entityCacheKey ~= key then
			entityCache, entityCacheKey = { Npc = {}, Quest = {}, Object = {} }, key
		end
		local bucket = entityCache[kind]
		local cached = bucket[id]
		if cached ~= nil then return cached ~= false and cached or fallback end
		local value = QuestieRead(kind, id, "name")
		if type(value) == "string" and value ~= "" then
			bucket[id] = value
			return value
		end
		bucket[id] = false
		return fallback
	end

	function F.LocalizedNpcName(id, fallback)
		return LocalizedEntity("Npc", id, fallback)
	end

	function F.LocalizedQuestName(id, fallback)
		return LocalizedEntity("Quest", id, fallback)
	end

	function F.LocalizedObjectName(id, fallback)
		return LocalizedEntity("Object", id, fallback)
	end

	function F.LocalizedAreaName(areaID, fallback)
		if type(areaID) ~= "number" or not ActiveNonEnglishClientLocale() then return fallback end
		local cached = areaCache[areaID]
		if cached ~= nil then return cached ~= false and cached or fallback end
		if C_Map and type(C_Map.GetAreaInfo) == "function" then
			local ok, name = pcall(C_Map.GetAreaInfo, areaID)
			if ok and type(name) == "string" and name ~= "" then
				areaCache[areaID] = name
				return name
			end
		end
		areaCache[areaID] = false
		return fallback
	end

	local function ZoneIndex()
		if zoneIndex then return zoneIndex end
		zoneIndex = {}
		local gatheringZones = ns.GatheringData and ns.GatheringData.zones
		if type(gatheringZones) == "table" then
			for areaID, zone in pairs(gatheringZones) do
				if type(zone) == "table" and type(zone[1]) == "string" then
					local lower = zone[1]:lower()
					zoneIndex[lower] = zoneIndex[lower] or { areaID = areaID, mapID = zone[2] }
				end
			end
		end
		if type(ns.Npcs) == "table" then
			for _, npc in pairs(ns.Npcs) do
				for i = 3, #npc do
					local l = npc[i]
					if type(l) == "table" and type(l[1]) == "string" and type(l[2]) == "number" then
						local lower = l[1]:lower()
						local entry = zoneIndex[lower]
						if not entry then
							zoneIndex[lower] = { mapID = l[2] }
						elseif not entry.mapID then
							entry.mapID = l[2]
						end
					end
				end
			end
		end
		return zoneIndex
	end

	function F.LocalizedZoneName(zoneName)
		if type(zoneName) ~= "string" or zoneName == "" then return "" end
		local special = SPECIAL_ZONE_LABELS[zoneName]
		if special then return L[special] end
		if not ActiveNonEnglishClientLocale() then return zoneName end
		local lower = zoneName:lower()
		if lower == "dire maul (north)" then
			local base = F.LocalizedAreaName(2557)
			return base and ("%s (%s)"):format(base, L["Northern"]) or zoneName
		end
		if lower == "scarlet monastery graveyard" then
			local base = F.LocalizedAreaName(796)
			return base and ("%s (%s)"):format(base, L["Graveyard"]) or zoneName
		end
		local explicitArea = EXPLICIT_AREA_IDS[lower]
		if explicitArea then
			local name = F.LocalizedAreaName(explicitArea)
			if not name and explicitArea == 16076 then name = F.LocalizedAreaName(3428) end
			if name then return name end
		end
		local entrance = ns.FindInstanceEntrance and ns.FindInstanceEntrance(zoneName)
		if entrance and entrance.zoneIDs and #entrance.zoneIDs == 1 then
			local name = F.LocalizedAreaName(entrance.zoneIDs[1])
			if name then return name end
		end
		local entry = ZoneIndex()[lower]
		if entry then
			local map = entry.mapID and MapInfo(entry.mapID)
			if map and type(map.name) == "string" and map.name ~= "" then return map.name end
			if entry.areaID then
				local name = F.LocalizedAreaName(entry.areaID)
				if name then return name end
			end
		end
		return zoneName
	end
end

function F.NpcInfo(id)
	local npc = ns.Npcs and ns.Npcs[id]
	if not npc then return end
	local faction = npc[2]
	if faction and faction ~= (UnitFactionGroup("player") == "Horde" and "H" or "A") then return end
	local npcName = F.LocalizedNpcName(id, npc[1])
	local faireMap
	if id == 14828 then -- Gelvas Grimegate travels with the Faire.
		faireMap = FR.WorldEvents.GetDarkmoonFaireMapID()
		if not faireMap then return npcName end
	end
	local zoneOnly
	for i = 3, #npc do
		local l = npc[i]
		if l[2] and (not faireMap or l[2] == faireMap) then
			return npcName, { zone = l[1], mapID = l[2], x = l[3], y = l[4], approximate = l.approximate }
		end
		zoneOnly = zoneOnly or { zone = l[1] }
	end
	if not faireMap and zoneOnly then
		local entrance = ns.FindInstanceEntrance and ns.FindInstanceEntrance(zoneOnly.zone)
		if entrance then
			return npcName, { zone = zoneOnly.zone, mapID = entrance.mapID, x = entrance.x, y = entrance.y, keepZoneName = true }
		end
		return npcName, zoneOnly
	end
	return npcName, nil
end

function F.IsNpcInClosedInstance(id)
	local npc = ns.Npcs and ns.Npcs[id]
	if not (npc and ns.FindInstanceEntrance) then return false end
	for i = 3, #npc do
		local l = npc[i]
		local entrance = l and ns.FindInstanceEntrance(l[1])
		if entrance and entrance.isAvailable == false then
			return true
		end
	end
	return false
end

-- Faction restrictions come from explicit source facts, never city-based inference.
F.RecipeFaction = function(spell, data)
	if data.meta and data.meta.variantFaction then return data.meta.variantFaction end
	local seen = {}
	local function note(id)
		local npc = ns.Npcs and ns.Npcs[id]
		seen[npc and npc[2] or "N"] = true
	end
	for _, tr in ipairs(F.SourceTrainers(spell) or {}) do note(tr[1]) end
	local meta = ns.SourceMeta and ns.SourceMeta[spell]
	local interaction = meta and meta.interaction
	if interaction and interaction.npcs then
		for _, row in ipairs(interaction.npcs) do note(row[1]) end
	end
	local teach = data[5]
	if teach then
		for _, item in ipairs(ns.RecipeItems and ns.RecipeItems[spell] or {teach}) do
			for _, npc in ipairs(ns.Sellers[item] or {}) do note(npc) end
		end
		if ns.Drops[teach] or (ns.OtherDrops and ns.OtherDrops[teach]) then seen.N = true end
		for _, id in ipairs(ns.QuestRewards[teach] or {}) do
			local q = F.QuestDetails and F.QuestDetails(id, true) or ns.QuestMeta and ns.QuestMeta[id]
			local side = q and q.side
			seen[(side == "Horde" or side == "horde") and "H" or (side == "Alliance" or side == "alliance") and "A" or "N"] = true
		end
	end
	local sourceMeta = ns.SourceMeta and ns.SourceMeta[spell]
	if sourceMeta and sourceMeta.spellDrops and #sourceMeta.spellDrops > 0 then seen.N = true end
	if not seen.N then
		if seen.H and not seen.A then return "H" end
		if seen.A and not seen.H then return "A" end
	end
end

function F.LocationName(loc)
	if not loc or type(loc.zone) ~= "string" then return "" end
	-- Keep the raw zone for map pins. Interior coordinates point to the instance entrance.
	local instance = loc.zone:match("^Inside (.+)$")
	if instance then return F.LocalizedZoneName((instance:gsub(" %(entrance%)$", ""))) end
	local outside = loc.zone:match("^Outside (.+) entrance$")
	if outside then return ns.Format("Outside %s entrance", F.LocalizedZoneName(outside)) end
	if loc.zone:lower():find("entrance", 1, true) then
		local name = loc.zone:match("^(.+) [Ee]ntrance$")
		return name and ns.Format("%s entrance", F.LocalizedZoneName(name)) or F.LocalizedZoneName(loc.zone)
	end
	if loc.keepZoneName then return F.LocalizedZoneName(loc.zone) end
	local map = loc.mapID and MapInfo(loc.mapID)
	return map and map.name or F.LocalizedZoneName(loc.zone)
end

function F.LocationText(loc)
	if not loc then return "" end
	local zone = F.LocationName(loc)
	if loc.mapID and type(loc.x) == "number" and type(loc.y) == "number" then
		local text = ("%s |cffffd100(%d, %d)|r"):format(zone, loc.x + 0.5, loc.y + 0.5)
		return loc.approximate and (text .. L[" (approx.)"]) or text
	end
	return zone
end

function F.QuestStarterLocation(loc)
	if not loc then return end
	local map = loc.uiMapId or loc.mapId
	if map and type(loc.x) == "number" and type(loc.y) == "number" then
		return {zone = loc.zone or "", mapID = map, x = loc.x, y = loc.y, approximate = loc.approximate}
	end
	if type(loc.zone) == "string" then return {zone = loc.zone} end
end

function F.QuestStarterEntry(start)
	local name = start.name
	if start.npcID then name = F.LocalizedNpcName(start.npcID, name)
	elseif start.objectID then name = F.LocalizedObjectName(start.objectID, name)
	elseif start.itemId and C_Item and C_Item.GetItemNameByID then name = C_Item.GetItemNameByID(start.itemId) or name end
	if not name then return end
	local loc = F.QuestStarterLocation(start.location)
	return {name = L["Start: "] .. name, where = F.Colored(F.LocationText(loc), "66ccff"),
		kind = start.itemId and "item" or loc and loc.mapID and "go" or nil,
		id = start.itemId, loc = loc, title = name}
end

function F.QuestName(id, recordedName)
	local title = C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(id)
	if type(title) == "string" and title ~= "" then return title end
	local localized = F.LocalizedQuestName(id)
	if type(localized) == "string" and localized ~= "" then return localized end
	local quest = ns.Quests and ns.Quests[id]
	return recordedName or (quest and quest[1]) or ns.Format("Quest %d", id)
end

-- Read optional quest details on demand. Never copy provider data through this runtime adapter,
-- infer reward relationships, or overwrite an explicit bundled value (including empty lists).
do
	local module = QuestieModule
	local read = QuestieRead
	local function spawn(kind, id)
		local spawns = read(kind, id, "spawns")
		if type(spawns) ~= "table" then return end
		local areas = {}
		for area in pairs(spawns) do if type(area) == "number" and area > 0 then areas[#areas + 1] = area end end
		table.sort(areas)
		local zones = module("ZoneDB")
		local zoneOnly
		for _, area in ipairs(areas) do
			local zone = C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(area)
			local map
			if zones and type(zones.GetUiMapIdByAreaId) == "function" then
				local ok, value = pcall(zones.GetUiMapIdByAreaId, zones, area)
				if ok and type(value) == "number" and value > 0 then map = value end
			end
			if map then
				local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
				zone = zone or (info and info.name)
				for _, point in ipairs(type(spawns[area]) == "table" and spawns[area] or {}) do
					local x, y = point[1], point[2]
					-- Questie uses AreaIDs and percent coordinates, including (-1,-1) sentinels.
					if type(x) == "number" and type(y) == "number" and x >= 0 and x <= 100 and y >= 0 and y <= 100 then
						return {zone = zone or "", uiMapId = map, x = x, y = y}
					end
				end
			end
			if zone then zoneOnly = zoneOnly or {zone = zone} end
		end
		return zoneOnly
	end
	-- Confirmed racial camping introductions; Questie's faction-wide masks are
	-- too broad for these starters. Keep this correction local and read-only.
	local campingIntroRaces = { [95998] = 1, [96101] = 12884901888, [96604] = 130,
		[96605] = 32, [96606] = 8, [96607] = 16, [96608] = 68 }
	local campingStarterRaces = { [263399] = 1, [263664] = 12884901888, [265809] = 130,
		[265810] = 32, [265811] = 8, [265812] = 16, [265813] = 68 }
	local campingRaceFlags = { [1] = 1, [2] = 2, [3] = 4, [4] = 8, [5] = 16, [6] = 32,
		[7] = 64, [8] = 128, [95] = 4294967296, [96] = 8589934592 }
	F.QuestRaceMatches = function(id)
		if F.IsLinkedView and F.IsLinkedView() then return true end
		local primary = ns.QuestMeta and ns.QuestMeta[id]
		local fallback = F.CampingQuestStarter and F.CampingQuestStarter(id)
		local side = (primary and primary.side) or (fallback and fallback.side)
		local faction = UnitFactionGroup and UnitFactionGroup("player")
		if faction and (side == "Alliance" or side == "Horde") and faction ~= side then return false end
		local races = primary and primary.requiredRaces
		if races == nil then races = read("Quest", id, "requiredRaces") end
		local _, _, raceID
		if UnitRace then _, _, raceID = UnitRace("player") end
		local lib = GetQuestieLib()
		local masks = lib and lib.Enum and lib.Enum.raceMaskById
		local flag = masks and masks[raceID] or (fallback and campingRaceFlags[raceID])
		-- Use the provider's encoding: custom race IDs need not be bit positions.
		-- Arithmetic also preserves Skyborne flags above the 32-bit range.
		if type(flag) ~= "number" or flag <= 0 then return true end
		if type(races) == "number" and races > 0 and races % (2 * flag) < flag then return false end
		local campingRaces = campingIntroRaces[id]
		if not campingRaces then
			for _, previous in ipairs(read("Quest", id, "preQuestSingle") or {}) do
				if campingIntroRaces[previous] then
					local starts = read("Quest", id, "startedBy")
					local npcs = type(starts) == "table" and starts[1]
					-- Only narrow a single confirmed camping starter, never a mixed list.
					if type(npcs) == "table" and #npcs == 1 then campingRaces = campingStarterRaces[npcs[1]] end
					break
				end
			end
		end
		campingRaces = campingRaces or (fallback and campingStarterRaces[fallback.npcID])
		return not campingRaces or campingRaces % (2 * flag) >= flag
	end
	F.QuestDetails = function(id, factionOnly, options)
		local primary = ns.QuestMeta and ns.QuestMeta[id]
		local q = {}
		for key, value in pairs(primary or {}) do q[key] = value end
		if q.name == nil then q.name = read("Quest", id, "name") end
		local localizedName = F.LocalizedQuestName(id)
		if localizedName then q.name = localizedName end
		for _, field in ipairs({"requiredLevel", "requiredSkill"}) do
			if q[field] == nil then q[field] = read("Quest", id, field) end
		end
		if q.side == nil then
			local races = read("Quest", id, "requiredRaces")
			local lib = GetQuestieLib()
			local masks = lib and lib.Enum and lib.Enum.factionRaceMasks
			local db = module("QuestieDB")
			masks = masks or (db and db.raceKeys and {Alliance = db.raceKeys.ALL_ALLIANCE, Horde = db.raceKeys.ALL_HORDE})
			if type(races) == "number" and races > 0 and masks then
				local a, h, outside = false, false, false
				for bit = 0, 52 do
					local value = 2 ^ bit
					if math.floor(races / value) % 2 == 1 then
						local alliance = type(masks.Alliance) == "number" and math.floor(masks.Alliance / value) % 2 == 1
						local horde = type(masks.Horde) == "number" and math.floor(masks.Horde / value) % 2 == 1
						a, h, outside = a or alliance, h or horde, outside or not (alliance or horde)
					end
				end
				if not outside then q.side = a and not h and "Alliance" or h and not a and "Horde" or nil end
			end
		end
		if factionOnly then return q end
		if q.start == nil then
			local starts = read("Quest", id, "startedBy")
			local fallback = F.CampingQuestStarter and F.CampingQuestStarter(id)
			if type(starts) == "table" then
				q.starts = {}
				local allFactions = options and options.allFactions
				local side = not allFactions and UnitFactionGroup and UnitFactionGroup("player") == "Horde" and "H" or "A"
				for index, kind in ipairs({"Npc", "Object", "Item"}) do
					for _, starter in ipairs(type(starts[index]) == "table" and starts[index] or {}) do
						local faction = kind == "Npc" and read(kind, starter, "friendlyToFaction")
						if allFactions or not faction or faction == "AH" or faction == side then
							local location = kind ~= "Item" and spawn(kind, starter) or nil
							if kind == "Npc" and fallback and fallback.npcID == starter and (not location or not location.uiMapId) then
								location = fallback.location
							end
							local starterName = read(kind, starter, "name")
							if not starterName then
								if kind == "Item" then starterName = F.ItemName(starter)
								elseif kind == "Npc" then starterName = ns.Format("NPC %d", starter)
								else starterName = ns.Format("Object %d", starter) end
							end
							q.starts[#q.starts + 1] = {name = starterName,
								location = location,
								npcID = kind == "Npc" and starter or nil,
								objectID = kind == "Object" and starter or nil,
								itemId = kind == "Item" and starter or nil}
						end
					end
				end
			elseif fallback and q.starts == nil then
				q.starts = {fallback}
			end
		end
		if q.previous == nil then
			local single = read("Quest", id, "preQuestSingle")
			local group = read("Quest", id, "preQuestGroup")
			if type(single) == "table" or type(group) == "table" then
				q.previous = {}
				local predecessors = type(single) == "table" and #single > 0 and single or group
				for _, previous in ipairs(type(predecessors) == "table" and predecessors or {}) do
					-- Negative Questie entries carry special/exclusive semantics; do not turn them into ordinary prerequisites.
					if type(previous) == "number" and previous > 0 and (predecessors ~= single or F.QuestRaceMatches(previous)) then
						q.previous[#q.previous + 1] = {questId = previous, name = read("Quest", previous, "name"),
							relation = predecessors == single and "Requires one of" or "Requires all"}
					end
				end
			end
		end
		return q
	end
	local function call(fn, ...)
		if type(fn) ~= "function" then return end
		local ok, value = pcall(fn, ...)
		if ok then return value end
	end
	local function complete(id)
		local value = call(C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted or IsQuestFlaggedCompleted, id)
		if type(value) == "boolean" then return value end
		local completed = Questie and Questie.db and Questie.db.char and Questie.db.char.complete
		if completed then return completed[id] == true or completed[id] == 1 end
	end
	local professionSpells = { [164] = 2018, [165] = 2108, [171] = 2259, [185] = 2550,
		[182] = 2366, [186] = 2575, [197] = 3908, [202] = 4036, [333] = 7411, [356] = 7620, [393] = 8613, [129] = 3273 }
	local function profession(line, linked)
		local spell = professionSpells[line]
		local name = spell and C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spell) or L["Profession"]
		if linked then return name end
		if GetProfessions and GetProfessionInfo then
			for _, index in pairs({GetProfessions()}) do
				local label, _, rank, _, _, _, id = GetProfessionInfo(index)
				if id == line then return label or name, rank end
			end
		end
		if C_SkillInfo and C_SkillInfo.GetNumSkillLines and C_SkillInfo.GetSkillLineInfo then
			for i = 1, C_SkillInfo.GetNumSkillLines() do
				local skill = C_SkillInfo.GetSkillLineInfo(i)
				if skill and skill.skillID == line then return skill.name or name, skill.rank end
			end
		end
		return name
	end
	-- Guardians of Hyjal choose-one-per-standing quests from Aisarra Nightmeadow (264797).
	F.HYJAL_TIERED_QUESTS = {
		[96404] = { npcID = 264797, spells = { 1293559, 1293560, 1293561, 1293562 } }, -- A Useful Concoction (Alchemy)
		[96414] = { npcID = 264797, spells = { 1293849, 1293850 } },                   -- Choice Ammunition (Engineering)
		[96422] = { npcID = 264797, spells = { 1219577, 1219578, 1219581, 1220623 } }, -- Dust to Dust (Enchanting)
	}
	function F.HyjalTieredQuestRule(id, linked)
		local base = id and ns.QuestReputation and ns.QuestReputation[id]
		if not base then return nil, 0, nil end
		local tiered = F.HYJAL_TIERED_QUESTS[id]
		if not tiered then return base, 0, nil end
		local total = #tiered.spells
		if linked or not F.SpellKnown then return base, 0, total end
		local learned = 0
		for _, spellID in ipairs(tiered.spells) do
			if F.SpellKnown(spellID) == true then learned = learned + 1 end
		end
		local remaining = math.max(1, total - learned)
		if learned <= 0 then return base, 0, remaining end
		local standing = math.min(8, (base[2] or 5) + learned)
		return { base[1], standing }, learned, remaining
	end

	F.QuestState = function(id, q, requirementsOnly)
		local state = {requirements = {}}
		local linked = F.IsLinkedView and F.IsLinkedView()
		local blocked
		local function requirement(text, met)
			local shown = met
			if linked then shown = nil end
			state.requirements[#state.requirements + 1] = {text = text, met = shown}
			if met == false then blocked = blocked or (L["Requires "] .. text) end
		end
		if type(q.requiredLevel) == "number" and q.requiredLevel > 0 then
			local level = not linked and UnitLevel and UnitLevel("player")
			local met
			if level and level > 0 then met = level >= q.requiredLevel end
			requirement(L["Level "] .. q.requiredLevel, met)
		end
		if type(q.requiredSkill) == "table" and type(q.requiredSkill[1]) == "number" and type(q.requiredSkill[2]) == "number" then
			local name, rank = profession(q.requiredSkill[1], linked)
			local met
			if type(rank) == "number" then met = rank >= q.requiredSkill[2]
			elseif not linked then
				local prof = module("QuestieProfessions")
				if prof and type(prof.HasProfessionAndSkillLevel) == "function" then
					local ok, has, enough = pcall(prof.HasProfessionAndSkillLevel, prof, q.requiredSkill)
					if ok and type(has) == "boolean" and type(enough) == "boolean" then met = has and enough end
				end
			end
			requirement(name .. " " .. q.requiredSkill[2], met)
		end
		local rule, tierOffset, remaining = F.HyjalTieredQuestRule(id, linked)
		if rule then
			local rep = F.SourceReputationRequirement(rule, linked)
			local suffix = ""
			if remaining then
				if linked then suffix = " (" .. L["1 per standing tier"] .. ")"
				elseif remaining > 1 then suffix = " (" .. ns.Format("choose 1 of %d", remaining) .. ")"
				else suffix = " (" .. L["final choice"] .. ")" end
			end
			requirement(rep.factionName .. ": " .. rep.requiredLabel .. suffix, rep.met)
		end
		if requirementsOnly then return state end
		if linked then state.label, state.color = L["Character status unavailable"], "aaaaaa"; return state end
		state.completed = complete(id)
		if state.completed then
			if tierOffset and tierOffset > 0 then
				if blocked then state.label, state.color = blocked, "ff6666"; return state end
				state.label, state.color = L["Available"], "ffd100"; return state
			end
			state.label, state.color = L["Completed"], "66dd66"; return state
		end
		local active = call(C_QuestLog and C_QuestLog.IsOnQuest, id)
		if active == nil then
			local index = call(GetQuestLogIndexByID, id)
			if type(index) == "number" then active = index > 0 end
		end
		if active then state.label, state.color = L["In progress"], "66ccff"; return state end
		if blocked then state.label, state.color = blocked, "ff6666"; return state end
		local db = module("QuestieDB")
		if db and type(db.IsDoableVerbose) == "function" then
			-- Read-only validation includes race/class, reputation and special quest conditions.
			-- IsDoable also mutates Questie's blacklist, so never call it from a hover.
			local ok, text, unavailable, code = pcall(db.IsDoableVerbose, id, false, true, true)
			local codes = db.DoableStates
			if ok and codes and type(code) == "number" then
				if code == codes.AVAILABLE then state.label, state.color = L["Available"], "ffd100"; return state end
				if unavailable == true and type(text) == "string" and text ~= "" then
					state.label, state.color = text, "ff6666"; return state
				end
			end
		end
		-- Without Questie's full validator, show confirmed missing prerequisites but do
		-- not claim availability from level/profession checks alone.
		local alternatives, missing, unknown = {}, {}, false
		for _, pre in ipairs(type(q.previous) == "table" and q.previous or {}) do
			local done = pre.questId and complete(pre.questId)
			if pre.relation == "Requires one of" then alternatives[#alternatives + 1] = done == true
			elseif pre.relation == "Requires all" and done == false then missing[#missing + 1] = pre.name or ns.Format("Quest %d", pre.questId) end
			if done == nil then unknown = true end
		end
		if #alternatives > 0 then
			local any
			for _, done in ipairs(alternatives) do any = any or done end
			if not any and not unknown then missing[#missing + 1] = L["an earlier quest"] end
		end
		if #missing > 0 then state.label, state.color = L["Complete "] .. missing[1], "ff6666"
		else state.label, state.color = L["Availability not confirmed"], "aaaaaa" end
		return state
	end
end

local function SetWaypoint(name, loc)
	local nav = _G.WaypointUIAPI and WaypointUIAPI.Navigation
	if nav and nav.NewUserNavigation then
		local ok, result = pcall(nav.NewUserNavigation, {
			name = name, mapID = loc.mapID, x = loc.x, y = loc.y,
			requestRecolor = true, suppressAudio = false,
		})
		if ok and result then return true end
	end
	if _G.TomTom and TomTom.AddWaypoint then
		local ok, result = pcall(TomTom.AddWaypoint, TomTom, loc.mapID, loc.x / 100, loc.y / 100,
			{ title = name, persistent = false })
		if ok and result then return true end
	end
	if C_Map and C_Map.SetUserWaypoint and UiMapPoint and C_Map.CanSetUserWaypointOnMap(loc.mapID) then
		C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(loc.mapID, loc.x / 100, loc.y / 100))
		if C_SuperTrack then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
		if PlaySound and SOUNDKIT and SOUNDKIT.UI_MAP_WAYPOINT_SUPER_TRACK_ON then
			pcall(PlaySound, SOUNDKIT.UI_MAP_WAYPOINT_SUPER_TRACK_ON)
		end
		return true
	end
	F.Print(("/way #%d %.1f %.1f %s"):format(loc.mapID, loc.x, loc.y, name))
	return false
end

-- Opens the world map on a zone only when the World Map is already open (e.g.
-- zooming a map cluster pin). Never open WorldMapFrame from closed state via
-- addon code: C_Map.OpenWorldMap runs Blizzard's opener tainted on Forever.
local function OpenMapAt(mapID)
	local wmf = _G.WorldMapFrame
	if wmf and wmf:IsShown() and not (InCombatLockdown and InCombatLockdown()) and C_Map and C_Map.OpenWorldMap then
		local ok = pcall(C_Map.OpenWorldMap, mapID)
		if ok then return true end
	end
	return false
end

function F.GoTo(name, loc)
	SetWaypoint(name, loc)
end

F.SetWaypoint = SetWaypoint
F.OpenMapAt = OpenMapAt

local STANDING_FALLBACK = {
	[5] = "Friendly",
	[6] = "Honored",
	[7] = "Revered",
	[8] = "Exalted",
}

local function StandingLabel(reaction)
	if type(reaction) ~= "number" then return nil end
	local globalLabel = _G["FACTION_STANDING_LABEL" .. reaction]
	if type(globalLabel) == "string" and globalLabel ~= "" then return globalLabel end
	local fallback = STANDING_FALLBACK[reaction]
	return fallback and L[fallback] or tostring(reaction)
end

function F.RecipeReputationRequirement(spell, data, linked, itemID)
	local teach = itemID or (data and data[5])
	-- A recipe with several teaching items has no single required standing.
	local items = not itemID and ns.RecipeItems and ns.RecipeItems[spell]
	if items and #items > 1 then
		local alternatives = {}
		for _, item in ipairs(items) do
			local rep = F.RecipeReputationRequirement(spell, data, linked, item)
			if not rep then return nil end -- No known requirement on this route.
			alternatives[#alternatives + 1] = rep
		end
		return {alternatives = alternatives}
	end
	return F.SourceReputationRequirement(teach and ns.RecipeReputation and ns.RecipeReputation[teach], linked)
end

local function FactionData(factionID)
	if C_Reputation and type(C_Reputation.GetFactionDataByID) == "function" then
		local ok, info = pcall(C_Reputation.GetFactionDataByID, factionID)
		if ok and type(info) == "table" then return info end
	end
end

local function ClanFriendly(factionID)
	local info = FactionData(factionID)
	local rank = info and info.reaction
	if type(rank) == "number" and rank >= 1 and rank <= 8 then return rank >= 5 end
end

F.MAGRAM, F.GELKIS = 93, 92
function F.ChosenCentaurClan()
	local magram, gelkis = ClanFriendly(F.MAGRAM), ClanFriendly(F.GELKIS)
	if magram == nil or gelkis == nil or magram == gelkis then return end
	return magram and F.MAGRAM or F.GELKIS
end

function F.SourceReputationRequirement(req, linked)
	if not req then return nil end
	local factionID, minReaction = req[1], req[2]
	local factionData = FactionData(factionID)
	local factionName = (factionData and type(factionData.name) == "string" and factionData.name ~= "" and factionData.name)
		or (ns.ReputationFactionNames and ns.ReputationFactionNames[factionID])
		or ns.Format("Faction %d", factionID)
	local requiredLabel = StandingLabel(minReaction)
	local result = {
		factionID = factionID,
		factionName = factionName,
		minReaction = minReaction,
		requiredLabel = requiredLabel,
		linked = not not linked,
	}
	if not minReaction then return result end
	if not linked and factionData and type(factionData.reaction) == "number" then
		local reaction = factionData.reaction
		result.currentReaction = reaction
		result.currentLabel = StandingLabel(reaction)
		result.met = reaction >= minReaction
		local cur = factionData.currentStanding
		local lo = factionData.currentReactionThreshold
		local hi = factionData.nextReactionThreshold
		if reaction < 8 and type(cur) == "number" and type(lo) == "number" and type(hi) == "number" and hi > lo then
			result.currentValue = math.max(0, cur - lo)
			result.maxValue = hi - lo
		end
	elseif not linked then
		result.met = false
	end
	return result
end

