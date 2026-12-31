-- Gathering materials, skill thresholds, and zone-center destinations.
local _, ns = ...
local L, F = ns.L, ns.internal
local data = ns.GatheringData
local clientLocale = GetLocale and GetLocale()
local useLoadingName = clientLocale and clientLocale ~= "enUS" and clientLocale ~= "enGB"
local G = {}
ns.Gathering = G
local SKINNING_TRIVIAL_OFFSET = 60

local function LowerRequirement(current, required)
	if required and (not current or required < current) then return required end
	return current
end

function G.ItemName(itemID, fallback, requestDetails)
	local name = C_Item.GetItemNameByID(itemID)
	if name then return name end
	if requestDetails then F.RequestItemData(itemID, "gathering") end
	if useLoadingName and F.IsItemDataPending(itemID) then
		return RETRIEVING_ITEM_INFO or L["Loading item data"]
	end
	return fallback
end

local function SearchItemName(itemID, fallback, pendingItems)
	local name = C_Item.GetItemNameByID(itemID)
	if not name and pendingItems then
		pendingItems[itemID] = true
		F.RequestItemData(itemID, "search")
	end
	return name or fallback
end

function G.IsFishing(line)
	return line == 356
end

function G.IsSkinning(line)
	return line == 393
end

function G.EntryKey(entry)
	if not entry then return nil end
	if entry.zoneID then
		return "Z" .. entry.zoneID .. (entry.splitKey and (":" .. entry.splitKey) or "")
	end
	return entry.itemID
end

local FISHING_EXTRA_FISH = {
	[13888] = "Darkclaw Lobster",
	[13893] = "Large Raw Mightfish",
}

local FISHING_FISH_LEVEL = {
	[6291] = 1,    -- Raw Brilliant Smallfish
	[6303] = 1,    -- Raw Slitherskin Mackerel
	[6317] = 50,   -- Raw Loch Frenzy
	[6289] = 50,   -- Raw Longjaw Mud Snapper
	[6361] = 50,   -- Raw Rainbow Fin Albacore
	[21071] = 80,  -- Raw Sagefish
	[6308] = 100,  -- Raw Bristle Whisker Catfish
	[6362] = 175,  -- Raw Rockscale Cod
	[8365] = 175,  -- Raw Mithril Head Trout
	[21153] = 175, -- Raw Greater Sagefish
	[4603] = 225,  -- Raw Spotted Yellowtail
	[13754] = 225, -- Raw Glossy Mightfish
	[13758] = 225, -- Raw Redgill
	[13759] = 250, -- Raw Nightfin Snapper
	[13760] = 250, -- Raw Sunscale Salmon
	[13888] = 275, -- Darkclaw Lobster
	[13889] = 275, -- Raw Whitescale Salmon
	[13893] = 275, -- Large Raw Mightfish
}

local FISHING_SPLIT_ZONES = {
	[16] = {
		{
			key = "general",
			suffix = "General",
			required = 205,
			guaranteed = 300,
			fish = {
				[4603] = true, [6289] = true, [6308] = true, [6362] = true, [8365] = true,
				[13754] = true, [13758] = true, [13759] = true, [13760] = true, [13889] = true,
			},
		},
		{
			key = "bay",
			suffix = "Bay of Storms",
			required = 330,
			guaranteed = 425,
			fish = { [4603] = true, [6362] = true },
			extraFish = { 13888, 13893 },
		},
	},
	[33] = {
		{
			key = "north",
			suffix = "Northern",
			required = 130,
			guaranteed = 225,
			fish = { [4603] = true, [6289] = true, [6308] = true, [6362] = true, [8365] = true, [21153] = true },
		},
		{
			key = "south",
			suffix = "Southern",
			required = 205,
			guaranteed = 300,
			fish = { [4603] = true, [6289] = true, [6308] = true, [6362] = true, [8365] = true, [13754] = true, [21153] = true },
		},
	},
	[357] = {
		{
			key = "general",
			suffix = "General",
			required = 205,
			guaranteed = 300,
			fish = { [4603] = true, [6362] = true, [8365] = true, [13754] = true, [13758] = true, [13759] = true, [13760] = true },
		},
		{
			key = "jademir",
			suffix = "Jademir Lake",
			required = 330,
			guaranteed = 425,
			fish = { [8365] = true, [13758] = true, [13759] = true, [13760] = true, [13889] = true },
		},
	},
}

local fishingZones
local function FishingZoneIndex()
	if fishingZones then return fishingZones end
	fishingZones = {}
	for itemID, material in pairs(data.materials[356] or {}) do
		for _, zoneID in ipairs(material[2] or {}) do
			local list = fishingZones[zoneID]
			if not list then
				list = {}
				fishingZones[zoneID] = list
			end
			list[#list + 1] = itemID
		end
	end
	for _, list in pairs(fishingZones) do
		table.sort(list)
	end
	return fishingZones
end

local function OvertimeInfo(linked)
	if linked then return 0, 0 end
	if not (ns.Crafting and ns.Crafting.TalentBonuses) then return 0, 0 end
	local _, bonus, ranks = ns.Crafting.TalentBonuses()
	local rank = ranks and ranks[1225451] or 0
	return bonus or 0, rank
end

local function ApplyOvertime(base, bonus)
	if not bonus or bonus <= 0 then return base end
	return math.min(1, base * (1 + bonus))
end

local function EstimateSkinningLevel(skill, capped, level, bonus)
	local required = data.skinningRequirements[level]
	-- Same-level reference model. These color thresholds are unverified in Forever.
	local yellow, gray = required, required + SKINNING_TRIVIAL_OFFSET
	local belowRequirement = skill < required
	local base = 0
	if not capped and not belowRequirement then base = math.max(0, (gray - skill) / (gray - yellow)) end
	return { level = level, required = required, yellow = yellow, gray = gray, base = base,
		chance = ApplyOvertime(base, bonus), belowRequirement = belowRequirement }
end

function G.SkinningSkillUpEstimate(itemID, skill, cap, characterLevel)
	if type(skill) ~= "number" or F.IsSecretValue(skill)
		or type(cap) ~= "number" or F.IsSecretValue(cap) or cap <= 0
		or type(characterLevel) ~= "number" or F.IsSecretValue(characterLevel)
		or not data.skinningRequirements[characterLevel] then return nil end

	local sourceLevels = data.skinningSourceLevels[itemID]
	if not sourceLevels or not sourceLevels[1] then return nil end
	local targetLevel, targetDistance
	for _, level in ipairs(sourceLevels) do
		if skill < data.skinningRequirements[level] then break end
		local distance = math.abs(level - characterLevel)
		if not targetDistance or distance < targetDistance then
			targetLevel, targetDistance = level, distance
		end
	end
	-- The first source represents the minimum requirement when all sources are locked.
	targetLevel = targetLevel or sourceLevels[1]

	local bonus, rank = OvertimeInfo(false)
	local capped = skill >= cap
	local estimate = EstimateSkinningLevel(skill, capped, targetLevel, bonus)
	estimate.skinning, estimate.skill, estimate.capped = true, skill, capped
	estimate.sourceLevels, estimate.characterLevel = sourceLevels, characterLevel
	estimate.currentRank, estimate.currentBonus = rank, bonus
	return estimate
end

function G.SkinningSkillUpExamples(estimate)
	local level = estimate.level
	local first, last = level - 5, level + 5
	local rows, zeroChance = {}, nil
	for _, creatureLevel in ipairs(estimate.sourceLevels) do
		if creatureLevel >= first and creatureLevel <= last then
			local example = EstimateSkinningLevel(estimate.skill, estimate.capped, creatureLevel, estimate.currentBonus)
			if example.belowRequirement then
				rows[#rows + 1] = example
				break
			elseif example.chance > 0 then
				rows[#rows + 1] = example
			elseif not zeroChance or zeroChance.level ~= level then
				zeroChance = example
			end
		end
	end
	if zeroChance then table.insert(rows, 1, zeroChance) end
	return rows
end

function G.SkinningSourceThresholds(itemID, skill)
	local rows = {}
	local knownSkill = type(skill) == "number" and not F.IsSecretValue(skill)
	for _, level in ipairs(data.skinningSourceLevels[itemID] or {}) do
		local required = data.skinningRequirements[level]
		local last = rows[#rows]
		if last and last.required == required and last.lastLevel + 1 == level then
			last.lastLevel = level
		else
			local met
			if knownSkill then met = skill >= required end
			rows[#rows + 1] = {firstLevel = level, lastLevel = level, required = required, met = met}
		end
	end
	return rows
end

local function UsesZoneSources(line)
	return G.IsFishing(line) or G.IsSkinning(line)
end

local function VisitBonusLoot(line, itemID, sources, visit)
	if G.IsFishing(line) then return false end
	if G.IsSkinning(line) then
		for _, bonusID in ipairs(data.lootSkinning[itemID] or {}) do
			if visit(bonusID) then return true end
		end
	else
		for _, sourceID in ipairs(sources) do
			for _, bonusID in ipairs(data.lootNodes[sourceID] or {}) do
				if visit(bonusID) then return true end
			end
		end
	end
	return false
end

function G.PossibleLoot(entry)
	local loot, seen = {}, {}
	local fishing = G.IsFishing(entry.line)
	if fishing and entry.fish then
		local fishMaterials = data.materials[356] or {}
		for _, itemID in ipairs(entry.fish) do
			if not seen[itemID] then
				seen[itemID] = true
				local fallback = (fishMaterials[itemID] and fishMaterials[itemID][1]) or FISHING_EXTRA_FISH[itemID] or ""
				local level = FISHING_FISH_LEVEL[itemID]
					or (C_Item and C_Item.GetDetailedItemLevelInfo and C_Item.GetDetailedItemLevelInfo(itemID))
					or math.huge
				loot[#loot + 1] = { id = itemID, name = G.ItemName(itemID, fallback, true), level = level }
			end
		end
	else
		VisitBonusLoot(entry.line, entry.itemID, entry.sources, function(itemID)
			if not seen[itemID] then
				seen[itemID] = true
				loot[#loot + 1] = { id = itemID, name = G.ItemName(itemID, data.lootItems[itemID], true) }
			end
		end)
	end
	table.sort(loot, function(a, b)
		if fishing and a.level ~= b.level then return a.level < b.level end
		local names = strcmputf8i(a.name, b.name)
		if names ~= 0 then return names < 0 end
		return a.id < b.id
	end)
	return loot
end

local function MatchesMaterial(line, itemID, material, name, matchesName, pendingItems)
	if not matchesName or matchesName(name) then return true end
	return VisitBonusLoot(line, itemID, material[2], function(bonusID)
		return matchesName(SearchItemName(bonusID, data.lootItems[bonusID], pendingItems))
	end)
end

local function MatchesFishingZone(zoneName, fishIDs, matchesName, pendingItems)
	if not matchesName or matchesName(zoneName) then return true end
	local fishMaterials = data.materials[356] or {}
	for _, fishID in ipairs(fishIDs) do
		local fallback = (fishMaterials[fishID] and fishMaterials[fishID][1]) or FISHING_EXTRA_FISH[fishID]
		if matchesName(SearchItemName(fishID, fallback, pendingItems)) then
			return true
		end
	end
	return false
end

function G.Entries(line, matchesName, pendingItems)
	local entries = {}
	if G.IsFishing(line) then
		for zoneID, fishIDs in pairs(FishingZoneIndex()) do
			local zone = data.zones[zoneID]
			if zone then
				local mapInfo
				if zone[2] and C_Map and C_Map.GetMapInfo then
					local ok, info = pcall(C_Map.GetMapInfo, zone[2])
					if ok then mapInfo = info end
				end
				local baseName = (mapInfo and mapInfo.name) or (F.LocalizedAreaName and F.LocalizedAreaName(zoneID)) or zone[1]
				local splits = FISHING_SPLIT_ZONES[zoneID]
				if splits then
					for _, split in ipairs(splits) do
						local splitFish = {}
						for _, fishID in ipairs(fishIDs) do
							if split.fish[fishID] then splitFish[#splitFish + 1] = fishID end
						end
						for _, fishID in ipairs(split.extraFish or {}) do
							splitFish[#splitFish + 1] = fishID
						end
						local name = ("%s (%s)"):format(baseName, L[split.suffix] or split.suffix)
						if #splitFish > 0 and MatchesFishingZone(name, splitFish, matchesName, pendingItems) then
							entries[#entries + 1] = {
								kind = "gathering", zoneID = zoneID, splitKey = split.key, line = line,
								info = { name = name }, sources = { zoneID }, fish = splitFish,
								required = split.required, guaranteed = split.guaranteed,
							}
						end
					end
				elseif MatchesFishingZone(baseName, fishIDs, matchesName, pendingItems) then
					entries[#entries + 1] = {
						kind = "gathering", zoneID = zoneID, line = line, info = { name = baseName },
						sources = { zoneID }, fish = fishIDs, required = zone[3], guaranteed = zone[4],
					}
				end
			end
		end
	else
		for itemID, material in pairs(data.materials[line] or {}) do
			local name = SearchItemName(itemID, material[1], pendingItems)
			if MatchesMaterial(line, itemID, material, name, matchesName, pendingItems) then
				local required = material[3]
				if not G.IsSkinning(line) then
					for _, sourceID in ipairs(material[2]) do
						required = LowerRequirement(required, data.nodes[sourceID][2])
					end
				end
				entries[#entries + 1] = {
					kind = "gathering", itemID = itemID, line = line, info = { name = name },
					sources = material[2], required = required,
				}
			end
		end
	end
	table.sort(entries, function(a, b)
		if a.required ~= b.required then return (a.required or -1) > (b.required or -1) end
		if a.guaranteed ~= b.guaranteed then return (a.guaranteed or -1) > (b.guaranteed or -1) end
		local compare = strcmputf8i(a.info.name, b.info.name)
		if compare ~= 0 then return compare < 0 end
		return (a.itemID or a.zoneID or 0) < (b.itemID or b.zoneID or 0)
	end)
	return entries
end

function G.PrimaryNode(entry)
	if not entry or not entry.sources or UsesZoneSources(entry.line) then return nil end
	local primary
	for _, id in ipairs(entry.sources) do
		local node = data.nodes[id]
		if node and (not primary or (node[3] and not primary[3])) then
			primary = node
			if primary[3] then break end
		end
	end
	return primary
end

local function BandChance(bands, skill, bonus)
	if not bands or type(skill) ~= "number" then return nil end
	local yellow, grey = bands[2], bands[4]
	if not yellow or not grey then return nil end
	local base = grey <= yellow and (skill < grey and 1 or 0)
		or math.max(0, math.min(1, (grey - skill) / (grey - yellow)))
	return ApplyOvertime(base, bonus), base
end

local function BandDifficulty(bands, skill)
	local difficulty = Enum and Enum.TradeskillRelativeDifficulty
	if not (bands and difficulty and type(skill) == "number") then return nil end
	if skill >= bands[4] then return difficulty.Trivial end
	if skill >= bands[3] then return difficulty.Easy end
	if skill >= bands[2] then return difficulty.Medium end
	return difficulty.Optimal
end

function G.RowDetail(entry, info)
	local skill = info and info.skillLevel
	local required, bands
	if not G.IsFishing(entry.line) then
		local primary = G.PrimaryNode(entry)
		required = (primary and primary[2]) or entry.required
		bands = primary and primary[3]
	else
		required = entry.required
	end
	local linked = F.IsLinkedView and F.IsLinkedView()
	local bonus = OvertimeInfo(linked)
	local blocked = (type(skill) == "number" and required and skill < required) and required or nil
	local chance = not blocked and BandChance(bands, skill, bonus) or nil
	local rel = BandDifficulty(bands, skill)
	return {
		chance = chance,
		blockedRequirement = blocked,
		requiredDisplay = required,
		relativeDifficulty = rel,
		bands = bands,
	}
end

function G.SkillStatus(required, bands, skill, cap)
	if type(skill) ~= "number" then return end
	if required and skill < required then return L["Below requirement"] end
	local linked = F.IsLinkedView and F.IsLinkedView()
	local bonus = OvertimeInfo(linked)
	local chance = BandChance(bands, skill, bonus)
	if chance == nil then return L["Unavailable"] end
	return ("%d%%"):format(math.floor(chance * 100 + 0.5))
end

function G.SkillUpComparison(required, bands, skill, cap)
	local linked = F.IsLinkedView and F.IsLinkedView()
	if linked then return { state = "linked" } end
	if type(skill) ~= "number" then return { state = "requirement" } end
	if required and skill < required then return { state = "required" } end
	if not bands then return { state = "requirement" } end
	local bonus, rank = OvertimeInfo(false)
	local current, base = BandChance(bands, skill, bonus)
	if current == nil then return { state = "requirement" } end
	return {
		base = base,
		current = current,
		currentRank = rank,
		currentBonus = bonus,
		capped = cap and cap > 0 and skill >= cap or false,
	}
end

local function MapInfo(mapID)
	if not (mapID and C_Map and C_Map.GetMapInfo) then return end
	local ok, info = pcall(C_Map.GetMapInfo, mapID)
	if ok then return info end
end

local function CanMark(mapID)
	if not (MapInfo(mapID) and C_Map.CanSetUserWaypointOnMap and C_Map.SetUserWaypoint
		and UiMapPoint and UiMapPoint.CreateFromCoordinates) then return false end
	local ok, supported = pcall(C_Map.CanSetUserWaypointOnMap, mapID)
	return ok and supported
end

local FACTION_ENTRANCES = {
	[2597] = { -- Alterac Valley (Alterac Mountains)
		Horde = { mapID = 1416, x = 62.3, y = 58.9, pvp = true },
		Alliance = { mapID = 1416, x = 39.5, y = 81.2, pvp = true },
	},
	[3358] = { -- Arathi Basin (Arathi Highlands)
		Horde = { mapID = 1417, x = 73.7, y = 29.3, pvp = true },
		Alliance = { mapID = 1417, x = 45.4, y = 44.2, pvp = true },
	},
}

local function ZoneEntrance(zoneID)
	local entrance = ns.InstanceEntranceByZone and ns.InstanceEntranceByZone[zoneID]
	if entrance then return entrance end
	local byFaction = FACTION_ENTRANCES[zoneID]
	if not byFaction then return nil end
	local faction = UnitFactionGroup and UnitFactionGroup("player")
	return byFaction[faction]
end

local function ZoneLabel(zone, entrance, info, zoneID)
	local areaName = zoneID and F.LocalizedAreaName and F.LocalizedAreaName(zoneID)
	if entrance then
		local label = ns.Format("%s entrance", areaName or zone[1])
		if entrance.pvp then label = label .. " " .. F.Colored("(PvP)", "ff6a4d") end
		return label
	end
	return (info and info.name) or areaName or zone[1]
end

function G.MarkZone(mapID, x, y)
	if (InCombatLockdown and InCombatLockdown()) or not CanMark(mapID) then return false end
	local ok, point = pcall(UiMapPoint.CreateFromCoordinates, mapID, (x or 50) / 100, (y or 50) / 100)
	if not ok or not point then return false end
	local marked, result = pcall(C_Map.SetUserWaypoint, point)
	if not marked or result == false then return false end
	if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
		pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
	end
	return true
end

local function CurrentZone(candidates)
	if not (C_Map and C_Map.GetBestMapForUnit) then return end
	local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
	if not ok then return end
	for _ = 1, 16 do
		if not mapID or mapID == 0 then return end
		for _, row in ipairs(candidates) do
			if row.destinationMapID == mapID then return mapID end
		end
		local info = MapInfo(mapID)
		mapID = info and info.parentMapID
	end
end

local function VisitZones(entry, visit)
	local direct = UsesZoneSources(entry.line)
	for _, id in ipairs(entry.sources) do
		if direct then visit(id)
		else
			for _, zoneID in ipairs(data.nodes[id][4]) do visit(zoneID) end
		end
	end
end

local function SkinningLocation(entry, zoneID, name)
	local displayName = F.Colored(name, "66ccff")
	local locations = data.skinningLocations[entry.itemID]
	local source = locations and locations[zoneID]
	if not source then return displayName end
	local minimum, maximum, examples = source[1], source[2], source[3]
	local levelRange
	if minimum then
		local levels = minimum == maximum and tostring(minimum) or ("%d–%d"):format(minimum, maximum)
		levelRange = F.Colored("(" .. levels .. ")", "aaaaaa")
	end
	local names = {}
	for _, id in ipairs(examples) do
		local fallback = data.skinningCreatureNames[id]
		names[#names + 1] = F.LocalizedNpcName and F.LocalizedNpcName(id, fallback) or fallback
	end
	return displayName, levelRange, names
end

function G.Destinations(entry, skill)
	local candidates, seen = {}, {}
	local skinning = G.IsSkinning(entry.line)
	local function AddZone(zoneID)
		local zone = data.zones[zoneID]
		local entrance = not zone[2] and ZoneEntrance(zoneID) or nil
		local mapID = zone[2] or (entrance and entrance.mapID)
		local key = entrance and ("dungeon:" .. zoneID) or (mapID and ("map" .. mapID) or zoneID)
		if seen[key] then return end
		seen[key] = true
		local info = MapInfo(mapID)
		local name = ZoneLabel(zone, entrance, info, zoneID)
		local x, y = entrance and entrance.x or 50, entrance and entrance.y or 50
		candidates[#candidates + 1] = {
			name = name, zoneID = zoneID, destinationMapID = mapID, available = CanMark(mapID),
			entrance = entrance ~= nil, x = x, y = y,
			loc = info and { mapID = mapID, x = x, y = y } or nil,
		}
	end
	VisitZones(entry, AddZone)
	local snapshot = F.Proximity:Snapshot()
	local current = CurrentZone(candidates)
	local ordered = F.Proximity:Order(candidates, snapshot and snapshot.positionKnown and snapshot or nil, false, false, true)
	for index, row in ipairs(ordered) do
		if current and not row.entrance and row.destinationMapID == current then
			table.remove(ordered, index)
			table.insert(ordered, 1, row)
			break
		end
	end
	local lines = {}
	for _, row in ipairs(ordered) do
		local detail = row.detail
		local mapID, x, y = row.destinationMapID, row.x, row.y
		local callback
		if row.available then
			callback = function()
				if not G.MarkZone(mapID, x, y) then F.Print(L["Waypoint unavailable"]) end
			end
		else
			detail = detail and (detail .. " " .. L["Waypoint unavailable"]) or L["Waypoint unavailable"]
		end
		local displayName, levelRange, examples
		if skinning then displayName, levelRange, examples = SkinningLocation(entry, row.zoneID, row.name) end
		lines[#lines + 1] = { name = row.name, displayName = displayName, levelRange = levelRange, examples = examples, detail = detail,
			callback = callback, loc = row.loc, entrance = row.entrance }
	end
	local regions = F.Proximity:Regions(lines, snapshot, true)
	for _, line in ipairs(lines) do
		if not line.entrance then line.loc = nil end
		line.entrance = nil
	end
	local count = snapshot and 0 or #lines
	if snapshot then
		for _, region in ipairs(regions) do
			if region.current then count = count + #region.lines end
		end
	end
	local subtitle = F.Proximity:Summary(count, "location", snapshot)
	return lines, regions, subtitle
end

function G.HoverLocations(entry, skill)
	local zones, seen = {}, {}
	local function AddZone(zoneID)
		local zone = data.zones[zoneID]
		if not zone then return end
		local entrance = not zone[2] and ZoneEntrance(zoneID) or nil
		local mapID = zone[2] or (entrance and entrance.mapID)
		local key = entrance and ("dungeon:" .. zoneID) or (mapID and ("map" .. mapID) or zoneID)
		if seen[key] then return end
		seen[key] = true
		local info = MapInfo(mapID)
		zones[#zones + 1] = {
			name = ZoneLabel(zone, entrance, info, zoneID),
			available = CanMark(mapID),
		}
	end
	VisitZones(entry, AddZone)
	table.sort(zones, function(a, b) return strcmputf8i(a.name, b.name) < 0 end)
	return zones
end

function G.ZoneDestination(zoneID)
	local zone = zoneID and data.zones[zoneID]
	if not zone then return nil end
	local entrance = not zone[2] and ZoneEntrance(zoneID) or nil
	local mapID = zone[2] or (entrance and entrance.mapID)
	local info = MapInfo(mapID)
	local x, y = entrance and entrance.x or 50, entrance and entrance.y or 50
	return {
		zoneID = zoneID,
		name = ZoneLabel(zone, entrance, info, zoneID),
		mapID = mapID,
		x = x,
		y = y,
		entrance = entrance ~= nil,
		available = CanMark(mapID),
	}
end

function G.HasLocations(entry)
	if G.IsFishing(entry.line) and entry.zoneID then
		local dest = G.ZoneDestination(entry.zoneID)
		return dest and dest.available or false
	end
	if UsesZoneSources(entry.line) then return #entry.sources > 0 end
	for _, id in ipairs(entry.sources) do
		if #data.nodes[id][4] > 0 then return true end
	end
	return false
end

local nodeIndex

local function BuildNodeIndex()
	if nodeIndex then return nodeIndex end
	nodeIndex = { [182] = {}, [186] = {} }
	for _, line in ipairs({ 182, 186 }) do
		local byName = nodeIndex[line]
		for _, material in pairs(data.materials[line] or {}) do
			local sources = material[2]
			local primary
			for _, id in ipairs(sources) do
				local node = data.nodes[id]
				if node and (not primary or (node[3] and not primary[3])) then
					primary = node
					if primary[3] then break end
				end
			end
			for _, id in ipairs(sources) do
				local node = data.nodes[id]
				if node and type(node[1]) == "string" then
					local bands = node[3] or (primary and primary[2] == node[2] and primary[3]) or nil
					local function register(label)
						if type(label) ~= "string" or label == "" then return end
						local key = label:lower()
						local existing = byName[key]
						if not existing or (bands and not existing.bands) then
							byName[key] = { line = line, required = node[2], bands = bands }
						end
					end
					register(node[1])
					local localized = F.LocalizedObjectName and F.LocalizedObjectName(id)
					if localized and localized ~= node[1] then register(localized) end
				end
			end
		end
	end
	return nodeIndex
end

function G.PlayerSkill(line)
	if GetProfessions and GetProfessionInfo then
		for _, index in pairs({ GetProfessions() }) do
			local name, _, rank, maxRank, _, _, skillLine = GetProfessionInfo(index)
			if skillLine == line then
				return rank, maxRank, name
			end
		end
	end
	if C_SkillInfo and C_SkillInfo.GetNumSkillLines and C_SkillInfo.GetSkillLineInfo then
		for i = 1, C_SkillInfo.GetNumSkillLines() do
			local info = C_SkillInfo.GetSkillLineInfo(i)
			if info and info.skillID == line then
				return info.rank, info.maxRank, info.name
			end
		end
	end
	local last = ns.FR and ns.FR.lastInfo
	if last and (last.professionID == line or last.parentProfessionID == line) then
		return last.skillLevel, last.maxSkillLevel or last.skillMax or last.skillCap, last.professionName or last.parentProfessionName
	end
	return nil
end

local function MatchGatheringLine(lineText)
	if type(lineText) ~= "string" or lineText == "" then return nil end
	local lower = lineText:lower()
	for _, line in ipairs({ 182, 186 }) do
		local display = C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillDisplayName and C_TradeSkillUI.GetTradeSkillDisplayName(line)
		if type(display) == "string" and display:lower() == lower then return line, display end
		local _, _, knownName = G.PlayerSkill(line)
		if type(knownName) == "string" and knownName:lower() == lower then return line, knownName end
	end
	if lower == (L["Herbalism"] or "Herbalism"):lower() or lower == "herbalism" then return 182, L["Herbalism"] end
	if lower == (L["Mining"] or "Mining"):lower() or lower == "mining" then return 186, L["Mining"] end
	return nil
end

local function BuildTooltipInfo(line, node)
	local skill, cap = G.PlayerSkill(line)
	local required = node.required
	local rankMet = (required and type(skill) == "number") and (skill >= required) or false
	local requiredText = (not rankMet and required) and tostring(required) or nil
	local chanceText, difficulty
	local capped = type(skill) == "number" and skill >= 300 and (not cap or cap <= 300)
	if rankMet and not capped then
		local bonus = OvertimeInfo(false)
		local chance = BandChance(node.bands, skill, bonus)
		if chance ~= nil then
			chanceText = ("%d%%"):format(math.floor(chance * 100 + 0.5))
			difficulty = BandDifficulty(node.bands, skill)
		else
			chanceText = L["Unavailable"]
		end
	end
	return {
		requiredText = requiredText,
		rankMet = rankMet,
		hasSkill = type(skill) == "number",
		chanceText = chanceText,
		difficulty = difficulty,
	}
end

function G.TooltipInfo(nodeName, lineText)
	if type(nodeName) ~= "string" or nodeName == "" then return nil end
	local line = MatchGatheringLine(lineText)
	if not line then return nil end
	local index = BuildNodeIndex()
	local node = index[line] and index[line][nodeName:lower()]
	if not node then return nil end
	return BuildTooltipInfo(line, node)
end
