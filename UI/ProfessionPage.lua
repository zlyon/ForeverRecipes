-- ForeverRecipes | UI/ProfessionPage.lua
-- ProfessionsFrame.CraftingPage post-hooks (HookPage), Filter/Sort reset integration,
-- recipe mode indicator, and deferred combat-safe row/detail refresh helpers.

local ADDON, ns = ...
local L = ns.L
local FR, S, F = ns.FR, ns.state, ns.internal

function FR.TryNative(page, recipeInfo, origSelect, ...)
	if ForeverRecipesDB and ForeverRecipesDB.noNative then return false end
	local ok, real = pcall(C_TradeSkillUI.GetRecipeInfo, recipeInfo.recipeID)
	if not ok or type(real) ~= "table" or not real.recipeID then return false end
	F.HideForeverPanel(page)
	local ok3, err = pcall(FR.CallNative, origSelect, page, real, ...)
	if not ok3 then
		if ForeverRecipesDB and ForeverRecipesDB.debug then F.Print("native form failed:", err) end
		return false
	end
	if ForeverRecipesDB and ForeverRecipesDB.debug then F.Print("native form ok for", recipeInfo.name) end
	return true
end
local sortResetHooked = setmetatable({}, { __mode = "k" })
local filterOverlayByDropdown = setmetatable({}, { __mode = "k" })
local filterOpenHooked = setmetatable({}, { __mode = "k" })
local modeIndicatorBySearch = setmetatable({}, { __mode = "k" })

-- Custom sorts, appearance filters and saved ranges enable the native reset action.
local function ForeverDefaultFilters()
	local api, professions = C_TradeSkillUI, Professions
	if not (api and professions) then return end
	for _, key in ipairs({ "GetDefaultShowUnlearned", "GetNewestKnownProfessionInfo", "GetProfessionInfo", "AreAllSourcesUnfiltered" }) do
		if type(professions[key]) ~= "function" then return end
	end
	-- Forever resets unlearned to false; the shared native checker requires true.
	if professions.GetDefaultShowUnlearned() ~= false then return end
	for _, key in ipairs({ "GetShowUnlearned", "GetShowLearned", "GetOnlyShowMakeableRecipes",
		"GetOnlyShowSkillUpRecipes", "GetOnlyShowFirstCraftRecipes", "AreAnyInventorySlotsFiltered", "AnyRecipeCategoriesFiltered" }) do
		if type(api[key]) ~= "function" then return end
	end
	local newest = professions.GetNewestKnownProfessionInfo()
	local current = professions.GetProfessionInfo()
	local defaultSkillLine = not newest or (current and (current.professionID == newest.professionID
		or (current.parentProfessionID and current.parentProfessionID == newest.professionID)))
	return not not (defaultSkillLine and api.GetShowUnlearned() == false and api.GetShowLearned()
		and not api.GetOnlyShowMakeableRecipes() and not api.GetOnlyShowSkillUpRecipes()
		and not api.GetOnlyShowFirstCraftRecipes() and not api.AreAnyInventorySlotsFiltered()
		and not api.AnyRecipeCategoriesFiltered() and professions.AreAllSourcesUnfiltered())
end

local function AddonFiltersAreDefault()
	if F.IsLinkedView() then return true end
	return F.RequestedSortMode() == "categories" and not F.ActiveAppearanceFilter()
		and FR.RecipeFilters.RangesAreDefault() and not FR.RecipeFilters.Binding()
		and not (FR.RecipeFilters.RecipeItemBinding and FR.RecipeFilters.RecipeItemBinding())
		and not (FR.RecipeFilters.OnlyFavoritesEnabled and FR.RecipeFilters.OnlyFavoritesEnabled())
		and not (ForeverRecipesDB and ForeverRecipesDB.onlyCraftsmansWrits == true and F.ProfessionHasCraftsmansWrits and F.ProfessionHasCraftsmansWrits(S.currentLine))
		and not (ForeverRecipesDB and ForeverRecipesDB.seasonalFilter ~= nil)
		and not F.LearnedCategoriesFirst()
		and not (ForeverRecipesDB and ForeverRecipesDB.ignoreVendorReagents)
		and not (F.HasSessionNativeFilters and F.HasSessionNativeFilters())
end

local function SyncFilterResetButton(dropdown, allowNativeFallback)
	local reset = dropdown and dropdown.ResetButton
	if not reset then return end
	if InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()
		and InCombatLockdown and InCombatLockdown() then return end
	local foreverDefault = ForeverDefaultFilters()
	if foreverDefault ~= nil then
		reset:SetShown(not (foreverDefault and AddonFiltersAreDefault()))
		return
	end
	if allowNativeFallback and type(dropdown.ValidateResetState) == "function"
		and not (InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()) then
		pcall(dropdown.ValidateResetState, dropdown)
		return
	end
	local isDefault = (not reset:IsShown()) and AddonFiltersAreDefault()
	reset:SetShown(not isDefault)
end

local function HookFilterSortReset(page, rebuild)
	local dropdown = page.RecipeList and page.RecipeList.FilterDropdown
	local reset = dropdown and dropdown.ResetButton
	if not reset or not reset.HookScript or sortResetHooked[reset] then return end
	sortResetHooked[reset] = true
	-- Keep Blizzard's reset callback intact; extend only the native X click.
	reset:HookScript("OnClick", function()
		if F.IsLinkedView() then return end
		local previous = F.RequestedSortMode()
		local appearance = F.RequestedAppearanceFilter()
		local bindingChanged = FR.RecipeFilters.Binding() ~= nil
		local recipeBindingChanged = FR.RecipeFilters.RecipeItemBinding and FR.RecipeFilters.RecipeItemBinding() ~= nil
		local favoritesChanged = FR.RecipeFilters.OnlyFavoritesEnabled and FR.RecipeFilters.OnlyFavoritesEnabled()
		local writsChanged = ForeverRecipesDB and ForeverRecipesDB.onlyCraftsmansWrits == true
			and F.ProfessionHasCraftsmansWrits and F.ProfessionHasCraftsmansWrits(S.currentLine)
		local seasonalChanged = ForeverRecipesDB and ForeverRecipesDB.seasonalFilter ~= nil
		local rangesChanged = not FR.RecipeFilters.RangesAreDefault()
		local categoriesChanged = F.LearnedCategoriesFirst()
		local materialsChanged = ForeverRecipesDB and ForeverRecipesDB.ignoreVendorReagents
		local sessionChanged = F.HasSessionNativeFilters and F.HasSessionNativeFilters()
		ForeverRecipesDB = ForeverRecipesDB or {}
		F.SetSortMode("categories")
		F.SetLearnedCategoriesFirst(false)
		ForeverRecipesDB.ignoreVendorReagents = nil
		if FR.MaterialFilter then FR.MaterialFilter.Sync() end
		if F.ClearSessionNativeFilters then F.ClearSessionNativeFilters() end
		ForeverRecipesDB.bindingFilter = nil
		ForeverRecipesDB.recipeBindingFilter = nil
		ForeverRecipesDB.onlyFavorites = nil
		if writsChanged then ForeverRecipesDB.onlyCraftsmansWrits = nil end
		ForeverRecipesDB.seasonalFilter = nil
		FR.RecipeFilters.ClearRanges()
		FR.RecipeFilters.UpdateControls()
		if FR.GamepadFilterMenu and FR.GamepadFilterMenu.Hide then FR.GamepadFilterMenu:Hide() end
		if previous ~= "categories" or appearance or rangesChanged or categoriesChanged or materialsChanged
			or sessionChanged or bindingChanged or recipeBindingChanged or favoritesChanged or seasonalChanged or writsChanged then rebuild() end
		if dropdown and C_Timer and C_Timer.After then
			C_Timer.After(0, function() SyncFilterResetButton(dropdown, true) end)
		end
	end)
	-- Keep FilterDropdown.isDefaultCallback Blizzard-owned in all UI modes so
	-- ProfessionsFrame:Show -> CraftingPage:Init -> ValidateResetState stays
	-- taint-free and never propagates taint into UIParentPanelManager.
	if type(dropdown.ValidateResetState) == "function" then
		hooksecurefunc(dropdown, "ValidateResetState", function()
			SyncFilterResetButton(dropdown, false)
		end)
	end
end

local function RecipeModeIndicator()
	if F.IsLinkedView() then return end
	local appearance = F.ActiveAppearanceFilter()
	if appearance then
		for _, option in ipairs(F.APPEARANCE_FILTERS) do if option[1] == appearance then return L["Appearance"], option[2] end end
	end
	local mode = F.ActiveSortMode()
	if mode == "categories" then return end
	for _, option in ipairs(F.SORT_CHOICES) do
		if option[1] == mode then
			local label = option[2]
			if FR.PerSkillUp(mode) then
				local labels = { skillCost = L["Craft cost"], vendorCost = L["Vendor net cost"], auctionCost = L["AH net cost"], deCost = L["DE net cost"], bestCost = L["Best net cost"] }
				label = labels[mode] .. L[" per skill-up"]
			end
			return FR.PerSkillUp(mode) and L["Per skill-up"] or F.IsChanceSortMode(mode) and L["Skill-up"] or L["Profit"], label
		end
	end
end

local searchTipsHooked = setmetatable({}, { __mode = "k" })
local searchTipsTooltip

function F.HideSearchTipsTooltip()
	if searchTipsTooltip and searchTipsTooltip:IsShown() then
		searchTipsTooltip:Hide()
	end
end

local function LayoutSearchTipsTooltip(tip, search, filterBtn, showShiftHint)
	local padX, padY = 10, 10
	local width = 280
	local left = search.GetLeft and search:GetLeft()
	local right = (filterBtn and filterBtn.GetRight and filterBtn:GetRight()) or (search.GetRight and search:GetRight())
	if type(left) == "number" and type(right) == "number" and not F.IsSecretValue(left) and not F.IsSecretValue(right) then
		local span = right - (left - 5)
		if span >= 120 then width = span end
	end
	local textWidth = math.max(100, width - padX * 2)
	local y = padY
	local function PlaceLine(fs, gapAfter)
		fs:ClearAllPoints()
		fs:SetPoint("TOPLEFT", tip, "TOPLEFT", padX, -y)
		fs:SetWidth(textWidth)
		local h = math.ceil(fs:GetStringHeight() or 12)
		y = y + h + (gapAfter or 3)
	end
	PlaceLine(tip.title, 6)
	PlaceLine(tip.line1, 1)
	PlaceLine(tip.example1, 6)
	PlaceLine(tip.line2, 1)
	PlaceLine(tip.example2, showShiftHint and 6 or 7)
	if showShiftHint then
		tip.shiftLine:Show()
		PlaceLine(tip.shiftLine, 7)
	else
		tip.shiftLine:Hide()
	end
	if tip.divider then
		tip.divider:ClearAllPoints()
		tip.divider:SetPoint("TOPLEFT", tip, "TOPLEFT", padX, -y)
		tip.divider:SetPoint("TOPRIGHT", tip, "TOPRIGHT", -padX, -y)
		y = y + 7
	end
	PlaceLine(tip.footer, 0)
	tip:SetHeight(y + padY)
end

local function ShowSearchTipsTooltip(search, filterBtn)
	if ForeverRecipesDB and ForeverRecipesDB.showSearchTips == false then return end
	if F.IsLinkedView and F.IsLinkedView() then return end
	if not searchTipsTooltip then
		local f = CreateFrame("Frame", "ForeverRecipesSearchTipsTooltip", UIParent, "BackdropTemplate")
		-- Keep persistent search help below active hovers while the edit box has focus.
		f:SetFrameStrata("FULLSCREEN_DIALOG")
		f:SetClampedToScreen(true)
		f:EnableMouse(false)
		f:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 16,
			insets = { left = 4, right = 4, top = 4, bottom = 4 },
		})
		f:SetBackdropColor(0.02, 0.02, 0.03, 0.94)
		f:SetBackdropBorderColor(0.65, 0.5, 0.25, 1)
		local function MakeLine(fontObject, r, g, b)
			local fs = f:CreateFontString(nil, "OVERLAY", fontObject)
			fs:SetJustifyH("LEFT")
			fs:SetWordWrap(true)
			fs:SetTextColor(r, g, b)
			return fs
		end
		f.title = MakeLine("GameTooltipHeaderText", 1, 0.82, 0)
		f.line1 = MakeLine("GameTooltipText", 1, 1, 1)
		f.example1 = MakeLine("GameTooltipText", 0.36, 0.84, 0.36)
		f.line2 = MakeLine("GameTooltipText", 1, 1, 1)
		f.example2 = MakeLine("GameTooltipText", 0.36, 0.84, 0.36)
		f.shiftLine = MakeLine("GameTooltipText", 1, 1, 1)
		f.divider = f:CreateTexture(nil, "ARTWORK")
		f.divider:SetHeight(1)
		f.divider:SetColorTexture(0.55, 0.45, 0.25, 0.55)
		f.footer = MakeLine("GameTooltipText", 0.68, 0.68, 0.68)
		searchTipsTooltip = f
	end
	local tip = searchTipsTooltip
	local isGamepad = InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled() == true
	local showShiftHint = not isGamepad
	local setText = F.USE_LOCALIZED_TOOLTIP_FONT and F.SetTooltipFieldText or function(field, text) field:SetText(text) end
	setText(tip.title, L["Search tips"], GameTooltipHeaderText)
	setText(tip.line1, L["• |cffffd100Text:|r Recipe, reagent, category, specialization, or currency"], GameTooltipText)
	local exampleCurrency = F.VendorPaymentInfo({ kind = "currency", id = 3402, name = "Merchant's Favor" })
	setText(tip.example1, ns.Format("  |cff999999Example:|r Campfire, Runecloth, Camping, Armorsmith, %s", exampleCurrency), GameTooltipText)
	setText(tip.line2, L["• |cffffd100\"Quotes\":|r Recipe title only"], GameTooltipText)
	setText(tip.example2, L["  |cff999999Example:|r \"Runecloth\""], GameTooltipText)
	if showShiftHint then
		setText(tip.shiftLine, L["• |cffffd100Shift + Left-Click|r a recipe or reagent to search for it."], GameTooltipText)
	end
	setText(tip.footer, L["Hide this tooltip under |cff66ccffFilter > Options > QoL|r."], GameTooltipText)
	tip:ClearAllPoints()
	tip:SetPoint("BOTTOMLEFT", search, "TOPLEFT", -5, 6)
	tip:SetPoint("BOTTOMRIGHT", filterBtn or search, "TOPRIGHT", 0, 6)
	LayoutSearchTipsTooltip(tip, search, filterBtn, showShiftHint)
	tip:Show()
end

local function HookSearchTips(page, search)
	if not search or not search.HookScript or searchTipsHooked[search] then return end
	searchTipsHooked[search] = true
	local filterBtn = page.RecipeList and page.RecipeList.FilterDropdown
	search:HookScript("OnEditFocusGained", function(self) ShowSearchTipsTooltip(self, filterBtn) end)
	search:HookScript("OnEditFocusLost", function()
		F.HideSearchTipsTooltip()
		if C_Timer and C_Timer.After and FR.FlushSearchNativeHydrate then
			C_Timer.After(0, function()
				if page and page:IsVisible() then FR.FlushSearchNativeHydrate(page) end
			end)
		end
	end)
	search:HookScript("OnHide", function() F.HideSearchTipsTooltip() end)
end

local nativeOutputShiftHooked = setmetatable({}, { __mode = "k" })

local function HookNativeOutputShiftSearch(page)
	local outputIcon = page and page.SchematicForm and page.SchematicForm.OutputIcon
	if not outputIcon or not outputIcon.HookScript or nativeOutputShiftHooked[outputIcon] then return end
	nativeOutputShiftHooked[outputIcon] = true
	-- SchematicForm:Init calls SetScript("OnClick") on OutputIcon, which clears
	-- OnClick HookScripts; HookScript("OnMouseUp") persists cleanly without taint.
	outputIcon:HookScript("OnMouseUp", function(self, button)
		if button ~= "LeftButton" or (self.IsMouseOver and not self:IsMouseOver()) then return end
		if F.IsLinkedView and F.IsLinkedView() then return end
		if F.IsNativeSchematicMasked and F.IsNativeSchematicMasked() then return end
		local isShift = (IsModifiedClick and IsModifiedClick("CHATLINK")) or (IsShiftKeyDown and IsShiftKeyDown())
		if not isShift then return end
		if ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow() then return end
		if (_G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown())
			or (_G.AuctionFrame and _G.AuctionFrame:IsShown()) then return end
		local searchBox = page.RecipeList and page.RecipeList.SearchBox
		if not (searchBox and searchBox.SetText) then return end
		local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
		if focus and focus ~= searchBox then return end
		local spell = S.currentSpell
		if not spell then return end
		local data = ns.Recipes and ns.Recipes[spell]
		local itemID = data and data[4] and data[4][1]
		local name = itemID and C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
		if not name and C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
			local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, spell)
			if ok and info and type(info.name) == "string" and info.name ~= "" then name = info.name end
		end
		if not name then
			name = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spell))
				or (ns.RecipeNames and ns.RecipeNames[spell])
		end
		if name and name ~= "" then
			C_Timer.After(0, function()
				if page and page:IsVisible() and searchBox and searchBox.SetText then
					searchBox:SetText(name)
					if FR.ScrollList and FR.ScrollList.QueueSearchRefresh then
						FR.ScrollList.QueueSearchRefresh(page)
					end
				end
			end)
		end
	end)
end

local function UpdateRecipeModeIndicator(page)
	local search = page.RecipeList and page.RecipeList.SearchBox
	if not search then return end
	HookSearchTips(page, search)
	HookNativeOutputShiftSearch(page)
	local indicator = modeIndicatorBySearch[search]
	if not indicator then
		indicator = CreateFrame("Button", nil, search, "UIPanelButtonTemplate")
		modeIndicatorBySearch[search] = indicator
		if type(SmartNavigation_MarkFrameIgnored) == "function" and not (InCombatLockdown and InCombatLockdown()) then
			pcall(SmartNavigation_MarkFrameIgnored, indicator)
		end
		indicator:SetFrameLevel(search:GetFrameLevel() + 2)
		indicator:SetPoint("RIGHT", search, "RIGHT", 0, 0)
		indicator:EnableMouse(true)
		indicator.label = indicator:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		indicator.label:SetText(L["Appearance"])
		indicator.label:SetTextColor(1, 0.82, 0)
		local close = CreateFrame("Button", nil, indicator, "UIResetButtonTemplate")
		indicator.close = close
		close:SetPoint("RIGHT", indicator, "RIGHT", -1, 0)
		close:Show()
		indicator.label:SetPoint("RIGHT", close, "LEFT", -1, 0)
		indicator.insets = { search:GetTextInsets() }
		local clear = search.clearButton
		if clear then
			indicator.clearPoints = {}
			for i = 1, clear:GetNumPoints() do indicator.clearPoints[i] = { clear:GetPoint(i) } end
		end
		local function SetHovered(hovered)
			if hovered then
				indicator:LockHighlight()
				close:LockHighlight()
				indicator.label:SetTextColor(1, 1, 1)
			else
				indicator:UnlockHighlight()
				close:UnlockHighlight()
				indicator.label:SetTextColor(1, 0.82, 0)
			end
		end
		local function HideTooltip()
			SetHovered(false)
			F.HideOwnTooltip(indicator)
		end
		local function ShowTooltip()
			local label, detail = RecipeModeIndicator()
			if not label then return end
			SetHovered(true)
			local tip = F.OwnTooltip(indicator, "ANCHOR_RIGHT")
			if not tip then return end
			tip:SetText(label .. L[" mode"], 1, 0.82, 0)
			tip:AddLine(detail, 1, 1, 1)
			tip:AddLine(L["Other recipes may be hidden. Click to restore Categories."], 0.82, 0.82, 0.82, true)
			if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(tip, 1) end
			tip:Show()
		end
		indicator:SetScript("OnEnter", ShowTooltip)
		indicator:SetScript("OnLeave", HideTooltip)
		indicator:SetScript("OnHide", HideTooltip)
		close:SetScript("OnEnter", ShowTooltip)
		close:SetScript("OnLeave", HideTooltip)
		local function ResetMode()
			F.SetSortMode("categories")
			HideTooltip()
			UpdateRecipeModeIndicator(page)
			if FR.Rebuild then FR.Rebuild() end
		end
		indicator:SetScript("OnClick", ResetMode)
		close:SetScript("OnClick", ResetMode)
		search:HookScript("OnShow", function() UpdateRecipeModeIndicator(page) end)
	end
	local label = RecipeModeIndicator()
	local active = label ~= nil
	indicator.label:SetText(label or "")
	local width = math.ceil(indicator.label:GetStringWidth()) + 32
	local height = search.Left and search.Left:GetHeight() or search:GetHeight()
	if height <= 0 then height = search:GetHeight() end
	indicator:SetSize(width, height)
	indicator.close:SetSize(math.min(20, height), math.min(20, height))
	local insets = indicator.insets
	local rightInset = insets[2] + (active and width + 4 or 0)
	if indicator.lastRightInset ~= rightInset then
		indicator.lastRightInset = rightInset
		search:SetTextInsets(insets[1], rightInset, insets[3], insets[4])
	end
	local clear = search.clearButton
	if clear and indicator.clearPoints then
		clear:ClearAllPoints()
		if active then
			clear:SetPoint("RIGHT", indicator, "LEFT", -4, 0)
		else
			for _, point in ipairs(indicator.clearPoints) do clear:SetPoint(unpack(point)) end
		end
	end
	indicator:SetShown(active)
	-- Clearing a custom mode does not generate a native menu response.
	local dropdown = page.RecipeList.FilterDropdown
	if dropdown then SyncFilterResetButton(dropdown, true) end
end

-- Change this ID only when there is a new player-facing announcement to show.
function FR.DeferDiagnosticRowRefresh(page)
	if page and InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled()
		and InCombatLockdown and InCombatLockdown() then
		FR.pendingRecipeRows = page
		return true
	end
	return false
end
function FR.RefreshDiagnosticRows(page)
	if FR.DeferDiagnosticRowRefresh(page) then return end
	FR.pendingRecipeRows = nil
	if page ~= FR.page or not page:IsVisible() then return end
	local box = page.RecipeList.ScrollBox
	for _, row in pairs(box:GetFrames()) do
		local node = row.GetElementData and row:GetElementData()
		if node then F.DecorateEstimateRow(FR, row, node) end
	end
end
function FR.FlushDiagnosticRows()
	local page = FR.pendingRecipeRows
	if page then FR.RefreshDiagnosticRows(page) end
end

-- Trial41: paint native-recipe details without rebuilding native lists.
function FR.RefreshDiagnosticDetails(page, recipeInfo)
	if page ~= FR.page then return end
	if FR.DeferDiagnosticRowRefresh(page) then
		if S.slider then F.HidePanelTooltip(S.slider.requirementRow) end
		if S.sourcePanel then F.HidePanelTooltip(S.sourcePanel) end
		F.CloseSpecializationPicker()
		FR.pendingRecipeDetails = page
		return
	end
	FR.pendingRecipeDetails = nil
	if not page:IsVisible() then return end
	if FR.GatheringPanel and FR.GatheringPanel.Selected() and not F.IsLinkedView() then
		FR.GatheringPanel.Refresh(page)
		return
	end
	if F.IsLinkedView() then
		F.UpdateSlider(page, recipeInfo and recipeInfo.recipeID)
		return
	end
	S.currentSpell = recipeInfo and recipeInfo.recipeID
	FR.Favorites.UpdateDetails(page, recipeInfo, (S.panel and S.panel:IsShown()) and S.panel or nil)
	F.UpdateSlider(page, S.currentSpell)
end
function FR.FlushDiagnosticDetails()
	local page = FR.pendingRecipeDetails
	if page then
		if FR.DeferDiagnosticRowRefresh(page) then return end
		FR.pendingRecipeDetails = nil
		if page == FR.page and page:IsVisible() then
			local info = (S.panel and S.panel:IsShown() and S.panel.frRecipeInfo)
				or (page.SchematicForm and page.SchematicForm.GetRecipeInfo and page.SchematicForm:GetRecipeInfo())
			FR.RefreshDiagnosticDetails(page, info)
		end
	end
end

-- Trial61: lazy visible estimates, chunked row creation (zero open freeze), scrollbar padding, cursor clamping.
function F.HookPage()
	if S.hooked then return end
	local frame = _G.ProfessionsFrame
	local page = frame and frame.CraftingPage
	if not page or not page.Init then return end
	S.hooked = true
	if FR.WindowExpand then FR.WindowExpand.Hook() end
	local showHistory
	local function InstallFilterMenu(rebuildFn)
		local function AddFilterOptions(owner, rootDescription)
			if owner ~= page.RecipeList.FilterDropdown or F.IsLinkedView() then return end
			ForeverRecipesDB = ForeverRecipesDB or {}
			local keepOpen = MenuResponse and MenuResponse.Refresh
			rootDescription:CreateDivider()
			local heading = rootDescription:CreateTitle(L["Forever Recipes"])
			heading:AddInitializer(function(row)
				local icon = row:AttachTexture()
				icon:SetTexture("Interface\\AddOns\\ForeverRecipes\\Icon.png")
				icon:SetDrawLayer("OVERLAY")
				icon:SetAlpha(1)
				icon:SetVertexColor(1, 1, 1)
				icon:SetSize(24, 24)
				icon:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, 0)
				return F.DestinationTextWidth(row.fontString) + 32, math.ceil(row.fontString:GetStringHeight()) + 6
			end)
			rootDescription:CreateCheckbox(L["Learned"], function()
				return ForeverRecipesDB.showLearned ~= false
			end, function()
				ForeverRecipesDB.showLearned = ForeverRecipesDB.showLearned == false
				rebuildFn()
				return keepOpen
			end)
			rootDescription:CreateCheckbox(L["Missing"], function()
				return ForeverRecipesDB.showMissing ~= false
			end, function()
				ForeverRecipesDB.showMissing = ForeverRecipesDB.showMissing == false
				rebuildFn()
				return keepOpen
			end)
			local sub = rootDescription:CreateButton(L["Source"])
			local learnedFilter = sub:CreateCheckbox(L["Always show learned recipes"], function()
				return ForeverRecipesDB.alwaysShowLearned == true
			end, function()
				ForeverRecipesDB.alwaysShowLearned = not ForeverRecipesDB.alwaysShowLearned
				rebuildFn()
				return keepOpen
			end)
			if learnedFilter and learnedFilter.SetTooltip then
				learnedFilter:SetTooltip(function(tooltip)
					tooltip:AddLine(L["Always show learned recipes"])
					tooltip:AddLine(L["Keep learned recipes visible regardless of source filters."], 1, 1, 1, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Requires Learned to be checked. Crafted-item binding, appearance filters, Level/Skill ranges, search, Blizzard's filters and sort eligibility still apply."], 0.8, 0.8, 0.8, true)
				end)
			end
			sub:CreateDivider()
			for _, s in ipairs(F.SOURCE_FILTERS) do
				sub:CreateCheckbox(s.label, function()
					return FR.SourceIsChecked(s.key)
				end, function()
					FR.ToggleSourceFilter(s.key)
					rebuildFn()
					return keepOpen
				end)
			end
			sub:CreateDivider()
			sub:CreateTitle(L["Crafted item"])
			for _, choice in ipairs({
				{ false, L["All items"], L["Show recipes regardless of their crafted item's binding."] },
				{ "bop", L["BoP (Bind on pickup)"], L["Show recipes that craft bind-on-pickup items."] },
				{ "boe", L["BoE (Bind on equip)"], L["Show recipes that craft bind-on-equip items."] },
				{ "unbound", L["Unbound"], L["Show recipes that craft items with no binding."] },
			}) do
				local key, label, explanation = choice[1], choice[2], choice[3]
				local radio = sub:CreateRadio(label, function()
					return (FR.RecipeFilters.Binding() or false) == key
				end, function()
					if (FR.RecipeFilters.Binding() or false) ~= key then
						ForeverRecipesDB.bindingFilter = key or nil
						rebuildFn()
					end
					return keepOpen
				end)
				if radio and radio.SetTooltip then
					radio:SetTooltip(function(tooltip)
						tooltip:AddLine(label, 1, 0.82, 0)
						tooltip:AddLine(explanation, 1, 1, 1, true)
						if key then
							tooltip:AddLine(" ")
							tooltip:AddLine(L["Applies to learned and missing recipes. Items with unknown binding and recipes without an item output are hidden."], 0.8, 0.8, 0.8, true)
						end
						if key == "boe" or key == "unbound" then
							tooltip:AddLine(" ")
							tooltip:AddLine(L["Binding alone does not guarantee an item can be sold on the Auction House."], 0.8, 0.8, 0.8, true)
						end
					end)
				end
			end
			sub:CreateDivider()
			sub:CreateButton(L["Clear"], function()
				ForeverRecipesDB.bindingFilter = nil
				ForeverRecipesDB.sourceFilter = nil
				rebuildFn()
				return keepOpen
			end)
			local sort = rootDescription:CreateButton(L["Sort"])
			local costToggle, categoryToggle
			local function UpdateCostToggle()
				if categoryToggle and categoryToggle.SetEnabled then
					categoryToggle:SetEnabled(F.RequestedSortMode() == "categories")
				end
				if costToggle and costToggle.SetEnabled then
					costToggle:SetEnabled(not F.IsLinkedView() and FR.IsCostSortMode(F.RequestedSortMode()))
				end
			end
			for _, choice in ipairs(F.SORT_CHOICES) do
				local key, label = choice[1], choice[2]
				if key == "chance" or key == "profit" then
					if key == "profit" then
						local toggle = sort:CreateCheckbox(L["Per skill-up"], function()
							F.RequestedSortMode()
							return F.CostPerSkillUp()
						end, function()
							local mode = F.RequestedSortMode()
							if F.IsLinkedView() or not FR.IsCostSortMode(mode) then return keepOpen end
							F.SetCostPerSkillUp(not F.CostPerSkillUp())
							rebuildFn()
							return keepOpen
						end)
						costToggle = toggle
						UpdateCostToggle()
						if toggle and toggle.SetTooltip then
							toggle:SetTooltip(function(tooltip)
								tooltip:AddLine(L["Per skill-up"])
								tooltip:AddLine(L["Show estimated cost per skill point instead of per craft. Accounts for skill-up chance and the output value used by your selected cost sort."], 1, 1, 1, true)
								tooltip:AddLine(" ")
								tooltip:AddLine(L["Select a cost sort to enable this option."], 1, 1, 1, true)
							end)
						end
					end
					sort:CreateDivider()
					sort:CreateTitle(key == "chance" and L["Skill-up"] or L["Profit"])
				end
				local radio = sort:CreateRadio(label, function() return F.RequestedSortMode() == key end, function()
					if F.IsLinkedView() and F.IsChanceSortMode(key) then return keepOpen end
					F.SetSortMode(key)
					UpdateCostToggle()
					rebuildFn()
					return keepOpen
				end)
				if key == "categories" then
					categoryToggle = FR.CategoryGroups.AddOption(sort, rebuildFn, keepOpen)
					UpdateCostToggle()
				end
				if radio and radio.SetEnabled and F.IsLinkedView() and F.IsChanceSortMode(key) then
					radio:SetEnabled(false)
				end
			end
			F.AddAppearanceSortOptions(sort, function()
				UpdateCostToggle()
				rebuildFn()
			end, keepOpen)
			local options = rootDescription:CreateButton(L["Options"])
			options:CreateTitle(L["Recipe list"])
			for _, option in ipairs({
				{ "showListSkillChance", L["Skill-up chance (est.)"] },
				{ "showListCraftCost", L["Craft cost (est.)"] },
			}) do
				local key, label = option[1], option[2]
				options:CreateCheckbox(label, function() return ForeverRecipesDB[key] ~= false end, function()
					ForeverRecipesDB[key] = ForeverRecipesDB[key] == false
					F.RefreshEstimateRows()
					return keepOpen
				end)
			end
			options:CreateDivider()
			options:CreateTitle(L["Craft panel"])
			for _, option in ipairs({
				{ "showPanelDifficulty", L["Difficulty"] },
				{ "showPanelCraftCost", L["Craft cost (est.)"] },
				{ "showPanelSkillChance", L["Skill-up chance (est.)"] },
				{ "showPanelDEValue", L["DE value (est.)"] },
				{ "showPanelProfit", L["Best profit (est.)"] },
				{ "showPanelDifficultyBar", L["Difficulty bar"] },
				{ "showPanelSource", L["Source"] },
				{ "showPanelEnchantTarget", L["Enchanting target"] },
			}) do
				local key, label = option[1], option[2]
				options:CreateCheckbox(label, function() return F.PanelOptionEnabled(key) end, function()
					ForeverRecipesDB[key] = not F.PanelOptionEnabled(key)
					if S.currentSpell and page:IsVisible() then
						if S.panel and S.panel:IsShown() then F.RenderPanel(page, S.currentSpell) end
						F.UpdateSlider(page, S.currentSpell)
					end
					return keepOpen
				end)
			end
			options:CreateDivider()
			options:CreateTitle(L["Item tooltips"])
			for _, option in ipairs({
				{ "showTooltipCraftCost", L["Craft cost"] },
				{ "showTooltipDEValue", L["DE value"] },
				{ "showTooltipDEPossibilities", L["Show disenchant possibilities"] },
			}) do
				local key, label = option[1], option[2]
				options:CreateCheckbox(label, function()
					return ForeverRecipesDB[key] ~= false
				end, function()
					ForeverRecipesDB[key] = ForeverRecipesDB[key] == false
					return keepOpen
				end)
			end
			rootDescription:CreateButton(L["Changelog"], function()
				if showHistory then showHistory() end
			end)
		end
		if Menu and Menu.ModifyMenu then Menu.ModifyMenu("MENU_PROFESSIONS_FILTER", AddFilterOptions) end
	end
	if F.PROFESSION_ATTACHMENT_DISABLED then
		-- Trial27: preserve the native entry; adjust only final basic-reagent placement.
		if Professions and Professions.LayoutReagentSlots and not FR.layoutWrapped then
			FR.layoutWrapped = true
			hooksecurefunc(Professions, "LayoutReagentSlots", function(slots, container, spacingX, spacingY, stride)
				if not slots or container ~= page.SchematicForm.Reagents or stride ~= 4 then return end
				if FR.WindowExpand and FR.WindowExpand.LayoutReagents then
					FR.WindowExpand.LayoutReagents(slots, container, spacingX, spacingY)
					return
				end
				if not (GridLayoutMixin and AnchorUtil and CreateAnchor) then return end
				local layout = AnchorUtil.CreateGridLayout(GridLayoutMixin.Direction.TopLeftToBottomRight, 2, spacingX, spacingY)
				local anchor = CreateAnchor("TOPLEFT", container, "TOPLEFT", 1, -20)
				AnchorUtil.GridLayout(slots, anchor, layout)
				FR.CallNative(container.Layout, container)
			end)
		end
		FR.page = page -- Trial29: reference/callback exposure only; native Init intact.
		if not S.currentLine and page.professionInfo then
			FR.lastInfo = FR.lastInfo or page.professionInfo
			S.currentLine = F.ResolveProfessionLine(page.professionInfo)
		end
		FR.ScrollList.Attach(page)
		local searchHydrateGen = 0
		local pendingHydrate
		local pendingFastHydrate
		local restoringSearchText = false
		FR.CancelSearchNativeHydrate = function()
			searchHydrateGen = searchHydrateGen + 1
			pendingHydrate = nil
			pendingFastHydrate = nil
		end
		FR.FlushSearchNativeHydrate = function(targetPage)
			if F.IsLinkedView() or not targetPage or not targetPage:IsVisible() then return false end
			if InCombatLockdown and InCombatLockdown() then return false end
			local api = C_TradeSkillUI
			if not (api and type(api.GetRecipeItemNameFilter) == "function"
				and type(api.SetRecipeItemNameFilter) == "function") then return false end
			if api.GetRecipeItemNameFilter() == "" then return false end
			local query = F.RecipeSearchText(targetPage)
			if not query or query == "" then return false end
			local profession = S.currentLine or (FR.lastInfo and FR.lastInfo.professionID)
			searchHydrateGen = searchHydrateGen + 1
			pendingHydrate = nil
			if type(api.GetFilteredRecipeIDs) == "function" then
				local ok, ids = pcall(api.GetFilteredRecipeIDs)
				if ok and type(ids) == "table" then
					FR.ScrollList.CacheNativeSearch(profession, query, ids)
				end
			end
			local curForm = targetPage.SchematicForm and targetPage.SchematicForm.GetRecipeInfo
				and targetPage.SchematicForm:GetRecipeInfo()
			local hasOverlay = (S.panel and S.panel:IsShown())
				or (FR.GatheringPanel and FR.GatheringPanel.Selected and FR.GatheringPanel.Selected() ~= nil)
			local fastToken = {
				line = profession,
				query = query,
				skill = FR.lastInfo and FR.lastInfo.skillLevel,
				recipeID = curForm and curForm.recipeID or S.currentSpell,
				hasOverlay = hasOverlay == true,
			}
			pendingFastHydrate = fastToken
			if C_Timer and C_Timer.After then
				C_Timer.After(0.5, function()
					if pendingFastHydrate == fastToken then pendingFastHydrate = nil end
				end)
			end
			pcall(api.SetRecipeItemNameFilter, "")
			return true
		end
		FR.QueueSearchNativeHydrate = function(targetPage, query, profession, resetDebounce)
			if F.IsLinkedView() or not targetPage or not query or query == "" then return end
			local api = C_TradeSkillUI
			if not (api and type(api.GetRecipeItemNameFilter) == "function"
				and type(api.SetRecipeItemNameFilter) == "function") then return end
			if api.GetRecipeItemNameFilter() == "" then return end
			-- Avoid resetting a pending hydrate timer for the same query on background refreshes
			-- (e.g. item-data preload batches), while still debouncing active keystrokes.
			if not resetDebounce and pendingHydrate
				and pendingHydrate.query == query and pendingHydrate.line == profession then
				return
			end
			searchHydrateGen = searchHydrateGen + 1
			local gen = searchHydrateGen
			pendingHydrate = { gen = gen, query = query, line = profession }
			C_Timer.After(0.6, function()
				if gen ~= searchHydrateGen or not targetPage:IsVisible() or F.IsLinkedView() then return end
				pendingHydrate = nil
				if (InCombatLockdown and InCombatLockdown()) then return end
				if F.RecipeSearchText(targetPage) ~= query then return end
				local curLine = S.currentLine or (FR.lastInfo and FR.lastInfo.professionID)
				if profession and curLine and curLine ~= profession then return end
				FR.FlushSearchNativeHydrate(targetPage)
			end)
		end
		if Professions and type(Professions.OnRecipeListSearchTextChanged) == "function" then
			hooksecurefunc(Professions, "OnRecipeListSearchTextChanged", function()
				pendingFastHydrate = nil
				local query = F.RecipeSearchText(page)
				if not restoringSearchText then
					FR.ScrollList.CacheNativeSearch(nil, nil, nil)
					local pendingOpen = FR.navigation and FR.navigation.pendingAsyncOpen
					if pendingOpen and query ~= "" and query ~= pendingOpen.savedSearch then
						pendingOpen.savedSearch = nil
					end
				end
				if query ~= "" and FR.QueueSearchNativeHydrate then
					FR.QueueSearchNativeHydrate(page, query, S.currentLine or (FR.lastInfo and FR.lastInfo.professionID), true)
				elseif FR.CancelSearchNativeHydrate then
					FR.CancelSearchNativeHydrate()
				end
				FR.ScrollList.QueueSearchRefresh(page)
			end)
		end
		FR.Rebuild = function()
			pendingFastHydrate = nil
			UpdateRecipeModeIndicator(page)
			if page and page:IsVisible() then FR.ScrollList.Refresh(page, true) end
		end
		FR.RecipeFilters.Attach(page)
		local dropdown = page.RecipeList and page.RecipeList.FilterDropdown
		-- Use our addon-owned Filter menu in both Mouse/Keyboard and Gamepad UI via
		-- an addon-owned overlay button so Blizzard's FilterDropdown and Menu.lua are
		-- never modified or tainted (including in combat). Linked profession views
		-- hide the overlay so Blizzard's unmodified menu opens directly.
		HookFilterSortReset(page, FR.Rebuild)
		local function IsGamepadUI()
			return InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()
		end
		local filterOverlay = dropdown and filterOverlayByDropdown[dropdown]
		if dropdown and not filterOverlay then
			filterOverlay = CreateFrame("Button", nil, dropdown)
			filterOverlay:SetAllPoints(dropdown)
			if dropdown.GetFrameLevel and filterOverlay.SetFrameLevel then
				local baseLevel = dropdown:GetFrameLevel()
				filterOverlay:SetFrameLevel(baseLevel + 1)
				local resetBtn = dropdown.ResetButton
				if resetBtn and resetBtn.GetFrameLevel and resetBtn.SetFrameLevel
					and resetBtn:GetFrameLevel() <= baseLevel + 1
					and not (InCombatLockdown and InCombatLockdown()) then
					resetBtn:SetFrameLevel(baseLevel + 2)
				end
			end
			filterOverlay:EnableMouse(true)
			local hl = filterOverlay:CreateTexture(nil, "HIGHLIGHT")
			hl:SetPoint("TOPLEFT", filterOverlay, "TOPLEFT", 2, -2)
			hl:SetPoint("BOTTOMRIGHT", filterOverlay, "BOTTOMRIGHT", -2, 2)
			hl:SetColorTexture(1, 0.96, 0.85, 0.12)
			hl:SetBlendMode("ADD")
			local function OpenAddonFilter()
				if not F.IsLinkedView() then
					FR.GamepadFilterMenu:Toggle(dropdown, page, FR.Rebuild, showHistory)
				end
			end
			filterOverlay:SetScript("OnMouseDown", function(_, mouseButton)
				if mouseButton == "LeftButton" then OpenAddonFilter() end
			end)
			filterOverlayByDropdown[dropdown] = filterOverlay
		end
		if filterOverlay then filterOverlay:SetShown(not F.IsLinkedView() and not IsGamepadUI()) end
		if IsGamepadUI() and dropdown and type(dropdown.OpenMenu) == "function" and not filterOpenHooked[dropdown] then
			filterOpenHooked[dropdown] = true
			-- In Gamepad UI, the controller's Filter shortcut invokes OpenMenu directly.
			-- Intercept before origOpenMenu runs so Blizzard's MenuManager never activates
			-- a binding group (closing it from a post-hook triggers SetPreferredGamepadInteractTarget).
			-- In Mouse/Keyboard UI, filterOverlay intercepts clicks without touching dropdown.OpenMenu.
			local origOpenMenu = dropdown.OpenMenu
			dropdown.OpenMenu = function(self, ...)
				if not F.IsLinkedView() then
					FR.GamepadFilterMenu:Toggle(self, page, FR.Rebuild, showHistory)
					return
				end
				return FR.CallNative(origOpenMenu, self, ...)
			end
		end
		UpdateRecipeModeIndicator(page)
		showHistory = F.HookWhatsNew(page, frame, dropdown)
		local focusSyncQueued = false
		if type(frame.UpdateSmartNavFocus) == "function" then
			hooksecurefunc(frame, "UpdateSmartNavFocus", function()
				if focusSyncQueued or not IsGamepadUI() or not (C_Timer and C_Timer.After) then return end
				focusSyncQueued = true
				C_Timer.After(0, function()
					focusSyncQueued = false
					if not (F.IsProfessionsSmartNavActive and F.IsProfessionsSmartNavActive()) then return end
					if not (page and page:IsVisible()) or F.IsLinkedView() then return end
					if S.pendingSmartNavRefresh and F.RefreshProfessionsSmartNav and F.RefreshProfessionsSmartNav(false) then
						if F.WireGamepadDetailNav then F.WireGamepadDetailNav(page) end
					end
					if FR.ScrollList and FR.ScrollList.SyncGamepadScrollBar then
						FR.ScrollList.SyncGamepadScrollBar()
					end
				end)
			end)
		end
		frame:HookScript("OnHide", function()
			S.pendingSmartNavRefresh = nil
			local nav = FR.navigation
			local pending = nav and nav.pending
			if ((pending and pending.usingOpenRecipe) or (nav and nav.pendingAsyncOpen)) and C_Timer and C_Timer.After then
				C_Timer.After(0.5, function()
					if not frame:IsShown() then FR.navigation:Clear() end
				end)
				return
			end
			FR.navigation:Clear()
		end)
		hooksecurefunc(page, "ValidateControls", function(self)
			if FR.GatheringPanel then FR.GatheringPanel.OnNativeControlsValidated(self) end
			if S.panel and S.panel:IsShown() then F.HideCraftControls(self) end
		end)
		if page.SchematicForm and page.SchematicForm.Init then
			hooksecurefunc(page.SchematicForm, "Init", function(form, recipeInfo)
				if F.IsLinkedView() then return end
				if (S.panel and S.panel:IsShown()) or (FR.GatheringPanel and FR.GatheringPanel.Selected and FR.GatheringPanel.Selected()) then
					F.SetNativeSchematicMasked(page, true)
					return
				end
				FR.Favorites.UpdateDetails(page, recipeInfo)
				F.UpdateEnchantTarget(page)
				FR.navigation:BindNative(page)
				C_Timer.After(0, function() F.PlaceSlider(page) end)
			end)
		end
		hooksecurefunc(page, "Init", function(self, professionInfo)
			FR.FeatureGuide.QueueRefresh()
			local overlay = dropdown and filterOverlayByDropdown[dropdown]
			if overlay then overlay:SetShown(not F.IsLinkedView() and not IsGamepadUI()) end
			if F.IsLinkedView() then
				FR.lastInfo = professionInfo
				S.currentLine = F.GuessLine(professionInfo)
				if FR.GamepadFilterMenu and FR.GamepadFilterMenu.Hide then FR.GamepadFilterMenu:Hide() end
				FR.ScrollList.Refresh(self, false)
				UpdateRecipeModeIndicator(self)
				FR.RecipeFilters.UpdateControls()
				if FR.navigation and FR.navigation.UpdateBack then FR.navigation:UpdateBack() end
				FR.RefreshDiagnosticDetails(self, self.SchematicForm:GetRecipeInfo())
				return
			end
			local navigation = FR.navigation
			local prevLine = S.currentLine
			local prevSkill = FR.lastInfo and FR.lastInfo.skillLevel
			local destinationLine = F.ResolveProfessionLine(professionInfo)
			local openRecipeID = professionInfo and professionInfo.openRecipeID
			local sameProfession = prevLine ~= nil and destinationLine == prevLine
			local fast = pendingFastHydrate
			if fast then
				pendingFastHydrate = nil
				local curQuery = F.RecipeSearchText(self)
				local curForm = self.SchematicForm and self.SchematicForm.GetRecipeInfo and self.SchematicForm:GetRecipeInfo()
				local curOverlay = ((S.panel and S.panel:IsShown())
					or (FR.GatheringPanel and FR.GatheringPanel.Selected and FR.GatheringPanel.Selected() ~= nil)) == true
				local formUnchanged = (fast.hasOverlay and curOverlay)
					or (not fast.hasOverlay and not curOverlay
						and (not fast.recipeID or (curForm and curForm.recipeID == fast.recipeID)))
				if sameProfession and not openRecipeID and not navigation.pending and not navigation.selected
					and prevSkill == (professionInfo and professionInfo.skillLevel)
					and fast.line == destinationLine and fast.query == curQuery and formUnchanged
					and FR.ScrollList.SyncNativeButtonsOnly
					and FR.ScrollList.SyncNativeButtonsOnly(self, destinationLine, curQuery) then
					FR.lastInfo = professionInfo
					if fast.hasOverlay then F.SetNativeSchematicMasked(self, true) end
					if navigation.SyncSecureTargets then navigation:SyncSecureTargets() end
					return
				end
			end
			if destinationLine and navigation.pendingAsyncOpen and navigation.pendingAsyncOpen.line == destinationLine then
				local savedSearch = navigation.pendingAsyncOpen.savedSearch
				if openRecipeID and openRecipeID == navigation.pendingAsyncOpen.id then
					navigation.pendingAsyncOpen = nil
				end
				if savedSearch and savedSearch ~= "" then
					local box = self.RecipeList and self.RecipeList.SearchBox
					if box and box.GetText and box.SetText and strtrim(box:GetText() or "") == "" then
						if navigation.pendingAsyncOpen then
							navigation.pendingAsyncOpen.savedSearch = nil
						end
						restoringSearchText = true
						pcall(box.SetText, box, savedSearch)
						restoringSearchText = false
						if C_Timer and C_Timer.After and FR.FlushSearchNativeHydrate then
							local targetPage = self
							C_Timer.After(0, function()
								if targetPage and targetPage:IsVisible() and FR.FlushSearchNativeHydrate then
									FR.FlushSearchNativeHydrate(targetPage)
								end
							end)
						end
					end
				end
			end
			if not sameProfession or openRecipeID then
				FR.ScrollList.ClearUserSelected()
				F.HideForeverPanel(self, nil, true)
			end
			if not sameProfession and FR.GamepadFilterMenu and FR.GamepadFilterMenu.Hide then
				FR.GamepadFilterMenu:Hide()
			end
			if navigation.pending and navigation.pending.target.line == destinationLine then
				navigation:RestoreFilters(navigation.pending.filters)
			elseif navigation.selected and navigation.selected.line ~= destinationLine then
				navigation.selected = nil
			end
			FR.lastInfo = professionInfo
			S.currentLine = destinationLine
			FR.MaterialFilter.Sync()
			if not sameProfession and S.currentLine then
				F.PreloadLineItems(S.currentLine)
			end
			if not sameProfession or prevSkill ~= (professionInfo and professionInfo.skillLevel) then
				S.sortMetrics = {}
			end
			FR.ScrollList.Refresh(self, false)
			local focusRecipeID = openRecipeID
				or (navigation.pending and navigation.pending.target.line == destinationLine and navigation.pending.target.id)
				or (navigation.pendingFocusRecipe and navigation.pendingFocusLine == destinationLine and navigation.pendingFocusRecipe)
			if focusRecipeID and FR.ScrollList and FR.ScrollList.ScrollToRecipe then
				FR.ScrollList.ScrollToRecipe(focusRecipeID)
			end
			UpdateRecipeModeIndicator(self)
			FR.RecipeFilters.UpdateControls()
			navigation:BindNative(self)
			navigation:UpdateBack()
			local restored = false
			if sameProfession and not openRecipeID and not navigation.pending then
				if S.panel and S.panel:IsShown() and S.currentSpell
					and (not navigation.selected or navigation.selected.id == S.currentSpell) then
					F.SetNativeSchematicMasked(self, true)
					restored = true
				elseif FR.GatheringPanel and FR.GatheringPanel.Selected and FR.GatheringPanel.Selected()
					and not navigation.selected then
					F.SetNativeSchematicMasked(self, true)
					restored = true
				elseif not navigation.selected then
					local saved = FR.ScrollList.GetUserSelected()
					local current = self.SchematicForm and self.SchematicForm:GetRecipeInfo()
					if saved and saved.line == destinationLine and
						(not current or current.recipeID ~= saved.recipeID) then
						restored = FR.ScrollList.RestoreUserSelected(self)
					end
				end
			end
			if not restored then
				FR.RefreshDiagnosticDetails(self, self.SchematicForm:GetRecipeInfo())
			end
			if FR.navigation and FR.navigation.SyncSecureTargets then
				FR.navigation:SyncSecureTargets()
			end
			local generation = navigation.generation
			if navigation.pending or navigation.selected then
				C_Timer.After(0, function()
					if not self:IsVisible() or generation ~= navigation.generation then return end
					if navigation.pending then navigation:Complete(navigation.pending); return end
					if navigation.selected and navigation.selected.line == S.currentLine then
						if not FR.NativeRecipeSelected(self, navigation.selected.id)
							and not (S.panel and S.panel:IsShown() and S.currentSpell == navigation.selected.id) then
							navigation:Select(navigation.selected)
						end
					end
				end)
			end
		end)
		-- Bag buttons read SchematicForm.currentRecipeInfo (tainted by addon recipe selection)
		-- while CraftingPage is visible, then refresh MerchantFrame's footer even when closed,
		-- tainting Blizzard's gamepad binding groups (SetPreferredGamepadInteractTarget).
		local BAG_EVENTS = { "BAG_UPDATE", "BAG_UPDATE_DELAYED", "UNIT_INVENTORY_CHANGED",
			"UPDATE_INVENTORY_ALERTS", "PLAYER_EQUIPMENT_CHANGED" }
		local pausedBagEvents = {}
		local function PauseBagButtons()
			if not IsGamepadUI() or type(GetFramesRegisteredForEvent) ~= "function" then return end
			if #pausedBagEvents > 0 then return end
			for _, event in ipairs(BAG_EVENTS) do
				for _, f in ipairs({ GetFramesRegisteredForEvent(event) }) do
					if f and not (f.IsForbidden and f:IsForbidden()) and type(f.BagSlotOnEvent) == "function" then
						pcall(f.UnregisterEvent, f, event)
						pausedBagEvents[#pausedBagEvents + 1] = { f, event }
					end
				end
			end
		end
		local function ResumeBagButtons()
			for _, p in ipairs(pausedBagEvents) do
				-- Blizzard unregisters all but BAG_UPDATE_DELAYED while a button is hidden.
				if p[2] == "BAG_UPDATE_DELAYED" or (p[1].IsVisible and p[1]:IsVisible()) then
					pcall(p[1].RegisterEvent, p[1], p[2])
				end
			end
			wipe(pausedBagEvents)
		end
		page:HookScript("OnShow", PauseBagButtons)
		page:HookScript("OnHide", ResumeBagButtons)
		if page:IsVisible() then PauseBagButtons() end
		-- Hold X crafts from a timer callback, which is blocked when the recipe form is tainted.
		-- Cancel Blizzard's hold timer, raise the craft amount after the hold threshold, and let
		-- Blizzard's own tap handler craft on release inside the hardware input event.
		local holdHooked, holdToken, holdRaisedBox = false, 0, nil
		local function RestoreInterruptedHold()
			if holdRaisedBox and holdRaisedBox.box and holdRaisedBox.box.SetValue then
				pcall(holdRaisedBox.box.SetValue, holdRaisedBox.box, holdRaisedBox.prev)
			end
			holdRaisedBox = nil
		end
		local function HookHoldCreate()
			local footer = frame.craftingPageFooter
			if holdHooked or not IsGamepadUI() or not (footer and footer.promptedBindings) then return end
			for _, binding in ipairs(footer.promptedBindings) do
				local fb = binding.footerBinding
				if fb and fb.onHeld and fb.onTap and binding.keys and binding.keys[1] == GAMEPAD_FACE_LEFT then
					holdHooked = true
					hooksecurefunc(binding, "TriggerBinding", function(_, keyIndex, down)
						holdToken = holdToken + 1
						if not down then
							-- Release ran Blizzard's onTap handler; consume any raised hold state.
							holdRaisedBox = nil
							return
						end
						-- If a previous hold's release was swallowed by a popup or focus change,
						-- restore the prior count before starting a new tap or hold.
						RestoreInterruptedHold()
						local timer = fb.holdTimer and fb.holdTimer[keyIndex]
						if not timer or F.IsLinkedView() then return end
						local all, box = page.CreateAllButton, page.CreateMultipleInputBox
						if not (all and all:IsShown() and all:IsEnabled() and box) then return end
						if timer.Cancel then timer:Cancel() end
						local prevVal = box.GetValue and box:GetValue() or 1
						local token = holdToken
						C_Timer.After(fb.holdTime and fb.holdTime[keyIndex] or 0.5, function()
							if token ~= holdToken or not page:IsVisible() or F.IsLinkedView() then return end
							if not (all:IsShown() and all:IsEnabled()) then return end
							local count = page.GetCraftableCount and page:GetCraftableCount() or 0
							if count > 1 and box.SetValue then
								box:SetValue(count)
								holdRaisedBox = { box = box, prev = prevVal }
							end
						end)
					end)
					return
				end
			end
		end
		page:HookScript("OnShow", HookHoldCreate)
		page:HookScript("OnHide", function()
			holdToken = holdToken + 1
			RestoreInterruptedHold()
		end)
		if page:IsVisible() then HookHoldCreate() end
		page:HookScript("OnShow", function(self)
			if F.IsLinkedView() then
				if FR.GamepadFilterMenu and FR.GamepadFilterMenu.Hide then FR.GamepadFilterMenu:Hide() end
				FR.ScrollList.Refresh(self, false)
				UpdateRecipeModeIndicator(self)
				FR.RecipeFilters.UpdateControls()
				if FR.navigation and FR.navigation.UpdateBack then FR.navigation:UpdateBack() end
				FR.RefreshDiagnosticDetails(self, self.SchematicForm:GetRecipeInfo())
				return
			end
			if FR.ScrollList.pendingShowRefresh == self then
				FR.ScrollList.pendingShowRefresh = nil
				FR.ScrollList.Refresh(self, false)
			end
		end)
		page:HookScript("OnHide", function()
			FR.pendingRecipeDetails = nil
			S.currentSpell = nil
			F.HideSlider()
			if FR.pendingRecipeRows == page then FR.pendingRecipeRows = nil end
			FR.ScrollList.OnHide(page)
		end)
		F.HookAuctionatorCraftingInfo()
		F.HookAuctionMasterCraftingInfo()
		-- Trial69: keep Blizzard's native page.SelectRecipe completely untouched (pure post-hook only).
		hooksecurefunc(page, "SelectRecipe", function(self, recipeInfo)
			if F.IsLinkedView() then
				F.HideForeverPanel(self, nil, true)
				FR.RefreshDiagnosticDetails(self, recipeInfo)
				return
			end
			local navigation = FR.navigation
			-- Background CraftingPage:Init calls SelectRecipe on the hidden native recipe
			-- while DetailPanel or GatheringPanel is showing an addon preview. Explicit
			-- user clicks on learned rows/reagents/< Back hide DetailPanel in PostClick.
			if not navigation.selecting and ((S.panel and S.panel:IsShown())
				or (FR.GatheringPanel and FR.GatheringPanel.Selected and FR.GatheringPanel.Selected())) then
				F.SetNativeSchematicMasked(self, true)
				return
			end
			local formInfo = self.SchematicForm and self.SchematicForm.GetRecipeInfo and self.SchematicForm:GetRecipeInfo()
			if recipeInfo and recipeInfo.recipeID and formInfo and formInfo.recipeID
				and formInfo.recipeID ~= recipeInfo.recipeID then
				-- Blizzard's RecipeList:SelectRecipe rejected recipeInfo (filtered out of ScrollBox)
				-- without switching SchematicForm. Never desync the detail slider/sources from SchematicForm.
				return
			end
			if not navigation.selecting and not navigation.initializing then
				navigation.selected = nil
				if not navigation.pending then
					navigation.generation = navigation.generation + 1
					navigation:UpdateBack()
				end
			end
			if not navigation.selecting and recipeInfo and not recipeInfo.isForeverRecipes then
				F.HideForeverPanel(self, recipeInfo)
			end
			local recipeID = recipeInfo and recipeInfo.recipeID
			if recipeID and navigation.pendingFocusRecipe == recipeID
				and (not navigation.pendingFocusLine or navigation.pendingFocusLine == S.currentLine)
				and FR.ScrollList and FR.ScrollList.ScrollToRecipe then
				if FR.ScrollList.ScrollToRecipe(recipeID) then
					navigation.pendingFocusRecipe = nil
					navigation.pendingFocusLine = nil
				end
			else
				FR.ScrollList.SetSelectedRecipe(recipeID)
			end
			if recipeID and not navigation.selecting and FR.ScrollList and FR.ScrollList.SetUserSelected then
				FR.ScrollList.SetUserSelected(recipeID, formInfo or recipeInfo)
			end
			FR.RefreshDiagnosticDetails(self, recipeInfo)
		end)
		if type(C_TradeSkillUI.SetRecipeFavorite) == "function" then
			hooksecurefunc(C_TradeSkillUI, "SetRecipeFavorite", FR.Favorites.QueueRefresh)
		end
		return
	end
	FR.page = page
	if type(C_TradeSkillUI.SetRecipeFavorite) == "function" then
		hooksecurefunc(C_TradeSkillUI, "SetRecipeFavorite", FR.Favorites.QueueRefresh)
	end
	F.HookAuctionatorCraftingInfo()
	F.HookAuctionMasterCraftingInfo()

	-- Instance override: our rows must never reach Blizzard's schematic form.
	local origSelect = page.SelectRecipe
	page.SelectRecipe = function(self, recipeInfo, skipSelectInList, ...)
		-- Native list selection already owns the row highlight. Re-notifying it from
		-- addon execution makes Professions.RecipeSelected attempt a protected refocus.
		if InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled() then
			skipSelectInList = true
		end
		local navigation = FR.navigation
		if not navigation.selecting and not navigation.initializing then
			navigation.selected, navigation.pending = nil, nil
			navigation.generation = navigation.generation + 1
			navigation:UpdateBack()
		end
		if recipeInfo and recipeInfo.isForeverRecipes then
			S.currentSpell = recipeInfo.recipeID
			-- Prefer Blizzard's own form (exact look) when the client knows the recipe; else our panel.
			local native = FR.TryNative(self, recipeInfo, origSelect, skipSelectInList, ...)
			S.currentSpell = recipeInfo.recipeID
			if not native then F.ShowForeverRecipe(self, recipeInfo) end
			FR.Favorites.UpdateDetails(self, recipeInfo, not native and S.panel or nil)
			F.UpdateSlider(self, recipeInfo.recipeID)
			return
		end
		F.HideForeverPanel(self)
		local result = FR.CallNative(origSelect, self, recipeInfo, skipSelectInList, ...)
		S.currentSpell = recipeInfo and recipeInfo.recipeID
		FR.Favorites.UpdateDetails(self, recipeInfo)
		F.UpdateSlider(self, recipeInfo and recipeInfo.recipeID)
		return result
	end
	frame:HookScript("OnHide", function() FR.navigation:Clear() end)
	-- Blizzard re-shows these on every validation (bag/skill events).
	hooksecurefunc(page, "ValidateControls", function(self)
		if S.panel and S.panel:IsShown() then F.HideCraftControls(self) end
	end)
	page:HookScript("OnHide", function()
		F.HideForeverPanel(page, nil, true)
		F.HideSlider()
	end)
	if page.SchematicForm and page.SchematicForm.Init then
		hooksecurefunc(page.SchematicForm, "Init", function(form, recipeInfo)
			FR.Favorites.UpdateDetails(page, recipeInfo)
			F.UpdateEnchantTarget(page)
			FR.navigation:BindNative(page)
			C_Timer.After(0, function() F.PlaceSlider(page) end)
		end)
	end
	-- Basic reagents: always two per row, filled left to right (default is columns of four).
	if Professions and Professions.LayoutReagentSlots and not FR.layoutWrapped then
		FR.layoutWrapped = true
		local origLayout = Professions.LayoutReagentSlots
		Professions.LayoutReagentSlots = function(slots, container, spacingX, spacingY, stride, direction)
			if container == page.SchematicForm.Reagents and stride == 4 and GridLayoutMixin then
				stride = 2
				direction = GridLayoutMixin.Direction.TopLeftToBottomRight
			end
			return origLayout(slots, container, spacingX, spacingY, stride, direction)
		end
	end
	-- Add our rows to the provider before Blizzard installs it, so the restored scroll position and
	-- selection are computed against the full list.
	local scrollBox = page.RecipeList.ScrollBox
	if ScrollUtil and ScrollUtil.AddInitializedFrameCallback then
		ScrollUtil.AddInitializedFrameCallback(scrollBox, F.DecorateEstimateRow, FR)
	end
	local origSetProvider = scrollBox.SetDataProvider
	local inInit = false
	scrollBox.SetDataProvider = function(sb, provider, ...)
		if inInit then
			local ok, err = pcall(F.AppendUnlearned, page, provider)
			if not ok then F.Print("append failed:", err) end
		end
		return FR.CallNative(origSetProvider, sb, provider, ...)
	end
	local origInit = page.Init
	local function Rebuild()
		UpdateRecipeModeIndicator(page)
		if page:IsVisible() and FR.lastInfo then
			local info = FR.lastInfo
			if not F.IsLinkedView() and Professions and type(Professions.GetProfessionInfo) == "function" then
				local current = Professions.GetProfessionInfo()
				if current and F.GuessLine(current) == S.currentLine then info = current end
			end
			page:Init(info)
		end
	end
	FR.Rebuild = Rebuild
	FR.CategoryGroups.Attach(page)
	FR.RecipeFilters.Attach(page)
	HookFilterSortReset(page, Rebuild)
	FR.MaterialFilter.Install()
	UpdateRecipeModeIndicator(page)
	local showHistory
	local function AddFilterOptions(owner, rootDescription)
		if owner ~= page.RecipeList.FilterDropdown then return end
		ForeverRecipesDB = ForeverRecipesDB or {}
		local keepOpen = MenuResponse and MenuResponse.Refresh
		rootDescription:CreateDivider()
		local heading = rootDescription:CreateTitle(L["Forever Recipes"])
		heading:AddInitializer(function(row)
			local icon = row:AttachTexture()
			icon:SetTexture("Interface\\AddOns\\ForeverRecipes\\Icon.png")
			icon:SetDrawLayer("OVERLAY")
			icon:SetAlpha(1)
			icon:SetVertexColor(1, 1, 1)
			icon:SetSize(24, 24)
			icon:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, 0)
			-- Keep the native title gap while excluding the icon from row sizing.
			return F.DestinationTextWidth(row.fontString) + 32, math.ceil(row.fontString:GetStringHeight()) + 6
		end)
		rootDescription:CreateCheckbox(L["Learned"], function()
			return ForeverRecipesDB.showLearned ~= false
		end, function()
			ForeverRecipesDB.showLearned = ForeverRecipesDB.showLearned == false
			Rebuild()
			return keepOpen
		end)
		rootDescription:CreateCheckbox(L["Missing"], function()
			return ForeverRecipesDB.showMissing ~= false
		end, function()
			ForeverRecipesDB.showMissing = ForeverRecipesDB.showMissing == false
			Rebuild()
			return keepOpen
		end)
		local sub = rootDescription:CreateButton(L["Source"])
		local learnedFilter = sub:CreateCheckbox(L["Always show learned recipes"], function()
			return ForeverRecipesDB.alwaysShowLearned == true
		end, function()
			ForeverRecipesDB.alwaysShowLearned = not ForeverRecipesDB.alwaysShowLearned
			Rebuild()
			return keepOpen
		end)
		if learnedFilter and learnedFilter.SetTooltip then
			learnedFilter:SetTooltip(function(tooltip)
				tooltip:AddLine(L["Always show learned recipes"])
				tooltip:AddLine(L["Keep learned recipes visible regardless of source filters."], 1, 1, 1, true)
				tooltip:AddLine(" ")
				tooltip:AddLine(L["Requires Learned to be checked. Crafted-item binding, appearance filters, Level/Skill ranges, search, Blizzard's filters and sort eligibility still apply."], 0.8, 0.8, 0.8, true)
			end)
		end
		sub:CreateDivider()
		for _, s in ipairs(F.SOURCE_FILTERS) do
			sub:CreateCheckbox(s.label, function()
				return FR.SourceIsChecked(s.key)
			end, function()
				FR.ToggleSourceFilter(s.key)
				Rebuild()
				return keepOpen
			end)
		end
		sub:CreateDivider()
		sub:CreateTitle(L["Crafted item"])
		for _, choice in ipairs({
			{ false, L["All items"], L["Show recipes regardless of their crafted item's binding."] },
			{ "bop", L["BoP (Bind on pickup)"], L["Show recipes that craft bind-on-pickup items."] },
			{ "boe", L["BoE (Bind on equip)"], L["Show recipes that craft bind-on-equip items."] },
			{ "unbound", L["Unbound"], L["Show recipes that craft items with no binding."] },
		}) do
			local key, label, explanation = choice[1], choice[2], choice[3]
			local radio = sub:CreateRadio(label, function()
				return (FR.RecipeFilters.Binding() or false) == key
			end, function()
				if (FR.RecipeFilters.Binding() or false) ~= key then
					ForeverRecipesDB.bindingFilter = key or nil
					Rebuild()
				end
				return keepOpen
			end)
			if radio and radio.SetTooltip then
				radio:SetTooltip(function(tooltip)
					tooltip:AddLine(label, 1, 0.82, 0)
					tooltip:AddLine(explanation, 1, 1, 1, true)
					if key then
						tooltip:AddLine(" ")
						tooltip:AddLine(L["Applies to learned and missing recipes. Items with unknown binding and recipes without an item output are hidden."], 0.8, 0.8, 0.8, true)
					end
					if key == "boe" or key == "unbound" then
						tooltip:AddLine(" ")
						tooltip:AddLine(L["Binding alone does not guarantee an item can be sold on the Auction House."], 0.8, 0.8, 0.8, true)
					end
				end)
			end
		end
		sub:CreateDivider()
		sub:CreateButton(L["Clear"], function()
			ForeverRecipesDB.bindingFilter = nil
			ForeverRecipesDB.sourceFilter = nil
			Rebuild()
			return keepOpen
		end)
		local sort = rootDescription:CreateButton(L["Sort"])
		local costToggle, categoryToggle
		local function UpdateCostToggle()
			if categoryToggle and categoryToggle.SetEnabled then
				categoryToggle:SetEnabled(F.RequestedSortMode() == "categories")
			end
			if costToggle and costToggle.SetEnabled then
				costToggle:SetEnabled(not F.IsLinkedView() and FR.IsCostSortMode(F.RequestedSortMode()))
			end
		end
		for _, choice in ipairs(F.SORT_CHOICES) do
			local key, label = choice[1], choice[2]
			if key == "chance" or key == "profit" then
				if key == "profit" then
					local toggle = sort:CreateCheckbox(L["Per skill-up"], function()
						F.RequestedSortMode()
						return F.CostPerSkillUp()
					end, function()
						local mode = F.RequestedSortMode()
						if F.IsLinkedView() or not FR.IsCostSortMode(mode) then return keepOpen end
						F.SetCostPerSkillUp(not F.CostPerSkillUp())
						Rebuild()
						return keepOpen
					end)
					costToggle = toggle
					UpdateCostToggle()
					if toggle and toggle.SetTooltip then
						toggle:SetTooltip(function(tooltip)
							tooltip:AddLine(L["Per skill-up"])
							tooltip:AddLine(L["Show estimated cost per skill point instead of per craft. Accounts for skill-up chance and the output value used by your selected cost sort."], 1, 1, 1, true)
							tooltip:AddLine(" ")
							tooltip:AddLine(L["Select a cost sort to enable this option."], 1, 1, 1, true)
						end)
					end
				end
				sort:CreateDivider()
				sort:CreateTitle(key == "chance" and L["Skill-up"] or L["Profit"])
			end
			local radio = sort:CreateRadio(label, function() return F.RequestedSortMode() == key end, function()
				if F.IsLinkedView() and F.IsChanceSortMode(key) then return keepOpen end
				F.SetSortMode(key)
				UpdateCostToggle()
				Rebuild()
				return keepOpen
			end)
			if key == "categories" then
				categoryToggle = FR.CategoryGroups.AddOption(sort, Rebuild, keepOpen)
				UpdateCostToggle()
			end
			if radio and radio.SetEnabled and F.IsLinkedView() and F.IsChanceSortMode(key) then
				radio:SetEnabled(false)
			end
		end
		F.AddAppearanceSortOptions(sort, function()
			UpdateCostToggle()
			Rebuild()
		end, keepOpen)
		local options = rootDescription:CreateButton(L["Options"])
		options:CreateTitle(L["Recipe list"])
		for _, option in ipairs({
			{ "showListSkillChance", L["Skill-up chance (est.)"] },
			{ "showListCraftCost", L["Craft cost (est.)"] },
		}) do
			local key, label = option[1], option[2]
			options:CreateCheckbox(label, function() return ForeverRecipesDB[key] ~= false end, function()
				ForeverRecipesDB[key] = ForeverRecipesDB[key] == false
				F.RefreshEstimateRows()
				return keepOpen
			end)
		end
		options:CreateDivider()
		options:CreateTitle(L["Craft panel"])
		for _, option in ipairs({
			{ "showPanelDifficulty", L["Difficulty"] },
			{ "showPanelCraftCost", L["Craft cost (est.)"] },
			{ "showPanelSkillChance", L["Skill-up chance (est.)"] },
			{ "showPanelDEValue", L["DE value (est.)"] },
			{ "showPanelProfit", L["Best profit (est.)"] },
			{ "showPanelDifficultyBar", L["Difficulty bar"] },
			{ "showPanelSource", L["Source"] },
			{ "showPanelEnchantTarget", L["Enchanting target"] },
		}) do
			local key, label = option[1], option[2]
			options:CreateCheckbox(label, function() return F.PanelOptionEnabled(key) end, function()
				ForeverRecipesDB[key] = not F.PanelOptionEnabled(key)
				if S.currentSpell and page:IsVisible() then
					if S.panel and S.panel:IsShown() then F.RenderPanel(page, S.currentSpell) end
					F.UpdateSlider(page, S.currentSpell)
				end
				return keepOpen
			end)
		end
		options:CreateDivider()
		options:CreateTitle(L["Item tooltips"])
		for _, option in ipairs({
			{ "showTooltipCraftCost", L["Craft cost"] },
			{ "showTooltipDEValue", L["DE value"] },
			{ "showTooltipDEPossibilities", L["Show disenchant possibilities"] },
		}) do
			local key, label = option[1], option[2]
			options:CreateCheckbox(label, function()
				return ForeverRecipesDB[key] ~= false
			end, function()
				ForeverRecipesDB[key] = ForeverRecipesDB[key] == false
				return keepOpen
			end)
		end
		rootDescription:CreateButton(L["Changelog"], function()
			showHistory()
		end)
	end
	if Menu and Menu.ModifyMenu then Menu.ModifyMenu("MENU_PROFESSIONS_FILTER", AddFilterOptions) end
	page.Init = function(self, professionInfo, ...)
		if FR.DeferProfessionInit(self, professionInfo, ...) then return end
		FR.CategoryGroups.Capture(self)
		local preserveSpell = S.currentSpell
		local navigation = FR.navigation
		local destinationLine = F.GuessLine(professionInfo)
		if navigation.pending and navigation.pending.target.line == destinationLine then
			navigation:RestoreFilters(navigation.pending.filters)
		elseif navigation.selected and navigation.selected.line ~= destinationLine then
			navigation.selected = nil
		end
		FR.lastInfo = professionInfo
		S.currentLine = F.GuessLine(professionInfo)
		FR.MaterialFilter.Sync()
		if S.currentLine then F.PreloadLineItems(S.currentLine) end
		self.frEmptySortMode = nil
		inInit = true
		navigation.initializing = true
		local ok, err = pcall(FR.CallNative, origInit, self, professionInfo, ...)
		navigation.initializing = nil
		inInit = false
		if not ok then error(err, 0) end
		F.UpdateSortEmptyState(self)
		UpdateRecipeModeIndicator(self)
		FR.RecipeFilters.UpdateControls()
		navigation:BindNative(self)
		navigation:UpdateBack()
		local generation = navigation.generation
		if navigation.pending or navigation.selected or (preserveSpell and ns.Recipes[preserveSpell]) then
			C_Timer.After(0, function()
				if not self:IsVisible() or generation ~= navigation.generation then return end
				if navigation.pending then navigation:Complete(navigation.pending); return end
				if navigation.selected and navigation.selected.line == S.currentLine then
					if not FR.NativeRecipeSelected(self, navigation.selected.id) then navigation:Select(navigation.selected) end
					return
				end
				if not preserveSpell or not ns.Recipes[preserveSpell] or ns.Recipes[preserveSpell][1] ~= S.currentLine then return end
				-- Native Init already retains an unchanged recipe. Selecting it again
				-- clears its transaction, including the player's enchant target.
				if FR.NativeRecipeSelected(self, preserveSpell) then return end
				local provider = self.RecipeList and self.RecipeList.ScrollBox and self.RecipeList.ScrollBox:GetDataProvider()
				if not provider then return end
				for _, node in provider:EnumerateEntireRange() do
					local d = node:GetData()
					if d and d.recipeInfo and d.recipeInfo.recipeID == preserveSpell then
						self:SelectRecipe(d.recipeInfo)
						return
					end
				end
			end)
		end
	end
	showHistory = F.HookWhatsNew(page, frame)
end

