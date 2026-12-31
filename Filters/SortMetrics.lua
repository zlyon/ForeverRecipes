-- ForeverRecipes | Filters/SortMetrics.lua
-- Sort mode definitions, cost/profit/skill-up metric helpers, recipe list row estimate
-- decoration, and level/metric sort comparators.

local ADDON, ns = ...
local L = ns.L
local FR, S, F = ns.FR, ns.state, ns.internal
local skillUnavailableReasons = {
	linked = L["Unavailable: the linked player's legacy talents are unknown."],
	required = L["Unavailable below the recipe's required skill."],
	talents = L["Unavailable until committed legacy talent ranks load."],
	requirement = L["Unavailable: the learning requirement or skill thresholds are not recorded."],
	level = L["Unavailable below the required character level."],
}

----------------------------------------------------------------------
-- List rows
----------------------------------------------------------------------

S.infoCache = {}
S.lineLists = {}
local estimateRows = {}
S.sortMetrics = {}
S.nativeMissingMatches = {}
S.sortComparatorMode = "categories"

local SORT_MODES = { "categories", "chance", "skillCost", "vendorCost", "auctionCost", "deCost", "bestCost", "profit", "profitPercent", "deProfit", "vendorProfit", "bestProfit", "appearanceCollectible", "appearanceUncollected", "appearanceCollected" }
F.APPEARANCE_SORTS = { appearanceCollectible = "collectible", appearanceUncollected = "uncollected", appearanceCollected = "collected" }
F.SORT_CHOICES = {
	{ "categories", L["Categories"] }, { "chance", L["Skill-up chance"] }, { "skillCost", L["Craft cost"] },
	{ "vendorCost", L["Net gold (Vendor)"] }, { "auctionCost", L["Net gold (AH)"] },
	{ "deCost", L["Net gold (DE)"] }, { "bestCost", L["Net gold (Best return)"] },
	{ "profit", L["AH profit"] }, { "profitPercent", L["AH profit %"] }, { "deProfit", L["DE profit"] }, { "vendorProfit", L["Vendor profit"] }, { "bestProfit", L["Best profit"] },
}

local function SortStore(line)
	if not ForeverRecipesDB then return nil end
	local key = line or S.currentLine
	if key and type(ForeverRecipesDB.professionSort) == "table" then
		return ForeverRecipesDB.professionSort[key]
	end
	return ForeverRecipesDB
end

local function EnsureSortStore(line)
	ForeverRecipesDB = ForeverRecipesDB or {}
	local key = line or S.currentLine
	if not key then return ForeverRecipesDB end
	if type(ForeverRecipesDB.professionSort) ~= "table" then
		ForeverRecipesDB.professionSort = {}
		local entry = {}
		if ForeverRecipesDB.sortMode ~= nil then entry.sortMode = ForeverRecipesDB.sortMode end
		if ForeverRecipesDB.costPerSkillUp ~= nil then
			entry.costPerSkillUp = ForeverRecipesDB.costPerSkillUp
		elseif ForeverRecipesDB.sortMode == "skillCost" then
			entry.costPerSkillUp = true
		end
		if ForeverRecipesDB.learnedCategoriesFirst ~= nil then entry.learnedCategoriesFirst = ForeverRecipesDB.learnedCategoriesFirst end
		ForeverRecipesDB.professionSort[key] = entry
		ForeverRecipesDB.sortMode = nil
		ForeverRecipesDB.costPerSkillUp = nil
		ForeverRecipesDB.learnedCategoriesFirst = nil
		return entry
	end
	local entry = ForeverRecipesDB.professionSort[key]
	if type(entry) ~= "table" then
		entry = {}
		ForeverRecipesDB.professionSort[key] = entry
	end
	return entry
end

function F.RequestedSortMode(line)
	-- Upgrade the former independent appearance filter to a single saved list mode.
	if ForeverRecipesDB and ForeverRecipesDB.appearanceFilter ~= nil then
		for mode, appearance in pairs(F.APPEARANCE_SORTS) do
			if appearance == ForeverRecipesDB.appearanceFilter then
				F.SetSortMode(mode, line)
				break
			end
		end
		ForeverRecipesDB.appearanceFilter = nil
	end
	local store = SortStore(line)
	local mode = store and store.sortMode
	-- The old skillCost mode always divided by chance; recovery sorts did not.
	if store and store == ForeverRecipesDB and store.costPerSkillUp == nil then
		store.costPerSkillUp = mode == "skillCost"
	end
	for _, candidate in ipairs(SORT_MODES) do if candidate == mode then return mode end end
	return "categories"
end

function F.SetSortMode(mode, line)
	local store = EnsureSortStore(line)
	if ForeverRecipesDB then ForeverRecipesDB.appearanceFilter = nil end
	store.sortMode = mode
end

function F.CostPerSkillUp(line)
	local store = SortStore(line)
	if not store then return false end
	if store == ForeverRecipesDB and store.costPerSkillUp == nil then
		return store.sortMode == "skillCost"
	end
	return store.costPerSkillUp == true
end

function F.SetCostPerSkillUp(enabled, line)
	local store = EnsureSortStore(line)
	store.costPerSkillUp = enabled == true
end

function F.LearnedCategoriesFirst(line)
	local store = SortStore(line)
	return store ~= nil and store.learnedCategoriesFirst == true
end

function F.SetLearnedCategoriesFirst(enabled, line)
	local store = EnsureSortStore(line)
	store.learnedCategoriesFirst = enabled and true or nil
end

function FR.IsCostSortMode(mode)
	return mode == "skillCost" or mode == "vendorCost" or mode == "auctionCost" or mode == "deCost" or mode == "bestCost"
end

function F.IsProfitSortMode(mode)
	return mode == "profit" or mode == "profitPercent" or mode == "deProfit" or mode == "vendorProfit" or mode == "bestProfit"
end

function F.SortRecoveryRoutes(mode)
	return mode == "profit" or mode == "profitPercent" or mode == "auctionCost" or mode == "bestCost" or mode == "bestProfit",
		mode == "deProfit" or mode == "deCost" or mode == "bestCost" or mode == "bestProfit",
		mode == "vendorProfit" or mode == "vendorCost" or mode == "bestCost" or mode == "bestProfit"
end

local LIST_SKILL_INDICATORS = { percent = true, level = true, native = true, icons = true, off = true }
local CAPPED_LEFT_INDICATORS = { icons = true, off = true }
local LIST_VALUE_MODES = { cost = true, ahPrice = true, profit = true, profitPercent = true, bestProfit = true, off = true }

function F.RecipeRowIcons(spell, data)
	local icons
	local specID = data and data.meta and data.meta.requiredSpecialization
	if specID then
		local specIcon = F.SpecializationIcon and F.SpecializationIcon(specID) or 134400
		local unlock = F.SpecializationUnlock and F.SpecializationUnlock(specID)
		local specLabel = (F.SpecializationName and F.SpecializationName(data))
			or (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(specID))
			or (unlock and unlock.name)
		icons = icons or {}
		icons[#icons + 1] = { icon = specIcon, label = specLabel }
	end
	if F.IsCraftsmansWritRecipe and F.IsCraftsmansWritRecipe(spell, data) then
		icons = icons or {}
		icons[#icons + 1] = {
			icon = F.CraftsmansWritIcon and F.CraftsmansWritIcon() or "Interface\\Icons\\INV_Scroll_03",
			label = L["Craftsman's Writ"],
		}
	end
	if F.RecipeVendorPayments then
		local _, payments = F.RecipeVendorPayments(spell, data)
		if payments then
			icons = icons or {}
			for _, payment in ipairs(payments) do
				local label, icon = F.VendorPaymentInfo(payment, "rowIcons")
				icons[#icons + 1] = { icon = icon or 134400, label = label }
			end
		end
	end
	return icons
end

function F.SortDisplayGroup(requestedMode)
	local mode = requestedMode or F.RequestedSortMode()
	if F.APPEARANCE_SORTS[mode] then return "appearance" end
	if F.IsProfitSortMode(mode) then return "profit" end
	if F.IsChanceSortMode(mode) then return "skillUp" end
	return "categories"
end

local function EnsureListDisplayGroup(group)
	local store = EnsureSortStore()
	if type(store.listDisplay) ~= "table" then store.listDisplay = {} end
	if type(store.listDisplay[group]) ~= "table" then store.listDisplay[group] = {} end
	return store.listDisplay[group]
end

local function ListDisplayChoice(store, group, field)
	local display = type(store) == "table" and store.listDisplay
	local entry = type(display) == "table" and display[group]
	if type(entry) == "table" then return entry[field] end
end

local function SavedListDisplayChoice(group, field, allowed)
	local store = SortStore()
	local choice = ListDisplayChoice(store, group, field)
	if choice and allowed[choice] then return choice end
	-- The former account-wide choices are defaults for professions without an override.
	if store ~= ForeverRecipesDB then
		choice = ListDisplayChoice(ForeverRecipesDB, group, field)
		if choice and allowed[choice] then return choice end
	end
end

local function IsCappedLeft()
	return not (F.IsLinkedView and F.IsLinkedView()) and F.IsProfessionAt300 and F.IsProfessionAt300(FR.lastInfo)
end

function F.ListSkillIndicator(group, capped)
	local g = group or F.SortDisplayGroup()
	if g == "skillUp" then return "percent" end
	local at300 = capped
	if at300 == nil then at300 = IsCappedLeft() end
	if at300 then
		return SavedListDisplayChoice(g, "leftAt300", CAPPED_LEFT_INDICATORS) or "icons"
	end
	local saved = SavedListDisplayChoice(g, "left", LIST_SKILL_INDICATORS)
	if saved then return saved end
	local legacy = ForeverRecipesDB and ForeverRecipesDB.listSkillIndicator
	if legacy and LIST_SKILL_INDICATORS[legacy] then return legacy end
	if ForeverRecipesDB and ForeverRecipesDB.showListSkillChance == false then return "native" end
	return "percent"
end

function F.SetListSkillIndicator(mode, group, capped)
	local g = group or F.SortDisplayGroup()
	if g == "skillUp" then return end
	local at300 = capped
	if at300 == nil then at300 = IsCappedLeft() end
	if at300 then
		if not CAPPED_LEFT_INDICATORS[mode] then return end
		EnsureListDisplayGroup(g).leftAt300 = mode
	else
		if not LIST_SKILL_INDICATORS[mode] then mode = "percent" end
		EnsureListDisplayGroup(g).left = mode
	end
	if F.RefreshEstimateRows then F.RefreshEstimateRows() end
end

function F.ListValueMode(group)
	local g = group or F.SortDisplayGroup()
	if g ~= "categories" and g ~= "appearance" then g = "categories" end
	local saved = SavedListDisplayChoice(g, "right", LIST_VALUE_MODES)
	if saved then return saved end
	local legacy = ForeverRecipesDB and ForeverRecipesDB.listValueMode
	if legacy and LIST_VALUE_MODES[legacy] then return legacy end
	if ForeverRecipesDB and ForeverRecipesDB.showListCraftCost == false then return "off" end
	return "cost"
end

function F.SetListValueMode(mode, group)
	if not LIST_VALUE_MODES[mode] then mode = "cost" end
	local g = group or F.SortDisplayGroup()
	if g ~= "categories" and g ~= "appearance" then return end
	local entry = EnsureListDisplayGroup(g)
	entry.right = mode
	S.sortMetrics = {}
	if F.RefreshEstimateRows then F.RefreshEstimateRows() end
end

function F.EffectiveSkillIndicator(sortMode)
	local mode = sortMode or F.ActiveSortMode()
	if F.IsChanceSortMode(mode) then return "percent" end
	if F.IsProfitSortMode(mode) then return F.ListSkillIndicator("profit") end
	local group = F.SortDisplayGroup(F.RequestedSortMode())
	return F.ListSkillIndicator(group == "appearance" and "appearance" or "categories")
end

function F.EffectiveRowMetricMode(sortMode)
	local mode = sortMode or F.ActiveSortMode()
	if mode == "categories" then
		local group = F.SortDisplayGroup(F.RequestedSortMode())
		return F.ListValueMode(group == "appearance" and "appearance" or "categories")
	end
	return mode
end

function F.RowRecoveryRoutes(sortMode, displayMode)
	local needAH, needDE, needVendor = F.SortRecoveryRoutes(sortMode)
	local display = displayMode or F.EffectiveRowMetricMode(sortMode)
	if display == "profit" or display == "profitPercent" then
		needAH = true
	elseif display == "bestProfit" then
		needAH, needDE, needVendor = true, true, true
	end
	return needAH, needDE, needVendor
end

function FR.PerSkillUp(mode, line)
	return FR.IsCostSortMode(mode) and F.CostPerSkillUp(line)
end

function FR.SortMetricKey(mode)
	if mode == "skillCost" then return FR.PerSkillUp(mode) and "skillCost" or "cost" end
	return FR.PerSkillUp(mode) and (mode .. "PerSkill") or mode
end

function FR.BlockedSkillEstimate(metric)
	return metric and (metric.chanceState == "required" or metric.chanceState == "level") or false
end

function FR.SortMetricValue(mode, metric)
	if not metric then return end
	if FR.IsCostSortMode(mode) then
		if not metric.costComplete then return end
		if FR.BlockedSkillEstimate(metric) then
			-- Without a current skill-up chance, use the selected cost per craft.
			return metric[mode == "skillCost" and "cost" or mode]
		end
	end
	return metric[FR.SortMetricKey(mode)]
end

function FR.SortChance(mode, metric)
	if not metric then return end
	if mode == "chance" and FR.BlockedSkillEstimate(metric) then return metric.sortChance end
	return metric.chance
end

function F.SortChanceKey(mode, metric)
	local chance = FR.SortChance(mode, metric)
	if chance == nil then return end
	local rounded = math.floor(chance * 100 + 0.5)
	-- A positive chance that rounds to 0% still ranks ahead of a true zero.
	if mode == "chance" and rounded == 0 and chance > 0 then return -0.5 end
	return -rounded
end

function F.IsChanceSortMode(mode)
	return mode == "chance" or mode == "skillCost" or mode == "vendorCost" or mode == "auctionCost" or mode == "deCost" or mode == "bestCost"
end

function F.ActiveSortMode()
	local mode = F.RequestedSortMode()
	if F.APPEARANCE_SORTS[mode] then return "categories" end
	if F.IsLinkedView and F.IsLinkedView() and F.IsChanceSortMode(mode) then return "categories" end
	return mode
end

local UNAVAILABLE_ESTIMATE = "|cffff4040N/A|r"

local function CompactProfitPercent(value)
	if value == nil then return UNAVAILABLE_ESTIMATE end
	if math.abs(value) < 0.05 then return "0%" end
	local amount = ("%+.1f"):format(value):gsub("%.0$", "")
	return amount .. "%"
end

local function MoneySign(copper, showGain)
	if copper < 0 then return "-" end
	if showGain and copper > 0 then return "+" end
	return ""
end

local function CompactMoney(copper, showGain)
	if type(copper) ~= "number" then return UNAVAILABLE_ESTIMATE end
	local sign = MoneySign(copper, showGain)
	copper = math.abs(copper)
	local parts = {}
	local values = {
		{ math.floor(copper / 10000), "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t" },
		{ math.floor((copper % 10000) / 100), "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t" },
		{ copper % 100, "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t" },
	}
	for _, part in ipairs(values) do
		if part[1] > 0 then parts[#parts + 1] = part[1] .. part[2] end
	end
	-- Keep rows compact: show the two most significant non-zero denominations.
	while #parts > 2 do table.remove(parts) end
	local text = #parts > 0 and table.concat(parts, " ") or "0|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"
	return sign .. text
end
F.CompactMoney = CompactMoney

local function RecoveryGold(mode, metric)
	local cost = FR.SortMetricValue(mode, metric)
	if cost ~= nil then return -math.floor(cost + 0.5) end
end

function F.EstimateRowText(recipeID)
	local data = ns.Recipes[recipeID]
	local info = FR.lastInfo
	if not data or not info then return "", nil end
	local mode = F.ActiveSortMode()
	local displayMode = F.EffectiveRowMetricMode(mode)
	local needAH, needDE, needVendor = F.RowRecoveryRoutes(mode, displayMode)
	local metric = S.sortMetrics[recipeID]
	if not metric or (needAH and not metric.profitLoaded) or (needDE and not metric.deProfitLoaded) or (needVendor and not metric.vendorLoaded) then
		metric = ns.Crafting.Metrics(recipeID, data, info.skillLevel or 0, F.RequiredSkill and F.RequiredSkill(recipeID),
			info.maxSkillLevel or info.skillMax or info.skillCap, F.IsLinkedView(), needAH, needDE, needVendor)
		S.sortMetrics[recipeID] = metric
	end
	local value
	if displayMode == "off" then
		value = ""
	elseif displayMode == "ahPrice" then
		local product = data[4]
		local itemID = product and product[1]
		local price = itemID and ns.Crafting.AuctionPrice and ns.Crafting.AuctionPrice(itemID) or nil
		value = CompactMoney(price)
	elseif displayMode == "profitPercent" then
		value = CompactProfitPercent(metric.profitPercent)
	elseif displayMode == "bestProfit" then
		local bestProfit = metric.bestCost ~= nil and -metric.bestCost or nil
		value = CompactMoney(bestProfit, true)
	elseif F.IsProfitSortMode(displayMode) then
		value = CompactMoney(metric[displayMode], true)
	elseif displayMode == "skillCost" then
		local amount = FR.SortMetricValue(displayMode, metric)
		value = amount ~= nil and CompactMoney(math.floor(amount + 0.5)) or UNAVAILABLE_ESTIMATE
	elseif FR.IsCostSortMode(displayMode) then
		value = CompactMoney(RecoveryGold(displayMode, metric), true)
	else value = metric.costComplete and metric.cost ~= nil and CompactMoney(metric.cost) or UNAVAILABLE_ESTIMATE end
	local required = F.RequiredSkill and F.RequiredSkill(recipeID)
	local meta = data.meta
	local requiredDisplay = (meta and meta.levelRequired) and (meta.requirementKnown and meta.levelRequired or nil) or required
	local blockedRequirement = required and (info.skillLevel or 0) < required and required or nil
	if metric.chanceState == "level" then blockedRequirement = meta and (meta.levelRequired or meta.minCharacterLevel) end
	local detail = { lines = metric.lines, missing = metric.missing, cost = metric.cost, chance = metric.chance, state = metric.chanceState,
		metric = metric, mode = mode, displayMode = displayMode, perSkillUp = FR.PerSkillUp(mode) and not FR.BlockedSkillEstimate(metric),
		requiredDisplay = requiredDisplay, blockedRequirement = blockedRequirement,
		relativeDifficulty = F.RelativeDifficulty and F.RelativeDifficulty(data[2]) }
	return value, detail
end

function F.EstimateProfit(detail)
	if not detail then return nil end
	local displayMode = detail.displayMode or detail.mode
	if displayMode == "skillCost" or displayMode == "cost" or displayMode == "ahPrice" or displayMode == "off" then return nil end
	if displayMode == "bestProfit" then
		return detail.metric and detail.metric.bestCost ~= nil and -detail.metric.bestCost or nil
	end
	if F.IsProfitSortMode(displayMode) then return detail.metric[displayMode] end
	if FR.IsCostSortMode(displayMode) then return RecoveryGold(displayMode, detail.metric) end
	return nil
end

function F.DifficultyColor(relativeDifficulty)
	local E = Enum.TradeskillRelativeDifficulty
	local colorName, fallback
	if relativeDifficulty == E.Optimal then colorName, fallback = "ORANGE_FONT_COLOR", { 1, 0.5, 0.25 }
	elseif relativeDifficulty == E.Medium then colorName, fallback = "YELLOW_FONT_COLOR", { 1, 1, 0 }
	elseif relativeDifficulty == E.Easy then colorName, fallback = "GREEN_FONT_COLOR", { 0.25, 0.75, 0.25 }
	else colorName, fallback = "GRAY_FONT_COLOR", { 0.6, 0.6, 0.6 } end
	local color = _G[colorName]
	if color and color.GetRGB then return color:GetRGB() end
	return unpack(fallback)
end

function F.SkillIndicatorColor(detail, indicator)
	if detail and indicator == "percent" and detail.chance == 0 then
		return F.DifficultyColor(Enum.TradeskillRelativeDifficulty.Trivial)
	end
	return F.DifficultyColor(detail and detail.relativeDifficulty)
end

-- Favorites use Blizzard's storage wherever the client accepts the recipe.
-- Only unsupported unlearned recipes need character-specific fallback storage.
local function HideRowIcons(row)
	if not row or not row.frRowIcons then return end
	for i = 1, #row.frRowIcons do row.frRowIcons[i]:Hide() end
end

local function RestoreSkillUps(row)
	local skillUps = row.SkillUps
	if skillUps then
		if row.frOriginalSkillUpsWidth then skillUps:SetWidth(row.frOriginalSkillUpsWidth) end
		if row.frOriginalSkillUpsAlpha then skillUps:SetAlpha(row.frOriginalSkillUpsAlpha) end
	end
	if row.frChanceText then row.frChanceText:Hide() end
	HideRowIcons(row)
end

local function UpdateChanceText(row, detail)
	local chanceText = row.frChanceText
	if not chanceText then return end
	local sortMode = F.ActiveSortMode()
	local indicator = F.EffectiveSkillIndicator(sortMode)
	if indicator == "icons" then
		local skillUps = row.SkillUps
		local icons = row.frRecipeID and F.RecipeRowIcons and F.RecipeRowIcons(row.frRecipeID, ns.Recipes and ns.Recipes[row.frRecipeID]) or nil
		local count = icons and #icons or 0
		local width = math.max(36, 4 + count * 16)
		if skillUps then
			if row.frOriginalSkillUpsWidth == nil then row.frOriginalSkillUpsWidth = skillUps:GetWidth() end
			if row.frOriginalSkillUpsAlpha == nil then row.frOriginalSkillUpsAlpha = skillUps:GetAlpha() end
			skillUps:SetAlpha(0)
			skillUps:SetWidth(math.max(width, row.frOriginalSkillUpsWidth or 0))
		end
		chanceText:Hide()
		local list = row.frRowIcons
		if count > 0 and not list then
			list = {}
			row.frRowIcons = list
		end
		for i = 1, count do
			local tex = list[i]
			if not tex then
				tex = row:CreateTexture(nil, "OVERLAY")
				tex:SetSize(14, 14)
				tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
				tex:SetPoint("LEFT", skillUps or row, "LEFT", 2 + (i - 1) * 16, 0)
				list[i] = tex
			end
			tex:SetTexture(icons[i].icon)
			tex:Show()
		end
		if list then
			for i = count + 1, #list do list[i]:Hide() end
		end
		return
	end
	HideRowIcons(row)
	if indicator == "native" or (detail and detail.state == "linked") then
		RestoreSkillUps(row)
		return
	end
	local skillUps = row.SkillUps
	if indicator == "off" then
		if skillUps then
			if row.frOriginalSkillUpsWidth == nil then row.frOriginalSkillUpsWidth = skillUps:GetWidth() end
			if row.frOriginalSkillUpsAlpha == nil then row.frOriginalSkillUpsAlpha = skillUps:GetAlpha() end
			skillUps:SetAlpha(0)
			skillUps:SetWidth(1)
		end
		chanceText:Hide()
		return
	end
	local flatMode = sortMode ~= "categories"
	local chanceWidth = flatMode and 44 or 36
	if skillUps then
		if row.frOriginalSkillUpsWidth == nil then row.frOriginalSkillUpsWidth = skillUps:GetWidth() end
		if row.frOriginalSkillUpsAlpha == nil then row.frOriginalSkillUpsAlpha = skillUps:GetAlpha() end
		skillUps:SetAlpha(0)
		skillUps:SetWidth(math.max(chanceWidth, row.frOriginalSkillUpsWidth or 0))
		chanceText:ClearAllPoints()
		chanceText:SetPoint("LEFT", skillUps, "LEFT", flatMode and 4 or 0, 0)
		chanceText:SetWidth(math.max(chanceWidth, skillUps:GetWidth()))
	else
		chanceText:ClearAllPoints()
		chanceText:SetPoint("LEFT", row, "LEFT", 0, 0)
		chanceText:SetWidth(chanceWidth)
	end
	chanceText:SetJustifyH("CENTER")
	local value = ""
	if indicator == "level" then
		if detail and detail.blockedRequirement then
			value = ("|cffff4040%d|r"):format(detail.blockedRequirement)
		elseif detail and detail.requiredDisplay then
			value = ("%d"):format(detail.requiredDisplay)
		end
	else
		value = UNAVAILABLE_ESTIMATE
		if detail and detail.chance ~= nil then
			value = ("%d%%"):format(math.floor(detail.chance * 100 + 0.5))
		elseif detail and detail.blockedRequirement then
			value = ("|cffff4040%d|r"):format(detail.blockedRequirement)
		end
	end
	chanceText:SetText(value)
	chanceText:SetTextColor(F.SkillIndicatorColor(detail, indicator))
	chanceText:Show()
end

local function LayoutEstimateRow(row)
	local text, label = row.frEstimateText, row.Label or row.Text
	if not text or not label then return end
	local rowWidth = row:GetWidth()
	local showCost = F.EffectiveRowMetricMode() ~= "off"
	text:SetShown(showCost)
	local lockedWidth = row.LockedIcon and row.LockedIcon:IsShown() and row.LockedIcon:GetWidth() or 0
	text:ClearAllPoints()
	text:SetPoint("RIGHT", row, "RIGHT", -5 - lockedWidth, 0)
	-- Measure this row's actual price instead of reserving a fixed money column.
	text:SetWidth(rowWidth)
	local priceWidth = showCost and math.ceil(text:GetStringWidth()) or 0
	text:SetWidth(math.max(1, priceWidth))
	local skillUps = row.SkillUps
	local leftInset = (skillUps and skillUps:GetWidth() or 0) + 4
	if skillUps then
		local point, relativeTo, relativePoint, x = skillUps:GetPoint()
		if point == "LEFT" and relativeTo == row and relativePoint == "LEFT" then
			leftInset = leftInset + x
		end
	end
	local countWidth = row.Count and row.Count:IsShown() and row.Count:GetStringWidth() or 0
	local available = math.max(1, rowWidth - leftInset - countWidth - lockedWidth - priceWidth - 13)
	-- Native row frames are reused: never carry a previous recipe's name width forward.
	label:SetWidth(rowWidth)
	label:SetWidth(math.min(available, label:GetStringWidth()))
end

function F.RefreshEstimateRows()
	if FR.ScrollList and FR.ScrollList.RefreshEstimates then FR.ScrollList.RefreshEstimates() end
	if FR.DeferDiagnosticRowRefresh and FR.DeferDiagnosticRowRefresh(FR.page) then return end
	for row in pairs(estimateRows) do
		if row and row:IsShown() and row.frRecipeID and row.frEstimateText then
			local label, detail = F.EstimateRowText(row.frRecipeID)
			row.frEstimateText:SetText(label)
			row.frEstimateDetail = detail
			local rowProfit = F.EstimateProfit(detail)
			if rowProfit ~= nil then
				if rowProfit > 0 then row.frEstimateText:SetTextColor(0.2, 1, 0.2)
				elseif rowProfit < 0 then row.frEstimateText:SetTextColor(1, 0.25, 0.25)
				else row.frEstimateText:SetTextColor(0.82, 0.78, 0.67) end
			else row.frEstimateText:SetTextColor(0.82, 0.78, 0.67) end
			UpdateChanceText(row, detail)
			LayoutEstimateRow(row)
		end
	end
end

local function HideAuctionMasterRecipeTip(row, data)
	if row and row.AMAmount then
		-- AuctionMaster reuses this font string for recommendation prices and
		-- shopping quantities. Keep quantities visible when a row is recycled.
		row.AMAmount:SetAlpha(data and data.AMSuggestion and 0 or 1)
	end
	local tip = row and row.AMTip
	if not tip then return end
	if not tip.frHideHooked then
		tip.frHideHooked = true
		tip:HookScript("OnShow", function(self) self:Hide() end)
	end
	-- The hidden recommendation icon must not intercept row clicks or hovers.
	tip:EnableMouse(false)
	tip:Hide()
end

local function HookCraftableCountLayout(row)
	if row.frCountLayoutHooked or type(row.SetCraftableCount) ~= "function" then return end
	row.frCountLayoutHooked = true
	hooksecurefunc(row, "SetCraftableCount", function(self)
		if not self.frRecipeID then return end
		if FR.DeferDiagnosticRowRefresh and FR.DeferDiagnosticRowRefresh(FR.page) then return end
		local node = self.GetElementData and self:GetElementData()
		local recipe = node and node.data and node.data.recipeInfo
		if recipe and recipe.recipeID == self.frRecipeID then LayoutEstimateRow(self) end
	end)
end

local function HookCraftableCountCleanup(row)
	if row.frCountCleanupHooked or type(row.SetCraftableCount) ~= "function"
		or not EventRegistry or type(EventRegistry.UnregisterCallback) ~= "function" then return end
	row.frCountCleanupHooked = true
	row:HookScript("OnHide", function(self)
		-- Native OnHide registers this callback even when the pool releases the row.
		-- Remove that row's registration after native hide; native OnShow restores it.
		EventRegistry:UnregisterCallback("ProfessionsRecipeListMixin.Event.RefreshCraftableCount", self)
	end)
end

function F.DecorateEstimateRow(_, row, node)
	HookCraftableCountLayout(row)
	HookCraftableCountCleanup(row)
	local data = node and node:GetData()
	HideAuctionMasterRecipeTip(row, data)
	local recipe = data and data.recipeInfo
	FR.Favorites.Decorate(row, recipe)
	local text = row.frEstimateText
	if not text then
		text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		text:SetJustifyH("RIGHT")
		row.frEstimateText = text
	end
	local chanceText = row.frChanceText
	if not chanceText then
		chanceText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.frChanceText = chanceText
	end
	if not recipe or not ns.Recipes[recipe.recipeID] then
		row.frRecipeID = nil
		row.frEstimateDetail = nil
		text:Hide()
		RestoreSkillUps(row)
		return
	end
	row.frRecipeID = recipe.recipeID
	estimateRows[row] = true
	text:SetTextColor(0.82, 0.78, 0.67)
	local value, detail = F.EstimateRowText(row.frRecipeID)
	text:SetText(value)
	row.frEstimateDetail = detail
	local rowProfit = F.EstimateProfit(detail)
	if rowProfit ~= nil then
		if rowProfit > 0 then text:SetTextColor(0.2, 1, 0.2)
		elseif rowProfit < 0 then text:SetTextColor(1, 0.25, 0.25)
		else text:SetTextColor(0.82, 0.78, 0.67) end
	else text:SetTextColor(0.82, 0.78, 0.67) end
	UpdateChanceText(row, detail)
	LayoutEstimateRow(row)
	if not row.frEstimateTooltipHooked then
		row.frEstimateTooltipHooked = true
		row:HookScript("OnEnter", function(self)
			if not self.frEstimateDetail or not GameTooltip:IsOwned(self) then return end
			local d = self.frEstimateDetail
			local firstLine = F.USE_LOCALIZED_TOOLTIP_FONT and GameTooltip:NumLines() + 1
			GameTooltip:AddLine(L["Craft estimate"], 1, 0.82, 0)
			if d.cost ~= nil then GameTooltip:AddLine((d.metric.costComplete and L["One craft: "] or L["Known craft cost subtotal: "]) .. ns.Crafting.GoldText(d.cost), 1, 1, 1) end
			if d.chance ~= nil then GameTooltip:AddLine(ns.Format("Skill-up chance: %d%% estimate", math.floor(d.chance * 100 + 0.5)), 0.7, 0.9, 1) end
			if d.chance == nil and d.blockedRequirement then
				GameTooltip:AddLine((d.state == "level" and L["Requires character level %d"] or L["Requires profession skill %d"]):format(d.blockedRequirement), 1, 0.25, 0.25)
			end
			if d.state == "cap" then GameTooltip:AddLine(L["Profession capped: raise your skill cap to gain skill."], 1, 0.75, 0.4, true) end
			local m = d.metric
			if d.mode == "chance" and m.sortChance ~= nil then
				GameTooltip:AddLine(ns.Format("Sort estimate: %d%%; learning requirements still apply.", math.floor(m.sortChance * 100 + 0.5)), 1, 1, 1, true)
			end
			if d.chance == nil and not d.blockedRequirement and d.state then
				GameTooltip:AddLine(skillUnavailableReasons[d.state] or L["Estimate unavailable"], 1, 0.6, 0.4, true)
			end
			if FR.PerSkillUp(d.mode) and FR.BlockedSkillEstimate(m) then
				GameTooltip:AddLine(L["Shows the amount per craft until you meet the learning requirements."], 0.8, 0.8, 0.8, true)
			end
			if d.mode == "skillCost" then
				GameTooltip:AddLine(d.perSkillUp and L["Full craft cost divided by skill-up chance; lowest expected cost first."] or L["Full craft cost; lowest cost first."], 0.8, 0.8, 0.8, true)
				if d.perSkillUp and m.skillCost ~= nil then
					GameTooltip:AddLine(L["Expected cost per skill-up: "] .. ns.Crafting.GoldText(m.skillCost), 1, 1, 1)
				end
				if d.perSkillUp then GameTooltip:AddLine(L["Uses unrounded chance; actual skill gains can vary."], 0.8, 0.8, 0.8, true) end
			elseif d.mode ~= "categories" and d.mode ~= "chance" then
				local profitMode = F.IsProfitSortMode(d.mode)
				local percentMode = d.mode == "profitPercent"
				local recoveryMode = (percentMode or d.mode == "profit") and "auctionCost" or d.mode == "deProfit" and "deCost" or d.mode == "vendorProfit" and "vendorCost" or d.mode == "bestProfit" and "bestCost" or d.mode
				if percentMode then
					GameTooltip:AddLine(L["Estimated AH profit divided by craft cost. Highest percentage first."], 1, 1, 1, true)
				elseif profitMode then
					GameTooltip:AddLine(L["Output value minus craft cost; highest profit first, then highest skill-up chance"], 0.8, 0.8, 0.8)
					GameTooltip:AddLine(L["Positive values mean profit. Values cover one whole craft."], 0.8, 0.8, 0.8, true)
				else
					GameTooltip:AddLine(d.perSkillUp and L["Output value minus craft cost, divided by skill-up chance. Highest expected net gold first."] or L["Output value minus craft cost. Highest net gold first."], 1, 1, 1, true)
					GameTooltip:AddLine(L["Positive values show a gain. Negative values show a loss."], 0.8, 0.8, 0.8, true)
				end
				local reasons = { soulbound = L["output is soulbound"], itemdata = L["output item data is loading"],
					auction = L["auction price missing"], cost = L["reagent cost is incomplete"], nooutput = L["craft has no output item"],
					unsellable = L["output has no vendor sell value"], profile = L["no supported disenchant profile"],
					unsupported = L["disenchant profile is unresolved"], excluded = L["output cannot be disenchanted"],
					ineligible = L["output cannot be disenchanted"] }
				for _, entry in ipairs({
					{ "vendorCost", L["Vendor"], m.vendorValue, m.vendorState, nil },
					{ "auctionCost", "AH", m.outputValue, m.profitState, m.outputAuctionCut },
					{ "deCost", "DE", m.deValue, m.deProfitState, m.deAuctionCut },
				}) do
					if recoveryMode == entry[1] or recoveryMode == "bestCost" then
						local label, recovery, state, cut = entry[2], entry[3], entry[4], entry[5]
						if m[entry[1]] ~= nil then
							local cutText = cut ~= nil and (L[" (after 5% cut: -"] .. ns.Crafting.GoldText(cut) .. ")") or ""
							GameTooltip:AddLine(label .. L[" output value: "] .. ns.Crafting.GoldText(recovery) .. cutText, 1, 1, 1)
						else GameTooltip:AddLine(label .. L[" unavailable: "] .. (reasons[state] or L["unknown data"]), 1, 0.5, 0.4, true) end
					end
				end
				if percentMode and m.profitPercent ~= nil then
					GameTooltip:AddLine(L["Estimated AH profit: "] .. CompactProfitPercent(m.profitPercent), 1, 1, 1)
				end
				local net = percentMode and m.profit or m[d.mode]
				if net ~= nil then
					if not profitMode then net = -net end
					GameTooltip:AddLine((profitMode and L["Estimated profit: "] or L["Net gold per craft: "]) .. MoneySign(net, true) .. ns.Crafting.GoldText(math.abs(net)), 1, 1, 1)
				end
				if d.perSkillUp then
					local expected = RecoveryGold(d.mode, m)
					if expected ~= nil then
						GameTooltip:AddLine(L["Net gold per skill-up: "] .. MoneySign(expected, true) .. ns.Crafting.GoldText(math.abs(expected)), 1, 1, 1)
					end
					GameTooltip:AddLine(L["Uses unrounded chance and assumes the estimated return on each craft. Actual skill gains can vary."], 0.8, 0.8, 0.8, true)
				end
				if recoveryMode == "bestCost" then
					GameTooltip:AddLine(L["Best available return: "] .. (m.bestSource and L[m.bestSource] or L["Unavailable"]) .. L["; unavailable estimates are skipped."], 0.8, 0.8, 0.8, true)
				end
				if m.masterChefRank and m.masterChefRank > 0 then
					GameTooltip:AddLine(ns.Format("Master Chef · Rank %d/5 (+%d%% chance for +1 item)",
						m.masterChefRank, math.floor((m.masterChefBonus or 0) * 100 + 0.5)), 0.35, 1, 0.35)
				end
				if recoveryMode == "auctionCost" or recoveryMode == "bestCost" then
					GameTooltip:AddLine(L["Uses listed AH prices; sales are not guaranteed."], 1, 0.75, 0.4, true)
					if m.outputSource then
						local sourceLabel = m.outputSource == "AH scan" and L["AH scan"] or m.outputSource
						GameTooltip:AddLine(L["AH price source: "] .. sourceLabel, 0.8, 0.8, 0.8)
					end
					if m.outputAge then GameTooltip:AddLine(ns.Format("Auction scan age: %s days", m.outputAge), 0.8, 0.8, 0.8) end
				end
				if recoveryMode == "deCost" or recoveryMode == "bestCost" then
					GameTooltip:AddLine(L["DE uses estimated Classic baseline yields for WoW Forever."], 0.8, 0.8, 0.8, true)
				end
				if recoveryMode ~= "vendorCost" then
					if ns.Crafting.AuctionCutEnabled and ns.Crafting.AuctionCutEnabled() then
						GameTooltip:AddLine(L["Includes 5% faction AH cut; listing deposits are refunded on sale."], 0.8, 0.8, 0.8, true)
					else
						GameTooltip:AddLine(L["Auction values are before the 5% AH cut; deposits are refunded on sale."], 0.8, 0.8, 0.8, true)
					end
				end
				if F.IsLinkedView() then GameTooltip:AddLine(L["Reagent cost uses the viewing character's available estimates"], 0.8, 0.8, 0.8) end
				if m.masterChefUnconfirmed then F.AddCampingMasterChefNotice(GameTooltip) end
			end
			for _, line in ipairs(d.lines or {}) do GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true) end
			for _, item in ipairs(d.missing or {}) do GameTooltip:AddLine(L["Missing price: "] .. item, 1, 0.4, 0.4) end
			if firstLine then F.ApplyLocalizedTooltipFonts(GameTooltip, firstLine) end
			GameTooltip:Show()
		end)
		row:HookScript("OnLeave", GameTooltip_Hide)
	end
end

function F.SkillKeys(recipeInfo)
	local data = ns.Recipes[recipeInfo.recipeID]
	if data then
		local meta = data.meta
		if meta and meta.levelRequired then
			return meta.requirementKnown and meta.levelRequired or nil
		end
		return F.RequiredSkill(recipeInfo.recipeID)
	end
	local required = recipeInfo.requiredSkill
	if type(required) == "number" and required > 0 then return required end
end

-- Preserve category order and padding; mix learned and missing recipes by
-- learning requirement, highest first, with unknown requirements last.
function F.LevelSortComparator(lhs, rhs)
	local lhsData, rhsData = lhs:GetData(), rhs:GetData()
	local lc, rc = lhsData.categoryInfo, rhsData.categoryInfo
	if lc or rc then
		if lc and not rc then return true end
		if rc and not lc then return false end
		if lc.categoryID == -1 or rc.categoryID == -1 then return lc.categoryID == -1 and rc.categoryID ~= -1 end
		if lc.uiOrder ~= rc.uiOrder then return lc.uiOrder < rc.uiOrder end
		return strcmputf8i(lc.name, rc.name) < 0
	end
	local lr, rr = lhsData.recipeInfo, rhsData.recipeInfo
	if not lr or not rr then return (lhsData.order or 0) < (rhsData.order or 0) end
	local left, right = F.SkillKeys(lr), F.SkillKeys(rr)
	if left ~= right then
		if left == nil then return false end
		if right == nil then return true end
		return left > right
	end
	local names = strcmputf8i(lr.name or "", rr.name or "")
	if names ~= 0 then return names < 0 end
	return lr.recipeID < rr.recipeID
end

function F.CompareMetric(a, b)
	if a == nil and b == nil then return nil end
	if a == nil then return false end
	if b == nil then return true end
	if a ~= b then return a < b end
	return nil
end

function F.MetricSortComparator(lhs, rhs)
	local ld, rd = lhs:GetData(), rhs:GetData()
	local lr, rr = ld and ld.recipeInfo, rd and rd.recipeInfo
	if not lr then return false end
	if not rr then return true end
	local lm, rm = S.sortMetrics[lr.recipeID], S.sortMetrics[rr.recipeID]
	local mode = S.sortComparatorMode
	local result
	-- Compare costs ascending. Recovery rows show the equivalent net gold with the opposite sign.
	-- Compare displayed percentages only after the selected monetary value ties.
	local chanceA, chanceB = F.SortChanceKey(mode, lm), F.SortChanceKey(mode, rm)
	if mode == "chance" then
		result = F.CompareMetric(chanceA, chanceB)
		if result ~= nil then return result end
		result = F.CompareMetric(lm and lm.costComplete and lm.cost or nil, rm and rm.costComplete and rm.cost or nil)
	elseif F.IsProfitSortMode(mode) then
		result = F.CompareMetric(lm and lm[mode] and -lm[mode], rm and rm[mode] and -rm[mode])
	else
		result = F.CompareMetric(FR.SortMetricValue(mode, lm), FR.SortMetricValue(mode, rm))
	end
	if result ~= nil then return result end
	if mode ~= "chance" then
		result = F.CompareMetric(chanceA, chanceB)
		if result ~= nil then return result end
	end
	local names = strcmputf8i(lr.name or "", rr.name or "")
	if names ~= 0 then return names < 0 end
	return lr.recipeID < rr.recipeID
end

