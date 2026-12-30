-- ForeverRecipes | Core/Events.lua
-- Central event listener (combat end, bags, favorites, transmog, merchant, item data,
-- skill/level/faction/traits, AH addons) and /fr slash commands.

local ADDON, ns = ...
local L = ns.L
local FR, S, F = ns.FR, ns.state, ns.internal

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("TRADE_SKILL_SHOW")
pcall(f.RegisterEvent, f, "TRADE_SKILL_DATA_SOURCE_CHANGING")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("AUCTION_HOUSE_CLOSED")
f:RegisterEvent("GET_ITEM_INFO_RECEIVED")
f:RegisterEvent("ITEM_DATA_LOAD_RESULT")
f:RegisterEvent("SKILL_LINES_CHANGED")
f:RegisterEvent("PLAYER_LEVEL_UP")
f:RegisterEvent("UPDATE_FACTION")
f:RegisterEvent("TRAIT_CONFIG_UPDATED")
f:RegisterEvent("MERCHANT_SHOW")
f:RegisterEvent("MERCHANT_UPDATE")
f:RegisterEvent("BAG_UPDATE_DELAYED")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
pcall(f.RegisterEvent, f, "PLAYERBANKSLOTS_CHANGED")
pcall(f.RegisterEvent, f, "TRADE_SKILL_FAVORITES_CHANGED")
pcall(f.RegisterEvent, f, "TRACKED_RECIPE_UPDATE")
pcall(f.RegisterEvent, f, "NEW_RECIPE_LEARNED")
pcall(f.RegisterEvent, f, "SPELLS_CHANGED")
pcall(f.RegisterEvent, f, "QUEST_TURNED_IN")
pcall(f.RegisterEvent, f, "ZONE_CHANGED_NEW_AREA")
pcall(f.RegisterEvent, f, "MINIMAP_UPDATE_ZOOM")
local appearanceEvents = {
	TRANSMOG_COLLECTION_UPDATED = true,
	TRANSMOG_COLLECTION_SOURCE_ADDED = true,
	TRANSMOG_COLLECTION_SOURCE_REMOVED = true,
	TRANSMOG_COLLECTION_ITEM_UPDATE = true,
}
for event in pairs(appearanceEvents) do pcall(f.RegisterEvent, f, event) end
local refreshQueued
local professionProgressChanged
local nativeFilterRefreshQueued
local merchantCaptureQueued

local itemRefreshQueued, pendingItemRefresh
local function RefreshSortedRecipeMetrics(affected)
	local mode = F.ActiveSortMode()
	if mode == "categories" then
		if affected then
			for spell in pairs(affected) do S.sortMetrics[spell] = nil end
		else S.sortMetrics = {} end
		return
	end
	local info = FR.lastInfo
	if not info or not S.currentLine then return end
	local refreshed, changed = affected and S.sortMetrics or {}, false
	local linked, cap = F.IsLinkedView(), info.maxSkillLevel or info.skillMax or info.skillCap
	local needAH, needDE, needVendor = F.SortRecoveryRoutes(mode)
	local function Refresh(spell, data)
		local previous = S.sortMetrics[spell]
		local metric = ns.Crafting.Metrics(spell, data, info.skillLevel or 0, F.RequiredSkill(spell),
			cap, linked, needAH, needDE, needVendor)
		refreshed[spell] = metric
		local chance, oldChance = F.SortChanceKey(mode, metric), F.SortChanceKey(mode, previous)
		if not previous or chance ~= oldChance or metric.chanceState ~= previous.chanceState
			or F.MatchesSortEligibility(mode, metric) ~= F.MatchesSortEligibility(mode, previous)
			or (mode == "chance" and (metric.costComplete ~= previous.costComplete or metric.cost ~= previous.cost))
			or (mode ~= "chance" and FR.SortMetricValue(mode, metric) ~= FR.SortMetricValue(mode, previous)) then
			changed = true
		end
	end
	if affected then
		-- The sort cache includes filtered candidates whose metrics may have
		-- excluded them from the rows. Reevaluate those as well.
		for spell in pairs(affected) do
			local data = ns.Recipes[spell]
			if S.sortMetrics[spell] and data and data[1] == S.currentLine then Refresh(spell, data) end
		end
	else
		for _, spell in ipairs(F.GetLineList(S.currentLine)) do Refresh(spell, ns.Recipes[spell]) end
	end
	-- Item tooltips can repeatedly notify us about already-loaded data. Keep row
	-- frames (and their hovered tooltip) intact unless sort keys or membership change.
	S.sortMetrics = refreshed
	if changed and FR.Rebuild then
		FR.Rebuild()
		return true
	end
	return false
end

local priceRefreshGeneration = 0
local function RefreshCraftDetails()
	priceRefreshGeneration = priceRefreshGeneration + 1
	ns.Crafting.InvalidateMetrics()
	local updateProgress = professionProgressChanged
	professionProgressChanged = nil
	if not (FR.page and FR.page:IsVisible()) then return end
	if updateProgress and FR.lastInfo and not F.IsLinkedView()
		and Professions and type(Professions.GetProfessionInfo) == "function" then
		local current = Professions.GetProfessionInfo()
		if current and F.GuessLine(current) == S.currentLine then
			FR.lastInfo = current
			FR.GamepadFilterMenu:RefreshSortAvailability()
		end
	end
	local rebuilt = F.RefreshNativeRecipeFilters()
	if RefreshSortedRecipeMetrics() then rebuilt = true end
	if not rebuilt and updateProgress and F.OnlyShowSkillUpRecipes and F.OnlyShowSkillUpRecipes()
		and FR.ScrollList and FR.ScrollList.Refresh then
		FR.ScrollList.Refresh(FR.page, true)
		rebuilt = true
	end
	if S.currentSpell then
		if S.panel and S.panel:IsShown() then F.RenderPanel(FR.page, S.currentSpell) end
		F.UpdateSlider(FR.page, S.currentSpell)
	end
	if FR.GatheringPanel and updateProgress then FR.GatheringPanel.Refresh(FR.page) end
	if not rebuilt then F.RefreshEstimateRows() end
end
function F.QueueAuctionPriceRefresh()
	ns.Crafting.InvalidateMetrics()
	priceRefreshGeneration = priceRefreshGeneration + 1
	local gen = priceRefreshGeneration
	-- Trailing debounce: while browsing/searching on the AH, Auctionator emits
	-- PricesProcessed on every result page; wait for bursts to settle before
	-- recomputing metrics across the open Professions list.
	local ahOpen = (_G.AuctionHouseFrame and _G.AuctionHouseFrame.IsShown and _G.AuctionHouseFrame:IsShown())
		or (_G.AuctionFrame and _G.AuctionFrame.IsShown and _G.AuctionFrame:IsShown())
	local delay = ahOpen and 0.5 or 0.2
	if C_Timer and C_Timer.After then
		C_Timer.After(delay, function()
			if gen ~= priceRefreshGeneration then return end
			RefreshCraftDetails()
		end)
	else
		RefreshCraftDetails()
	end
end
if ns.AuctionScan then ns.AuctionScan.OnPricesChanged = F.QueueAuctionPriceRefresh end

local function CanRefreshItemDetails(page)
	return not (page and page:IsVisible() and InputUtil and InputUtil.IsGamepadUIEnabled
		and InputUtil.IsGamepadUIEnabled() and InCombatLockdown and InCombatLockdown())
end

local function QueueItemRefresh()
	if itemRefreshQueued or not pendingItemRefresh or not CanRefreshItemDetails(pendingItemRefresh.page) then return end
	itemRefreshQueued = true
	C_Timer.After(0.75, function()
		itemRefreshQueued = false
		local pending = pendingItemRefresh
		local page = pending.page
		if not CanRefreshItemDetails(page) then return end
		pendingItemRefresh = nil
		local affected = pending.metrics and ns.Crafting.InvalidateItemMetrics(pending.metrics)
		local refreshView = page and page == FR.page and page:IsVisible() and pending.line == S.currentLine
		if pending.ranges then FR.RecipeFilters.RefreshItemData(pending.ranges, refreshView) end
		if not refreshView then return end
		local rebuilt = false
		if pending.slots then
			rebuilt = F.RefreshNativeRecipeFilters()
			if not rebuilt and F.AreAnyInventorySlotsFiltered and F.AreAnyInventorySlotsFiltered()
				and FR.ScrollList and FR.ScrollList.Refresh then
				FR.ScrollList.Refresh(page, true)
				rebuilt = true
			end
		end
		if pending.metrics and RefreshSortedRecipeMetrics(affected) then rebuilt = true end
		if not rebuilt and (pending.metrics or pending.rowIcons) then F.RefreshEstimateRows() end
		if pending.search then FR.ScrollList.QueueSearchRefresh(page) end
		if (pending.details or pending.gathering) and FR.GatheringPanel then FR.GatheringPanel.Refresh(page) end
		if S.currentSpell and (pending.details or pending.metrics) then
			if S.panel and S.panel:IsShown() then F.RenderPanel(page, S.currentSpell) end
			F.UpdateSlider(page, S.currentSpell)
		end
	end)
end

f:SetScript("OnEvent", function(_, event, name, success)
	if event == "TRADE_SKILL_DATA_SOURCE_CHANGING" then
		if FR.page and FR.ScrollList and FR.ScrollList.PrepareNativeBox then
			FR.ScrollList.PrepareNativeBox(FR.page)
		end
		return
	end
	if event == "PLAYER_REGEN_ENABLED" then
		FR.FlushProfessionInit()
		FR.FlushDiagnosticRows()
		FR.FlushDiagnosticDetails()
		FR.ScrollList.Flush()
		if FR.GatheringPanel then FR.GatheringPanel.Flush() end
		if FR.navigation then
			if FR.navigation.UpdateBack then FR.navigation:UpdateBack() end
			if FR.navigation.SyncSecureTargets then FR.navigation:SyncSecureTargets() end
		end
		FR.GamepadFilterMenu:RefreshSortAvailability()
		if FR.WindowExpand then FR.WindowExpand.Flush() end
		if FR.WorldMapPins then FR.WorldMapPins.FlushToggleRefresh() end
		if S.pendingSmartNavRefresh and F.RefreshProfessionsSmartNav and F.RefreshProfessionsSmartNav(false) then
			if F.WireGamepadDetailNav and FR.page and FR.page:IsVisible() then F.WireGamepadDetailNav(FR.page) end
			if FR.ScrollList and FR.ScrollList.SyncGamepadScrollBar then FR.ScrollList.SyncGamepadScrollBar() end
		end
		QueueItemRefresh()
		return
	end
	if event == "PLAYERBANKSLOTS_CHANGED" then event = "BAG_UPDATE_DELAYED" end
	if event == "TRADE_SKILL_FAVORITES_CHANGED" then
		FR.Favorites.QueueRefresh()
		return
	end
	if event == "TRACKED_RECIPE_UPDATE" then
		if FR.Favorites and FR.Favorites.RefreshTrackState then FR.Favorites.RefreshTrackState() end
		return
	end
	if event == "NEW_RECIPE_LEARNED" or event == "SPELLS_CHANGED" then
		if FR.WorldMapPins then FR.WorldMapPins.Invalidate() end
		if event == "SPELLS_CHANGED" and ForeverRecipesDB and ForeverRecipesDB.onlyMySpecialization == true
			and FR.page and FR.page:IsVisible() and not F.IsLinkedView() and FR.ScrollList.SpecializationFilterChanged() then
			FR.RecipeFilters.QueueRefresh()
		end
		return
	end
	if event == "QUEST_TURNED_IN" then
		if F.IsFailSafeQuest and F.IsFailSafeQuest(arg1) and FR.WorldMapPins then FR.WorldMapPins.Invalidate() end
		return
	end
	if event == "ZONE_CHANGED_NEW_AREA" or event == "MINIMAP_UPDATE_ZOOM" then
		if FR.MinimapPins then FR.MinimapPins.Refresh(true) end
		return
	end
	if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" or event == "TRADE_SKILL_SHOW" then
		if F.QueueLiveSchematicsSync then F.QueueLiveSchematicsSync()
		elseif F.SyncLiveSchematics then F.SyncLiveSchematics() end
	end
	if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
		if FR.WorldMapButton then FR.WorldMapButton.Hook() end
		if FR.WorldMapPins then
			FR.WorldMapPins.Hook()
			FR.WorldMapPins.Invalidate()
		end
		if FR.MinimapPins then
			FR.MinimapPins.Hook()
			FR.MinimapPins.Refresh(true)
		end
	end
	if event == "BAG_UPDATE_DELAYED" then
		if not nativeFilterRefreshQueued and FR.page and FR.page:IsVisible() then
			nativeFilterRefreshQueued = true
			C_Timer.After(0, function()
				nativeFilterRefreshQueued = false
				if FR.page and FR.page:IsVisible() then
					local rebuilt = F.RefreshNativeRecipeFilters()
					if not rebuilt and F.OnlyShowMakeableRecipes and F.OnlyShowMakeableRecipes()
						and FR.ScrollList and FR.ScrollList.Refresh then
						FR.ScrollList.Refresh(FR.page, true)
					elseif not rebuilt and FR.ScrollList and FR.ScrollList.RefreshCounts then
						FR.ScrollList.RefreshCounts()
					end
					if S.panel and S.panel:IsShown() and S.currentSpell and ns.Recipes[S.currentSpell] then
						F.RenderPanel(FR.page, S.currentSpell)
					end
				end
			end)
		end
		return
	end
	if appearanceEvents[event] then
		if F.ActiveAppearanceFilter() then
			for itemID, state in pairs(S.appearanceCache) do S.appearanceDirty[itemID] = S.appearanceDirty[itemID] or state end
		end
		S.appearanceCache = {}
		F.QueueAppearanceRefresh()
		return
	end
	if event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then
		if not merchantCaptureQueued then
			merchantCaptureQueued = true
			C_Timer.After(0.2, function()
				merchantCaptureQueued = false
				if MerchantFrame and not MerchantFrame:IsShown() then return end
				if ns.Crafting.CaptureMerchant() > 0 then RefreshCraftDetails() end
			end)
		end
		return
	end
	-- TSM exposes price reads but no public price-update subscription. Retry
	-- after loading and at normal UI boundaries without polling its internals.
	if ns.Crafting and ns.Crafting.HasTSM() and
		(event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" or event == "TRADE_SKILL_SHOW" or event == "AUCTION_HOUSE_CLOSED" or
		(event == "ADDON_LOADED" and (name == "TradeSkillMaster" or name == "TradeSkillMaster_AppHelper"))) then
		F.QueueAuctionPriceRefresh()
	end
	if event == "ADDON_LOADED" and (name == "Auctionator" or name == "AuctionMaster" or name == "TradeSkillMaster" or name == "TradeSkillMaster_AppHelper" or name == ADDON) then
		F.HookAuctionatorPrices()
		F.HookAuctionMasterPrices()
		F.HookAuctionatorCraftingInfo()
		F.HookAuctionMasterCraftingInfo()
		if name ~= ADDON then F.QueueAuctionPriceRefresh() end
	end

	if event == "GET_ITEM_INFO_RECEIVED" or event == "ITEM_DATA_LOAD_RESULT" then
		local itemID = tonumber(name)
		if not itemID then return end
		local pending
		if success == false then
			local failed = F.MarkItemDataFailed(itemID)
			if not failed then return end
			pending = { gathering = failed.gathering }
		else
			pending = F.TakePendingItemData(itemID)
			local state = S.appearanceCache[itemID]
			if state and (state.eligible == nil or (state.eligible and state.collected == nil)) then
				if F.ActiveAppearanceFilter() then S.appearanceDirty[itemID] = S.appearanceDirty[itemID] or state end
				S.appearanceCache[itemID] = nil
				F.QueueAppearanceRefresh()
			end
			if pending and pending.map and FR.WorldMapPins then FR.WorldMapPins.OnItemDataLoaded() end
		end
		local search = FR.ScrollList.SearchItemLoaded(itemID)
		if not (search or pending and (pending.details or pending.gathering or pending.metrics or pending.ranges or pending.slots or pending.rowIcons)) then return end
		local page = FR.page
		if not (page and page:IsVisible()) then page = nil end
		if not page and not (pending and (pending.metrics or pending.ranges)) then return end
		if not pendingItemRefresh or pendingItemRefresh.page ~= page or pendingItemRefresh.line ~= S.currentLine then
			local previous = pendingItemRefresh
			pendingItemRefresh = { page = page, line = S.currentLine,
				metrics = previous and previous.metrics, ranges = previous and previous.ranges }
		end
		if pending then
			if pending.metrics then
				pendingItemRefresh.metrics = pendingItemRefresh.metrics or {}
				pendingItemRefresh.metrics[itemID] = true
			end
			pendingItemRefresh.details = pendingItemRefresh.details or pending.details
			pendingItemRefresh.gathering = pendingItemRefresh.gathering or pending.gathering
			if pending.ranges then
				pendingItemRefresh.ranges = pendingItemRefresh.ranges or {}
				pendingItemRefresh.ranges[itemID] = true
			end
			pendingItemRefresh.rowIcons = pendingItemRefresh.rowIcons or pending.rowIcons
			pendingItemRefresh.slots = pendingItemRefresh.slots or pending.slots
		end
		pendingItemRefresh.search = pendingItemRefresh.search or search
		QueueItemRefresh()
		return
	end
	if event == "PLAYER_LEVEL_UP" or event == "SKILL_LINES_CHANGED" or event == "UPDATE_FACTION" or event == "TRAIT_CONFIG_UPDATED" then
		ns.Crafting.InvalidateMetrics()
		if FR.WorldMapPins then FR.WorldMapPins.Invalidate() end
		if event == "SKILL_LINES_CHANGED" and FR.page and FR.page:IsVisible() then professionProgressChanged = true end
		if event == "PLAYER_LEVEL_UP" or event == "SKILL_LINES_CHANGED" then FR.RecipeFilters.QueueProgressRefresh() end
		if event == "UPDATE_FACTION" and FR.ReputationFilter and FR.ReputationFilter() == "met"
			and FR.page and FR.page:IsVisible() and not F.IsLinkedView() then
			FR.RecipeFilters.QueueRefresh()
		end
		if event == "TRAIT_CONFIG_UPDATED" then ns.Crafting.InvalidateTalentBonuses() end
		if FR.page and FR.page:IsVisible() and not refreshQueued then
			refreshQueued = true
			C_Timer.After(0, function()
				refreshQueued = false
				RefreshCraftDetails()
			end)
		end
		return
	end
	if event == "ADDON_LOADED" and name == "Blizzard_WorldMap" then
		if FR.WorldMapPins then FR.WorldMapPins.Hook() end
		if FR.WorldMapButton then FR.WorldMapButton.Hook() end
		return
	end
	if event == "ADDON_LOADED" and name ~= "Blizzard_Professions" and name ~= ADDON then return end
	if event == "ADDON_LOADED" and name == ADDON and type(ForeverRecipesDB) == "table" then
		ForeverRecipesDB.locale = nil
		F.MigrateSourceFilterPreferences()
	end
	if FR.WorldMapPins then FR.WorldMapPins.Hook() end
	if FR.MinimapPins then FR.MinimapPins.Hook() end
	F.HookPage()
end)

SLASH_FOREVERRECIPES1 = "/fr"
SlashCmdList.FOREVERRECIPES = function(msg)
	msg = type(msg) == "string" and msg:match("^%s*(.-)%s*$") or ""
	if msg == "taint" or msg:match("^taint%s+") then
		if FR.TaintWatch then FR.TaintWatch.Command(msg:sub(6)) end
		return
	end
	if msg == "debug" or msg == "debug timing" then
		ForeverRecipesDB = ForeverRecipesDB or {}
		ForeverRecipesDB.debug = not ForeverRecipesDB.debug
		F.Print("debug timing", ForeverRecipesDB.debug and "on" or "off")
		return
	end
	if msg == "event" or msg:match("^event%s+") then
		if not FR.WorldEvents then return end
		local key, action = msg:match("^event%s+(%S+)%s+(%S+)$")
		if key and action then
			local state
			if action == "on" then state = true
			elseif action == "off" then state = false
			elseif action == "auto" then state = nil
			else
				return F.Print(ns.Format("Usage: %s", "/fr event [winterVeil|lunarFestival|darkmoonFaire] [on|off|auto]"))
			end
			if not FR.WorldEvents.SetOverride(key, state) then
				return F.Print(ns.Format("Unknown event: %s", key),
					ns.Format("Use one of these event keys: %s", "winterVeil, lunarFestival, darkmoonFaire"))
			end
			F.Print("Event", FR.WorldEvents.GetEventName(key), "set to", action, "(active:", FR.WorldEvents.IsEventActive(key) and "yes)" or "no)")
			return
		end
		local overrides = ForeverRecipesDB and ForeverRecipesDB.eventOverrides
		for _, ek in ipairs(FR.WorldEvents.EventKeys()) do
			local ov = overrides and overrides[ek]
			local tag = ov == true and " (override: on)" or (ov == false and " (override: off)" or "")
			F.Print(ek .. ":", FR.WorldEvents.GetEventName(ek), "-", FR.WorldEvents.IsEventActive(ek) and "active" or "inactive", tag)
		end
		return
	end
	if msg == "drift" or msg:match("^drift%s+") then
		local arg = msg:match("^drift%s+(%S+)$")
		if arg == "clear" then
			if ForeverRecipesDB then ForeverRecipesDB.schematicDriftCapture = nil end
			F.Print("Cleared saved schematic drift capture.")
			return
		end
		if F.SyncLiveSchematics then F.SyncLiveSchematics(true) end
		local drift, stats = F.LiveSchematicDrift()
		if arg == "save" then
			ForeverRecipesDB = ForeverRecipesDB or {}
			local ver, build
			if GetBuildInfo then ver, build = GetBuildInfo() end
			local recipes = {}
			for id, entry in pairs(drift) do
				recipes[id] = {
					reagents = entry.liveReagents,
					staticReagents = entry.staticReagents,
					output = entry.liveOutput,
					staticOutput = entry.staticOutput,
				}
			end
			ForeverRecipesDB.schematicDriftCapture = {
				version = ver,
				build = build,
				capturedAt = time and time() or 0,
				checked = stats.checked or 0,
				resolved = stats.resolved or 0,
				changed = stats.changed or 0,
				recipes = recipes,
			}
			F.Print(("Saved %d schematic diffs (build %s.%s) to ForeverRecipesDB.schematicDriftCapture. Run /reload to flush SavedVariables."):format(
				stats.changed or 0, tostring(ver or "?"), tostring(build or "?")))
			return
		end
		F.Print(("Live schematic sync: %d/%d resolved, %d differ from static DB."):format(
			stats.resolved or 0, stats.checked or 0, stats.changed or 0))
		local limit = tonumber(arg) or 10
		local ids = {}
		for recipeID in pairs(drift) do ids[#ids + 1] = recipeID end
		table.sort(ids)
		local function FormatReagents(list)
			if type(list) ~= "table" or #list == 0 then return "none" end
			local parts = {}
			for i = 1, #list, 2 do parts[#parts + 1] = list[i] .. "x" .. list[i + 1] end
			return table.concat(parts, ", ")
		end
		for i = 1, math.min(limit, #ids) do
			local id = ids[i]
			local entry = drift[id]
			local rName = (ns.RecipeNames and ns.RecipeNames[id]) or ("Recipe " .. id)
			F.Print(("[%d] %s: %s -> %s"):format(id, rName, FormatReagents(entry.staticReagents), FormatReagents(entry.liveReagents)))
		end
		if #ids > limit then
			F.Print(("... and %d more (use /fr drift %d to list all)."):format(#ids - limit, #ids))
		end
		return
	end
	if msg == "debug source" then
		local data = S.currentSpell and ns.Recipes[S.currentSpell]
		if not data then return F.Print(L["Select a recipe in the profession window first."]) end
		local trainers, withProfession = F.SourceTrainers(S.currentSpell)
		local named, visible = 0, 0
		for _, tr in ipairs(trainers or {}) do
			if ns.Npcs and ns.Npcs[tr[1]] then named = named + 1 end
			if F.NpcInfo(tr[1]) then visible = visible + 1 end
		end
		F.Print("Recipe", S.currentSpell, "line", data[1], "teaching item", data[5] or "none",
			"faction", UnitFactionGroup("player"), "trainers", #(trainers or {}), "named", named,
			"visible", visible, "with profession", withProfession and "yes" or "no")
		for _, entry in ipairs(F.SourceEntries(S.currentSpell, data)) do
			if entry.group then F.Print("Source:", entry.group) end
		end
		return
	end
	F.Print("hooked:", S.hooked and "yes" or "no", "line:", tostring(S.currentLine),
		"Auctionator:", _G.Auctionator and "yes" or "no",
		"WaypointUI:", C_AddOns.IsAddOnLoaded("WaypointUI") and "yes" or "no")
end
