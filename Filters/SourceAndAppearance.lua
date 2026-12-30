-- ForeverRecipes | Filters/SourceAndAppearance.lua
-- Recipe catalog builders, source filters, Transmog/Appearance
-- filtering, material filter (FR.MaterialFilter), and native slot/Enchanting overrides.

local ADDON, ns = ...
local L = ns.L
local FR, S, F = ns.FR, ns.state, ns.internal

function F.BuildRecipeInfo(spell, data)
	local cached = S.infoCache[spell]
	if cached then FR.Favorites.Sync(cached); return cached end
	local info = C_Spell.GetSpellInfo(spell)
	local orange = data[2][1] > 0 and data[2][1] or data[2][2]
	cached = {
		recipeID = spell,
		name = info and info.name or (ns.RecipeNames and ns.RecipeNames[spell]) or (L["Spell "] .. spell),
		icon = info and info.iconID or 134400,
		learned = false,
		favorite = false,
		canSkillUp = false,
		numSkillUps = 0,
		relativeDifficulty = Enum.TradeskillRelativeDifficulty.Trivial,
		categoryID = data[6],
		isForeverRecipes = true,
		requiredSkill = F.RequiredSkill(spell),
		-- Compatibility fields for native recipe rows; Categories uses SkillKeys.
		difficulty = 4,
		maxTrivialLevel = 1000 - orange,
		itemLevel = 0,
	}
	if info then S.infoCache[spell] = cached end
	FR.Favorites.Sync(cached)
	return cached
end

-- Spells of one profession ordered by required skill, built once.
function F.GetLineList(line)
	local list = S.lineLists[line]
	if list then return list end
	list = {}
	local ranks = {}
	for spell, data in pairs(ns.Recipes) do
		if data[1] == line then
			list[#list + 1] = spell
			ranks[spell] = F.RequiredSkill(spell) or data[2][1]
		end
	end
	table.sort(list, function(a, b)
		local oa, ob = ranks[a], ranks[b]
		if oa ~= ob then return oa < ob end
		return a < b
	end)
	S.lineLists[line] = list
	return list
end

function F.CollectNodes(provider)
	local byCategory, all = {}, {}
	local group
	for _, node in provider:EnumerateEntireRange() do
		all[#all + 1] = node
		local data = node:GetData()
		local ci = data and data.categoryInfo
		if ci and ci.categoryID ~= -1 and not byCategory[ci.categoryID] then
			byCategory[ci.categoryID] = node
			group = group or ci.group
		end
	end
	return byCategory, all, group or F.DEFAULT_GROUP
end

-- Skill needed to learn/craft: the trainer requirement when known, else the game's orange level.
function F.RecipeReachable(spell, skill)
	local data = ns.Recipes[spell]
	local meta = data and data.meta
	if meta and meta.requiredSpecialization then
		if F.IsLinkedView() or not F.SpellKnown(meta.requiredSpecialization) then return false end
	end
	if meta and meta.minCharacterLevel then
		local level = not F.IsLinkedView() and UnitLevel and UnitLevel("player")
		if not level or level < meta.minCharacterLevel then return false end
	end
	if meta and meta.levelRequired then
		local level = not F.IsLinkedView() and UnitLevel and UnitLevel("player")
		return level and level >= meta.levelRequired or false
	end
	local required = F.RequiredSkill(spell)
	return required ~= nil and skill >= required
end

F.RelativeDifficulty = function(c, page)
	local E = Enum.TradeskillRelativeDifficulty
	local info = FR.lastInfo
	local skill = info and info.skillLevel or 0
	if skill < c[2] then return E.Optimal end
	if skill < c[3] then return E.Medium end
	if skill < c[4] then return E.Easy end
	return E.Trivial
end

F.IsLinkedView = function()
	local T = C_TradeSkillUI
	return (T.IsTradeSkillLinked and T.IsTradeSkillLinked())
		or (T.IsTradeSkillGuild and T.IsTradeSkillGuild())
		or (T.IsTradeSkillGuildMember and T.IsTradeSkillGuildMember())
end

-- Recipes the viewed character knows: ourselves, or the player whose linked profession is open.
function F.BuildKnownCheck(allNodes)
	if not F.IsLinkedView() then return F.SpellKnown end
	local known = {}
	local ok, ids = pcall(C_TradeSkillUI.GetAllRecipeIDs)
	if ok and type(ids) == "table" then
		for _, id in ipairs(ids) do known[id] = true end
	end
	for _, node in ipairs(allNodes) do
		local d = node:GetData()
		local ri = d and d.recipeInfo
		if ri and not ri.isForeverRecipes then known[ri.recipeID] = true end
	end
	return function(spell) return known[spell] end
end

F.SOURCE_FILTERS = {
	{ key = "trainer", label = L["Trainer"] },
	{ key = "vendor", label = L["Vendor (Gold)"] },
	{ key = "vendorCurrency", label = L["Vendor (Currency)"] },
	{ key = "drop", label = L["Drop"] },
	{ key = "quest", label = L["Quest"] },
	{ key = "interactable", label = L["Interactable"] },
	{ key = "sourceLocked", label = L["Source locked"] },
	{ key = "unknown", label = L["Unknown"] },
}

-- Only coin-only offers count as gold. A recipe can have separate offers
-- for both filters, including through alternate teaching items.
local function AddVendorPayments(spell, item, gold, payments)
	local costs = item and ns.RecipeVendorCosts and ns.RecipeVendorCosts[item]
	local sellers = costs and ns.Sellers and ns.Sellers[item]
	if not sellers then return gold, payments end
	for _, npc in ipairs(sellers) do
		local cost = costs[npc]
		if cost and #cost > 0 and (not F.IsVendorVisible or F.IsVendorVisible(spell, npc)) then
			local coinsOnly = true
			for _, payment in ipairs(cost) do
				if payment.kind ~= "money" then coinsOnly = false end
				if payment.kind == "currency" or payment.kind == "item" then
					payments = payments or {}
					local duplicate = false
					for _, existing in ipairs(payments) do
						if existing.kind == payment.kind and existing.id == payment.id then duplicate = true; break end
					end
					if not duplicate then payments[#payments + 1] = payment end
				end
			end
			gold = gold or coinsOnly
		end
	end
	return gold, payments
end

function F.RecipeVendorPayments(spell, data)
	local teach = data and data[5]
	local gold, payments = AddVendorPayments(spell, teach, false)
	local items = ns.RecipeItems and ns.RecipeItems[spell]
	if items then
		for _, item in ipairs(items) do
			if item ~= teach then gold, payments = AddVendorPayments(spell, item, gold, payments) end
		end
	end
	return gold, payments
end

function F.DefaultSourceChecked(key)
	return key ~= "sourceLocked"
end

local function IsDefaultSourceFilter(filter)
	for _, s in ipairs(F.SOURCE_FILTERS) do
		if (filter[s.key] == true) ~= F.DefaultSourceChecked(s.key) then
			return false
		end
	end
	return true
end

function FR.SourceIsChecked(key)
	local filter = ForeverRecipesDB and ForeverRecipesDB.sourceFilter
	if filter == nil then return F.DefaultSourceChecked(key) end
	return filter[key] == true
end

function F.MigrateSourceFilterPreferences()
	ForeverRecipesDB.factionFilter = nil -- Retired faction checkboxes.
	local filter = ForeverRecipesDB.sourceFilter
	if type(filter) ~= "table" then return end
	-- Keep vendor for gold and preserve explicit Off choices on upgrade.
	if filter.vendorCurrency == nil then filter.vendorCurrency = filter.merchantFavor == true end
	filter.merchantFavor = nil
	if filter.sourceLocked == nil then
		filter.sourceLocked = false
	end
	if filter.interactable == nil then filter.interactable = filter.unknown == true end
	if IsDefaultSourceFilter(filter) then ForeverRecipesDB.sourceFilter = nil end
end

function FR.ToggleSourceFilter(key)
	ForeverRecipesDB = ForeverRecipesDB or {}
	local filter = ForeverRecipesDB.sourceFilter
	if filter == nil then
		filter = {}
		for _, s in ipairs(F.SOURCE_FILTERS) do
			local def = F.DefaultSourceChecked(s.key)
			filter[s.key] = (s.key == key) and (not def) or def
		end
		ForeverRecipesDB.sourceFilter = filter
		return
	end
	filter[key] = not filter[key]
	if IsDefaultSourceFilter(filter) then ForeverRecipesDB.sourceFilter = nil end
end

function FR.SetAllSourcesChecked(checked)
	ForeverRecipesDB = ForeverRecipesDB or {}
	if checked then
		local filter = {}
		for _, s in ipairs(F.SOURCE_FILTERS) do filter[s.key] = true end
		ForeverRecipesDB.sourceFilter = filter
	else
		ForeverRecipesDB.sourceFilter = {}
	end
end

local function HasClosedInstanceSource(spell, teach)
	if not F.IsNpcInClosedInstance then return false end
	for _, npcID in ipairs((teach and ns.Sellers and ns.Sellers[teach]) or {}) do
		if F.IsNpcInClosedInstance(npcID) then return true end
	end
	for _, tr in ipairs(F.SourceTrainers(spell) or {}) do
		if F.IsNpcInClosedInstance(tr[1]) then return true end
	end
	return false
end

local function IsSourceLocked(spell, data, sourceMeta)
	local teach = data[5]
	return (sourceMeta and (sourceMeta.lockedDropSource or sourceMeta.lockedInstance))
		or HasClosedInstanceSource(spell, teach)
end

local function MatchesSourceType(spell, data, filter, isLearned)
	if filter == nil then
		if isLearned then return true end
		local sourceMeta = ns.SourceMeta and ns.SourceMeta[spell]
		if not IsSourceLocked(spell, data, sourceMeta) then return true end
		local teach = data[5]
		local vendor, currencies = F.RecipeVendorPayments(spell, data)
		local trainer = F.SourceTrainers(spell) or (ns.AutomaticRecipes and ns.AutomaticRecipes[spell])
		local drop = (teach and (ns.Drops[teach] or (ns.OtherDrops and ns.OtherDrops[teach])))
			or (sourceMeta and sourceMeta.spellDrops and #sourceMeta.spellDrops > 0)
		local quest = (teach and ns.QuestRewards[teach]) or (ns.AutomaticQuests and ns.AutomaticQuests[spell])
		local interactable = sourceMeta and sourceMeta.interaction and not sourceMeta.lockedInstance
		local crafted = sourceMeta and sourceMeta.teachingItemCraft
		return (trainer or vendor or drop or quest or currencies or interactable or crafted) and true or false
	end
	if not next(filter) then return false end
	local teach = data[5]
	local vendor, currencies = F.RecipeVendorPayments(spell, data)
	local trainer = F.SourceTrainers(spell) or (ns.AutomaticRecipes and ns.AutomaticRecipes[spell])
	local sourceMeta = ns.SourceMeta and ns.SourceMeta[spell]
	local drop = (teach and (ns.Drops[teach] or (ns.OtherDrops and ns.OtherDrops[teach])))
		or (sourceMeta and sourceMeta.spellDrops and #sourceMeta.spellDrops > 0)
	local quest = (teach and ns.QuestRewards[teach]) or (ns.AutomaticQuests and ns.AutomaticQuests[spell])
	if filter.trainer and trainer then return true end
	if filter.vendor and vendor then return true end
	if filter.drop and drop then return true end
	if filter.quest and quest then return true end
	local interactable = sourceMeta and sourceMeta.interaction and not sourceMeta.lockedInstance
	if filter.vendorCurrency and currencies then return true end
	if filter.interactable and interactable then return true end
	local crafted = sourceMeta and sourceMeta.teachingItemCraft
	if crafted then
		return (filter.trainer or filter.vendor or filter.vendorCurrency or filter.drop or filter.quest or filter.interactable) == true
	end
	if trainer or vendor or drop or quest or currencies or interactable then return false end
	if IsSourceLocked(spell, data, sourceMeta) then
		return filter.sourceLocked == true
	end
	return filter.unknown == true
end

function FR.SeasonalFilter()
	local mode = ForeverRecipesDB and ForeverRecipesDB.seasonalFilter
	if mode == "all" or mode == "hide" then return mode end
	return "active"
end

function FR.SetSeasonalFilter(mode)
	ForeverRecipesDB = ForeverRecipesDB or {}
	if mode == "all" or mode == "hide" then
		ForeverRecipesDB.seasonalFilter = mode
	else
		ForeverRecipesDB.seasonalFilter = nil
	end
end

function FR.ReputationFilter()
	local mode = ForeverRecipesDB and ForeverRecipesDB.reputationFilter
	if mode == "hide" or mode == "met" or mode == "only" then return mode end
	return "all"
end

function FR.SetReputationFilter(mode)
	ForeverRecipesDB = ForeverRecipesDB or {}
	if mode == "hide" or mode == "met" or mode == "only" then
		ForeverRecipesDB.reputationFilter = mode
	else
		ForeverRecipesDB.reputationFilter = nil
	end
end

local function IsOpposingFactionBoP(spell, data)
	local faction = UnitFactionGroup and UnitFactionGroup("player")
	local mine = faction == "Horde" and "H" or (faction == "Alliance" and "A" or nil)
	if not mine then return false end
	local recipeFaction = F.RecipeFaction and F.RecipeFaction(spell, data)
	if not recipeFaction or recipeFaction == mine then return false end
	local teach = data[5]
	if not teach then return true end
	local binding = ns.RecipeItemBinding
	if not binding then return false end
	local items = ns.RecipeItems and ns.RecipeItems[spell] or { teach }
	for _, item in ipairs(items) do
		if binding[item] ~= "onPickup" then return false end
	end
	return true
end

function F.MatchesSourceFilter(spell, data, filter, isLearned)
	if not F.IsLinkedView() then
		local variant = data.meta and data.meta.variantFaction
		if variant then
			local mine = UnitFactionGroup("player") == "Horde" and "H" or "A"
			if variant ~= mine then return false end
		end
		if not isLearned and IsOpposingFactionBoP(spell, data) then return false end
	end
	local eventKey = FR.WorldEvents and FR.WorldEvents.GetRecipeEvent(spell)
	if eventKey then
		local seasonal = FR.SeasonalFilter()
		if seasonal == "hide" then return false end
		if seasonal == "active" and not FR.WorldEvents.IsEventActive(eventKey) then return false end
	end
	local repMode = FR.ReputationFilter()
	if repMode ~= "all" and not (repMode == "met" and F.IsLinkedView()) then
		local requiresRep, met = false, true
		if F.RecipeReputationStatus then
			requiresRep, met = F.RecipeReputationStatus(spell, data, F.IsLinkedView())
		end
		if repMode == "hide" and requiresRep then return false end
		if repMode == "met" and requiresRep and not met then return false end
		if repMode == "only" and not requiresRep then return false end
	end
	return MatchesSourceType(spell, data, filter, isLearned)
end

function F.HasSourceFilter(filter)
	return filter ~= nil
		or (ForeverRecipesDB and (ForeverRecipesDB.seasonalFilter ~= nil or ForeverRecipesDB.reputationFilter ~= nil))
end

F.APPEARANCE_FILTERS = {
	{ "collectible", L["Collectible appearances"], "appearanceCollectible" },
	{ "uncollected", L["Uncollected appearances"], "appearanceUncollected" },
	{ "collected", L["Collected appearances"], "appearanceCollected" },
}
S.appearanceCache, S.appearanceDirty = {}, {}
local appearanceRefreshQueued

function F.AppearanceAPIsAvailable()
	local api = C_TransmogCollection
	return api and type(api.GetItemInfo) == "function"
		and type(api.GetAppearanceInfoBySource) == "function"
		and type(api.AccountCanCollectSource) == "function"
end

function F.RequestedAppearanceFilter()
	return F.APPEARANCE_SORTS[F.RequestedSortMode()]
end

function F.ActiveAppearanceFilter()
	if F.AppearanceAPIsAvailable() then return F.RequestedAppearanceFilter() end
end

function F.AddAppearanceSortOptions(sort, rebuild, keepOpen)
	sort:CreateDivider()
	sort:CreateTitle(L["Appearance"])
	for _, option in ipairs(F.APPEARANCE_FILTERS) do
		local mode, label = option[3], option[2]
		local radio = sort:CreateRadio(label, function() return F.RequestedSortMode() == mode end, function()
			if not F.AppearanceAPIsAvailable() then return keepOpen end
			F.SetSortMode(F.RequestedSortMode() == mode and "categories" or mode)
			rebuild()
			return keepOpen
		end)
		if radio and radio.SetEnabled then radio:SetEnabled(not not F.AppearanceAPIsAvailable()) end
	end
end

local function ItemAppearance(itemID)
	local cached = S.appearanceCache[itemID]
	if cached then return cached end
	local result = {} -- No eligibility/ownership means pending, never uncollected.
	S.appearanceCache[itemID] = result
	local getInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
	local itemInfo = getInfo and { getInfo(itemID) } or {}
	local name, link, classID = itemInfo[1], itemInfo[2], itemInfo[12]
	if not name then
		F.RequestItemData(itemID, "appearance")
		return result
	end
	if classID and classID ~= 2 and classID ~= 4 then result.eligible = false; return result end
	local api = C_TransmogCollection
	local ok, visualID, sourceID = pcall(api.GetItemInfo, link or itemID)
	if not ok or not sourceID or sourceID <= 0 or not visualID or visualID <= 0 then return result end
	local infoOK, info = pcall(api.GetAppearanceInfoBySource, sourceID)
	if not infoOK or type(info) ~= "table" then return result end
	-- This is appearance ownership, including equivalent sources, not character usability.
	if info.sourceIsCollected == true then
		result.eligible, result.collected = true, true
		return result
	end
	local collectOK, hasItemData, canCollect = pcall(api.AccountCanCollectSource, sourceID)
	if not collectOK or hasItemData ~= true or type(canCollect) ~= "boolean" then return result end
	result.eligible = canCollect
	if canCollect and type(info.appearanceIsCollected) == "boolean" then
		result.collected = info.appearanceIsCollected
	end
	return result
end

local function MatchesAppearanceState(state, mode)
	return state.eligible == true and (mode == "collectible"
		or (mode == "collected" and state.collected == true)
		or (mode == "uncollected" and state.collected == false))
end

function F.MatchesAppearanceFilter(spell, data, mode)
	if not mode then return true end
	local itemID = data and data[4] and data[4][1]
	if not data and C_TradeSkillUI.GetRecipeItemLink then
		local ok, link = pcall(C_TradeSkillUI.GetRecipeItemLink, spell)
		if ok and type(link) == "string" then itemID = tonumber(link:match("item:(%d+)")) end
	end
	if not itemID then return false end
	return MatchesAppearanceState(ItemAppearance(itemID), mode)
end

function F.QueueAppearanceRefresh()
	if not F.ActiveAppearanceFilter() or appearanceRefreshQueued then return end
	appearanceRefreshQueued = true
	C_Timer.After(0.2, function()
		appearanceRefreshQueued = false
		local dirty = S.appearanceDirty
		S.appearanceDirty = {}
		local mode = F.ActiveAppearanceFilter()
		if not mode then return end
		-- Repeated item notifications and unrelated unlocks must not disturb hovered rows.
		local changed = false
		for itemID, previous in pairs(dirty) do
			if MatchesAppearanceState(previous, mode) ~= MatchesAppearanceState(ItemAppearance(itemID), mode) then changed = true end
		end
		if changed and FR.Rebuild then FR.Rebuild() end
	end)
end

function F.MatchesSortEligibility(mode, metric)
	if mode == "categories" then return true end
	if mode == "chance" then
		return FR.SortChance(mode, metric) ~= 0 or not F.OnlyShowSkillUpRecipes()
	end
	if not metric then return false end
	if F.IsProfitSortMode(mode) then
		return metric[mode] ~= nil
	end
	if metric.sortChance == 0 then return false end
	if not FR.BlockedSkillEstimate(metric) and
		(metric.chance == nil or math.floor(metric.chance * 100 + 0.5) <= 0) then return false end
	return FR.SortMetricValue(mode, metric) ~= nil
end

function F.UpdateSortEmptyState(page)
	local label = page.RecipeList and page.RecipeList.NoResultsText
	if not label then return end
	-- Reuse Blizzard's localized text, font and placement for every sort.
	-- Init already updates native visibility; enforce our filtered flat-list result.
	if page.frEmptySortMode then label:Show() end
end

FR.MaterialFilter = {}

function FR.MaterialFilter.Relaxed()
	return not F.IsLinkedView() and ForeverRecipesDB and ForeverRecipesDB.ignoreVendorReagents == true
end

function FR.MaterialFilter.Sync()
	-- ScrollList reads C_TradeSkillUI.GetOnlyShowMakeableRecipes() natively and
	-- supplements learned recipes when Relaxed() is active, so no API override is needed.
end

function FR.MaterialFilter.QueueRefresh()
	local self = FR.MaterialFilter
	if self.refreshQueued then return end
	self.refreshQueued = true
	C_Timer.After(0, function()
		self.refreshQueued = nil
		if FR.Rebuild then FR.Rebuild() end
	end)
end

function FR.MaterialFilter.Install()
	-- No-op: Ignore vendor reagents is rendered directly below Have Materials in
	-- FR.GamepadFilterMenu without hooking Blizzard's Menu.lua or C_TradeSkillUI.
end

function FR.MaterialFilter.Predicate()
	local counts, vendors = {}, {}
	local ignore = FR.MaterialFilter.Relaxed()
	local side = ignore and (UnitFactionGroup("player") == "Horde" and "H" or "A")
	local group = side == "H" and 4 or 2
	local function IsVendorReagent(itemID)
		if vendors[itemID] ~= nil then return vendors[itemID] end
		local eligible = false
		for _, seller in ipairs(ns.VendorSellers and ns.VendorSellers[itemID] or {}) do
			local npc = ns.Npcs and ns.Npcs[seller.npc]
			local eventAvailable = not (FR.WorldEvents and not FR.WorldEvents.IsNpcAvailable(seller.npc))
			local enemy = seller.enemyGroup or 0
			local enemyMatches = enemy > 0 and math.floor(enemy / group) % 2 == 1
			-- Generated positive prices identify confirmed unlimited-stock offers.
			if eventAvailable and npc and type(seller.price) == "number" and seller.price > 0
				and (not seller.faction or seller.faction == side)
				and (not npc[2] or npc[2] == side)
				and (not seller.factionGroup or seller.factionGroup == 0 or seller.factionGroup == group)
				and not enemyMatches then eligible = true; break end
		end
		vendors[itemID] = eligible
		return eligible
	end
	return function(data)
		if not data or type(data[3]) ~= "table" or #data[3] % 2 ~= 0 then return false end
		local getCount = C_Item and C_Item.GetItemCount or GetItemCount
		for i = 1, #data[3], 2 do
			local itemID, quantity = data[3][i], data[3][i + 1]
			if type(itemID) ~= "number" or type(quantity) ~= "number" or quantity <= 0 then return false end
			if counts[itemID] == nil then counts[itemID] = getCount and getCount(itemID, false) or 0 end
			if counts[itemID] < quantity and not (ignore and IsVendorReagent(itemID)) then return false end
		end
		return true
	end
end

local sessionFilters = {
	onlySkillUp = false,
	onlyMakeable = false,
	excludedSlots = {},
	slotsLine = nil,
}

local function SyncSessionSlotsLine()
	if sessionFilters.slotsLine ~= S.currentLine then
		sessionFilters.slotsLine = S.currentLine
		for k in pairs(sessionFilters.excludedSlots) do sessionFilters.excludedSlots[k] = nil end
	end
end

function F.OnlyShowSkillUpRecipes()
	local api = C_TradeSkillUI
	local native = api and api.GetOnlyShowSkillUpRecipes and api.GetOnlyShowSkillUpRecipes() == true or false
	if F.IsLinkedView() then return native end
	return sessionFilters.onlySkillUp or native
end

function F.SetOnlyShowSkillUpRecipes(enabled)
	local want = enabled == true
	sessionFilters.onlySkillUp = want
	local api = C_TradeSkillUI
	if not want and api and api.GetOnlyShowSkillUpRecipes and api.GetOnlyShowSkillUpRecipes() == true
		and api.SetOnlyShowSkillUpRecipes then
		pcall(api.SetOnlyShowSkillUpRecipes, false)
	end
end

function F.OnlyShowMakeableRecipes()
	local api = C_TradeSkillUI
	local native = api and api.GetOnlyShowMakeableRecipes and api.GetOnlyShowMakeableRecipes() == true or false
	if F.IsLinkedView() then return native end
	return sessionFilters.onlyMakeable or native
end

function F.SetOnlyShowMakeableRecipes(enabled)
	local want = enabled == true
	sessionFilters.onlyMakeable = want
	local api = C_TradeSkillUI
	if not want and api and api.GetOnlyShowMakeableRecipes and api.GetOnlyShowMakeableRecipes() == true
		and api.SetOnlyShowMakeableRecipes then
		pcall(api.SetOnlyShowMakeableRecipes, false)
	end
end

function F.IsInventorySlotFiltered(slotIdx)
	local api = C_TradeSkillUI
	local native = api and api.IsInventorySlotFiltered and api.IsInventorySlotFiltered(slotIdx) == true or false
	if F.IsLinkedView() then return native end
	SyncSessionSlotsLine()
	local name = api and api.GetFilterableInventorySlotName and api.GetFilterableInventorySlotName(slotIdx)
	return (name and sessionFilters.excludedSlots[name] == true) or native
end

function F.SetInventorySlotFilter(slotIdx, allowed)
	local api = C_TradeSkillUI
	SyncSessionSlotsLine()
	local name = api and api.GetFilterableInventorySlotName and api.GetFilterableInventorySlotName(slotIdx)
	if name then
		sessionFilters.excludedSlots[name] = (not allowed) and true or nil
	end
	if allowed and api and api.IsInventorySlotFiltered and api.IsInventorySlotFiltered(slotIdx) == true
		and api.SetInventorySlotFilter then
		pcall(api.SetInventorySlotFilter, slotIdx, true)
	end
end

function F.ClearInventorySlotFilter()
	SyncSessionSlotsLine()
	for k in pairs(sessionFilters.excludedSlots) do sessionFilters.excludedSlots[k] = nil end
	local api = C_TradeSkillUI
	if api and api.AreAnyInventorySlotsFiltered and api.AreAnyInventorySlotsFiltered() == true then
		if api.ClearInventorySlotFilter then
			pcall(api.ClearInventorySlotFilter)
		elseif api.SetInventorySlotFilter and api.GetAllFilterableInventorySlotsCount then
			for i = 1, api.GetAllFilterableInventorySlotsCount() do
				pcall(api.SetInventorySlotFilter, i, true)
			end
		end
	end
end

function F.AreAnyInventorySlotsFiltered()
	local api = C_TradeSkillUI
	local native = api and api.AreAnyInventorySlotsFiltered and api.AreAnyInventorySlotsFiltered() == true or false
	if F.IsLinkedView() then return native end
	SyncSessionSlotsLine()
	return next(sessionFilters.excludedSlots) ~= nil or native
end

function F.HasSessionNativeFilters()
	if F.IsLinkedView() then return false end
	SyncSessionSlotsLine()
	return sessionFilters.onlySkillUp or sessionFilters.onlyMakeable or next(sessionFilters.excludedSlots) ~= nil
end

function F.ClearSessionNativeFilters()
	sessionFilters.onlySkillUp = false
	sessionFilters.onlyMakeable = false
	for k in pairs(sessionFilters.excludedSlots) do sessionFilters.excludedSlots[k] = nil end
end

function F.NativeRecipeFilter()
	local api = C_TradeSkillUI
	local makeable = F.OnlyShowMakeableRecipes()
	local skillUp = F.OnlyShowSkillUpRecipes()
	local materials = FR.MaterialFilter.Predicate()
	local slotMatches
	if F.AreAnyInventorySlotsFiltered()
		and api and api.GetAllFilterableInventorySlotsCount and api.GetFilterableInventorySlotName then
		-- Resolve the current menu once; matching recipes then uses inventory-type keys.
		local slots = {}
		for index = 1, api.GetAllFilterableInventorySlotsCount() do
			local name = api.GetFilterableInventorySlotName(index)
			local allowed = not F.IsInventorySlotFiltered(index)
			if name then
				slots[name] = allowed
			end
		end
		-- Ordered client-global aliases: a present unchecked entry is authoritative.
		-- Dedicated Shield must precede its ambiguous Off Hand tooltip label.
		local aliases = {
			INVTYPE_HEAD = { "INVTYPE_HEAD", "HEADSLOT" }, INVTYPE_NECK = { "INVTYPE_NECK", "NECKSLOT" },
			INVTYPE_SHOULDER = { "INVTYPE_SHOULDER", "SHOULDERSLOT" }, INVTYPE_BODY = { "INVTYPE_BODY", "SHIRTSLOT" },
			INVTYPE_CHEST = { "INVTYPE_CHEST", "CHESTSLOT" }, INVTYPE_ROBE = { "INVTYPE_ROBE", "INVTYPE_CHEST", "CHESTSLOT" },
			INVTYPE_WAIST = { "INVTYPE_WAIST", "WAISTSLOT" }, INVTYPE_LEGS = { "INVTYPE_LEGS", "LEGSSLOT" },
			INVTYPE_FEET = { "INVTYPE_FEET", "FEETSLOT" }, INVTYPE_WRIST = { "INVTYPE_WRIST", "WRISTSLOT" },
			INVTYPE_HAND = { "INVTYPE_HAND", "HANDSSLOT" }, INVTYPE_FINGER = { "INVTYPE_FINGER", "FINGER0SLOT" },
			INVTYPE_TRINKET = { "INVTYPE_TRINKET", "TRINKET0SLOT" }, INVTYPE_CLOAK = { "INVTYPE_CLOAK", "BACKSLOT" },
			INVTYPE_TABARD = { "INVTYPE_TABARD", "TABARDSLOT" }, INVTYPE_BAG = { "INVTYPE_BAG" },
			INVTYPE_WEAPON = { "INVTYPE_WEAPON", "MAINHANDSLOT" }, INVTYPE_2HWEAPON = { "INVTYPE_2HWEAPON", "MAINHANDSLOT" },
			INVTYPE_WEAPONMAINHAND = { "INVTYPE_WEAPONMAINHAND", "MAINHANDSLOT" },
			INVTYPE_SHIELD = { "SHIELDSLOT", "INVTYPE_SHIELD", "SECONDARYHANDSLOT" },
			INVTYPE_WEAPONOFFHAND = { "INVTYPE_WEAPONOFFHAND", "SECONDARYHANDSLOT" },
			INVTYPE_HOLDABLE = { "INVTYPE_HOLDABLE", "SECONDARYHANDSLOT" },
			INVTYPE_RANGED = { "INVTYPE_RANGED", "RANGEDSLOT" }, INVTYPE_RANGEDRIGHT = { "INVTYPE_RANGEDRIGHT", "RANGEDSLOT" },
			INVTYPE_THROWN = { "INVTYPE_THROWN", "RANGEDSLOT" }, INVTYPE_AMMO = { "AMMOSLOT", "INVTYPE_AMMO", "NONEQUIPSLOT" },
			INVTYPE_QUIVER = { "INVTYPE_QUIVER" }, INVTYPE_RELIC = { "INVTYPE_RELIC", "RANGEDSLOT", "INVTYPE_RANGED" },
			INVTYPE_NON_EQUIP = { "NONEQUIPSLOT" }, INVTYPE_NON_EQUIP_IGNORE = { "NONEQUIPSLOT" },
			[""] = { "NONEQUIPSLOT" },
			ENCHANT_MAINHAND = { "MAINHANDSLOT", "INVTYPE_WEAPONMAINHAND" },
			ENCHANT_OFFHAND = { "SECONDARYHANDSLOT", "INVTYPE_HOLDABLE" },
			ENCHANT_SHIELD = { "SHIELDSLOT" },
			ENCHANT_WEAPON = { "ENCHSLOT_WEAPON" }, ENCHANT_2HWEAPON = { "ENCHSLOT_2HWEAPON" },
		}
		slotMatches = {}
		for equipLoc, keys in pairs(aliases) do
			-- No recognized menu entry means unknown, not excluded. Only an
			-- explicitly mapped unchecked entry may hide recipes of this type.
			for _, key in ipairs(keys) do
				local allowed = slots[_G[key]]
				if allowed ~= nil then slotMatches[equipLoc] = allowed; break end
			end
		end
	end
	-- Deliberate Enchanting UI groups, independent of an enchant's eligible items.
	-- Native category IDs avoid name matching in translated clients. See AGENTS.md.
	local enchantGroups = {
		[2511] = "ENCHANT_MAINHAND", [2513] = "ENCHANT_OFFHAND", [2504] = "ENCHANT_OFFHAND",
		[2503] = "ENCHANT_SHIELD", [2502] = "ENCHANT_WEAPON", [2501] = "ENCHANT_2HWEAPON",
	}
	local function MatchesEnchantGroup(data)
		local key = data and data[1] == 333 and enchantGroups[data[6]]
		if slotMatches and key then return slotMatches[key] ~= false, key end
	end
	local outputMatches = {}
	local function MatchesSlot(data)
		local enchantMatch = MatchesEnchantGroup(data)
		if enchantMatch == false then return false end
		if slotMatches and enchantMatch == nil then
			local itemID = data[4] and data[4][1]
			if itemID then
				if outputMatches[itemID] == nil then
					local getInfo = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
					local equipLoc
					if getInfo then local _, _, _, location = getInfo(itemID); equipLoc = location end
					if equipLoc == nil then
						getInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
						if getInfo then local _, _, _, _, _, _, _, _, location = getInfo(itemID); equipLoc = location end
					end
					if equipLoc == nil then
						-- Keep unknown outputs visible until item-data events supply their slot.
						F.RequestItemData(itemID, "slots")
					end
					outputMatches[itemID] = slotMatches[equipLoc] ~= false
				end
				if not outputMatches[itemID] then return false end
			elseif data.meta and data.meta.targetInventoryTypes then
				local matches = false
				for _, equipLoc in ipairs(data.meta.targetInventoryTypes) do
					if slotMatches[equipLoc] ~= false then matches = true; break end
				end
				if not matches then return false end
			end
		end
		return true
	end
	return function(data)
		if not MatchesSlot(data) then return false end
		if skillUp then
			local meta = data.meta
			if (meta and (not meta.thresholdsKnown or not meta.requirementKnown))
				or F.RelativeDifficulty(data[2]) == Enum.TradeskillRelativeDifficulty.Trivial then return false end
		end
		if makeable and not materials(data) then return false end
		return true
	end, slotMatches, MatchesEnchantGroup, materials, MatchesSlot
end

function F.RefreshNativeRecipeFilters()
	local matches = F.NativeRecipeFilter()
	for spell, previous in pairs(S.nativeMissingMatches) do
		if matches(ns.Recipes[spell]) ~= previous then
			if FR.Rebuild then FR.Rebuild() end
			return true
		end
	end
	return false
end

