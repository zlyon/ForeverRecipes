-- ForeverRecipes | UI/SourcePanel.lua
-- Recipe source chips bar, recipe-level faction badge, Enchanting target slot layout,
-- and adaptive vertical anchoring below native reagents.

local ADDON, ns = ...
local L = ns.L
local FR, S, F = ns.FR, ns.state, ns.internal

function F.GetSourcePanel(page)
	if S.sourcePanel then return S.sourcePanel end
	local f = CreateFrame("Frame", nil, page)
	f.rows = {}
	f.content = f
	f:Hide()
	S.sourcePanel = f
	return f
end

local CHIP_HEIGHT = 22
local CHIP_GAP = 6
F.CHIP_COLORS = {
	crossFaction = "66ccff",
	automatic = "66ccff", crafted = "66ccff", interactable = "66ccff",
	trainer = "66ccff", gathering = "66ccff", vendor = "5dd75d", drop = "ff6a4d",
	quest = "ffd100", specialization = "ffd100", recipeItem = "c0a0ff", sourceLocked = "ffd100", unknown = "aaaaaa",
}

function F.CloseSpecializationPicker(owner)
	local picker = FR.DestinationPicker
	if picker and picker.frame and picker.group and picker.group.sourceType == "specialization"
		and (not owner or picker.owner == owner) and picker.frame:IsShown() then
		picker.frame:Hide()
	end
end

function F.CreateSourceChip(parent)
	local chip = CreateFrame("Button", nil, parent)
	chip:SetHeight(CHIP_HEIGHT)
	chip.bg = chip:CreateTexture(nil, "BACKGROUND")
	chip.bg:SetPoint("TOPLEFT", chip, "TOPLEFT", 0, -1)
	chip.bg:SetPoint("BOTTOMRIGHT", chip, "BOTTOMRIGHT")
	-- Keep the chip fill consistent over both recipe and Gathering artwork.
	chip.bg:SetColorTexture(0.06, 0.05, 0.04, 1)
	chip.line = chip:CreateTexture(nil, "BORDER")
	if PixelUtil and PixelUtil.SetHeight then
		PixelUtil.SetHeight(chip.line, 2.5)
	else
		chip.line:SetHeight(2.5)
	end
	chip.line:SetPoint("BOTTOMLEFT")
	chip.line:SetPoint("BOTTOMRIGHT")
	chip.hl = chip:CreateTexture(nil, "HIGHLIGHT")
	chip.hl:SetAllPoints()
	chip.hl:SetColorTexture(1, 1, 1, 0.12)
	chip.text = chip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	chip.text:SetPoint("CENTER", 0, 1)
	return chip
end

function F.SetSourceChipColor(chip, color)
	chip.line:SetColorTexture(tonumber(color:sub(1, 2), 16) / 255, tonumber(color:sub(3, 4), 16) / 255, tonumber(color:sub(5, 6), 16) / 255, 0.8)
end

-- Keep creature shortlists and world/container sources in one chip.
local function GetChip(panelFrame, i)
	local chip = panelFrame.rows[i]
	if chip then return chip end
	chip = F.CreateSourceChip(panelFrame)
	chip:SetScript("OnEnter", F.ChipEnter)
	chip.UpdateTooltip = F.ChipEnter
	chip:SetScript("OnLeave", F.HidePanelTooltip)
	chip:SetScript("OnHide", function(self)
		if S.dropHover and S.dropHover.owner == self then S.dropHover:Hide() end
		F.HidePanelTooltip(self)
		F.CloseSpecializationPicker(self)
	end)
	chip:SetScript("OnClick", F.ChipClick)
	panelFrame.rows[i] = chip
	return chip
end

-- Compact "Source:" line of hoverable chips; the details live in each chip's tooltip.
local FACTION_ICONS = {
	H = { "Interface\\TargetingFrame\\UI-PVP-Horde", L["Horde only"], "Horde" },
	A = { "Interface\\TargetingFrame\\UI-PVP-Alliance", L["Alliance only"], "Alliance" },
}

local function GetFactionIcon(panelFrame)
	local icon = panelFrame.factionIcon
	if icon then return icon end
	icon = CreateFrame("Frame", nil, panelFrame)
	icon:SetSize(CHIP_HEIGHT, CHIP_HEIGHT)
	icon.tex = icon:CreateTexture(nil, "ARTWORK")
	icon.tex:SetAllPoints()
	icon.tex:SetTexCoord(0, 0.59375, 0, 0.59375)
	icon:EnableMouse(true)
	icon:SetScript("OnEnter", function(self)
		local tip = F.OwnTooltip(self, "ANCHOR_RIGHT")
		if not tip then return end
		tip:SetText(self.title)
		if self.sourceOnly then
			tip:AddLine(L["Direct sources belong to the "] .. self.sourceFaction .. ".", 1, 1, 1, true)
			tip:AddLine(L["The recipe item is tradeable."], 0.4, 0.8, 1)
			if self.blocked then tip:AddLine(L["Check the neutral Auction House for player listings."], 1, 0.82, 0, true) end
		elseif self.blocked then
			tip:AddLine(L["Not available to your faction"], 1, 0.2, 0.2)
		else
			tip:AddLine(L["Available to your faction"], 0.3, 1, 0.3)
		end
		if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(tip, 1) end
		tip:Show()
	end)
	icon:SetScript("OnLeave", function(self) F.HideOwnTooltip(self) end)
	panelFrame.factionIcon = icon
	return icon
end

local function PlaceChip(chip, width, x, y, rowWidth)
	if x + width > rowWidth and x > 0 then x, y = 0, y + CHIP_HEIGHT + CHIP_GAP end
	chip:SetWidth(width)
	chip:ClearAllPoints()
	chip:SetPoint("TOPLEFT", x, -y)
	chip:Show()
	return x + width + CHIP_GAP, y
end

function F.FillSourcePanel(panelFrame, entries, faction, specialization, width, actionChip)
	if not panelFrame.label then
		panelFrame.label = panelFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		panelFrame.label:SetText(L["Source"])
	end
	local groups = F.GroupEntries(entries)
	if specialization then
		local index = #groups + 1
		for i, group in ipairs(groups) do
			if group.sourceType == "quest" then index = i + 1; break end
			if group.sourceType == "sourceLocked" then index = i; break end
		end
		table.insert(groups, index, specialization)
	end
	width = width or panelFrame:GetWidth()
	if not width or width < 50 then width = 280 end
	panelFrame.label:ClearAllPoints()
	panelFrame.label:SetPoint("TOPLEFT", 0, -5)
	local x, y = panelFrame.label:GetStringWidth() + 10, 0
	for i, g in ipairs(groups) do
		local chip = GetChip(panelFrame, i)
		chip.group = g
		local informational = g.locked or g.sourceType == "automatic" or g.sourceType == "crafted" or g.sourceType == "sourceLocked"
			or (g.sourceType == "interactable" and not g.loc)
		chip:SetScript("OnClick", not informational and not g.linked and F.ChipClick or nil)
		chip.hl:SetAlpha(informational and 0 or 1)
		local color = F.CHIP_COLORS[g.sourceType] or "ffffff"
		local count = g.count > 0 and (" |cffaaaaaa(" .. g.count .. ")|r") or ""
		if g.sourceType == "quest" or g.sourceType == "crossFaction" or g.sourceType == "crafted" or g.sourceType == "sourceLocked" or g.sourceType == "interactable" then count = "" end
		chip.text:SetText(F.Colored(g.label, color) .. count)
		F.SetSourceChipColor(chip, color)
		chip.text:ClearAllPoints()
		if g.icon then
			if not chip.icon then
				chip.icon = chip:CreateTexture(nil, "ARTWORK")
				chip.icon:SetSize(14, 14)
				chip.icon:SetPoint("LEFT", 8, 1)
			end
			chip.icon:SetTexture(g.icon)
			chip.icon:Show()
			chip.text:SetPoint("LEFT", chip.icon, "RIGHT", 4, 0)
		else
			if chip.icon then chip.icon:Hide() end
			chip.text:SetPoint("CENTER", 0, 1)
		end
		local w = chip.text:GetStringWidth() + 16 + (g.icon and 18 or 0)
		x, y = PlaceChip(chip, w, x, y, width)
	end
	for i = #groups + 1, #panelFrame.rows do panelFrame.rows[i]:Hide() end
	if actionChip then x, y = PlaceChip(actionChip, actionChip:GetWidth(), x, y, width) end
	local icon = GetFactionIcon(panelFrame)
	local fi = faction and FACTION_ICONS[faction]
	if fi then
		if x + CHIP_HEIGHT > width and x > 0 then x, y = 0, y + CHIP_HEIGHT + CHIP_GAP end
		local mine = UnitFactionGroup("player") == "Horde" and "H" or "A"
		icon.tex:SetTexture(fi[1])
		icon.sourceOnly = entries.tradeableRecipe
		icon.sourceFaction = fi[3] == "Alliance" and L["Alliance"] or L["Horde"]
		icon.title = icon.sourceOnly and (icon.sourceFaction .. L[" sources"]) or fi[2]
		icon.blocked = faction ~= mine
		icon.tex:SetDesaturated(icon.blocked)
		icon.tex:SetAlpha(icon.blocked and 0.6 or 1)
		icon:ClearAllPoints()
		icon:SetPoint("TOPLEFT", x, -y)
		icon:Show()
	else
		icon:Hide()
	end
	panelFrame:SetHeight(y + CHIP_HEIGHT + 2)
end

function F.LowestReagentBottom(page)
	local form = page.SchematicForm
	local lowest
	local function consider(f)
		if f and f:IsShown() then
			local b = f:GetBottom()
			if b and (not lowest or b < lowest) then lowest = b end
		end
	end
	if S.panel and S.panel:IsShown() then
		for _, r in ipairs(S.panel.reagents) do consider(r) end
		if not lowest and S.panel.icon then consider(S.panel.icon) end
		return lowest, S.panel
	end
	if form.reagentSlotPool and form.reagentSlotPool.EnumerateActive then
		for slot in form.reagentSlotPool:EnumerateActive() do consider(slot) end
	end
	return lowest, form
end

local enchantSlotState = setmetatable({}, { __mode = "k" })
local enchantLabelAlpha = setmetatable({}, { __mode = "k" })

function F.UpdateEnchantTarget(page)
	local form = page and page.SchematicForm
	local slot = form and form.enchantSlot
	if not slot then return end
	local state = enchantSlotState[slot]
	if not state then
		state = { nativeShown = slot:IsShown(), updating = false }
		enchantSlotState[slot] = state
		-- Track native intent even when our option already has the slot hidden.
		local function NativeVisibility(shown)
			if state.updating then return end
			state.nativeShown = shown
			F.UpdateEnchantTarget(page)
		end
		hooksecurefunc(slot, "Show", function() NativeVisibility(true) end)
		hooksecurefunc(slot, "Hide", function() NativeVisibility(false) end)
		hooksecurefunc(slot, "SetShown", function(_, shown) NativeVisibility(not not shown) end)
	end
	local enabled = F.PanelOptionEnabled("showPanelEnchantTarget")
	local shown = enabled and state.nativeShown
	if slot:IsShown() ~= shown then
		state.updating = true
		if shown then slot:Show() else slot:Hide() end
		state.updating = false
	end
	local optional = form and form.OptionalReagents
	local label = optional and optional.Label
	if label then
		if not enabled and state.nativeShown then
			if enchantLabelAlpha[label] == nil then enchantLabelAlpha[label] = label:GetAlpha() end
			label:SetAlpha(0)
		elseif enchantLabelAlpha[label] ~= nil then
			label:SetAlpha(enchantLabelAlpha[label]); enchantLabelAlpha[label] = nil
		end
	end
end

function F.NativeContentBottom(page)
	local form = page.SchematicForm
	local lowest
	local function consider(f)
		if f and f:IsShown() and f ~= S.slider and f ~= S.sourcePanel then
			local bottom = f:GetBottom()
			if bottom and (not lowest or bottom < lowest) then lowest = bottom end
		end
	end
	if form.reagentSlotPool and form.reagentSlotPool.EnumerateActive then
		for slot in form.reagentSlotPool:EnumerateActive() do consider(slot) end
	end
	if form.optionalReagentSlotPool and form.optionalReagentSlotPool.EnumerateActive then
		for slot in form.optionalReagentSlotPool:EnumerateActive() do consider(slot) end
	end
	-- Use bounds only for slot/target controls; container frames span the
	-- whole form and would push our controls outside the window.
	local target = form.enchantSlot
	if target and target:IsShown() then
		consider(target)
		consider(target.Button)
		local label = form.OptionalReagents and form.OptionalReagents.Label
		if label and (not label.GetAlpha or label:GetAlpha() > 0) then
			consider(label)
		end
	end
	local function ConsiderSlotChildren(parent)
		if not parent:IsShown() then return end
		for _, child in ipairs({ parent:GetChildren() }) do
			local name = child.GetName and child:GetName() or ""
			name = name:lower()
			if name:find("itemslot", 1, true)
				or name:find("inputslot", 1, true)
				or name:find("target", 1, true)
				or name:find("enchantingitem", 1, true) then
				consider(child)
			end
			ConsiderSlotChildren(child)
		end
	end
	ConsiderSlotChildren(form)
	if form.itemSlot then consider(form.itemSlot) end
	if form.ItemSlot then consider(form.ItemSlot) end
	if form.inputSlot then consider(form.inputSlot) end
	if form.InputSlot then consider(form.InputSlot) end
	local auctionator = _G.AuctionatorCraftingInfoProfessionsFrame
	if auctionator and auctionator:IsVisible() and auctionator.SearchButton
		and auctionator.SearchButton:IsShown() then
		consider(auctionator.SearchButton)
	end
	return lowest, form
end

function F.AnchorSourcePanel(sourcePanel, details, hasContent)
	sourcePanel:ClearAllPoints()
	sourcePanel:SetPoint("TOPLEFT", details, "BOTTOMLEFT", 0, hasContent and -12 or 0)
	sourcePanel:SetPoint("RIGHT", details, "RIGHT", 0, 0)
end

function F.PlaceSourcePanel(page)
	if not S.sourcePanel or not S.sourcePanel:IsShown() or not S.slider or not S.slider:IsShown() then return end
	F.AnchorSourcePanel(S.sourcePanel, S.slider, S.slider.hasContent)
end

