-- ForeverRecipes | UI/DetailPanel.lua
-- Unlearned recipe detail panel (icon, title, reagent grid), craft button hiding,
-- and native/unlearned recipe selection switching.

local ADDON, ns = ...
local L = ns.L
local FR, S, F = ns.FR, ns.state, ns.internal

----------------------------------------------------------------------
-- Detail panel (mirrors the native layout: icon + title, details, reagent grid)
----------------------------------------------------------------------




function F.ShowDetailItemTooltip(button, itemID, spellID)
	if not itemID and not spellID then return end
	local tip = F.ItemTooltip and F.ItemTooltip(button, "ANCHOR_RIGHT") or F.OwnTooltip(button, "ANCHOR_RIGHT")
	if not tip then return end
	if itemID then
		tip:SetItemByID(itemID)
	else
		if tip.SetSpellByID then pcall(tip.SetSpellByID, tip, spellID) end
		if not (tip.NumLines and tip:NumLines() > 0) then
			local sInfo = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(spellID)
			local title = (sInfo and sInfo.name) or (ns.RecipeNames and ns.RecipeNames[spellID])
			if title and title ~= "" then
				tip:SetText(title, 1, 0.82, 0)
				if button and button.frDescription and button.frDescription ~= "" then
					tip:AddLine(button.frDescription, 1, 1, 1, true)
				end
			end
		end
	end
	tip:Show()
end

local function RefreshBoundTooltip(self)
	local onEnter = self and self.GetScript and self:GetScript("OnEnter")
	if onEnter then onEnter(self) end
end

function F.BindDetailItemTooltip(button)
	button:EnableMouse(true)
	button:SetScript("OnEnter", function(self) F.ShowDetailItemTooltip(self, self.itemID, self.spellID) end)
	button.UpdateTooltip = RefreshBoundTooltip
	button:SetScript("OnLeave", F.HidePanelTooltip)
	button:SetScript("OnHide", F.HidePanelTooltip)
end

function F.CreateDetailItemButton(parent)
	local ok, b = pcall(CreateFrame, "ItemButton", nil, parent)
	if not ok or not b then
		b = CreateFrame("Button", nil, parent)
		b:SetSize(37, 37)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetAllPoints()
	end
	F.BindDetailItemTooltip(b)
	return b
end

function F.SetDetailButtonItem(b, itemID, count, useSlotBorder)
	b.itemID = itemID
	local icon = C_Item.GetItemIconByID(itemID)
	if SetItemButtonTexture then
		SetItemButtonTexture(b, icon)
		SetItemButtonCount(b, count or 0)
	elseif b.icon then
		b.icon:SetTexture(icon)
	end
	if SetItemButtonQuality and not useSlotBorder then
		local q = C_Item.GetItemQualityByID(itemID)
		SetItemButtonQuality(b, q, itemID)
	end
end

local maskedAlpha = setmetatable({}, { __mode = "k" })
local maskedWidgets = {}
local activePageForPanel
local isSchematicMasked = false

local function RefreshGamepadGroups()
	if F.RefreshProfessionsSmartNav then
		F.RefreshProfessionsSmartNav()
	elseif InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()
		and not (InCombatLockdown and InCombatLockdown())
		and _G.SmartNavigation and type(_G.SmartNavigation.RefreshButtonGroups) == "function"
		and _G.ProfessionsFrame and _G.ProfessionsFrame:IsVisible() then
		pcall(_G.SmartNavigation.RefreshButtonGroups, _G.SmartNavigation, _G.ProfessionsFrame)
	end
end

local function IsBackdropTexture(region)
	if not (region and region.IsObjectType and region:IsObjectType("Texture")) then return false end
	local layer = region.GetDrawLayer and region:GetDrawLayer()
	return layer == "BACKGROUND" or layer == "BORDER"
end

local function IsBackdropFrame(frame)
	if not (frame and frame.GetObjectType and frame:GetObjectType() == "Frame") then return false end
	local regions = frame.GetRegions and { frame:GetRegions() } or {}
	for _, region in ipairs(regions) do
		if not IsBackdropTexture(region) then return false end
	end
	local children = frame.GetChildren and { frame:GetChildren() } or {}
	for _, child in ipairs(children) do
		if not IsBackdropFrame(child) then return false end
	end
	return #regions > 0 or #children > 0
end

local function MaskWidget(widget)
	if not (widget and widget.GetAlpha and widget.SetAlpha) then return end
	if maskedAlpha[widget] == nil then
		maskedAlpha[widget] = widget:GetAlpha() or 1
		maskedWidgets[#maskedWidgets + 1] = widget
	end
	if (widget:GetAlpha() or 0) ~= 0 then
		widget:SetAlpha(0)
	end
end

function F.IsNativeSchematicMasked()
	return isSchematicMasked == true
end

-- Mask SchematicForm content with alpha instead of calling SchematicForm:Hide()/:Show():
-- Blizzard's OnHide fires ItemButtonUtil.Event.ItemContextChanged and OnShow re-runs
-- SchematicForm:Init(currentRecipeInfo), both under addon taint.
function F.SetNativeSchematicMasked(page, masked)
	local form = page and page.SchematicForm
	if not form then return end
	local wantMasked = masked == true
	local changed = isSchematicMasked ~= wantMasked
	isSchematicMasked = wantMasked
	if not wantMasked then
		if not (InCombatLockdown and InCombatLockdown())
			and type(_G.SmartNavigation_ClearIgnoreStatus) == "function" then
			pcall(_G.SmartNavigation_ClearIgnoreStatus, form)
		end
		if FR.gamepadOutputHit and form.OutputIcon and form.OutputIcon:IsShown()
			and InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled() then
			FR.gamepadOutputHit:Show()
		end
		for i = 1, #maskedWidgets do
			local widget = maskedWidgets[i]
			local alpha = maskedAlpha[widget]
			if alpha ~= nil and widget.SetAlpha then
				widget:SetAlpha(alpha)
			end
			maskedAlpha[widget] = nil
		end
		for i = #maskedWidgets, 1, -1 do maskedWidgets[i] = nil end
		if F.SyncAuctionatorNativeSearch then F.SyncAuctionatorNativeSearch(false) end
		if changed then RefreshGamepadGroups() end
		return
	end
	if not (InCombatLockdown and InCombatLockdown())
		and type(_G.SmartNavigation_MarkFrameIgnored) == "function" then
		pcall(_G.SmartNavigation_MarkFrameIgnored, form)
	end
	if FR.gamepadOutputHit then FR.gamepadOutputHit:Hide() end
	local aucExtra = _G.AuctionatorCraftingInfoProfessionsFrame
	if form.GetRegions then
		for _, region in ipairs({ form:GetRegions() }) do
			if not IsBackdropTexture(region) then MaskWidget(region) end
		end
	end
	if form.GetChildren then
		for _, child in ipairs({ form:GetChildren() }) do
			if child ~= form.NineSlice and child ~= aucExtra and not IsBackdropFrame(child) then MaskWidget(child) end
		end
	end
	if F.SyncAuctionatorNativeSearch then F.SyncAuctionatorNativeSearch(true) end
	if changed then RefreshGamepadGroups() end
end

local function BindItemFocus(button, isReagent)
	button.OnSmartNavSelect = function(self)
		F.ShowDetailItemTooltip(self, self.itemID, self.spellID)
		if isReagent and self.itemID and FR.navigation and FR.navigation.AppendTooltipHint then
			FR.navigation:AppendTooltipHint(self, self.itemID)
		end
	end
	button.OnSmartNavDeselect = F.HidePanelTooltip
end

local function MaskPortraitTexture(icon, texture)
	if not (icon.CreateMaskTexture and texture.AddMaskTexture) then return end
	local mask = icon:CreateMaskTexture()
	mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	mask:SetAllPoints(texture)
	texture:AddMaskTexture(mask)
end

local function CreatePortrait(parent, native)
	local ok, icon = pcall(CreateFrame, "Button", nil, parent, "ProfessionsOutputButtonTemplate")
	if ok and icon and icon.Icon then
		icon.noProfessionQualityOverlay = true
		if native then
			icon:SetAllPoints(native)
			if native.Icon then
				local width, height = native.Icon:GetWidth(), native.Icon:GetHeight()
				if width > 0 and height > 0 then icon.Icon:SetSize(width, height) end
			end
		else
			icon:SetSize(47, 47)
			icon:SetPoint("TOPLEFT", 28, -22)
		end
		if icon.CountShadow then icon.CountShadow:Hide() end
		icon.texture = icon.Icon
		return icon
	end
	if ok and icon then icon:Hide() end
	icon = CreateFrame("Button", nil, parent)
	icon:SetSize(52, 52)
	icon:SetPoint("TOPLEFT", 28, -22)
	local rim = icon:CreateTexture(nil, "BORDER")
	rim:SetAllPoints()
	rim:SetColorTexture(0.52, 0.39, 0.24, 1)
	MaskPortraitTexture(icon, rim)
	icon.texture = icon:CreateTexture(nil, "ARTWORK")
	icon.texture:SetPoint("TOPLEFT", 3, -3)
	icon.texture:SetPoint("BOTTOMRIGHT", -3, 3)
	MaskPortraitTexture(icon, icon.texture)
	return icon
end

local function CopyFormTexture(texture, source)
	if not texture then return end
	texture:SetShown(source and source:IsShown() or false)
	if not source then return end
	local atlas = source.GetAtlas and source:GetAtlas()
	if atlas and texture.SetAtlas then texture:SetAtlas(atlas)
	elseif source.GetTexture and texture.SetTexture then texture:SetTexture(source:GetTexture()) end
	if source.GetDrawLayer and texture.SetDrawLayer then texture:SetDrawLayer(source:GetDrawLayer()) end
	texture:ClearAllPoints()
	texture:SetAllPoints(source)
	if source.GetTexCoord and texture.SetTexCoord then texture:SetTexCoord(source:GetTexCoord()) end
	if source.GetVertexColor and texture.SetVertexColor then texture:SetVertexColor(source:GetVertexColor()) end
	if source.GetAlpha and texture.SetAlpha then texture:SetAlpha(source:GetAlpha()) end
end

local function ApplyFormArt(page, p)
	local form = page and page.SchematicForm
	if not (form and p and p.background and p.insetBackdrop) then return end
	local insetBackdrop
	if form.GetRegions then
		for _, region in ipairs({ form:GetRegions() }) do
			if region.IsObjectType and region:IsObjectType("Texture")
				and region.GetAtlas and region:GetAtlas() == "common-insideframe" then
				insetBackdrop = region
				break
			end
		end
	end
	CopyFormTexture(p.insetBackdrop, insetBackdrop)
	CopyFormTexture(p.background, form.Background)
end

local function PaintPortrait(icon, itemID, qty, spellIcon, spellID)
	icon.itemID = itemID
	icon.spellID = not itemID and spellID or nil
	if itemID then
		local tex = C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)
		if icon.texture and icon.texture.SetTexture then icon.texture:SetTexture(tex) end
		if SetItemButtonTexture and not icon.texture then SetItemButtonTexture(icon, tex) end
		local count = (type(qty) == "number" and qty > 1) and math.floor(qty + 0.5) or 0
		if SetItemButtonCount then SetItemButtonCount(icon, count) end
		if icon.CountShadow then icon.CountShadow:SetShown(count > 0) end
		if SetItemButtonQuality then
			local q = C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(itemID)
			SetItemButtonQuality(icon, q or 1, itemID)
		end
	else
		if icon.texture and icon.texture.SetTexture then icon.texture:SetTexture(spellIcon) end
		if SetItemButtonTexture and not icon.texture then SetItemButtonTexture(icon, spellIcon) end
		if SetItemButtonCount then SetItemButtonCount(icon, 0) end
		if icon.CountShadow then icon.CountShadow:Hide() end
		if SetItemButtonQuality then SetItemButtonQuality(icon, 0) end
		if icon.IconBorder then
			if icon.IconBorder.SetAtlas then
				pcall(icon.IconBorder.SetAtlas, icon.IconBorder, "auctionhouse-itemicon-border-gray")
			end
			if icon.IconBorder.SetVertexColor then icon.IconBorder:SetVertexColor(1, 1, 1, 1) end
			if icon.IconBorder.Show then icon.IconBorder:Show() end
		end
	end
end

local function FillSearchOnShiftClick(name)
	if not name or name == "" then return end
	local isShift = (IsModifiedClick and IsModifiedClick("CHATLINK")) or (IsShiftKeyDown and IsShiftKeyDown())
	if not isShift then return end
	local searchBox = FR.page and FR.page.RecipeList and FR.page.RecipeList.SearchBox
	if searchBox and searchBox.SetText then
		searchBox:SetText(name)
		if FR.ScrollList and FR.ScrollList.QueueSearchRefresh then
			FR.ScrollList.QueueSearchRefresh(FR.page)
		end
	end
end

local function GetPanel(page)
	if S.panel then return S.panel end
	local form = page.SchematicForm
	S.panel = CreateFrame("Frame", nil, page)
	S.panel:SetAllPoints(form)
	if form and form.GetFrameLevel and S.panel.SetFrameLevel then
		S.panel:SetFrameLevel((form:GetFrameLevel() or 10) + 12)
	end
	if S.panel.EnableMouse then S.panel:EnableMouse(true) end
	S.panel:Hide()
	S.panel.background = S.panel:CreateTexture(nil, "BACKGROUND")
	S.panel.insetBackdrop = S.panel:CreateTexture(nil, "BORDER")

	S.panel.icon = CreatePortrait(S.panel, form and form.OutputIcon)
	F.BindDetailItemTooltip(S.panel.icon)
	BindItemFocus(S.panel.icon)
	S.panel.icon:SetScript("OnClick", function(self, button)
		if button and button ~= "LeftButton" then return end
		if self.itemID then
			local getInfo = C_Item.GetItemInfo or GetItemInfo
			local name, link
			if getInfo then name, link = getInfo(self.itemID) end
			if link and (F.HandleModifiedLinkClick and F.HandleModifiedLinkClick(link) or (not F.HandleModifiedLinkClick and HandleModifiedItemClick and HandleModifiedItemClick(link))) then return end
			FillSearchOnShiftClick(name or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(self.itemID)))
		elseif self.spellID then
			local link
			if F.IsAuctionHouseLinkTarget and F.IsAuctionHouseLinkTarget() and F.ResolveAuctionRecipeLink then
				link = F.ResolveAuctionRecipeLink(self.spellID, S.panel and S.panel.frLearned == true)
			end
			if not link and C_TradeSkillUI and type(C_TradeSkillUI.GetRecipeLink) == "function" then
				local ok, recipeLink = pcall(C_TradeSkillUI.GetRecipeLink, self.spellID)
				if ok and type(recipeLink) == "string" and recipeLink ~= "" then link = recipeLink end
			end
			if not link and C_Spell and type(C_Spell.GetSpellLink) == "function" then
				local ok, spellLink = pcall(C_Spell.GetSpellLink, self.spellID)
				if ok and type(spellLink) == "string" and spellLink ~= "" then link = spellLink end
			end
			if not link and type(GetSpellLink) == "function" then
				local ok, spellLink = pcall(GetSpellLink, self.spellID)
				if ok and type(spellLink) == "string" and spellLink ~= "" then link = spellLink end
			end
			local handled = false
			if link then
				handled = (F.HandleModifiedLinkClick and F.HandleModifiedLinkClick(link))
					or (not F.HandleModifiedLinkClick and HandleModifiedItemClick and HandleModifiedItemClick(link))
					or false
				if not handled and IsModifiedClick and IsModifiedClick("CHATLINK") then
					handled = (F.InsertChatLink and F.InsertChatLink(link))
						or (not F.InsertChatLink and ChatEdit_InsertLink and ChatEdit_InsertLink(link))
						or false
				end
			end
			if not handled then
				local spellName = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(self.spellID))
					or (ns.RecipeNames and ns.RecipeNames[self.spellID])
				FillSearchOnShiftClick(spellName)
			end
		end
	end)

	S.panel.title = S.panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightMed2")
	S.panel.title:SetPoint("LEFT", S.panel.icon, "RIGHT", 14, 17)
	S.panel.title:SetPoint("RIGHT", S.panel, "RIGHT", -46, 0)
	S.panel.title:SetJustifyH("LEFT")

	S.panel.requiredTools = S.panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	if form and form.RequiredTools and form.RequiredTools.GetFontObject and form.RequiredTools:GetFontObject() then
		S.panel.requiredTools:SetFontObject(form.RequiredTools:GetFontObject())
	end
	S.panel.requiredTools:SetPoint("TOPLEFT", S.panel.title, "BOTTOMLEFT", 0, -4)
	S.panel.requiredTools:SetPoint("RIGHT", S.panel, "RIGHT", -16, 0)
	S.panel.requiredTools:SetJustifyH("LEFT")
	S.panel.requiredTools:Hide()

	S.panel.sub = S.panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	S.panel.sub:SetPoint("TOPLEFT", S.panel.title, "BOTTOMLEFT", 0, -4)
	S.panel.sub:SetJustifyH("LEFT")

	S.panel.description = S.panel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	if form and form.Description then
		if form.Description.GetFontObject and form.Description:GetFontObject() then
			S.panel.description:SetFontObject(form.Description:GetFontObject())
		elseif form.Description.GetFont then
			local fp, fh, ff = form.Description:GetFont()
			if fp and fh then S.panel.description:SetFont(fp, fh, ff) end
		end
		if form.Description.GetSpacing and S.panel.description.SetSpacing then
			local sp = form.Description:GetSpacing()
			if sp then S.panel.description:SetSpacing(sp) end
		end
	end
	S.panel.description:SetTextColor(1, 1, 1, 1)
	S.panel.description:SetPoint("TOPLEFT", S.panel.icon, "BOTTOMLEFT", -1, -12)
	S.panel.description:SetJustifyH("LEFT")
	if S.panel.description.SetWordWrap then S.panel.description:SetWordWrap(true) end
	S.panel.description:Hide()

	S.panel.reagentsLabel = S.panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	local nativeReagentsLabel = form and form.Reagents and form.Reagents.Label
	if nativeReagentsLabel and nativeReagentsLabel.GetFontObject and nativeReagentsLabel:GetFontObject() then
		S.panel.reagentsLabel:SetFontObject(nativeReagentsLabel:GetFontObject())
	end
	S.panel.reagentsLabel:SetHeight(20)
	local reagentsJustifyV = (nativeReagentsLabel and nativeReagentsLabel.GetJustifyV and nativeReagentsLabel:GetJustifyV()) or "MIDDLE"
	S.panel.reagentsLabel:SetJustifyV(reagentsJustifyV)
	S.panel.reagentsLabel:SetPoint("TOPLEFT", S.panel.icon, "BOTTOMLEFT", -1, -33)
	S.panel.reagentsLabel:SetText((PROFESSIONS_COLUMN_HEADER_REAGENTS or L["Reagents"]) .. ":")
	S.panel.reagents = {}

	S.panel:SetScript("OnSizeChanged", function(self)
		if self:IsShown() and activePageForPanel and S.currentSpell then
			F.RenderPanel(activePageForPanel, S.currentSpell)
		end
	end)
	return S.panel
end

local REAGENT_ICON_SIZE = 39

local function GetReagentButton(p, index)
	local r = p.reagents[index]
	if r then return r end
	local ok, native = pcall(CreateFrame, "ItemButton", nil, p, "ProfessionsButtonTemplate")
	if ok and native and native.IconBorder and native.SetItem and native.SetSlotQuality and native.SetItemButtonCount then
		r = native
		r.useProfessionReagentStyle = true
		F.BindDetailItemTooltip(r)
	else
		if ok and native then native:Hide() end
		r = F.CreateDetailItemButton(p)
		local border = r:CreateTexture(nil, "OVERLAY")
		border:SetAtlas("Professions-Slot-Frame")
		border:SetAllPoints()
	end
	r:SetSize(REAGENT_ICON_SIZE, REAGENT_ICON_SIZE)
	BindItemFocus(r, true)
	r.text = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.text:SetPoint("LEFT", r, "RIGHT", 7, 0)
	r.text:SetSize(90, 36)
	r.text:SetJustifyH("LEFT")
	r.text:SetJustifyV("MIDDLE")
	r:SetScript("OnClick", function(self, button)
		if button and button ~= "LeftButton" then return end
		local getInfo = C_Item.GetItemInfo or GetItemInfo
		if not (getInfo and self.itemID) then return end
		local name, link = getInfo(self.itemID)
		if link and (F.HandleModifiedLinkClick and F.HandleModifiedLinkClick(link) or (not F.HandleModifiedLinkClick and HandleModifiedItemClick and HandleModifiedItemClick(link))) then return end
		FillSearchOnShiftClick(name or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(self.itemID)))
	end)
	-- Resolve the item on use: these buttons are recycled between recipes.
	if FR.navigation then FR.navigation:Bind(r, function() return r.itemID end, r.text) end
	p.reagents[index] = r
	return r
end

function F.PanelOptionEnabled(key)
	return not ForeverRecipesDB or ForeverRecipesDB[key] ~= false
end

local function FormatRequiredTools(spell)
	if not (C_TradeSkillUI and C_TradeSkillUI.GetRecipeRequirements) then return nil end
	local ok, reqs = pcall(C_TradeSkillUI.GetRecipeRequirements, spell)
	if not (ok and type(reqs) == "table" and #reqs > 0) then return nil end
	local parts = {}
	for _, req in ipairs(reqs) do
		if type(req) == "table" and type(req.name) == "string" and req.name ~= "" then
			if req.met == false then
				parts[#parts + 1] = "|cffff2020" .. req.name .. "|r"
			else
				parts[#parts + 1] = "|cffffffff" .. req.name .. "|r"
			end
		end
	end
	if #parts == 0 then return nil end
	local fmt = PROFESSIONS_REQUIRED_TOOLS or (L["Requires"] .. ": %s")
	return fmt:format(table.concat(parts, ", "))
end

local function GetRecipeDescriptionText(spell)
	local desc
	if C_TradeSkillUI and type(C_TradeSkillUI.GetRecipeDescription) == "function" then
		local ok, text = pcall(C_TradeSkillUI.GetRecipeDescription, spell, {})
		if ok and type(text) == "string" then desc = text end
	end
	if (not desc or desc == "") and C_Spell and type(C_Spell.GetSpellDescription) == "function" then
		local ok, text = pcall(C_Spell.GetSpellDescription, spell)
		if ok and type(text) == "string" then desc = text end
	end
	if type(desc) == "string" then
		desc = desc:match("^%s*(.-)%s*$")
		if desc ~= "" then return desc end
	end
	return nil
end

function F.RenderPanel(page, spell)
	local p = S.panel
	local data = ns.Recipes[spell]
	if not p or not data then return end
	S.currentSpell = spell
	ApplyFormArt(page, p)

	local width = math.max(260, p:GetWidth() or (page.SchematicForm and page.SchematicForm:GetWidth()) or 480)
	local sInfo = C_Spell.GetSpellInfo(spell)
	local product = data[4]

	p.title:SetText(sInfo and sInfo.name or (ns.RecipeNames and ns.RecipeNames[spell]) or (L["Spell "] .. spell))
	if product then
		PaintPortrait(p.icon, product[1], product[2], sInfo and sInfo.iconID, spell)
		local q = C_Item.GetItemQualityByID(product[1])
		local color = q and ITEM_QUALITY_COLORS[q]
		if color then p.title:SetTextColor(color.r, color.g, color.b) else p.title:SetTextColor(1, 0.82, 0) end
	else
		PaintPortrait(p.icon, nil, 0, sInfo and sInfo.iconID, spell)
		p.title:SetTextColor(1, 0.82, 0)
	end

	local toolsText = FormatRequiredTools(spell)
	p.sub:ClearAllPoints()
	if toolsText then
		p.requiredTools:SetText(toolsText)
		p.requiredTools:Show()
		p.sub:SetPoint("TOPLEFT", p.requiredTools, "BOTTOMLEFT", 0, -6)
	else
		p.requiredTools:SetText("")
		p.requiredTools:Hide()
		p.sub:SetPoint("TOPLEFT", p.title, "BOTTOMLEFT", 0, -4)
	end

	local isLearned = S.panel and S.panel.frLearned == true
	p.sub:SetText(isLearned and ("|cff40ff40" .. (L["Learned"]) .. "|r") or L["|cffff4040Not learned|r"])
	local descText = not product and GetRecipeDescriptionText(spell) or nil
	if not descText and product and C_TradeSkillUI and type(C_TradeSkillUI.GetRecipeDescription) == "function" then
		local ok, text = pcall(C_TradeSkillUI.GetRecipeDescription, spell, {})
		if ok and type(text) == "string" then
			text = text:match("^%s*(.-)%s*$")
			if text ~= "" then descText = text end
		end
	end
	p.icon.frDescription = descText
	p.reagentsLabel:ClearAllPoints()
	if descText and p.description then
		p.description:SetWidth(math.max(200, width - 44))
		p.description:SetText(descText)
		p.description:Show()
		p.reagentsLabel:SetPoint("TOPLEFT", p.description, "BOTTOMLEFT", 0, -21)
	else
		if p.description then
			p.description:SetText("")
			p.description:Hide()
		end
		p.reagentsLabel:SetPoint("TOPLEFT", p.icon, "BOTTOMLEFT", -1, -33)
	end

	local reagents = data[3]
	local count = #reagents / 2
	local expand = FR.WindowExpand
	local expanded = expand and expand.IsEnabled()
	local metrics = expand and expand.GetReagentLayoutMetrics and expand.GetReagentLayoutMetrics(width)
	local cols = metrics and metrics.cols or (expanded and 3 or 2)
	local cellW = metrics and metrics.cellWidth or (expanded and 147 or 165)
	local slotH = metrics and metrics.slotHeight or 50
	local spacingY = metrics and metrics.spacingY or -5
	local rowStep = math.max(REAGENT_ICON_SIZE + 6, slotH + spacingY)
	local maxNameW = metrics and metrics.nameWidth or (cols == 3 and 90 or 108)
	local textW = math.max(76, math.min(cellW - 46, maxNameW))

	local getCount = C_Item and C_Item.GetItemCount or GetItemCount
	local reagentVisChanged = false
	for n = 1, count do
		local itemID, qty = reagents[n * 2 - 1], reagents[n * 2]
		local isNew = p.reagents[n] == nil
		local r = GetReagentButton(p, n)
		if isNew or not r:IsShown() then reagentVisChanged = true end
		if r.itemID ~= itemID then F.HidePanelTooltip(r) end
		if r.useProfessionReagentStyle then
			r.itemID = itemID
			r:SetItem(itemID)
			r:SetSlotQuality((C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(itemID)) or 1)
			r:SetItemButtonCount(0)
		else
			F.SetDetailButtonItem(r, itemID, 0, true)
		end
		r:ClearAllPoints()
		local col, row = (n - 1) % cols, math.floor((n - 1) / cols)
		r:SetPoint("TOPLEFT", p.reagentsLabel, "BOTTOMLEFT", 1 + col * cellW, -5.5 - row * rowStep)
		r.text:SetWidth(textW)
		local owned = (getCount and getCount(itemID, false)) or 0
		local name = F.ItemName(itemID)
		r.text:SetText(("%d/%d %s"):format(owned, qty, name))
		if owned >= qty then
			r.text:SetTextColor(1, 1, 1)
		else
			r.text:SetTextColor(0.62, 0.62, 0.62)
		end
		r:Show()
		r.text:Show()
	end
	for n = count + 1, #p.reagents do
		if p.reagents[n]:IsShown() then reagentVisChanged = true end
		p.reagents[n]:Hide()
		p.reagents[n].text:Hide()
	end
	p.reagentsLabel:SetShown(count > 0)
	if F.UpdateUnlearnedAuctionatorSearch then
		F.UpdateUnlearnedAuctionatorSearch(p, spell, data)
	end
	if F.UpdateUnlearnedAuctionMasterPrices then
		local slotW = metrics and metrics.slotWidth or (expanded and 142 or 160)
		F.UpdateUnlearnedAuctionMasterPrices(p, spell, data, textW, slotW)
	end
	if reagentVisChanged then RefreshGamepadGroups() end
	if FR.Favorites and FR.Favorites.UpdateDetails then
		local info = p.frRecipeInfo or (F.BuildRecipeInfo and F.BuildRecipeInfo(spell, data))
		if info then FR.Favorites.UpdateDetails(page, info, p) end
	end
	if FR.navigation and FR.navigation.SyncSecureTargets then
		FR.navigation:SyncSecureTargets()
		if C_Timer and C_Timer.After then
			C_Timer.After(0, function()
				if S.panel and S.panel:IsShown() then
					if F.PlaceSlider then F.PlaceSlider(page) end
					if FR.navigation and FR.navigation.SyncSecureTargets then
						FR.navigation:SyncSecureTargets()
					end
				end
			end)
		end
	end
end

local CRAFT_CONTROLS = { "CreateButton", "CreateAllButton", "CreateMultipleInputBox", "GamepadCreateMultiple" }

function F.HideCraftControls(page)
	for _, key in ipairs(CRAFT_CONTROLS) do
		if page[key] then page[key]:Hide() end
	end
end

function F.ShowForeverRecipe(page, recipeInfo)
	local form = page.SchematicForm
	activePageForPanel = page
	F.SetNativeSchematicMasked(page, true)
	F.HideCraftControls(page)
	local p = GetPanel(page)
	p.frRecipeInfo = recipeInfo
	p.frLearned = recipeInfo and recipeInfo.learned == true or false
	p:ClearAllPoints()
	p:SetAllPoints(form)
	if form and form.GetFrameLevel and p.SetFrameLevel then
		p:SetFrameLevel((form:GetFrameLevel() or 10) + 12)
	end
	p:Show()
	F.RenderPanel(page, recipeInfo.recipeID)
end

function F.HideForeverPanel(page, targetInfo, skipCraftRestore)
	if S.panel and S.panel:IsShown() then
		FR.Favorites.UpdateDetails(page, nil)
		S.currentSpell = nil
		S.panel.frRecipeInfo = nil
		S.panel.frLearned = nil
		S.panel:Hide()
		if not (FR.GatheringPanel and FR.GatheringPanel.Selected and FR.GatheringPanel.Selected()) then
			F.SetNativeSchematicMasked(page, false)
			if not skipCraftRestore and not F.IsLinkedView() then
				local form = page and page.SchematicForm
				local info = targetInfo or (form and form.GetRecipeInfo and form:GetRecipeInfo())
				if info and info.learned == true and not info.disabled then
					local canMulti = info.canCreateMultiple == true and not info.isEnchantingRecipe
					local isGamepad = InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()
					if page.CreateButton then page.CreateButton:Show() end
					if page.CreateAllButton then page.CreateAllButton:SetShown(canMulti) end
					if page.CreateMultipleInputBox then page.CreateMultipleInputBox:SetShown(canMulti and not isGamepad) end
					if page.GamepadCreateMultiple then page.GamepadCreateMultiple:SetShown(canMulti and isGamepad) end
				end
			end
		end
		if FR.navigation and FR.navigation.SyncSecureTargets then
			FR.navigation:SyncSecureTargets()
		end
	end
end

function FR.NativeRecipeSelected(page, spell)
	if not spell or S.currentSpell ~= spell or (S.panel and S.panel:IsShown()) then return false end
	local form = page and page.SchematicForm
	if not form or not form:IsShown() then return false end
	local info = form.GetRecipeInfo and form:GetRecipeInfo()
	local transaction = form.GetTransaction and form:GetTransaction()
	return info and info.recipeID == spell and transaction
		and transaction:GetRecipeID() == spell or false
end

