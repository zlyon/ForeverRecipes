-- ForeverRecipes | UI/WorldMapPins.lua
-- Zero-dependency, taint-safe World Map pins for unlearned vendor recipes.
-- Renders addon-owned pins on WorldMapFrame:GetCanvas() via pure hooksecurefunc
-- post-hooks so Blizzard's MapCanvas dataProviders/pinPools are never mutated.

local ADDON, ns = ...
local L = ns.L
local FR, S, F = ns.FR, ns.state, ns.internal

FR.WorldMapPins = {}
do
	local M = FR.WorldMapPins
	local PIN_SIZE = 18
	local MIN_SCALE = 0.5
	local MAX_SCALE = 2.0
	local SCALE_STEPS = { 0.75, 1.0, 1.25, 1.5, 1.75 }
	local ZONE_CLUSTER_RADIUS_SQ = 0.008 * 0.008
	local CLUSTER_RADIUS_SQ = 0.014 * 0.014
	local WORLD_CLUSTER_RADIUS_SQ = 0.018 * 0.018
	local ENTRANCE_OFFSET_PX = 14
	local MAX_VENDOR_TOOLTIP_LINES = 18
	local MAX_CLUSTER_TOOLTIP_LINES = 16
	local MAX_UNIT_HOVER_LINES = 12

	local PROFESSION_SPELLS = {
		[164] = 2018, [165] = 2108, [171] = 2259, [182] = 2366,
		[185] = 2550, [186] = 2575, [197] = 3908, [202] = 4036,
		[333] = 7411, [356] = 7620, [393] = 8613, [129] = 3273,
		[40] = 2842,
	}

	local hooked = false
	local overlay = nil
	local lastCanvasW, lastCanvasH, lastPinScale
	local needsCanvasSize = false
	local pinPool = {}
	local activePins = {}
	local hoveredPin = nil
	local indexDirty = true
	local vendorsByID = {}
	local pinVendorsByID = {}
	local lineHasVendorsCache = {}
	local byMap = {}
	local byContinent = {}
	local continentCache = {}
	local projectionCache = {}
	local rectOnMapCache = {}
	local refreshQueued = false
	local toggleRefreshPending = false
	local hookedUnitTooltips = setmetatable({}, { __mode = "k" })
	local appendedUnits = setmetatable({}, { __mode = "k" })
	local unitTooltipHooked = false

	local function EnsureMigrated()
		if not ForeverRecipesDB or ForeverRecipesDB.showWorldMapPins ~= false then return end
		if ForeverRecipesDB.showAzerothMapPins == nil then ForeverRecipesDB.showAzerothMapPins = false end
		if ForeverRecipesDB.showContinentMapPins == nil then ForeverRecipesDB.showContinentMapPins = false end
		if ForeverRecipesDB.showZoneMapPins == nil then ForeverRecipesDB.showZoneMapPins = false end
		ForeverRecipesDB.showWorldMapPins = nil
	end

	function M.IsAzerothPinsEnabled()
		EnsureMigrated()
		return not ForeverRecipesDB or ForeverRecipesDB.showAzerothMapPins ~= false
	end

	function M.SetAzerothPinsEnabled(enabled)
		EnsureMigrated()
		ForeverRecipesDB = ForeverRecipesDB or {}
		ForeverRecipesDB.showAzerothMapPins = enabled and true or false
		if enabled then indexDirty = true end
		if FR.WorldMapButton and FR.WorldMapButton.UpdateState then FR.WorldMapButton.UpdateState() end
		if InCombatLockdown and InCombatLockdown() then
			toggleRefreshPending = true
			return
		end
		M.Refresh()
	end

	function M.IsContinentPinsEnabled()
		EnsureMigrated()
		return not ForeverRecipesDB or ForeverRecipesDB.showContinentMapPins ~= false
	end

	function M.SetContinentPinsEnabled(enabled)
		EnsureMigrated()
		ForeverRecipesDB = ForeverRecipesDB or {}
		ForeverRecipesDB.showContinentMapPins = enabled and true or false
		if enabled then indexDirty = true end
		if FR.WorldMapButton and FR.WorldMapButton.UpdateState then FR.WorldMapButton.UpdateState() end
		if InCombatLockdown and InCombatLockdown() then
			toggleRefreshPending = true
			return
		end
		M.Refresh()
	end

	function M.IsZonePinsEnabled()
		EnsureMigrated()
		return not ForeverRecipesDB or ForeverRecipesDB.showZoneMapPins ~= false
	end

	function M.SetZonePinsEnabled(enabled)
		EnsureMigrated()
		ForeverRecipesDB = ForeverRecipesDB or {}
		ForeverRecipesDB.showZoneMapPins = enabled and true or false
		if enabled then indexDirty = true end
		if FR.WorldMapButton and FR.WorldMapButton.UpdateState then FR.WorldMapButton.UpdateState() end
		if InCombatLockdown and InCombatLockdown() then
			toggleRefreshPending = true
			return
		end
		M.Refresh()
	end

	function M.IsEnabled()
		return M.IsAzerothPinsEnabled() or M.IsContinentPinsEnabled() or M.IsZonePinsEnabled()
	end

	function M.SetEnabled(enabled)
		ForeverRecipesDB = ForeverRecipesDB or {}
		local state = enabled and true or false
		ForeverRecipesDB.showWorldMapPins = nil
		ForeverRecipesDB.showAzerothMapPins = state
		ForeverRecipesDB.showContinentMapPins = state
		ForeverRecipesDB.showZoneMapPins = state
		if enabled then indexDirty = true end
		if FR.WorldMapButton and FR.WorldMapButton.UpdateState then FR.WorldMapButton.UpdateState() end
		if InCombatLockdown and InCombatLockdown() then
			toggleRefreshPending = true
			return
		end
		M.Refresh()
	end

	function M.FlushToggleRefresh()
		if not toggleRefreshPending or (InCombatLockdown and InCombatLockdown()) then return end
		toggleRefreshPending = false
		if _G.WorldMapFrame and _G.WorldMapFrame:IsVisible() then M.Refresh() end
	end

	function M.IsVendorHoverEnabled()
		return not ForeverRecipesDB or ForeverRecipesDB.showVendorHoverRecipes ~= false
	end

	function M.SetVendorHoverEnabled(enabled)
		ForeverRecipesDB = ForeverRecipesDB or {}
		ForeverRecipesDB.showVendorHoverRecipes = enabled and true or false
	end

	function M.IsLearnableOnly()
		return not ForeverRecipesDB or ForeverRecipesDB.worldMapLearnableOnly ~= false
	end

	function M.SetLearnableOnly(enabled)
		ForeverRecipesDB = ForeverRecipesDB or {}
		ForeverRecipesDB.worldMapLearnableOnly = enabled and true or false
		indexDirty = true
		M.Refresh()
		if FR.MinimapPins then FR.MinimapPins.Invalidate() end
	end

	function M.IsBopOnly()
		return ForeverRecipesDB and ForeverRecipesDB.mapPinBopOnly == true or false
	end

	function M.SetBopOnly(enabled)
		ForeverRecipesDB = ForeverRecipesDB or {}
		ForeverRecipesDB.mapPinBopOnly = enabled and true or nil
		indexDirty = true
		if FR.MinimapPins then FR.MinimapPins.Invalidate() end
		if InCombatLockdown and InCombatLockdown() then
			toggleRefreshPending = true
			return
		end
		M.Refresh()
	end

	local function SanitizeScale(value)
		if type(value) ~= "number" or value ~= value or math.abs(value) >= math.huge then
			return 1
		end
		return math.max(MIN_SCALE, math.min(MAX_SCALE, value))
	end

	function M.GetScale()
		return SanitizeScale(ForeverRecipesDB and ForeverRecipesDB.worldMapPinScale)
	end

	function M.SetScale(scale)
		ForeverRecipesDB = ForeverRecipesDB or {}
		local clean = SanitizeScale(scale)
		if math.abs(clean - 1) < 0.001 then
			ForeverRecipesDB.worldMapPinScale = nil
		else
			ForeverRecipesDB.worldMapPinScale = clean
		end
		M.Refresh()
	end

	function M.CycleScale(delta)
		local current = M.GetScale()
		local bestIdx, bestDist = 1, math.huge
		for i = 1, #SCALE_STEPS do
			local d = math.abs(SCALE_STEPS[i] - current)
			if d < bestDist then bestDist = d; bestIdx = i end
		end
		local step = (delta and delta < 0) and -1 or 1
		local nextIdx = ((bestIdx - 1 + step) % #SCALE_STEPS) + 1
		M.SetScale(SCALE_STEPS[nextIdx])
		return M.GetScale()
	end

	function M.Invalidate()
		indexDirty = true
		lineHasVendorsCache = {}
		if _G.WorldMapFrame and _G.WorldMapFrame:IsVisible() and M.IsEnabled() then
			M.QueueRefresh()
		end
		if FR.MinimapPins then FR.MinimapPins.Invalidate() end
	end

	local function HiddenProfessionsStore(create)
		local guid = UnitGUID and UnitGUID("player")
		if type(guid) ~= "string" or guid == "" or F.IsSecretValue(guid) then return nil end
		if create then
			ForeverRecipesDB = ForeverRecipesDB or {}
			ForeverRecipesDB.mapPinHiddenProfessions = ForeverRecipesDB.mapPinHiddenProfessions or {}
			ForeverRecipesDB.mapPinHiddenProfessions[guid] = ForeverRecipesDB.mapPinHiddenProfessions[guid] or {}
		end
		return ForeverRecipesDB and ForeverRecipesDB.mapPinHiddenProfessions and ForeverRecipesDB.mapPinHiddenProfessions[guid]
	end

	function M.IsProfessionEnabled(line)
		if type(line) ~= "number" then return true end
		local store = HiddenProfessionsStore(false)
		return not (store and store[line] == true)
	end

	function M.SetProfessionEnabled(line, enabled)
		if type(line) ~= "number" or not ns.LineSet[line] then return end
		local guid = UnitGUID and UnitGUID("player")
		if type(guid) ~= "string" or guid == "" or F.IsSecretValue(guid) then return end
		if enabled then
			local store = HiddenProfessionsStore(false)
			if store then
				store[line] = nil
				if not next(store) and ForeverRecipesDB and ForeverRecipesDB.mapPinHiddenProfessions then
					ForeverRecipesDB.mapPinHiddenProfessions[guid] = nil
					if not next(ForeverRecipesDB.mapPinHiddenProfessions) then
						ForeverRecipesDB.mapPinHiddenProfessions = nil
					end
				end
			end
		else
			local store = HiddenProfessionsStore(true)
			if store then store[line] = true end
		end
		indexDirty = true
		if FR.MinimapPins then FR.MinimapPins.Invalidate() end
		if InCombatLockdown and InCombatLockdown() then
			toggleRefreshPending = true
			return
		end
		M.Refresh()
	end

	local function IsFiniteNumber(value)
		return type(value) == "number" and value == value and math.abs(value) < math.huge
	end

	local function LineHasVendorRecipes(line)
		local cached = lineHasVendorsCache[line]
		if cached ~= nil then return cached end
		local found = false
		local sellersMap = ns.Sellers
		if sellersMap and F.GetLineList and ns.Recipes then
			local spells = F.GetLineList(line)
			for _, spell in ipairs(spells) do
				local data = ns.Recipes[spell]
				local teach = data and data[5]
				if teach then
					local items = (ns.RecipeItems and ns.RecipeItems[spell]) or { teach }
					for _, itemID in ipairs(items) do
						local sellers = sellersMap[itemID]
						if sellers and #sellers > 0 then
							found = true
							break
						end
					end
					if found then break end
				end
			end
		end
		lineHasVendorsCache[line] = found
		return found
	end

	local function ProfessionIcon(line, icon)
		if icon then return icon end
		local spellID = PROFESSION_SPELLS[line]
		if not spellID then return nil end
		if C_Spell and type(C_Spell.GetSpellTexture) == "function" then
			local tex = C_Spell.GetSpellTexture(spellID)
			if tex then return tex end
		end
		if type(GetSpellTexture) == "function" then
			local tex = GetSpellTexture(spellID)
			if tex then return tex end
		end
		return nil
	end

	local function PlayerProfessions()
		local profs = {}
		if GetProfessions and GetProfessionInfo then
			local p1, p2, p3, p4, p5, p6 = GetProfessions()
			local slots = { p1, p2, p3, p4, p5, p6 }
			for slotIdx = 1, 6 do
				local index = slots[slotIdx]
				if index then
					local name, icon, rank, _, _, _, line = GetProfessionInfo(index)
					if line and ns.LineSet[line] then
						profs[line] = {
							name = name or (L["Profession "] .. line),
							icon = ProfessionIcon(line, icon),
							skill = type(rank) == "number" and rank or 0,
							primary = (slotIdx <= 2),
						}
					end
				end
			end
		end
		if C_SkillInfo and C_SkillInfo.GetNumSkillLines and C_SkillInfo.GetSkillLineInfo then
			for i = 1, C_SkillInfo.GetNumSkillLines() do
				local skill = C_SkillInfo.GetSkillLineInfo(i)
				if skill and skill.skillID and ns.LineSet[skill.skillID] and not profs[skill.skillID] then
					profs[skill.skillID] = {
						name = skill.name or (L["Profession "] .. skill.skillID),
						icon = ProfessionIcon(skill.skillID, skill.icon),
						skill = type(skill.rank) == "number" and skill.rank or 0,
						primary = false,
					}
				end
			end
		end
		for line, spellID in pairs(PROFESSION_SPELLS) do
			if not profs[line] and F.SpellKnown(spellID) then
				local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID) or (L["Profession "] .. line)
				profs[line] = {
					name = name,
					icon = ProfessionIcon(line),
					skill = 0,
					primary = false,
				}
			end
		end
		return profs
	end

	function M.GetLearnedPinProfessions()
		local profs = PlayerProfessions()
		local list = {}
		for line, prof in pairs(profs) do
			if LineHasVendorRecipes(line) then
				list[#list + 1] = {
					line = line,
					name = prof.name,
					icon = prof.icon,
					primary = prof.primary == true,
				}
			end
		end
		table.sort(list, function(a, b)
			if a.primary ~= b.primary then return a.primary end
			if a.name ~= b.name then return a.name < b.name end
			return a.line < b.line
		end)
		return list
	end

	local function ContinentForMap(mapID)
		if not mapID then return nil end
		local cached = continentCache[mapID]
		if cached ~= nil then return cached or nil end
		local continentType = Enum and Enum.UIMapType and Enum.UIMapType.Continent or 2
		local worldType = Enum and Enum.UIMapType and Enum.UIMapType.World or 1
		local id, seen = mapID, {}
		local result = false
		if C_Map and type(C_Map.GetMapInfo) == "function" then
			for _ = 1, 16 do
				if not id or id == 0 or seen[id] then break end
				seen[id] = true
				local ok, info = pcall(C_Map.GetMapInfo, id)
				if not ok or type(info) ~= "table" then break end
				if info.mapType == continentType then
					result = id
					break
				end
				if info.mapType == worldType then break end
				id = info.parentMapID
			end
		end
		continentCache[mapID] = result
		return result or nil
	end

	local function ProjectToContinent(loc, continentMapID)
		if not (loc and loc.mapID and continentMapID) then return nil end
		if loc.mapID == continentMapID then
			return loc.x / 100, loc.y / 100
		end
		local key = loc.mapID .. ":" .. loc.x .. ":" .. loc.y .. ":" .. continentMapID
		local cached = projectionCache[key]
		if cached ~= nil then
			if cached == false then return nil end
			return cached[1], cached[2]
		end
		if not (C_Map and type(C_Map.GetWorldPosFromMapPos) == "function"
			and type(C_Map.GetMapPosFromWorldPos) == "function" and CreateVector2D) then
			projectionCache[key] = false
			return nil
		end
		local okW, instanceID, worldPos = pcall(C_Map.GetWorldPosFromMapPos, loc.mapID, CreateVector2D(loc.x / 100, loc.y / 100))
		if not okW or not IsFiniteNumber(instanceID) or not worldPos then
			projectionCache[key] = false
			return nil
		end
		local okM, _, mapPos = pcall(C_Map.GetMapPosFromWorldPos, instanceID, worldPos, continentMapID)
		if not okM or not mapPos or type(mapPos.GetXY) ~= "function" then
			projectionCache[key] = false
			return nil
		end
		local okXY, px, py = pcall(mapPos.GetXY, mapPos)
		if okXY and IsFiniteNumber(px) and IsFiniteNumber(py) and px >= 0 and px <= 1 and py >= 0 and py <= 1 then
			projectionCache[key] = { px, py }
			return px, py
		end
		projectionCache[key] = false
		return nil
	end

	local function RecipeDisplayName(entry)
		if entry.teachItem then
			local fallback = (ns.ItemNames and ns.ItemNames[entry.teachItem])
				or (ns.RecipeNames and ns.RecipeNames[entry.spell])
				or (L["Recipe "] .. entry.spell)
			return F.QualityColored(entry.teachItem, fallback, "map")
		end
		local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(entry.spell)
		return (info and info.name) or (ns.RecipeNames and ns.RecipeNames[entry.spell]) or (L["Spell "] .. entry.spell)
	end

	local function RecipeSortName(entry)
		return (entry.teachItem and ns.ItemNames and ns.ItemNames[entry.teachItem])
			or (ns.RecipeNames and ns.RecipeNames[entry.spell])
			or tostring(entry.spell)
	end

	-- Personal reachability check independent of C_TradeSkillUI / linked profession views.
	local function IsPlayerReachable(spell, data, skill)
		local meta = data and data.meta
		if meta and meta.requiredSpecialization and not F.SpellKnown(meta.requiredSpecialization) then
			return false
		end
		if meta and meta.minCharacterLevel then
			local level = UnitLevel and UnitLevel("player")
			if not level or level < meta.minCharacterLevel then return false end
		end
		if meta and meta.levelRequired then
			local level = UnitLevel and UnitLevel("player")
			return level and level >= meta.levelRequired or false
		end
		local required = F.RequiredSkill(spell)
		return required ~= nil and skill >= required
	end

	-- Only hide a quartermaster pin when the player's standings identify one clan.
	local GORHAK, MOLKAR = 253139, 253140
	local function OpposingCentaurVendor()
		if not vendorsByID[GORHAK] and not vendorsByID[MOLKAR] then return end
		local clan = F.ChosenCentaurClan()
		if clan then return clan == F.MAGRAM and MOLKAR or GORHAK end
	end

	local function RebuildIndex()
		vendorsByID = {}
		pinVendorsByID = {}
		byMap = {}
		byContinent = {}
		indexDirty = false

		local profs = PlayerProfessions()
		local learnableOnly = M.IsLearnableOnly()
		local onlyMySpec = ForeverRecipesDB and ForeverRecipesDB.onlyMySpecialization == true
		local playerFaction = UnitFactionGroup and (UnitFactionGroup("player") == "Horde" and "H" or "A") or nil
		local seenVendorSpell = {}

		for line, prof in pairs(profs) do
			local excludedSpecs = onlyMySpec and F.SpecializationExclusions and F.SpecializationExclusions(line, true) or nil
			local spells = F.GetLineList(line)
			for _, spell in ipairs(spells) do
				local data = ns.Recipes[spell]
				if data and not F.SpellKnown(spell) and (not excludedSpecs or F.MatchesSpecialization(data, excludedSpecs)) then
					local meta = data.meta
					local factionOk = not (meta and meta.variantFaction and playerFaction and meta.variantFaction ~= playerFaction)
					if factionOk then
						local reachable = IsPlayerReachable(spell, data, prof.skill)
						if not learnableOnly or reachable then
							local teach = data[5]
							if teach then
								local items = (ns.RecipeItems and ns.RecipeItems[spell]) or { teach }
								local sourceMeta = ns.SourceMeta and ns.SourceMeta[spell]
								local specID = meta and meta.requiredSpecialization or nil
								local specReq = specID and FR.SpecializationRequirement(data) or nil
								local specMet = specID and (F.SpellKnown(specID) == true) or false
								local reqSkill = line == 40 and (meta and meta.levelRequired) or F.RequiredSkill(spell)
								local minCharLevel = meta and meta.minCharacterLevel or nil
								for _, itemID in ipairs(items) do
									local sellers = ns.Sellers and ns.Sellers[itemID]
									if sellers then
										local limitedMap = sourceMeta and sourceMeta.limitedStockVendors and sourceMeta.limitedStockVendors[itemID]
										for _, npcID in ipairs(sellers) do
											local seenForNpc = seenVendorSpell[npcID]
											local eventAvailable = not (FR.WorldEvents and not FR.WorldEvents.IsNpcAvailable(npcID))
											local vendorVisible = not F.IsVendorVisible or F.IsVendorVisible(spell, npcID, false)
											if eventAvailable and vendorVisible and not (seenForNpc and seenForNpc[spell]) then
												local npcName, loc = F.NpcInfo(npcID)
												if npcName then
													if not seenForNpc then
														seenForNpc = {}
														seenVendorSpell[npcID] = seenForNpc
													end
													seenForNpc[spell] = true

													local vendor = vendorsByID[npcID]
													if not vendor then
														local hasCoords = loc and loc.mapID and IsFiniteNumber(loc.x) and IsFiniteNumber(loc.y) or false
														local eventKey = FR.WorldEvents and FR.WorldEvents.GetNpcEvent(npcID)
														vendor = {
															npcID = npcID,
															name = npcName,
															loc = hasCoords and loc or nil,
															eventName = eventKey and FR.WorldEvents.GetEventName(eventKey) or nil,
															recipes = {},
															profSet = {},
															profCount = 0,
														}
														vendorsByID[npcID] = vendor
													end
													if not vendor.profSet[line] then
														vendor.profSet[line] = true
														vendor.profCount = vendor.profCount + 1
													end
													local rawCost = ns.RecipeVendorCosts and ns.RecipeVendorCosts[itemID] and ns.RecipeVendorCosts[itemID][npcID]
													local questID = sourceMeta and sourceMeta.vendorQuests and sourceMeta.vendorQuests[npcID] or nil
													local repReq = F.RecipeReputationRequirement and F.RecipeReputationRequirement(spell, data, false, itemID) or nil
													vendor.recipes[#vendor.recipes + 1] = {
														spell = spell,
														teachItem = itemID,
														line = line,
														profName = prof.name,
														reqSkill = reqSkill,
														minCharLevel = minCharLevel,
														isPoison = (line == 40),
														reachable = reachable,
														specID = specID,
														specReq = specReq,
														specMet = specMet,
														repReq = repReq,
														cost = rawCost,
														limitedStock = limitedMap and limitedMap[npcID] or nil,
														vendorRequirement = F.VendorQuestCountText(sourceMeta, npcID),
														questID = questID,
													}
												end
											end
										end
									end
									local questIDs = F.HYJAL_TIERED_QUESTS and ns.QuestRewards and ns.QuestRewards[itemID]
									if questIDs then
										for _, qid in ipairs(questIDs) do
											local tiered = F.HYJAL_TIERED_QUESTS[qid]
											if tiered and tiered.npcID then
												local npcID = tiered.npcID
												local seenForNpc = seenVendorSpell[npcID]
												if not (seenForNpc and seenForNpc[spell]) then
													local npcName, loc = F.NpcInfo(npcID)
													if npcName then
														if not seenForNpc then
															seenForNpc = {}
															seenVendorSpell[npcID] = seenForNpc
														end
														seenForNpc[spell] = true
														local vendor = vendorsByID[npcID]
														if not vendor then
															local hasCoords = loc and loc.mapID and IsFiniteNumber(loc.x) and IsFiniteNumber(loc.y) or false
															vendor = {
																npcID = npcID,
																name = npcName,
																loc = hasCoords and loc or nil,
																recipes = {},
																profSet = {},
																profCount = 0,
															}
															vendorsByID[npcID] = vendor
														end
														if not vendor.profSet[line] then
															vendor.profSet[line] = true
															vendor.profCount = vendor.profCount + 1
														end
														vendor.recipes[#vendor.recipes + 1] = {
															spell = spell,
															teachItem = itemID,
															line = line,
															profName = prof.name,
															reqSkill = reqSkill,
															minCharLevel = minCharLevel,
															isPoison = false,
															reachable = reachable,
															specID = specID,
															specReq = specReq,
															specMet = specMet,
															hyjalQuestID = qid,
														}
													end
												end
											end
										end
									end
								end
							end
						end
					end
				end
			end
		end

		local hiddenQuartermaster = OpposingCentaurVendor()
		local bopOnly = M.IsBopOnly()
		local binding = bopOnly and ns.RecipeItemBinding or nil
		for npcID, vendor in pairs(vendorsByID) do
			table.sort(vendor.recipes, function(a, b)
				if vendor.profCount > 1 and a.profName ~= b.profName then
					return a.profName < b.profName
				end
				local ra, rb = a.reqSkill or math.huge, b.reqSkill or math.huge
				if ra ~= rb then return ra < rb end
				local na, nb = RecipeSortName(a), RecipeSortName(b)
				if na ~= nb then return na < nb end
				return a.spell < b.spell
			end)

			local allEnabled = true
			if bopOnly then
				for _, r in ipairs(vendor.recipes) do
					if not M.IsProfessionEnabled(r.line) or not (binding and r.teachItem and binding[r.teachItem] == "onPickup") then
						allEnabled = false
						break
					end
				end
			else
				for line in pairs(vendor.profSet) do
					if not M.IsProfessionEnabled(line) then
						allEnabled = false
						break
					end
				end
			end
			local pinVendor = nil
			if allEnabled then
				pinVendor = vendor
			else
				local filteredRecipes = {}
				local filteredProfSet = {}
				local filteredProfCount = 0
				for _, r in ipairs(vendor.recipes) do
					if M.IsProfessionEnabled(r.line) and (not bopOnly or (binding and r.teachItem and binding[r.teachItem] == "onPickup")) then
						filteredRecipes[#filteredRecipes + 1] = r
						if not filteredProfSet[r.line] then
							filteredProfSet[r.line] = true
							filteredProfCount = filteredProfCount + 1
						end
					end
				end
				if #filteredRecipes > 0 then
					pinVendor = {
						npcID = vendor.npcID,
						name = vendor.name,
						loc = vendor.loc,
						eventName = vendor.eventName,
						recipes = filteredRecipes,
						profSet = filteredProfSet,
						profCount = filteredProfCount,
					}
				end
			end

			if pinVendor and npcID ~= hiddenQuartermaster then
				pinVendorsByID[npcID] = pinVendor
				if pinVendor.loc and pinVendor.loc.mapID then
					local mapList = byMap[pinVendor.loc.mapID]
					if not mapList then
						mapList = {}
						byMap[pinVendor.loc.mapID] = mapList
					end
					mapList[#mapList + 1] = pinVendor

					local continentID = ContinentForMap(pinVendor.loc.mapID)
					if continentID then
						local contList = byContinent[continentID]
						if not contList then
							contList = {}
							byContinent[continentID] = contList
						end
						contList[#contList + 1] = pinVendor
					end
				end
			end
		end

		local function SortVendors(a, b)
			if a.name ~= b.name then return a.name < b.name end
			return a.npcID < b.npcID
		end
		for _, list in pairs(byMap) do table.sort(list, SortVendors) end
		for _, list in pairs(byContinent) do table.sort(list, SortVendors) end
	end

	local function HidePinTooltip(pin)
		if hoveredPin == pin then hoveredPin = nil end
		F.HideOwnTooltip(pin)
	end

	local function AddRecipeLine(tooltip, r, indent, npcID)
		local prefix = indent or ""
		local name = RecipeDisplayName(r)
		local reqTag = ""
		if r.reqSkill then
			local label = r.isPoison and (L["Lv "] .. r.reqSkill) or tostring(r.reqSkill)
			local met = r.reachable
			if not met and not (r.specReq and not r.specMet) then
				-- Distinguish skill/level failure from spec failure; red if unmet, green if met.
				reqTag = " " .. F.Colored("(" .. label .. ")", "ff5555")
			elseif met then
				reqTag = " " .. F.Colored("(" .. label .. ")", "55dd66")
			else
				reqTag = " " .. F.Colored("(" .. label .. ")", "aaaaaa")
			end
		end
		local left = prefix .. name .. reqTag
		local cost = F.FormatCurrencyCost(r.cost, "map", npcID)
		if cost then
			tooltip:AddDoubleLine(left, cost, 1, 1, 1, 1, 1, 1)
		else
			tooltip:AddLine(left, 1, 1, 1, true)
		end
		if r.specReq then
			local sr, sg, sb = 1, 0.35, 0.35
			if r.specMet then sr, sg, sb = 0.35, 0.9, 0.35 end
			local icon = r.specID and F.SpecializationIcon and F.SpecializationIcon(r.specID) or nil
			local iconTag = icon and ("|T%s:12:12|t "):format(icon) or ""
			tooltip:AddLine(prefix .. "  " .. iconTag .. r.specReq, sr, sg, sb, true)
		end
		local offer = (r.hyjalQuestID and F.HyjalTieredQuestText and F.HyjalTieredQuestText(r.hyjalQuestID, false))
			or (F.VendorReputationText and F.VendorReputationText(r.teachItem, npcID, false))
		if offer then
			local detail = offer:gsub("\n", "\n" .. prefix .. "    ")
			tooltip:AddLine(prefix .. "  |TInterface\\Common\\ReputationStar:12:12|t " .. detail, 0.8, 0.8, 0.8, true)
		end
		if r.repReq then
			local rep = r.repReq
			local rr, rg, rb = 1, 0.35, 0.35
			if rep.met then rr, rg, rb = 0.35, 0.9, 0.35 end
			tooltip:AddLine(prefix .. "  |TInterface\\Common\\ReputationStar:12:12|t " .. L["Requires "] .. rep.factionName .. ": " .. rep.requiredLabel, rr, rg, rb, true)
		end
		if r.questID then
			tooltip:AddLine(prefix .. "  |TInterface\\GossipFrame\\AvailableQuestIcon:12:12|t " .. ns.Format("Requires quest: %s", F.QuestName(r.questID)), 0.75, 0.75, 0.75, true)
		end
		if r.vendorRequirement then
			tooltip:AddLine(prefix .. "  " .. r.vendorRequirement, 0.75, 0.75, 0.75, true)
		end
		if r.limitedStock == "confirmed" then
			tooltip:AddLine(prefix .. L["  Limited supply"], 0.8, 0.8, 0.8, true)
		elseif r.limitedStock then
			tooltip:AddLine(prefix .. L["  Availability unconfirmed"], 1, 0.62, 0.18, true)
			return true
		end
	end

	local function IsInsideInstanceLoc(loc)
		return loc and type(loc.zone) == "string" and loc.zone:match("^Inside ") ~= nil or false
	end

	local function IsEntranceLoc(loc)
		if not (loc and type(loc.zone) == "string") then return false end
		return loc.zone:match("^Inside ") ~= nil or loc.zone:lower():find("entrance", 1, true) ~= nil
	end

	local function AddUnconfirmedNote(tooltip)
		tooltip:AddLine(" ")
		tooltip:AddLine(L["|cffff9e2eAvailability unconfirmed:|r Some limited-stock recipes may not be sold here."], 1, 1, 1, true)
		tooltip:AddLine(L["Missing or found it? Report recipe + vendor on CurseForge."], 0.55, 0.78, 1, true)
	end

	local function FormatClusterCount(count, singular, plural, few)
		if ns.locale == "ruRU" then
			local lastDigit, lastTwo = count % 10, count % 100
			if lastTwo >= 11 and lastTwo <= 14 then return ns.Format(plural, count) end
			if lastDigit == 1 then return ns.Format(singular, count) end
			if lastDigit >= 2 and lastDigit <= 4 then return ns.Format(few, count) end
		end
		return ns.Format(count == 1 and singular or plural, count)
	end

	local function ShowPinTooltip(pin, anchor)
		if not (pin and pin.data) then return end
		hoveredPin = pin
		if anchor then pin._tooltipAnchor = anchor end
		local tip = F.OwnTooltip(pin, pin._tooltipAnchor or "ANCHOR_RIGHT")
		if not tip then return end
		tip:ClearLines()

		local d = pin.data
		local unconfirmedVendorShown = false
		local insideInstanceShown = false
		if d.isCluster then
			local vendors = FormatClusterCount(#d.vendors, "%d vendor", "%d vendors", "%d vendors (few)")
			local recipes = FormatClusterCount(d.recipeCount, "%d recipe", "%d recipes", "%d recipes (few)")
			local title = ns.Format("%s (%s, %s)", d.primaryZone or L["Zone"], vendors, recipes)
			tip:AddLine(title, 1, 0.82, 0)
			if d.isZoneGroup and d.waypointLoc then
				tip:AddLine(F.LocationText(d.waypointLoc), 0.4, 0.8, 1)
			end
			tip:AddLine(" ")
			local shown = 0
			local remaining = 0
			for _, vendor in ipairs(d.vendors) do
				if shown >= MAX_CLUSTER_TOOLTIP_LINES then
					remaining = remaining + #vendor.recipes
				else
					local sub = vendor.name
					if vendor.loc and vendor.loc.zone and vendor.loc.zone ~= d.primaryZone then
						sub = sub .. " (" .. F.Colored(F.LocationName(vendor.loc), "66ccff") .. ")"
					end
					if IsInsideInstanceLoc(vendor.loc) then insideInstanceShown = true end
					tip:AddLine(sub, 0.25, 0.95, 0.30)
					for _, r in ipairs(vendor.recipes) do
						if shown < MAX_CLUSTER_TOOLTIP_LINES then
							if AddRecipeLine(tip, r, "  ", vendor.npcID) then unconfirmedVendorShown = true end
							shown = shown + 1
						else
							remaining = remaining + 1
						end
					end
				end
			end
			if remaining > 0 then
				tip:AddLine(ns.Format("...and %d more", remaining), 0.7, 0.7, 0.7)
			end
			if insideInstanceShown then
				tip:AddLine(" ")
				tip:AddLine(L["Vendor is inside this instance."], 0.8, 0.8, 0.8, true)
			end
			if unconfirmedVendorShown then
				AddUnconfirmedNote(tip)
			end
			tip:AddLine(" ")
			if d.isZoneGroup then
				tip:AddLine(L["|cffffd100Click|r to set waypoint"], 0.7, 0.7, 0.7)
			else
				tip:AddLine(L["|cffffd100Click|r to zoom to zone"], 0.7, 0.7, 0.7)
			end
		else
			local vendor = d.vendor
			tip:AddLine(vendor.name, 0.25, 0.95, 0.30)
			if vendor.loc then
				tip:AddLine(F.LocationText(vendor.loc), 0.4, 0.8, 1)
				if IsInsideInstanceLoc(vendor.loc) then
					tip:AddLine(L["Vendor is inside this instance."], 0.8, 0.8, 0.8, true)
				end
			end
			if vendor.eventName then
				tip:AddLine(L["World event: "] .. vendor.eventName, 1, 0.82, 0)
			end
			tip:AddLine(" ")
			local lastProf = nil
			local shown = 0
			for _, r in ipairs(vendor.recipes) do
				if shown >= MAX_VENDOR_TOOLTIP_LINES then break end
				if vendor.profCount > 1 and r.profName ~= lastProf then
					if lastProf then tip:AddLine(" ") end
					tip:AddLine(r.profName, 1, 0.82, 0)
					lastProf = r.profName
				end
				if AddRecipeLine(tip, r, "", vendor.npcID) then unconfirmedVendorShown = true end
				shown = shown + 1
			end
			if #vendor.recipes > shown then
				tip:AddLine(ns.Format("...and %d more", #vendor.recipes - shown), 0.7, 0.7, 0.7)
			end
			if unconfirmedVendorShown then
				AddUnconfirmedNote(tip)
			end
			if not pin._hideClickHint then
				tip:AddLine(" ")
				tip:AddLine(L["|cffffd100Click|r to set waypoint"], 0.7, 0.7, 0.7)
			end
		end
		if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(tip, 1) end
		tip:Show()
	end

	local function OnPinClick(pin, button)
		if button and button ~= "LeftButton" then return end
		local d = pin and pin.data
		if not d then return end
		if d.isCluster then
			if d.isZoneGroup then
				if d.waypointLoc and F.SetWaypoint then
					F.SetWaypoint(d.waypointName or d.primaryZone or L["Vendors"], d.waypointLoc)
				end
			elseif not (InCombatLockdown and InCombatLockdown()) and d.primaryMapID and F.OpenMapAt then
				F.OpenMapAt(d.primaryMapID)
			end
		elseif d.vendor and d.vendor.loc and F.SetWaypoint then
			F.SetWaypoint(d.vendor.name, d.vendor.loc)
		end
	end

	local function DisablePixelSnap(region)
		if not region then return end
		if type(region.SetTexelSnappingBias) == "function" then region:SetTexelSnappingBias(0) end
		if type(region.SetSnapToPixelGrid) == "function" then region:SetSnapToPixelGrid(false) end
	end

	local CIRCLE_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"

	local function ApplyCircleMask(pin, region)
		if not (pin.CreateMaskTexture and region.AddMaskTexture) then return nil end
		local mask = pin:CreateMaskTexture()
		mask:SetTexture(CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		mask:SetAllPoints(region)
		DisablePixelSnap(mask)
		region:AddMaskTexture(mask)
		return mask
	end

	function M.CreatePinVisuals(pin, size, showBadge)
		size = size or PIN_SIZE
		pin:SetSize(size, size)
		pin:EnableMouse(true)
		pin:RegisterForClicks("LeftButtonUp")

		-- Tightly fitted, perfectly centered thin dark+gold circular rim using built-in masks.
		local rimOuter = pin:CreateTexture(nil, "BACKGROUND")
		rimOuter:SetSize(size + 2, size + 2)
		rimOuter:SetPoint("CENTER", pin, "CENTER", 0, 0)
		rimOuter:SetColorTexture(0.06, 0.05, 0.04, 0.95)
		DisablePixelSnap(rimOuter)
		pin.rimOuterMask = ApplyCircleMask(pin, rimOuter)
		pin.rimOuter = rimOuter

		local rimGold = pin:CreateTexture(nil, "BORDER")
		rimGold:SetSize(size, size)
		rimGold:SetPoint("CENTER", pin, "CENTER", 0, 0)
		rimGold:SetColorTexture(0.88, 0.72, 0.28, 1)
		DisablePixelSnap(rimGold)
		pin.rimGoldMask = ApplyCircleMask(pin, rimGold)
		pin.rimGold = rimGold

		local icon = pin:CreateTexture(nil, "ARTWORK")
		icon:SetPoint("TOPLEFT", pin, "TOPLEFT", 1, -1)
		icon:SetPoint("BOTTOMRIGHT", pin, "BOTTOMRIGHT", -1, 1)
		icon:SetTexture("Interface\\Icons\\INV_Scroll_03")
		-- Crop Blizzard's built-in icon bezel so the scroll fills the circle edge-to-edge.
		icon:SetTexCoord(0.10, 0.90, 0.10, 0.90)
		DisablePixelSnap(icon)
		pin.mask = ApplyCircleMask(pin, icon)
		pin.icon = icon

		local hl = pin:CreateTexture(nil, "HIGHLIGHT")
		hl:SetSize(size + 4, size + 4)
		hl:SetPoint("CENTER", pin, "CENTER", 0, 0)
		hl:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
		hl:SetBlendMode("ADD")
		DisablePixelSnap(hl)
		pin.hl = hl

		if showBadge ~= false then
			local badge = pin:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
			badge:SetPoint("BOTTOMRIGHT", pin, "BOTTOMRIGHT", 3, -2)
			badge:SetTextColor(1, 0.88, 0.20)
			badge:SetShadowOffset(1, -1)
			badge:SetShadowColor(0, 0, 0, 1)
			badge:Hide()
			pin.badge = badge
		end
	end

	function M.UpdatePinBadge(pin, recipeCount)
		if not pin.badge then return end
		if recipeCount and recipeCount > 1 then
			pin.badge:SetText(tostring(recipeCount))
			pin.badge:Show()
		else
			pin.badge:Hide()
		end
	end

	local function AcquirePin()
		local pin = table.remove(pinPool)
		if not pin then
			pin = CreateFrame("Button", nil, overlay)
			M.CreatePinVisuals(pin, PIN_SIZE)
			pin:SetScript("OnEnter", function(self) ShowPinTooltip(self) end)
			pin:SetScript("OnLeave", function(self) HidePinTooltip(self) end)
			pin:SetScript("OnClick", OnPinClick)
		end
		activePins[#activePins + 1] = pin
		return pin
	end

	local function ReleaseAllPins()
		if hoveredPin then HidePinTooltip(hoveredPin) end
		for i = #activePins, 1, -1 do
			local pin = activePins[i]
			activePins[i] = nil
			pin.data = nil
			pin:Hide()
			pinPool[#pinPool + 1] = pin
		end
	end

	local function GetPinScale(canvas)
		-- Use the rendered scale, including zoom steps that precede the map's notification.
		local scale = canvas:GetScale()
		if not IsFiniteNumber(scale) or scale <= 0 then scale = 1 end
		return math.min(1.25, 1 / scale) * M.GetScale()
	end

	local function GetContinentRectOnWorld(continentMapID, worldMapID)
		local key = continentMapID .. ":" .. worldMapID
		local cached = rectOnMapCache[key]
		if cached ~= nil then
			if cached == false then return nil end
			return cached[1], cached[2], cached[3], cached[4]
		end
		if not (C_Map and type(C_Map.GetMapRectOnMap) == "function") then
			rectOnMapCache[key] = false
			return nil
		end
		local ok, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, continentMapID, worldMapID)
		if ok and IsFiniteNumber(minX) and IsFiniteNumber(maxX) and IsFiniteNumber(minY) and IsFiniteNumber(maxY)
			and maxX > minX and maxY > minY then
			rectOnMapCache[key] = { minX, maxX, minY, maxY }
			return minX, maxX, minY, maxY
		end
		rectOnMapCache[key] = false
		return nil
	end

	local function AddToClusters(clusters, vendor, px, py, radiusSq)
		local target = nil
		for _, cluster in ipairs(clusters) do
			local dx, dy = px - cluster.x, py - cluster.y
			if (dx * dx + dy * dy) <= radiusSq then
				target = cluster
				break
			end
		end
		if target then
			local n = #target.vendors
			target.x = (target.x * n + px) / (n + 1)
			target.y = (target.y * n + py) / (n + 1)
			target.vendors[n + 1] = vendor
			target.recipeCount = target.recipeCount + #vendor.recipes
		else
			clusters[#clusters + 1] = {
				x = px,
				y = py,
				vendors = { vendor },
				recipeCount = #vendor.recipes,
				primaryMapID = vendor.loc.mapID,
				primaryZone = vendor.loc.zone,
			}
		end
	end

	local function BuildContinentClusters(vendors, continentMapID)
		local clusters = {}
		for _, vendor in ipairs(vendors) do
			local px, py = ProjectToContinent(vendor.loc, continentMapID)
			if px and py then
				AddToClusters(clusters, vendor, px, py, CLUSTER_RADIUS_SQ)
			end
		end
		return clusters
	end

	local function BuildWorldClusters(worldMapID)
		local clusters = {}
		local continentIDs = {}
		for continentID in pairs(byContinent) do
			continentIDs[#continentIDs + 1] = continentID
		end
		table.sort(continentIDs)
		for _, continentID in ipairs(continentIDs) do
			local contInfo = C_Map and type(C_Map.GetMapInfo) == "function" and C_Map.GetMapInfo(continentID) or nil
			if contInfo and contInfo.parentMapID == worldMapID then
				local minX, maxX, minY, maxY = GetContinentRectOnWorld(continentID, worldMapID)
				if minX then
					local spanX, spanY = maxX - minX, maxY - minY
					for _, vendor in ipairs(byContinent[continentID]) do
						local cx, cy = ProjectToContinent(vendor.loc, continentID)
						if cx and cy then
							local wx = minX + cx * spanX
							local wy = minY + cy * spanY
							if wx >= 0 and wx <= 1 and wy >= 0 and wy <= 1 then
								AddToClusters(clusters, vendor, wx, wy, WORLD_CLUSTER_RADIUS_SQ)
							end
						end
					end
				end
			end
		end
		return clusters
	end

	local function LayoutPin(pin, canvasW, canvasH, pinScale)
		pin:SetScale(pinScale)
		pin:ClearAllPoints()
		pin:SetPoint("CENTER", overlay, "TOPLEFT",
			pin.mapX * canvasW / pinScale + pin.offsetX, -pin.mapY * canvasH / pinScale)
	end

	local function UpdatePinLayout(canvas)
		if #activePins == 0 and not needsCanvasSize then return end
		local width, height = canvas:GetWidth(), canvas:GetHeight()
		if width <= 0 or height <= 0 then return end
		if needsCanvasSize then
			M.QueueRefresh()
			return
		end
		local scale = GetPinScale(canvas)
		if width == lastCanvasW and height == lastCanvasH and scale == lastPinScale then return end
		lastCanvasW, lastCanvasH, lastPinScale = width, height, scale
		for _, pin in ipairs(activePins) do
			LayoutPin(pin, width, height, scale)
		end
	end

	local function PlacePin(x, y, data, recipeCount, offsetX)
		local pin = AcquirePin()
		pin.data = data
		pin.mapX, pin.mapY, pin.offsetX = x, y, offsetX or 0
		LayoutPin(pin, lastCanvasW, lastCanvasH, lastPinScale)
		M.UpdatePinBadge(pin, recipeCount)
		pin:Show()
	end

	local function TargetFrameLevel(wmf, canvas)
		local level = (canvas.GetFrameLevel and canvas:GetFrameLevel() or 1) + 20
		local mgr = wmf and wmf.pinFrameLevelsManager
		if mgr and type(mgr.GetValidFrameLevel) == "function" then
			for _, name in ipairs({ "PIN_FRAME_LEVEL_AREA_POI", "PIN_FRAME_LEVEL_QUEST_OFFER", "PIN_FRAME_LEVEL_MAP_EXPLORATION" }) do
				local ok, value = pcall(mgr.GetValidFrameLevel, mgr, name)
				if ok and IsFiniteNumber(value) and value + 10 > level then
					level = value + 10
					break
				end
			end
		end
		return math.max(level, 2100)
	end

	local function EnsureOverlay()
		local wmf = _G.WorldMapFrame
		if not wmf or type(wmf.GetCanvas) ~= "function" then return false end
		local canvas = wmf:GetCanvas()
		if not canvas then return false end
		local targetLevel = TargetFrameLevel(wmf, canvas)
		if not overlay then
			overlay = CreateFrame("Frame", "ForeverRecipesWorldMapOverlay", canvas)
			overlay:SetAllPoints(canvas)
			overlay:SetFrameLevel(targetLevel)
			overlay:EnableMouse(false)
			if type(SmartNavigation_MarkFrameIgnored) == "function" and not (InCombatLockdown and InCombatLockdown()) then
				pcall(SmartNavigation_MarkFrameIgnored, overlay)
			end
		elseif overlay.GetFrameLevel and overlay:GetFrameLevel() < targetLevel then
			overlay:SetFrameLevel(targetLevel)
		end
		if not hooked then
			hooked = true
			if type(wmf.OnMapChanged) == "function" then
				hooksecurefunc(wmf, "OnMapChanged", function() M.Refresh() end)
			end
			hooksecurefunc(canvas, "SetScale", UpdatePinLayout)
			if type(wmf.OnCanvasSizeChanged) == "function" then
				hooksecurefunc(wmf, "OnCanvasSizeChanged", function() UpdatePinLayout(canvas) end)
			end
			if type(wmf.HookScript) == "function" then
				wmf:HookScript("OnShow", function() M.Refresh() end)
				wmf:HookScript("OnHide", function()
					needsCanvasSize = false
					ReleaseAllPins()
				end)
			end
		end
		return true
	end

	function M.Hook()
		if EnsureOverlay() and _G.WorldMapFrame and _G.WorldMapFrame:IsVisible() then
			M.Refresh()
		end
	end

	function M.Refresh()
		if toggleRefreshPending then
			if InCombatLockdown and InCombatLockdown() then return end
			toggleRefreshPending = false
		end
		if not EnsureOverlay() then return end
		needsCanvasSize = false
		local wmf = _G.WorldMapFrame
		if not (wmf and wmf:IsVisible() and M.IsEnabled()) then
			ReleaseAllPins()
			if overlay then overlay:Hide() end
			return
		end
		local mapID = type(wmf.GetMapID) == "function" and wmf:GetMapID() or nil
		if not mapID then
			ReleaseAllPins()
			overlay:Hide()
			return
		end
		if indexDirty then RebuildIndex() end

		local canvas = wmf:GetCanvas()
		local canvasW = canvas and canvas.GetWidth and canvas:GetWidth() or 0
		local canvasH = canvas and canvas.GetHeight and canvas:GetHeight() or 0
		if canvasW <= 0 or canvasH <= 0 then
			needsCanvasSize = true
			ReleaseAllPins()
			overlay:Hide()
			return
		end

		ReleaseAllPins()
		overlay:Show()
		lastCanvasW, lastCanvasH, lastPinScale = canvasW, canvasH, GetPinScale(canvas)

		local function PlaceClusters(clusters)
			for _, cluster in ipairs(clusters) do
				if #cluster.vendors == 1 then
					local vendor = cluster.vendors[1]
					PlacePin(cluster.x, cluster.y,
						{ isCluster = false, vendor = vendor }, #vendor.recipes)
				else
					PlacePin(cluster.x, cluster.y,
						{ isCluster = true, vendors = cluster.vendors, recipeCount = cluster.recipeCount,
							primaryMapID = cluster.primaryMapID, primaryZone = cluster.primaryZone },
						cluster.recipeCount)
				end
			end
		end

		local worldType = Enum and Enum.UIMapType and Enum.UIMapType.World or 1
		local continentType = Enum and Enum.UIMapType and Enum.UIMapType.Continent or 2
		local mapInfo = C_Map and type(C_Map.GetMapInfo) == "function" and C_Map.GetMapInfo(mapID) or nil
		if mapInfo and mapInfo.mapType == worldType then
			if M.IsAzerothPinsEnabled() then
				PlaceClusters(BuildWorldClusters(mapID))
			end
		elseif mapInfo and mapInfo.mapType == continentType then
			if M.IsContinentPinsEnabled() then
				local contVendors = byContinent[mapID]
				if contVendors and #contVendors > 0 then
					PlaceClusters(BuildContinentClusters(contVendors, mapID))
				end
			end
		elseif M.IsZonePinsEnabled() then
			local zoneVendors = byMap[mapID]
			if zoneVendors and #zoneVendors > 0 then
				local clusters = {}
				for _, vendor in ipairs(zoneVendors) do
					AddToClusters(clusters, vendor, vendor.loc.x / 100, vendor.loc.y / 100, ZONE_CLUSTER_RADIUS_SQ)
				end
				for _, cluster in ipairs(clusters) do
					local hasEntrance = false
					for _, vendor in ipairs(cluster.vendors) do
						if IsEntranceLoc(vendor.loc) then hasEntrance = true; break end
					end
					local offsetX = hasEntrance and ENTRANCE_OFFSET_PX or 0
					if #cluster.vendors == 1 then
						local vendor = cluster.vendors[1]
						PlacePin(cluster.x, cluster.y,
							{ isCluster = false, vendor = vendor }, #vendor.recipes, offsetX)
					else
						local first = cluster.vendors[1]
						PlacePin(cluster.x, cluster.y,
							{
								isCluster = true,
								isZoneGroup = true,
								vendors = cluster.vendors,
								recipeCount = cluster.recipeCount,
								primaryMapID = cluster.primaryMapID,
								primaryZone = cluster.primaryZone,
								waypointLoc = first and first.loc or nil,
								waypointName = cluster.primaryZone or (first and first.name),
							},
							cluster.recipeCount, offsetX)
					end
				end
			end
		end
	end

	function M.QueueRefresh()
		if refreshQueued then return end
		refreshQueued = true
		C_Timer.After(0, function()
			refreshQueued = false
			M.Refresh()
		end)
	end

	function M.OnItemDataLoaded()
		if hoveredPin and hoveredPin:IsVisible() then
			ShowPinTooltip(hoveredPin)
		end
	end

	function M.GetVendor(npcID)
		if type(npcID) ~= "number" or npcID <= 0 then return nil end
		if indexDirty then RebuildIndex() end
		return vendorsByID[npcID]
	end

	function M.GetVendors()
		if indexDirty then RebuildIndex() end
		return vendorsByID
	end

	function M.GetPinVendors()
		if indexDirty then RebuildIndex() end
		return pinVendorsByID
	end

	M.ShowPinTooltip = ShowPinTooltip
	M.HidePinTooltip = HidePinTooltip
	M.OnPinClick = OnPinClick

	local function WatchUnitTooltip(tooltip)
		if hookedUnitTooltips[tooltip] then return end
		hookedUnitTooltips[tooltip] = true
		if type(tooltip.HookScript) == "function" then
			tooltip:HookScript("OnTooltipCleared", function(self)
				appendedUnits[self] = nil
			end)
		end
	end

	local function ExtractNpcIDFromTooltip(tooltip, data)
		local guid = data and data.guid
		if (guid == nil or F.IsSecretValue(guid)) and tooltip and type(tooltip.GetUnit) == "function" and UnitGUID then
			local _, unit = tooltip:GetUnit()
			if unit and not F.IsSecretValue(unit) then
				local ok, value = pcall(UnitGUID, unit)
				if ok then guid = value end
			end
		end
		if type(guid) ~= "string" or F.IsSecretValue(guid) then return nil end
		local kind, npcID = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
		if (kind == "Creature" or kind == "Vehicle") and npcID then
			return tonumber(npcID)
		end
	end

	local function AppendUnitVendorRecipes(tooltip, data)
		if not M.IsVendorHoverEnabled() then return end
		if not tooltip or tooltip ~= GameTooltip then return end
		if tooltip.IsForbidden and tooltip:IsForbidden() then return end
		WatchUnitTooltip(tooltip)
		if appendedUnits[tooltip] then return end
		local npcID = ExtractNpcIDFromTooltip(tooltip, data)
		if not npcID then return end
		local vendor = M.GetVendor(npcID)
		if not (vendor and vendor.recipes and #vendor.recipes > 0) then return end

		appendedUnits[tooltip] = npcID
		local firstLine = F.USE_LOCALIZED_TOOLTIP_FONT and tooltip:NumLines() + 1
		tooltip:AddLine(" ")
		tooltip:AddLine(L["Unlearned recipes"], 1, 0.82, 0)
		local lastProf = nil
		local shown = 0
		for _, r in ipairs(vendor.recipes) do
			if shown >= MAX_UNIT_HOVER_LINES then break end
			if vendor.profCount > 1 and r.profName ~= lastProf then
				tooltip:AddLine(r.profName, 0.95, 0.82, 0.25)
				lastProf = r.profName
			end
			AddRecipeLine(tooltip, r, "", npcID)
			shown = shown + 1
		end
		if #vendor.recipes > shown then
			tooltip:AddLine(ns.Format("...and %d more", #vendor.recipes - shown), 0.7, 0.7, 0.7)
		end
		if firstLine then F.ApplyLocalizedTooltipFonts(tooltip, firstLine) end
		-- Caller owns layout and showing; never call tooltip:Show() or ClearLines() here.
	end

	local function EnsureUnitTooltipHook()
		if unitTooltipHooked then return end
		if TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit then
			unitTooltipHooked = true
			TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, AppendUnitVendorRecipes)
		end
	end

	EnsureUnitTooltipHook()

	-- Exposed for focused unit tests.
	M._GetActivePins = function() return activePins end
	M._RebuildIndex = RebuildIndex
	M._AppendUnitVendorRecipes = AppendUnitVendorRecipes
end
