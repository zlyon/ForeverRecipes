-- ForeverRecipes | UI/Integrations.lua
-- Optional read-only UI and price-update hooks for Auctionator and AuctionMaster.
-- ForeverRecipes operates cleanly without either addon installed.

local ADDON, ns = ...
local FR, S, F = ns.FR, ns.state, ns.internal

----------------------------------------------------------------------
-- Hooks
----------------------------------------------------------------------


local auctionatorCraftingInitializer
local syncingAuctionatorNative = false

local function LayoutAuctionatorNativeSearch(extra)
	if not extra then return end
	local form = extra.GetParent and extra:GetParent()
	local reagents = form and form.Reagents
	local label = reagents and reagents.Label
	local search = extra.SearchButton
	if search and label then
		search:ClearAllPoints()
		search:SetPoint("RIGHT", form, "RIGHT", -22, 0)
		search:SetPoint("TOP", label, "TOP", 0, 5)
	end
	if FR.page and F.PlaceSlider then F.PlaceSlider(FR.page) end
end

-- Hide Auctionator's high-frameLevel (520) native Search container while our
-- unlearned DetailPanel or GatheringPanel is active so its invisible SearchButton
-- cannot intercept clicks meant for S.panel.auctionatorSearch, and restore it
-- cleanly whenever a learned recipe is active on SchematicForm.
function F.SyncAuctionatorNativeSearch(masked)
	local extra = _G.AuctionatorCraftingInfoProfessionsFrame
	if not extra or syncingAuctionatorNative then return end
	syncingAuctionatorNative = true
	if masked then
		if extra.SearchButton then extra.SearchButton:Hide() end
		if extra.CustomQuantity then extra.CustomQuantity:Hide() end
		extra:Hide()
	else
		if type(extra.ShowIfRelevant) == "function" then
			pcall(extra.ShowIfRelevant, extra)
		elseif extra.Show then
			extra:Show()
		end
		if extra:IsShown() and type(extra.UpdateSearchButton) == "function" then
			pcall(extra.UpdateSearchButton, extra)
		end
		if extra.Total then extra.Total:Hide() end
		LayoutAuctionatorNativeSearch(extra)
	end
	syncingAuctionatorNative = false
end

local function HideAuctionatorCraftingInfo()
	if not FR.page then return end
	local extra = _G.AuctionatorCraftingInfoProfessionsFrame
	if not extra then return end
	-- The container also owns Search and its quantity popup. Leave Auctionator
	-- in charge of those controls and suppress only the duplicate summary.
	local total = extra.Total
	if total then total:Hide() end
	if not extra.frSearchLayoutHooked then
		extra.frSearchLayoutHooked = true
		local function UpdateLayout()
			if syncingAuctionatorNative then return end
			if F.IsNativeSchematicMasked and F.IsNativeSchematicMasked() then
				F.SyncAuctionatorNativeSearch(true)
				return
			end
			LayoutAuctionatorNativeSearch(extra)
		end
		local function HideSummary()
			if extra.Total then extra.Total:Hide() end
			if not syncingAuctionatorNative and F.IsNativeSchematicMasked and F.IsNativeSchematicMasked() then
				F.SyncAuctionatorNativeSearch(true)
			end
		end
		extra:HookScript("OnShow", HideSummary)
		if type(extra.UpdateTotal) == "function" then
			hooksecurefunc(extra, "UpdateTotal", HideSummary)
		end
		-- Keep Search at the right end of the reagent heading, including after
		-- Auctionator updates its container or the AH opens/closes.
		if type(extra.ShowIfRelevant) == "function" then
			hooksecurefunc(extra, "ShowIfRelevant", UpdateLayout)
		end
		if type(extra.UpdateSearchButton) == "function" then
			hooksecurefunc(extra, "UpdateSearchButton", UpdateLayout)
		end
		extra:HookScript("OnHide", UpdateLayout)
		UpdateLayout()
	elseif F.IsNativeSchematicMasked and F.IsNativeSchematicMasked() then
		F.SyncAuctionatorNativeSearch(true)
	end
end

function F.HookAuctionatorCraftingInfo()
	local crafting = Auctionator and Auctionator.CraftingInfo
	if crafting and type(crafting.InitializeProfessionsFrame) == "function" and auctionatorCraftingInitializer ~= crafting.InitializeProfessionsFrame then
		hooksecurefunc(crafting, "InitializeProfessionsFrame", HideAuctionatorCraftingInfo)
		auctionatorCraftingInitializer = crafting.InitializeProfessionsFrame
	end
	HideAuctionatorCraftingInfo()
end

local function HideAuctionMasterCraftingInfo()
	local frame = _G.ProfessionsFrame
	local page = frame and frame.CraftingPage
	local form = page and page.SchematicForm
	local summary = form and form.AMSummary
	if not summary then return end
	if not summary.frHideHooked then
		summary.frHideHooked = true
		summary:HookScript("OnShow", function(self) self:Hide() end)
	end
	summary:Hide()
end

local amHideHooked = setmetatable({}, { __mode = "k" })
local amUpdateHooked = setmetatable({}, { __mode = "k" })

function F.HookAuctionMasterCraftingInfo()
	if not AuctionMaster then return end
	local frame = _G.ProfessionsFrame
	local page = frame and frame.CraftingPage
	local form = page and page.SchematicForm
	if frame and not amHideHooked[frame] then
		amHideHooked[frame] = true
		frame:HookScript("OnShow", HideAuctionMasterCraftingInfo)
	end
	if form and not amHideHooked[form] then
		amHideHooked[form] = true
		form:HookScript("OnShow", HideAuctionMasterCraftingInfo)
		if form.Init then hooksecurefunc(form, "Init", HideAuctionMasterCraftingInfo) end
	end
	if form and type(form.AMUpdate) == "function" and amUpdateHooked[form] ~= form.AMUpdate then
		hooksecurefunc(form, "AMUpdate", HideAuctionMasterCraftingInfo)
		amUpdateHooked[form] = form.AMUpdate
	end
	HideAuctionMasterCraftingInfo()
end

-- Returns true when Blizzard's native form rendered the recipe without error.
function F.HookAuctionatorPrices()
	if S.auctionatorHooked then return end
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if not (api and api.RegisterForDBUpdate) then return end
	local ok = pcall(api.RegisterForDBUpdate, "ForeverRecipes", F.QueueAuctionPriceRefresh)
	S.auctionatorHooked = ok
end
local auctionMasterPriceAPI
function F.HookAuctionMasterPrices()
	local api = AuctionMaster and AuctionMaster.API
	if not api or auctionMasterPriceAPI == api or type(api.AddDataChangeListener) ~= "function" then return end
	local ok, added = pcall(api.AddDataChangeListener, F.QueueAuctionPriceRefresh)
	if ok and added == true then auctionMasterPriceAPI = api end
end

local function AuctionatorSearchAvailable()
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if not (api and type(api.MultiSearchAdvanced) == "function") then return false end
	if Auctionator.Config and type(Auctionator.Config.Get) == "function"
		and Auctionator.Config.Options and Auctionator.Config.Options.CRAFTING_INFO_SHOW then
		local ok, enabled = pcall(Auctionator.Config.Get, Auctionator.Config.Options.CRAFTING_INFO_SHOW)
		if ok and enabled == false then return false end
	end
	return AuctionHouseFrame and AuctionHouseFrame:IsShown() == true or false
end

local function IsItemBoundInfo(itemInfo)
	if Auctionator and Auctionator.Utilities and type(Auctionator.Utilities.IsBound) == "function" then
		local ok, bound = pcall(Auctionator.Utilities.IsBound, itemInfo)
		if ok then return bound == true end
	end
	local bindType = itemInfo and itemInfo[14]
	return bindType == 1 or bindType == 4
end

local function RunUnlearnedAuctionatorSearch(spell, data, quantity)
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if not (api and type(api.MultiSearchAdvanced) == "function" and data) then return end
	if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then return end
	local mult = math.max(math.floor(tonumber(quantity) or 1), 1)
	local items, quantities = {}, {}
	local product = data[4] and data[4][1]
	if not product and Auctionator and Auctionator.CraftingInfo
		and Auctionator.CraftingInfo.EnchantSpellsToItems
		and Auctionator.CraftingInfo.EnchantSpellsToItems[spell] then
		product = Auctionator.CraftingInfo.EnchantSpellsToItems[spell][1]
	end
	if product then
		items[#items + 1] = product
		quantities[#quantities + 1] = 0
	end
	local reagents = data[3] or {}
	for i = 1, #reagents, 2 do
		local itemID, qty = reagents[i], reagents[i + 1] or 1
		if itemID then
			items[#items + 1] = itemID
			quantities[#quantities + 1] = qty
		end
	end
	local function Dispatch()
		local searchTerms = {}
		local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
		if not product then
			local sInfo = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(spell)
			local rName = (sInfo and sInfo.name) or (ns.RecipeNames and ns.RecipeNames[spell])
			if rName and rName ~= "" then
				searchTerms[#searchTerms + 1] = { searchString = rName }
			end
		end
		for i, itemID in ipairs(items) do
			local info = getInfo and { getInfo(itemID) } or {}
			local name = info[1] or (F.ItemName and F.ItemName(itemID))
			if name and name ~= "" and not IsItemBoundInfo(info) then
				searchTerms[#searchTerms + 1] = {
					searchString = name,
					isExact = true,
					quantity = (quantities[i] or 0) * mult,
				}
			end
		end
		if #searchTerms > 0 then
			pcall(api.MultiSearchAdvanced, AUCTIONATOR_L_REAGENT_SEARCH or "ForeverRecipes", searchTerms)
		end
	end
	if ContinuableContainer and ContinuableContainer.Create and Item and Item.CreateFromItemID and #items > 0 then
		local container = ContinuableContainer:Create()
		for _, itemID in ipairs(items) do
			container:AddContinuable(Item:CreateFromItemID(itemID))
		end
		container:ContinueOnLoad(Dispatch)
	else
		Dispatch()
	end
end

local function GetUnlearnedQuantityDialog(panel, baseLevel)
	local dialog = panel.auctionatorQuantity
	if dialog then
		dialog:SetFrameLevel((baseLevel or 530) + 10)
		return dialog
	end
	local ok, created = pcall(CreateFrame, "Frame", nil, panel, "ButtonFrameTemplate")
	dialog = (ok and created) or CreateFrame("Frame", nil, panel, "BackdropTemplate")
	dialog:SetSize(300, 80)
	dialog:SetPoint("CENTER", panel, "CENTER", 0, 0)
	dialog:SetFrameLevel((baseLevel or 530) + 10)
	dialog:EnableMouse(true)
	if ButtonFrameTemplate_HidePortrait then pcall(ButtonFrameTemplate_HidePortrait, dialog) end
	if ButtonFrameTemplate_HideButtonBar then pcall(ButtonFrameTemplate_HideButtonBar, dialog) end
	if dialog.Inset and dialog.Inset.Hide then dialog.Inset:Hide() end
	local titleText = AUCTIONATOR_L_SEARCH_FOR_QUANTITY or (ns.L["Search"] .. " (" .. (AUCTIONATOR_L_QUANTITY or ns.L["Quantity"]) .. ")")
	if dialog.SetTitle then
		pcall(dialog.SetTitle, dialog, titleText)
	elseif dialog.TitleText then
		dialog.TitleText:SetText(titleText)
	end

	local label = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	label:SetPoint("LEFT", dialog, "LEFT", 16, -13)
	label:SetText(AUCTIONATOR_L_QUANTITY or ns.L["Quantity"])
	dialog.label = label

	local okBox, editBox = pcall(CreateFrame, "EditBox", nil, dialog, "InputBoxTemplate")
	editBox = (okBox and editBox) or CreateFrame("EditBox", nil, dialog)
	editBox:SetSize(56, 22)
	editBox:SetPoint("LEFT", label, "RIGHT", 12, 0)
	if editBox.SetAutoFocus then editBox:SetAutoFocus(false) end
	if editBox.SetNumeric then editBox:SetNumeric(true) end
	if editBox.SetMaxLetters then editBox:SetMaxLetters(4) end
	if editBox.SetJustifyH then editBox:SetJustifyH("CENTER") end
	dialog.editBox = editBox

	local okBtn, searchBtn = pcall(CreateFrame, "Button", nil, dialog, "UIPanelDynamicResizeButtonTemplate")
	if not (okBtn and searchBtn) then
		okBtn, searchBtn = pcall(CreateFrame, "Button", nil, dialog, "UIPanelButtonTemplate")
	end
	searchBtn = (okBtn and searchBtn) or CreateFrame("Button", nil, dialog)
	searchBtn:SetText(AUCTIONATOR_L_SEARCH or SEARCH or ns.L["Search"])
	if DynamicResizeButton_Resize then pcall(DynamicResizeButton_Resize, searchBtn) end
	if (searchBtn:GetWidth() or 0) < 40 then searchBtn:SetSize(64, 22) end
	searchBtn:SetPoint("RIGHT", dialog, "RIGHT", -10, -13)
	dialog.searchBtn = searchBtn

	local function Submit()
		local btn = panel.auctionatorSearch
		local qty = (editBox.GetNumber and editBox:GetNumber()) or tonumber(editBox.GetText and editBox:GetText()) or 1
		if btn and btn.frSpell and btn.frData then
			RunUnlearnedAuctionatorSearch(btn.frSpell, btn.frData, math.max(qty, 1))
		end
		dialog:Hide()
	end
	searchBtn:SetScript("OnClick", Submit)
	editBox:SetScript("OnEnterPressed", Submit)
	editBox:SetScript("OnEscapePressed", function() dialog:Hide() end)
	dialog:SetScript("OnShow", function()
		if editBox.SetNumber then editBox:SetNumber(1) elseif editBox.SetText then editBox:SetText("1") end
		if editBox.SetFocus then editBox:SetFocus() end
		if editBox.HighlightText then editBox:HighlightText() end
	end)
	dialog:Hide()
	panel.auctionatorQuantity = dialog
	return dialog
end

local ahWatchFrame
local ahWatchQueued = false
local function RefreshUnlearnedAuctionatorOnAHChange()
	if not (S.panel and S.panel:IsShown() and S.currentSpell and ns.Recipes[S.currentSpell]) then return end
	local prev = S.panel.auctionatorSearch and S.panel.auctionatorSearch:IsShown() or false
	F.UpdateUnlearnedAuctionatorSearch(S.panel, S.currentSpell, ns.Recipes[S.currentSpell])
	local now = S.panel.auctionatorSearch and S.panel.auctionatorSearch:IsShown() or false
	if prev ~= now and InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function"
		and InputUtil.IsGamepadUIEnabled() and not (InCombatLockdown and InCombatLockdown()) then
		local refreshed = F.RefreshProfessionsSmartNav and F.RefreshProfessionsSmartNav()
		if refreshed and F.WireGamepadDetailNav and FR.page and FR.page:IsVisible() then
			F.WireGamepadDetailNav(FR.page)
		end
	end
end
local function EnsureAuctionHouseWatcher()
	if ahWatchFrame then return end
	ahWatchFrame = CreateFrame("Frame")
	pcall(ahWatchFrame.RegisterEvent, ahWatchFrame, "AUCTION_HOUSE_SHOW")
	pcall(ahWatchFrame.RegisterEvent, ahWatchFrame, "AUCTION_HOUSE_CLOSED")
	pcall(ahWatchFrame.RegisterEvent, ahWatchFrame, "PLAYER_INTERACTION_MANAGER_FRAME_SHOW")
	pcall(ahWatchFrame.RegisterEvent, ahWatchFrame, "PLAYER_INTERACTION_MANAGER_FRAME_HIDE")
	ahWatchFrame:SetScript("OnEvent", function(_, event, arg1)
		local auctioneer = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.Auctioneer
		if auctioneer and (event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" or event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE")
			and arg1 ~= auctioneer then
			return
		end
		if not (S.panel and S.panel:IsShown()) then return end
		-- Defer off the synchronous AH open/close event so SmartNavigation never
		-- runs while AuctionHouseFrame is tearing down or transferring focus.
		if C_Timer and C_Timer.After then
			if ahWatchQueued then return end
			ahWatchQueued = true
			C_Timer.After(0, function()
				ahWatchQueued = false
				RefreshUnlearnedAuctionatorOnAHChange()
			end)
		else
			RefreshUnlearnedAuctionatorOnAHChange()
		end
	end)
end

function F.UpdateUnlearnedAuctionatorSearch(panel, spell, data)
	if not panel then return end
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if api and type(api.MultiSearchAdvanced) == "function" then
		EnsureAuctionHouseWatcher()
	end
	local hasReagents = data and data[3] and #data[3] > 0
	local show = panel:IsShown() and hasReagents and AuctionatorSearchAvailable()
	local btn = panel.auctionatorSearch
	if panel.auctionatorQuantity then panel.auctionatorQuantity:Hide() end
	if not show then
		if btn then btn:Hide() end
		return
	end
	if not btn then
		local ok, created = pcall(CreateFrame, "Button", nil, panel, "UIPanelDynamicResizeButtonTemplate")
		if not (ok and created) then
			ok, created = pcall(CreateFrame, "Button", nil, panel, "UIPanelButtonTemplate")
		end
		btn = (ok and created) or CreateFrame("Button", nil, panel)
		btn:SetText(AUCTIONATOR_L_SEARCH or SEARCH or ns.L["Search"])
		if DynamicResizeButton_Resize then pcall(DynamicResizeButton_Resize, btn) end
		if (btn:GetWidth() or 0) < 40 then btn:SetSize(64, 22) end
		btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		btn:SetScript("OnClick", function(self, mouseButton)
			if not (self.frSpell and self.frData) then return end
			if mouseButton == "RightButton" then
				local dialog = GetUnlearnedQuantityDialog(panel, self:GetFrameLevel())
				dialog:Show()
			else
				if panel.auctionatorQuantity then panel.auctionatorQuantity:Hide() end
				RunUnlearnedAuctionatorSearch(self.frSpell, self.frData, 1)
			end
		end)
		btn.OnSmartNavClick = function(self)
			if self.frSpell and self.frData then
				if panel.auctionatorQuantity then panel.auctionatorQuantity:Hide() end
				RunUnlearnedAuctionatorSearch(self.frSpell, self.frData, 1)
			end
			return true
		end
		panel.auctionatorSearch = btn
	end
	btn.frSpell = spell
	btn.frData = data
	btn:ClearAllPoints()
	btn:SetPoint("RIGHT", panel, "RIGHT", -22, 0)
	if panel.reagentsLabel then
		btn:SetPoint("TOP", panel.reagentsLabel, "TOP", 0, 5)
	end
	local extra = _G.AuctionatorCraftingInfoProfessionsFrame
	local level = math.max((panel:GetFrameLevel() or 10) + 6, (extra and extra.GetFrameLevel and extra:GetFrameLevel() or 520) + 10)
	btn:SetFrameLevel(level)
	btn:Show()
end

local AM_STALE_SECONDS = 24 * 60 * 60

local function HideAuctionMasterSlotLabels(r)
	if r and r.amPrice then r.amPrice:Hide() end
	if r and r.amSource then r.amSource:Hide() end
end

function F.UpdateUnlearnedAuctionMasterPrices(panel, spell, data, textW, slotW)
	if not (panel and panel.reagents) then return end
	local master = _G.AuctionMaster and _G.AuctionMaster.API
	local active = master and type(master.GetLowestPrice) == "function"
	local reagents = data and data[3] or {}
	local count = math.floor(#reagents / 2)
	if not active or count == 0 then
		for i = 1, #panel.reagents do HideAuctionMasterSlotLabels(panel.reagents[i]) end
		return
	end
	local breakdownByItem = {}
	if ns.Crafting and type(ns.Crafting.Cost) == "function" then
		local _, _, _, breakdown = ns.Crafting.Cost(data)
		for _, item in ipairs(breakdown or {}) do
			if item.itemID then breakdownByItem[item.itemID] = item end
		end
	end
	local twoColumns = count > 1
	local singleX = (slotW or 142) + 10
	local avail = math.max(textW or 90, (slotW or 142) - 46)
	local L = ns.L
	for n = 1, count do
		local r = panel.reagents[n]
		if r then
			local itemID, qty = reagents[n * 2 - 1], reagents[n * 2] or 1
			if not r.amPrice then
				r.amPrice = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
				r.amSource = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
			end
			r.amPrice:ClearAllPoints()
			r.amSource:ClearAllPoints()
			if twoColumns then
				r.amPrice:SetPoint("TOPLEFT", r.text, "LEFT", 0, -17)
				r.amSource:SetPoint("LEFT", r.amPrice, "RIGHT", 4, 0)
			else
				r.amPrice:SetPoint("BOTTOMLEFT", r, "LEFT", singleX, 0)
				r.amSource:SetPoint("TOPLEFT", r, "LEFT", singleX, -1)
			end
			-- Read-only AuctionMaster GetLowestPrice + GetDataAge (seconds) compared
			-- against eligible vendor cost (retaining vendor on ties).
			local amOK, amUnit = pcall(master.GetLowestPrice, itemID)
			if not (amOK and type(amUnit) == "number" and amUnit > 0) then amUnit = nil end
			local amAge
			if amUnit and type(master.GetDataAge) == "function" then
				local ageOK, seconds = pcall(master.GetDataAge, itemID)
				if ageOK and type(seconds) == "number" and seconds >= 0 then amAge = seconds end
			end
			local info = breakdownByItem[itemID]
			local vendorUnit = info and info.source and info.source.kind == "vendor" and info.unit or nil
			local craftUnit = info and info.source and info.source.kind == "craft" and info.unit or nil
			local unit, sourceLabel, stale
			if vendorUnit and (not amUnit or vendorUnit <= amUnit) then
				unit, sourceLabel, stale = vendorUnit, L["Vendor"], false
			elseif craftUnit and (not amUnit or craftUnit < amUnit) then
				unit, sourceLabel, stale = craftUnit, L["Crafted"], false
			elseif amUnit then
				unit = amUnit
				sourceLabel = _G.AUCTION_HOUSE or L["AH"]
				stale = amAge ~= nil and amAge > AM_STALE_SECONDS
			elseif info and info.unit then
				unit = info.unit
				sourceLabel = _G.AUCTION_HOUSE or L["AH"]
				stale = info.source and info.source.age and info.source.age > 1 or false
			end
			local priceText = unit and ns.Crafting.GoldIcons(math.floor(unit * qty + 0.5)) or "-"
			if unit and stale then priceText = "|cff808080" .. priceText .. "|r" end
			r.amPrice:SetText(priceText)
			r.amSource:SetText(sourceLabel or "")
			r.amPrice:Show()
			if twoColumns then
				local needed = (r.amPrice:GetStringWidth() or 0) + 4 + (r.amSource:GetStringWidth() or 0)
				r.amSource:SetShown(sourceLabel ~= nil and needed <= avail)
			else
				r.amSource:SetShown(sourceLabel ~= nil)
			end
		end
	end
	for n = count + 1, #panel.reagents do
		HideAuctionMasterSlotLabels(panel.reagents[n])
	end
end
