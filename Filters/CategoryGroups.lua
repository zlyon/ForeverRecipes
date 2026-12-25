-- ForeverRecipes | Filters/CategoryGroups.lua
-- Native category grouping (FR.CategoryGroups) and unlearned recipe merging
-- (AppendUnlearned) for both Categories and flat metric/appearance sorts.

local ADDON, ns = ...
local L = ns.L
local FR, S, F = ns.FR, ns.state, ns.internal

FR.CategoryGroups = {}

-- Correct recorded armor mismatches while honoring any category Blizzard later assigns.
local categoryCorrections = {
	[12717] = { from = 2522, to = 2524 }, -- Goblin Mining Helmet: Cloth Headgear to Mail Headgear
	[16656] = { from = 2476, to = 2468 }, -- Radiant Boots: Plate Boots to Mail Boots
	[23703] = { from = 2555, to = 2558 }, -- Might of the Timbermaw: Leather Chestguards to Leather Belts
	[24357] = { from = 2522, to = 2523 }, -- Bloodvine Lens: Cloth Headgear to Leather Headgear
}

function F.RecipeDisplayCategory(info, data)
	local id = info.categoryID
	if not id or id <= 0 then id = data and data[6] end
	local correction = categoryCorrections[info.recipeID]
	if correction and id == correction.from and C_TradeSkillUI.GetCategoryInfo then
		local ok, category = pcall(C_TradeSkillUI.GetCategoryInfo, correction.to)
		if ok and category then return correction.to end
	end
	return id
end

-- Keep split-view collapse keys away from Blizzard's category-ID-only storage.
function FR.CategoryGroups.Capture(page)
	local box = page.RecipeList and page.RecipeList.ScrollBox
	local provider = box and box:GetDataProvider()
	if not provider or not provider.frCategoryGroupLine then return end
	page.frCategoryGroupCollapses = page.frCategoryGroupCollapses or {}
	local collapsed = page.frCategoryGroupCollapses[provider.frCategoryGroupLine] or {}
	page.frCategoryGroupCollapses[provider.frCategoryGroupLine] = collapsed
	local function Capture(parent)
		for _, node in ipairs(parent:GetNodes()) do
			local data = node:GetData()
			if data.frCategoryGroupKey and node.IsCollapsed then
				collapsed[data.frCategoryGroupKey] = node:IsCollapsed() or false
			elseif data.categoryInfo and data.categoryInfo.categoryID == -1 and node.IsCollapsed then
				page.collapses = page.collapses or {}
				page.collapses[-1] = node:IsCollapsed() or nil
			end
			Capture(node)
		end
	end
	Capture(provider:GetRootNode())
end

function FR.CategoryGroups.Attach(page)
	if page.frCategoryGroupsAttached then return end
	page.frCategoryGroupsAttached = true
	local store = page.StoreCollapses
	if store then
		page.StoreCollapses = function(self, box, ...)
			local provider = box and box:GetDataProvider()
			if provider and provider.frCategoryGroupLine then
				FR.CategoryGroups.Capture(self)
				return
			end
			return store(self, box, ...)
		end
	end
end

function FR.CategoryGroups.Rebuild(page, provider, suspend, isKnown, group)
	local root = provider:GetRootNode()
	local rows = {}
	local function Collect(parent, path)
		for _, child in ipairs(parent:GetNodes()) do
			local data = child:GetData()
			if data.categoryInfo and data.categoryInfo.categoryID ~= -1 then
				local nested = {}
				for i, ci in ipairs(path) do nested[i] = ci end
				nested[#nested + 1] = data.categoryInfo
				Collect(child, nested)
			elseif data.recipeInfo and not data.recipeInfo.favoritesInstance then
				rows[#rows + 1] = { info = data.recipeInfo, path = path }
			end
		end
	end
	Collect(root, {})
	-- A search can leave native learned rows directly at the root.
	local roots = {}
	if Professions and Professions.GetProfessionCategories then
		local ok, categories = pcall(Professions.GetProfessionCategories)
		if ok and categories then
			for _, ci in ipairs(categories) do roots[ci.categoryID] = true end
		end
	end
	local function ResolvePath(info)
		local recipe = ns.Recipes[info.recipeID]
		local id = info.categoryID or (recipe and recipe[6])
		local path, seen = {}, {}
		while id and id ~= 0 and (#path == 0 or not roots[id]) and not seen[id] do
			seen[id] = true
			local ci = C_TradeSkillUI.GetCategoryInfo(id)
			if not ci then break end
			table.insert(path, 1, ci)
			id = ci.parentCategoryID
		end
		if #path == 0 then path[1] = { categoryID = -2, name = OTHER or L["Other"], uiOrder = 9999 } end
		return path
	end
	local children = {}
	for _, child in ipairs(root:GetNodes()) do children[#children + 1] = child end
	for _, child in ipairs(children) do root:Remove(child) end
	provider.frCategoryGroupLine = S.currentLine
	local collapsed = page.frCategoryGroupCollapses and page.frCategoryGroupCollapses[S.currentLine] or {}
	local sections, categories, padded = {}, {}, {}
	local function InsertCategory(parent, ci, key)
		local copy = {}
		for k, value in pairs(ci) do copy[k] = value end
		copy.uiOrder = copy.uiOrder or 9999
		copy.group = group
		local node = parent:Insert({ categoryInfo = copy, group = group, frCategoryGroupKey = key })
		suspend(node)
		if collapsed[key] and node.SetCollapsed then node:SetCollapsed(true) end
		return node
	end
	for _, row in ipairs(rows) do
		local section = isKnown(row.info.recipeID) and "learned" or "unlearned"
		if not sections[section] then
			local learned = section == "learned"
			sections[section] = InsertCategory(root, {
				categoryID = learned and -3 or -4, name = learned and L["Learned"] or L["Unlearned"],
				uiOrder = learned and 0 or 1, unlearned = false,
			}, section)
		end
		local parent, key = sections[section], section
		local path = #row.path > 0 and row.path or ResolvePath(row.info)
		for _, ci in ipairs(path) do
			key = key .. ":" .. tostring(ci.categoryID)
			if not categories[key] then categories[key] = InsertCategory(parent, ci, key) end
			parent = categories[key]
		end
		if not padded[parent] then
			parent:Insert({ topPadding = true, order = -1 })
			parent:Insert({ bottomPadding = true, order = 1 })
			padded[parent] = true
		end
		parent:Insert({ recipeInfo = row.info, order = 0 })
	end
end

function FR.CategoryGroups.AddOption(sort, rebuild, keepOpen)
	local toggle = sort:CreateCheckbox(L["Learned categories first"], function()
		return F.LearnedCategoriesFirst()
	end, function()
		if F.RequestedSortMode() ~= "categories" then return keepOpen end
		F.SetLearnedCategoriesFirst(not F.LearnedCategoriesFirst())
		rebuild()
		return keepOpen
	end)
	if toggle and toggle.SetTooltip then
		toggle:SetTooltip(function(tooltip)
			tooltip:AddLine(L["Learned categories first"])
			tooltip:AddLine(L["Show learned recipes first, then unlearned recipes under matching category names."], 1, 1, 1, true)
		end)
	end
	return toggle
end

function F.AppendUnlearned(page, provider)
	if not provider or provider.ForeverRecipesAdded or not provider.GetRootNode then return end
	if not S.currentLine then return end
	provider.ForeverRecipesAdded = true
	page.frEmptySortMode = nil
	S.sortMetrics = {}
	FR.RecipeFilters.Reset()
	local hideMissing = ForeverRecipesDB and ForeverRecipesDB.showMissing == false
	local hideLearned = ForeverRecipesDB and ForeverRecipesDB.showLearned == false
	local sourceFilter = ForeverRecipesDB and ForeverRecipesDB.sourceFilter
	local appearanceFilter = F.ActiveAppearanceFilter()
	local playerSkill = FR.lastInfo and FR.lastInfo.skillLevel or 0
	local linkedView = F.IsLinkedView()
	local alwaysShowLearned = ForeverRecipesDB and ForeverRecipesDB.alwaysShowLearned == true
	local excludedSpecs = ForeverRecipesDB and ForeverRecipesDB.onlyMySpecialization == true
		and F.SpecializationExclusions(S.currentLine)
	local matchesNative, nativeSlotMatches, matchesEnchantGroup, matchesMaterials = F.NativeRecipeFilter()
	local relaxedMaterials = FR.MaterialFilter.Relaxed() and F.OnlyShowMakeableRecipes()
	local function MatchesLearnedFilters(spell, data)
		-- Faction variants share a spell ID; never expose the other faction's row.
		local variant = data and data.meta and data.meta.variantFaction
		if variant and not linkedView then
			local mine = UnitFactionGroup("player") == "Horde" and "H" or "A"
			if variant ~= mine then return false end
		end
		if matchesEnchantGroup(data) == false then return false end
		if excludedSpecs and not F.MatchesSpecialization(data, excludedSpecs) then return false end
		local onlyFavorites = FR.RecipeFilters.OnlyFavoritesEnabled and FR.RecipeFilters.OnlyFavoritesEnabled()
		if onlyFavorites and not FR.Favorites.IsFavorite({ recipeID = spell, learned = true }) then return false end
		if not FR.RecipeFilters.Matches(spell, data, true) then return false end
		if not F.MatchesAppearanceFilter(spell, data, appearanceFilter) then return false end
		if relaxedMaterials and not matchesMaterials(data) then return false end
		if alwaysShowLearned then return true end
		if not linkedView then
			if data then
				if not F.MatchesSourceFilter(spell, data, sourceFilter) then return false end
				if not F.MatchesSourceFilter(spell, data, sourceFilter, true) then return false end
			elseif sourceFilter ~= nil and sourceFilter.unknown ~= true then
				return false
			end
		end
		return true
	end

	local t0 = debugprofilestop()
	local searchText = page.RecipeList.SearchBox:GetText() or ""
	searchText = strtrim(searchText):lower()

	local nodes, allNodes, group = F.CollectNodes(provider)
	local isKnown = F.BuildKnownCheck(allNodes)
	for _, node in ipairs(allNodes) do
		local data = node:GetData()
		if data and data.recipeInfo then FR.Favorites.Sync(data.recipeInfo) end
	end
	S.nativeMissingMatches = {}

	-- Forever's API does not flag skill-ups on learned recipes; derive the indicator from our thresholds.
	if not linkedView then
		for _, node in ipairs(allNodes) do
			local d = node:GetData()
			local ri = d and d.recipeInfo
			local rd = ri and not ri.isForeverRecipes and ns.Recipes[ri.recipeID]
			if rd then
				local rel = F.RelativeDifficulty(rd[2], page)
				ri.relativeDifficulty = rel
				ri.canSkillUp = rel ~= Enum.TradeskillRelativeDifficulty.Trivial
				if ri.canSkillUp and (ri.numSkillUps or 0) < 1 then ri.numSkillUps = 1 end
			end
		end
	end

	local perCategory, order = {}, {}
	local count = 0
	for _, spell in ipairs(F.GetLineList(S.currentLine)) do
		local known = isKnown(spell)
		if not known or relaxedMaterials then S.nativeMissingMatches[spell] = matchesNative(ns.Recipes[spell]) end
		if not hideMissing and not known and S.nativeMissingMatches[spell]
			and (not excludedSpecs or F.MatchesSpecialization(ns.Recipes[spell], excludedSpecs))
			and FR.RecipeFilters.Matches(spell, ns.Recipes[spell], false) then
			local data = ns.Recipes[spell]
			if F.MatchesSourceFilter(spell, data, sourceFilter) and F.MatchesAppearanceFilter(spell, data, appearanceFilter) then
			local info = F.BuildRecipeInfo(spell, data)
			if not (FR.RecipeFilters.OnlyFavoritesEnabled and FR.RecipeFilters.OnlyFavoritesEnabled() and not FR.Favorites.IsFavorite(info)) then
			info.relativeDifficulty = F.RelativeDifficulty(data[2], page)
			-- Native display fields; Categories compares learning requirements.
			info.difficulty = info.relativeDifficulty
			info.maxTrivialLevel = data[2][4]
			info.canSkillUp = info.relativeDifficulty ~= Enum.TradeskillRelativeDifficulty.Trivial
			if F.MatchesSearch(info, searchText) then
				local cat = data[6]
				if not perCategory[cat] then
					perCategory[cat] = {}
					order[#order + 1] = cat
				end
				table.insert(perCategory[cat], info)
				count = count + 1
			end
			end
			end
		end
	end
	local factionVariants = not linkedView and ns.FactionRecipeLines and ns.FactionRecipeLines[S.currentLine]
	local pruneLearned = hideLearned or F.HasSourceFilter(sourceFilter) or appearanceFilter ~= nil or factionVariants
		or excludedSpecs
		or (FR.SeasonalFilter and FR.SeasonalFilter() ~= "all")
		or (S.currentLine == 333 and nativeSlotMatches ~= nil)
		or relaxedMaterials
		or FR.RecipeFilters.Active()
	local sortMode = F.ActiveSortMode()
	S.sortComparatorMode = sortMode
	FR.sortComparatorKey = FR.SortMetricKey(sortMode)
	if sortMode ~= "categories" then
		for _, spell in ipairs(F.GetLineList(S.currentLine)) do
			local data = ns.Recipes[spell]
			S.sortMetrics[spell] = ns.Crafting.Metrics(spell, data, playerSkill, F.RequiredSkill(spell),
				FR.lastInfo and (FR.lastInfo.maxSkillLevel or FR.lastInfo.skillMax or FR.lastInfo.skillCap), linkedView, F.SortRecoveryRoutes(sortMode))
		end
	end

	local root = provider:GetRootNode()
	local t0b = debugprofilestop()

	-- Every Insert would otherwise re-sort the whole tree; suspend that and do it once at the end.
	local noop = function() end
	local patched = {}
	local function Suspend(obj)
		if not patched[obj] then
			patched[obj] = { rawget(obj, "Invalidate") or false, rawget(obj, "Sort") or false }
			obj.Invalidate = noop
			obj.Sort = noop
		end
	end
	Suspend(provider)
	Suspend(root)
	for _, node in ipairs(allNodes) do Suspend(node) end

	-- Native roots belong to the currently open profession. Resolve them once per
	-- rebuilt provider so a profession switch or delayed data cannot reuse old IDs.
	local rootCategoryIDs
	local function IsRootCategory(id)
		if not rootCategoryIDs then
			rootCategoryIDs = {}
			local ok, list = pcall(Professions.GetProfessionCategories)
			if ok and list then
				for _, c in ipairs(list) do rootCategoryIDs[c.categoryID] = true end
			end
		end
		return rootCategoryIDs[id]
	end

	local function EnsureCategory(id)
		local node = nodes[id]
		if node then return node, false end
		local ci = id and id ~= 0 and C_TradeSkillUI.GetCategoryInfo(id)
		if not ci then
			-- Unknown category: rows directly under the root would break Blizzard's root sorter.
			if nodes.fallback then return nodes.fallback, false end
			ci = { name = OTHER or L["Other"], categoryID = -2, uiOrder = 9999 }
			id = "fallback"
		end
		local parent = root
		if ci.parentCategoryID and ci.parentCategoryID ~= 0 and not IsRootCategory(ci.parentCategoryID) then
			parent = EnsureCategory(ci.parentCategoryID)
		end
		ci.group = group
		ci.unlearned = false
		node = parent:Insert({ categoryInfo = ci, group = group })
		Suspend(node)
		nodes[id] = node
		return node, true
	end

	local function RemoveNode(node)
		local parent = node.GetParent and node:GetParent()
		if parent and parent.Remove then parent:Remove(node) end
	end

	local removedLearned = 0
	local ok, err = pcall(function()
		-- Rebuild Favorites from the final filtered rows, including addon-only recipes.
		for _, node in ipairs(allNodes) do
			local data = node:GetData()
			if data and data.categoryInfo and data.categoryInfo.categoryID == -1 then RemoveNode(node) end
		end
		if sortMode ~= "categories" then
			local recipes, seen = {}, {}
			for _, node in ipairs(allNodes) do
				local d, ri = node:GetData()
				ri = d and d.recipeInfo
				if ri and not ri.isForeverRecipes and not ri.favoritesInstance then
					local rd = ns.Recipes[ri.recipeID]
					local keep = not hideLearned and MatchesLearnedFilters(ri.recipeID, rd)
					if keep
						and F.MatchesSearch(ri, searchText) and F.MatchesSortEligibility(sortMode, S.sortMetrics[ri.recipeID]) then
						recipes[#recipes + 1] = ri
						seen[ri.recipeID] = true
					end
				end
			end
			for _, cat in ipairs(order) do
				for _, ri in ipairs(perCategory[cat]) do
					if not seen[ri.recipeID] and F.MatchesSortEligibility(sortMode, S.sortMetrics[ri.recipeID]) then
						recipes[#recipes + 1] = ri; seen[ri.recipeID] = true
					end
				end
			end
			-- Native providers may put recipes directly under the root. Replace all
			-- original rows so rejected recipes cannot survive the filtered rebuild.
			local rootNodes = {}
			for _, node in ipairs(root:GetNodes()) do
				rootNodes[#rootNodes + 1] = node
			end
			for _, node in ipairs(rootNodes) do RemoveNode(node) end
			for _, ri in ipairs(recipes) do root:Insert({ recipeInfo = ri, order = 0 }) end
			page.frEmptySortMode = #recipes == 0 and sortMode or nil
		else
			-- Apply the same learned-recipe policy in category and flat lists.
			if pruneLearned then
				for _, node in ipairs(allNodes) do
					local d = node:GetData()
					local ri = d and d.recipeInfo
					if ri and not ri.isForeverRecipes then
						local rd = ns.Recipes[ri.recipeID]
						if hideLearned or not MatchesLearnedFilters(ri.recipeID, rd) then
							removedLearned = removedLearned + 1; RemoveNode(node)
						end
					end
				end
			end
			for _, cat in ipairs(order) do
				local node, created = EnsureCategory(cat)
				if created then node:Insert({ topPadding = true, order = -1 }) end
				for _, info in ipairs(perCategory[cat]) do node:Insert({ recipeInfo = info, order = 0 }) end
				if created then node:Insert({ bottomPadding = true, order = 1 }) end
			end
			if pruneLearned then
				local all = {}
				for _, node in provider:EnumerateEntireRange() do all[#all + 1] = node end
				for i = #all, 1, -1 do
					local node = all[i]
					local d = node:GetData()
					if d and d.categoryInfo and d.categoryInfo.categoryID ~= -1 then
						local hasContent = false
						for _, child in ipairs(node:GetNodes()) do
							local cd = child:GetData()
							if cd and (cd.recipeInfo or cd.categoryInfo) then hasContent = true break end
						end
						if not hasContent then RemoveNode(node) end
					end
				end
			end
			if F.LearnedCategoriesFirst() then
				FR.CategoryGroups.Rebuild(page, provider, Suspend, isKnown, group)
			end
			FR.Favorites.RebuildSection(page, provider, Suspend, searchText ~= "")
		end
	end)
	local t1 = debugprofilestop()

	for obj, saved in pairs(patched) do
		obj.Invalidate = saved[1] or nil
		obj.Sort = saved[2] or nil
	end
	-- Category mode sorts by learning requirements; flat modes sort at the root.
	if sortMode ~= "categories" then
		if root.SetSortComparator then root:SetSortComparator(F.MetricSortComparator, false, true) end
		if root.Sort then root:Sort() end
	else
		-- Blizzard leaves an empty native provider without a root comparator.
		-- Missing-only categories still need the native uiOrder/name ordering.
		if root.SetSortComparator and (provider.frCategoryGroupLine or (root.HasSortComparator and not root:HasSortComparator())) then
			root:SetSortComparator(F.LevelSortComparator, false, true)
		end
		for obj in pairs(patched) do
			local data = obj.GetData and obj:GetData()
			if obj ~= provider and obj ~= root and data and data.categoryInfo and obj.SetSortComparator then
				obj:SetSortComparator(F.LevelSortComparator, false, true)
			end
		end
		for obj in pairs(patched) do
			if obj ~= provider and obj.HasSortComparator and obj:HasSortComparator() then obj:Sort() end
		end
	end
	if not ok then F.Print("insert failed:", err) end
	local t2 = debugprofilestop()
	if ForeverRecipesDB and ForeverRecipesDB.debug then
		F.Print(("rows %d | removed learned %d | hideMissing %s reachable %s skill %d | collect %.0f insert %.0f sort %.0f ms"):format(count, removedLearned, tostring(hideMissing), tostring(FR.RecipeFilters.Active()), playerSkill, t0b - t0, t1 - t0b, t2 - t1))
	end
end

