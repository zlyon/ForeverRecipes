-- Addon-owned details for gathering materials selected in the profession list.
local _, ns = ...
local L, FR, S, F = ns.L, ns.FR, ns.state, ns.internal
local G = ns.Gathering
local P = {}
FR.GatheringPanel = P

function P.IsEnabled()
	return not ForeverRecipesDB or ForeverRecipesDB.showGatheringHelper ~= false
end

local panel
local nativeControls = { "CreateButton", "CreateAllButton", "CreateMultipleInputBox" }
local thresholdGutter = 10
local lootIconSize = 39
local FISHING_ICON = 136245

local function InCombat()
	return InCombatLockdown and InCombatLockdown()
end

local function RefreshNavigation()
	if F.RefreshProfessionsSmartNav then
		F.RefreshProfessionsSmartNav()
		return
	end
	local nav = _G.SmartNavigation
	if nav and nav.RefreshButtonGroups and _G.ProfessionsFrame and _G.ProfessionsFrame:IsVisible() and not InCombat()
		and InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled() then
		pcall(nav.RefreshButtonGroups, nav, _G.ProfessionsFrame)
	end
end

local function CloseLocationsPicker()
	local picker = FR.DestinationPicker
	local owner = picker.owner
	if owner and picker.frame and owner:GetParent() == panel.sourcePanel then
		picker.frame:Hide()
	end
end

local function OpenLocations()
	if not panel.entry or not panel:IsVisible() then return end
	if InCombat() then F.Print(L["Cannot open destinations during combat."]); return end
	if G.IsFishing(panel.entry.line) and panel.entry.zoneID then
		local dest = G.ZoneDestination(panel.entry.zoneID)
		if not (dest and dest.available and G.MarkZone(dest.mapID, dest.x, dest.y)) then
			F.Print(L["Waypoint unavailable"])
		end
		return
	end
	local skill = FR.lastInfo and FR.lastInfo.skillLevel
	local lines, regions, subtitle = G.Destinations(panel.entry, skill)
	FR.DestinationPicker:Open(panel.locations, {
		sourceType = "gathering",
		label = L["Locations"],
		subtitle = subtitle or L["Zone center"],
		note = table.concat({
			L["|cffffd100• Zones:|r Marks the zone center."],
			L["|cffffd100• Entrances:|r Marks the dungeon entrance."],
			L["|cff999999• Spawns are spread across the area, not at the pin.|r"],
		}, "\n"),
		lines = lines,
		regions = regions,
	})
end

local function BindAction(button, action)
	button:EnableMouse(true)
	button:RegisterForClicks("LeftButtonUp")
	button:SetScript("OnMouseUp", function(self, key, inside)
		if key == "LeftButton" and inside ~= false and self:IsEnabled() then action() end
	end)
	button.OnSmartNavClick = function(self)
		if self:IsEnabled() then action() end
		return true
	end
	button.OnSmartNavSelect = function(self) self:LockHighlight() end
	button.OnSmartNavDeselect = function(self) self:UnlockHighlight() end
	return button
end

local function SourceAction(parent, label, action)
	local button = F.CreateSourceChip(parent)
	button.text:SetText(F.Colored(label, "66ccff"))
	button:SetWidth(button.text:GetStringWidth() + 16)
	F.SetSourceChipColor(button, "66ccff")
	return BindAction(button, action)
end

local function TextHover(frame, title, fill)
	frame:EnableMouse(true)
	frame:SetScript("OnEnter", function(self)
		local tip = F.OwnTooltip(self, "ANCHOR_RIGHT")
		if not tip then return end
		tip:SetText(title, 1, 0.82, 0)
		fill(self, tip)
		if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(tip, 1) end
		tip:Show()
	end)
	frame:SetScript("OnLeave", F.HidePanelTooltip)
	frame:SetScript("OnHide", F.HidePanelTooltip)
end

local function BindItemFocus(button)
	button.OnSmartNavSelect = function(self) F.ShowDetailItemTooltip(self, self.itemID) end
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
			icon:SetPoint("TOPLEFT", 28, -28)
		end
		if icon.CountShadow then icon.CountShadow:Hide() end
		icon.texture = icon.Icon
		return icon
	end
	if ok and icon then icon:Hide() end
	icon = CreateFrame("Button", nil, parent)
	icon:SetSize(52, 52)
	icon:SetPoint("TOPLEFT", 28, -28)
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
	texture:SetShown(source and source:IsShown() or false)
	if not source then return end
	local atlas = source:GetAtlas()
	if atlas then texture:SetAtlas(atlas)
	else texture:SetTexture(source:GetTexture()) end
	texture:SetDrawLayer(source:GetDrawLayer())
	texture:ClearAllPoints()
	texture:SetAllPoints(source)
	texture:SetTexCoord(source:GetTexCoord())
	texture:SetVertexColor(source:GetVertexColor())
	texture:SetAlpha(source:GetAlpha())
end

local function ApplyFormArt(page)
	local form = page.SchematicForm
	local insetBackdrop
	for _, region in ipairs({ form:GetRegions() }) do
		if region:IsObjectType("Texture") and region:GetAtlas() == "common-insideframe" then
			insetBackdrop = region
			break
		end
	end
	CopyFormTexture(panel.insetBackdrop, insetBackdrop)
	CopyFormTexture(panel.background, form.Background)
end

local function ScrollBy(delta)
	local scroll = panel.scroll
	local offset = scroll:GetVerticalScroll()
	scroll:SetVerticalScroll(math.max(0, math.min(scroll:GetVerticalScrollRange(), offset + delta)))
end

local function Details(page)
	if panel then return panel end
	if F.HookEstimateTooltipFonts then F.HookEstimateTooltipFonts() end
	local form = page.SchematicForm
	panel = CreateFrame("Frame", nil, page)
	panel:SetAllPoints(form)
	panel:SetFrameLevel((form:GetFrameLevel() or 10) + 12)
	if panel.EnableMouse then panel:EnableMouse(true) end
	panel:Hide()
	-- Forever draws its ornate frame as a texture above the profession artwork.
	panel.background = panel:CreateTexture(nil, "BACKGROUND")
	panel.insetBackdrop = panel:CreateTexture(nil, "BORDER")

	local icon = CreatePortrait(panel, form.OutputIcon)
	F.BindDetailItemTooltip(icon)
	BindItemFocus(icon)
	panel.icon = icon

	local title = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightMed2")
	title:SetPoint("LEFT", icon, "RIGHT", 14, 17)
	title:SetPoint("RIGHT", panel, "RIGHT", -16, 0)
	title:SetJustifyH("LEFT")
	panel.title = title

	local scroll = CreateFrame("ScrollFrame", nil, panel)
	scroll:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", -6 - thresholdGutter, -33)
	scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -22 + thresholdGutter, 64)
	scroll:SetClipsChildren(true)
	scroll:EnableMouse(true)
	scroll:EnableMouseWheel(true)
	scroll:SetScript("OnMouseWheel", function(_, delta) ScrollBy(-delta * 45) end)
	local scrollChild = CreateFrame("Frame", nil, scroll)
	scrollChild:SetSize(1, 1)
	scroll:SetScrollChild(scrollChild)
	-- The native threshold labels are centered on their ticks and extend past the content edges.
	local content = CreateFrame("Frame", nil, scrollChild)
	content:SetPoint("TOPLEFT", thresholdGutter, 0)
	content:SetPoint("BOTTOMRIGHT", -thresholdGutter, 0)
	panel.scroll, panel.scrollChild, panel.content, panel.sections = scroll, scrollChild, content, {}
	panel.lootButtons = {}
	panel.lootLabel = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	local nativeReagentsLabel = form and form.Reagents and form.Reagents.Label
	if nativeReagentsLabel and nativeReagentsLabel.GetFontObject and nativeReagentsLabel:GetFontObject() then
		panel.lootLabel:SetFontObject(nativeReagentsLabel:GetFontObject())
	end
	panel.lootLabel:SetHeight(20)
	local lootJustifyV = (nativeReagentsLabel and nativeReagentsLabel.GetJustifyV and nativeReagentsLabel:GetJustifyV()) or "MIDDLE"
	panel.lootLabel:SetJustifyV(lootJustifyV)

	local sourceAnchor = CreateFrame("Frame", nil, panel)
	sourceAnchor:SetPoint("TOPLEFT", scroll, "TOPLEFT", thresholdGutter, 0)
	sourceAnchor:SetPoint("RIGHT", scroll, "RIGHT", -thresholdGutter, 0)
	local sourcePanel = CreateFrame("Frame", nil, panel)
	sourcePanel.rows = {}
	sourcePanel:SetFrameLevel(scroll:GetFrameLevel() + 2)
	panel.sourceAnchor, panel.sourcePanel = sourceAnchor, sourcePanel
	panel.locations = SourceAction(sourcePanel, L["Locations"], OpenLocations)
	panel.locations:SetScript("OnEnter", function(self)
		if (ns.state and ns.state.activeDestinationMenu and ns.state.activeDestinationMenu:IsShown())
			or not panel.entry then return end
		local tip = F.OwnTooltip(self, "ANCHOR_RIGHT")
		if not tip then return end
		if G.IsFishing(panel.entry.line) and panel.entry.zoneID then
			local dest = G.ZoneDestination(panel.entry.zoneID)
			tip:SetText((dest and dest.name) or panel.title:GetText(), 0.4, 0.8, 1)
			tip:AddLine(" ", 1, 1, 1)
			if dest and dest.available then
				tip:AddLine(dest.entrance and L["Dungeon entrance"] or L["Zone center"], 1, 1, 1)
				tip:AddLine(" ", 1, 1, 1)
				tip:AddLine(L["|cffffd100Click|r to set waypoint"], 0.7, 0.7, 0.7)
			else
				tip:AddLine(L["Waypoint unavailable"], 0.65, 0.65, 0.65, true)
			end
			if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(tip, 1) end
			tip:Show()
			return
		end
		tip:SetText(L["Locations"], 0.4, 0.8, 1)
		local skill = FR.lastInfo and FR.lastInfo.skillLevel
		local zones = G.HoverLocations(panel.entry, skill)
		if #zones > 0 then
			tip:AddLine(" ", 1, 1, 1)
			local hasWaypoint = false
			for _, zone in ipairs(zones) do
				if zone.available then hasWaypoint = true end
				tip:AddLine(zone.name, 1, 1, 1)
				if zone.detail then
					tip:AddLine("  " .. zone.detail, 0.8, 0.8, 0.8, true)
				end
			end
			tip:AddLine(" ", 1, 1, 1)
			if hasWaypoint and FR.DestinationHint then
				tip:AddLine(FR.DestinationHint, 0.7, 0.7, 0.7)
			elseif hasWaypoint then
				tip:AddLine(L["Choose a location to place a waypoint at the center of the zone."], 0.7, 0.7, 0.7, true)
			else
				tip:AddLine(L["Waypoint unavailable"], 0.65, 0.65, 0.65, true)
			end
		else
			tip:AddLine(" ", 1, 1, 1)
			tip:AddLine(L["Waypoint unavailable"], 0.65, 0.65, 0.65, true)
		end
		if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(tip, 1) end
		tip:Show()
	end)
	panel.locations:SetScript("OnLeave", function(self) F.HideOwnTooltip(self) end)
	panel.locations:SetScript("OnHide", F.HidePanelTooltip)
	panel.previous = SourceAction(panel, L["Previous sources"], function() ScrollBy(-scroll:GetHeight() + 20) end)
	panel.previous:SetFrameLevel(scroll:GetFrameLevel() + 2)
	panel.previous:SetPoint("TOPLEFT", sourcePanel, "BOTTOMLEFT", 0, -6)
	panel.more = SourceAction(panel, L["More sources"], function() ScrollBy(scroll:GetHeight() - 20) end)
	panel.more:SetFrameLevel(scroll:GetFrameLevel() + 2)
	panel.more:SetPoint("LEFT", panel.previous, "RIGHT", 6, 0)
	panel.previous:Hide()
	panel.more:Hide()
	panel:SetScript("OnSizeChanged", function()
		if panel.entry then P.Refresh(page) end
	end)
	return panel
end

local function LootButton(index)
	local button = panel.lootButtons[index]
	if button then return button end
	local ok, native = pcall(CreateFrame, "ItemButton", nil, panel.content, "ProfessionsButtonTemplate")
	if ok and native and native.IconBorder and native.SetItem and native.SetSlotQuality and native.SetItemButtonCount then
		button = native
		button.useProfessionReagentStyle = true
		F.BindDetailItemTooltip(button)
	else
		if ok and native then native:Hide() end
		button = F.CreateDetailItemButton(panel.content)
		local border = button:CreateTexture(nil, "OVERLAY")
		border:SetAtlas("Professions-Slot-Frame")
		border:SetAllPoints()
	end
	button:SetSize(lootIconSize, lootIconSize)
	BindItemFocus(button)
	local label = CreateFrame("Frame", nil, button)
	label:SetPoint("LEFT", button, "RIGHT", 7, 0)
	label:EnableMouse(true)
	label:SetScript("OnEnter", function() F.ShowDetailItemTooltip(button, button.itemID) end)
	label:SetScript("OnLeave", function() F.HidePanelTooltip(button) end)
	button.lootName = label:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	button.lootName:SetPoint("LEFT", label, "LEFT")
	button.lootName:SetJustifyH("LEFT")
	button.labelHit = label
	panel.lootButtons[index] = button
	return button
end

local function LayoutLoot(entry, width)
	local loot = G.PossibleLoot(entry)
	local y = 0
	panel.lootLabel:SetShown(#loot > 0)
	panel.lootLabel:ClearAllPoints()
	panel.lootLabel:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 5, -y)
	panel.lootLabel:SetText((G.IsFishing(entry.line) and L["Possible loot"] or L["Bonus drops"]) .. ":")
	local expand = FR.WindowExpand
	local expanded = expand and expand.IsEnabled()
	local metrics = expand and expand.GetReagentLayoutMetrics and expand.GetReagentLayoutMetrics(panel:GetWidth())
	local columns = metrics and metrics.cols or (expanded and 3 or 2)
	local cellWidth = metrics and metrics.cellWidth or (expanded and 147 or 165)
	local slotHeight = metrics and metrics.slotHeight or 50
	local spacingY = metrics and metrics.spacingY or -5
	local bottomOffset = metrics and metrics.bottomOffset or 44.5
	local maxNameWidth = metrics and metrics.nameWidth or (columns == 3 and 90 or 108)
	if #loot > 0 then y = y + 25.5 end
	local rowHeight = lootIconSize
	for index, item in ipairs(loot) do
		local button = LootButton(index)
		if button.itemID ~= item.id then F.HidePanelTooltip(button) end
		if button.useProfessionReagentStyle then
			button.itemID = item.id
			button:SetItem(item.id)
			button:SetSlotQuality(C_Item.GetItemQualityByID(item.id) or 1)
			button:SetItemButtonCount(0)
		else
			F.SetDetailButtonItem(button, item.id, nil, true)
		end
		local column = (index - 1) % columns
		button:ClearAllPoints()
		button:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 6 + column * cellWidth, -y)
		local nameWidth = math.max(1, math.min(cellWidth - 46, maxNameWidth))
		button.lootName:SetWidth(nameWidth)
		button.lootName:SetText(item.name)
		local color = item.missing and 0.65 or 1
		button.lootName:SetTextColor(color, color, color)
		local labelHeight = math.ceil(button.lootName:GetStringHeight())
		button.labelHit:SetSize(nameWidth, math.max(lootIconSize, labelHeight))
		rowHeight = math.max(rowHeight, labelHeight)
		button:Show()
		if index == #loot then
			y = y + math.max(rowHeight, bottomOffset)
		elseif column == columns - 1 then
			y = y + math.max(rowHeight, slotHeight + spacingY)
			rowHeight = lootIconSize
		end
	end
	for index = #loot + 1, #panel.lootButtons do panel.lootButtons[index]:Hide() end
	local changed = panel.lootCount ~= #loot
	panel.lootCount = #loot
	return y > 0 and y + 16 or 0, changed
end

local function Section(index)
	local section = panel.sections[index]
	if section then return section end
	section = CreateFrame("Frame", nil, panel.content)
	section.title = section:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	section.title:SetPoint("TOPLEFT")
	section.title:SetPoint("RIGHT")
	section.title:SetJustifyH("LEFT")
	section.requirementRow = F.CreateDetailRow(section, L["Required"], true)
	section.requirementRow:Show()
	section.difficulty = F.CreateDetailRow(section, L["Skill-up chance (est.)"], true)
	section.estimateRows = { section.difficulty }
	section.requirementRow:EnableMouse(true)
	section.requirementRow:SetScript("OnEnter", function(self)
		if self.detail and F.ShowRequirementTooltip then F.ShowRequirementTooltip(self, self.detail) end
	end)
	section.requirementRow:SetScript("OnLeave", F.HidePanelTooltip)
	section.requirementRow:SetScript("OnHide", F.HidePanelTooltip)
	section.difficulty:EnableMouse(true)
	section.difficulty:SetScript("OnEnter", function(self)
		if self.tooltipFill then
			local tip = F.OwnTooltip(self, "ANCHOR_RIGHT")
			if not tip then return end
			tip:SetText(self.tooltipTitle or "", 1, 0.82, 0)
			self.tooltipFill(self, tip)
			if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(tip, 1) end
			tip:Show()
		elseif self.detail and F.ESTIMATE_TOOLTIP and F.ESTIMATE_TOOLTIP[2] then
			F.ESTIMATE_TOOLTIP[2](self, self.detail)
		end
	end)
	section.difficulty:SetScript("OnLeave", function(self)
		if self.tooltipFill then F.HidePanelTooltip(self)
		elseif F.HideEstimateTooltip then F.HideEstimateTooltip() end
	end)
	section.difficulty:SetScript("OnHide", F.HidePanelTooltip)
	panel.sections[index] = section
	return section
end

local function SetDetail(row, width, value, fullWidth, textOffset)
	row.label:SetShown(not fullWidth)
	row.label:SetPoint("LEFT", 0, textOffset or 0)
	row.value:ClearAllPoints()
	row.value:SetPoint("RIGHT", 0, textOffset or 0)
	row.value:SetWidth(fullWidth and width or 0)
	row.value:SetJustifyH(fullWidth and "LEFT" or "RIGHT")
	row.value:SetText(value)
	row:SetHeight(fullWidth and math.max(16, math.ceil(row.value:GetStringHeight())) or 16)
end

local function PlaceSection(index, width, y, name, requirement, status, bands, skill, fishing, reqDetail, skillDetail, statusLabel, statusTooltipFill)
	if index > 1 then y = y + 14 end
	local section = Section(index)
	section:ClearAllPoints()
	section:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, -y)
	section:SetWidth(width)
	section.title:SetText(name or "")
	section.title:SetShown(name ~= nil)
	local titleHeight = name and (math.ceil(section.title:GetStringHeight()) + 4) or 0
	SetDetail(section.requirementRow, width, requirement, fishing)
	section.requirementRow.detail = reqDetail
	section.difficulty:SetShown(status ~= nil)
	section.difficulty.detail = status and skillDetail or nil
	section.difficulty.tooltipTitle = status and statusLabel or nil
	section.difficulty.tooltipFill = status and statusTooltipFill or nil
	if status then
		section.difficulty.label:SetText(statusLabel or L["Skill-up chance (est.)"])
		SetDetail(section.difficulty, width, status)
	end
	if bands then
		if not section.bar then
			F.CreateDifficultyBar(section)
			TextHover(section.bar, L["Skill-up chance"], function(_, tip)
				local values = section.layoutState.c
				for i, tier in ipairs({ L["Orange"], L["Yellow"], L["Green"], L["Trivial"] }) do
					local color = F.SEG_COLORS[i]
					tip:AddDoubleLine(tier, tostring(values[i]), color[1], color[2], color[3], 1, 1, 1)
				end
			end)
		end
		section.layoutState = { first = 1, c = bands, skill = skill }
		section.bar:Show()
	elseif section.bar then
		section.bar:Hide()
	end
	local height = F.LayoutEstimateRows(section, titleHeight, 0)
	if bands then F.LayoutDifficultyBar(section) end
	section:Show()
	return y + height
end

local function UpdateSources(entry, width, height, viewHeight)
	local sources = panel.sourcePanel
	local label = G.IsFishing(entry.line) and L["Location"] or L["Locations"]
	panel.locations.text:SetText(F.Colored(label, "66ccff"))
	panel.locations:SetWidth(panel.locations.text:GetStringWidth() + 16)
	local available = G.HasLocations(entry)
	panel.locations:SetEnabled(available)
	panel.locations:SetAlpha(available and 1 or 0.45)
	F.FillSourcePanel(sources, {}, nil, nil, width, panel.locations)
	local paddedHeight = height > 0 and height + F.DETAIL_BOTTOM_PADDING or 0
	panel.sourceAnchor:SetHeight(math.max(0.001, math.min(paddedHeight, viewHeight)))
	F.AnchorSourcePanel(sources, panel.sourceAnchor, height > 0)
	sources:Show()
end

function P.LocationsButton(page)
	return Details(page).locations
end

function P.Selected()
	return panel and panel.entry
end

function P.Refresh(page, resetScroll)
	local entry = P.Selected()
	if not entry or not panel:IsVisible() then return end
	if InCombat() and InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled() then
		P.pending = page
		return
	end
	P.pending = nil
	local info = FR.lastInfo or {}
	local skill = info.skillLevel
	local cap = info.maxSkillLevel or info.skillMax or info.skillCap
	local scrollWidth = math.max(1, panel.scroll:GetWidth())
	local width = math.max(1, scrollWidth - thresholdGutter * 2)
	local count = 0
	panel.scrollChild:SetWidth(scrollWidth)
	local height, lootChanged = LayoutLoot(entry, width)
	if G.IsFishing(entry.line) then
		local required = entry.required
		local guaranteed = entry.guaranteed
		local requirement = required and tostring(required) or L["Unavailable"]
		if skill and required then requirement = F.Colored(requirement, skill >= required and "20ff20" or "ff4040") end
		local profession = info.professionName or info.parentProfessionName
		if required and profession then requirement = profession .. " " .. requirement end
		local rankText = required and (profession and ("%s %d"):format(profession, required) or tostring(required)) or nil
		local rankMet
		if required and not F.IsLinkedView() and type(skill) == "number" then
			rankMet = skill >= required
		end
		local reqDetail = { title = L["Required"], rank = rankText, rankMet = rankMet }
		local guaranteedText = guaranteed and tostring(guaranteed) or L["Unavailable"]
		if skill and guaranteed and skill >= guaranteed then
			guaranteedText = F.Colored(guaranteedText, "20ff20")
		end
		local guaranteedFill = function(_, tip)
			tip:AddLine(L["At this Fishing skill, fish will no longer get away in this zone."], 1, 1, 1, true)
			if guaranteed and type(skill) == "number" and skill < guaranteed then
				tip:AddLine(" ", 1, 1, 1)
				tip:AddLine(ns.Format("%d more skill needed.", guaranteed - skill), 1, 0.4, 0.4, true)
			elseif not guaranteed then
				tip:AddLine(" ", 1, 1, 1)
				tip:AddLine(L["Guaranteed catch skill is not confirmed for this zone."], 0.7, 0.7, 0.7, true)
			end
			tip:AddLine(" ", 1, 1, 1)
			tip:AddLine(L["WoW Forever is still new, so guaranteed catch values may not be 100% accurate. If fish still get away at or above this skill, please report it."], 0.65, 0.65, 0.65, true)
		end
		height = PlaceSection(1, width, height, nil, requirement, guaranteedText, nil, skill, nil, reqDetail, nil,
			L["Guaranteed catch"], guaranteedFill)
		count = 1
	else
		local primary = G.PrimaryNode(entry)
		if primary or G.IsSkinning(entry.line) then
			local required, bands = entry.required
			if primary then required, bands = primary[2], primary[3] end
			local requirement = required and tostring(required) or L["Unavailable"]
			if skill and required then requirement = F.Colored(requirement, skill >= required and "20ff20" or "ff4040") end
			local profession = info.professionName or info.parentProfessionName
			if required and profession then requirement = profession .. " " .. requirement end
			local rankText = required and (profession and ("%s %d"):format(profession, required) or tostring(required)) or nil
			local rankMet
			if required and not F.IsLinkedView() and type(skill) == "number" then
				rankMet = skill >= required
			end
			local reqDetail = { title = L["Required"], rank = rankText, rankMet = rankMet }
			local status, skillDetail
			local at300 = F.IsProfessionAt300(info)
			local showChance = F.PanelOptionEnabled("showPanelSkillChance")
			if G.IsSkinning(entry.line) then
				local linked = F.IsLinkedView()
				reqDetail.thresholds = G.SkinningSourceThresholds(entry.itemID, not linked and skill or nil)
				if showChance then status = L["Unavailable"] end
				if not linked then
					local level = UnitLevel and UnitLevel("player")
					if showChance then
						local estimate = G.SkinningSkillUpEstimate(entry.itemID, skill, cap, level)
						if estimate then
							skillDetail = estimate
							local value = estimate.belowRequirement and L["Below requirement"]
								or ("%d%%"):format(math.floor(estimate.chance * 100 + 0.5))
							status = ns.Format("%s (level %d)", value, estimate.level)
						end
					end
				end
			elseif not at300 and showChance then
				status = G.SkillStatus(required, bands, skill, cap)
				skillDetail = status and G.SkillUpComparison(required, bands, skill, cap) or nil
			end
			local showBands = not at300 and F.PanelOptionEnabled("showPanelDifficultyBar") and bands or nil
			height = PlaceSection(1, width, height, nil, requirement, status, showBands, skill, nil, reqDetail, skillDetail)
			count = 1
		end
	end
	for i = count + 1, #panel.sections do panel.sections[i]:Hide() end
	if entry.itemID then
		local texture = C_Item.GetItemIconByID(entry.itemID) or 134400
		panel.icon.itemID = entry.itemID
		panel.icon.texture:SetTexture(texture)
		if panel.icon.Icon and SetItemButtonQuality then
			local quality = C_Item.GetItemQualityByID(entry.itemID) or 0
			SetItemButtonQuality(panel.icon, quality, entry.itemID)
		end
		panel.title:SetText(G.ItemName(entry.itemID, entry.info.name, true))
	else
		panel.icon.itemID = nil
		panel.icon.texture:SetTexture(FISHING_ICON)
		if panel.icon.Icon and SetItemButtonQuality then
			SetItemButtonQuality(panel.icon, 1)
		end
		panel.title:SetText(entry.info.name)
	end
	panel.scrollChild:SetHeight(math.max(1, height))
	local viewHeight = panel.scroll:GetHeight()
	UpdateSources(entry, width, height, viewHeight)
	local overflow = height > viewHeight
	local changed = panel.more:IsShown() ~= overflow
	panel.previous:SetShown(overflow)
	panel.more:SetShown(overflow)
	if resetScroll or not overflow then panel.scroll:SetVerticalScroll(0) end
	if changed or lootChanged then RefreshNavigation() end
end

function P.Flush()
	local page = P.pending
	P.pending = nil
	if page and page == FR.page and page:IsVisible() then P.Refresh(page) end
end

function P.Show(page, entry)
	local details = Details(page)
	local wasShown = details:IsShown()
	if details.entry and G.EntryKey(details.entry) ~= G.EntryKey(entry) then
		F.HidePanelTooltip(details)
		CloseLocationsPicker()
	end
	if not wasShown then
		details.formWasShown = page.SchematicForm:IsShown()
		details.controls = {}
		for _, key in ipairs(nativeControls) do
			if page[key] then details.controls[key] = page[key]:IsShown() end
		end
	end
	details.entry = entry
	ApplyFormArt(page)
	F.SetNativeSchematicMasked(page, true)
	F.HideCraftControls(page)
	F.HideSlider()
	details:Show()
	P.Refresh(page, true)
	if not wasShown then RefreshNavigation() end
end

function P.OnNativeControlsValidated(page)
	if not P.Selected() then return end
	panel.controls = {}
	for _, key in ipairs(nativeControls) do
		if page[key] then panel.controls[key] = page[key]:IsShown() end
	end
	F.HideCraftControls(page)
	if FR.navigation and FR.navigation.SyncSecureTargets then
		FR.navigation:SyncSecureTargets()
	end
end

function P.Hide(page, nativeSelected)
	P.pending = nil
	if not P.Selected() then return end
	F.HidePanelTooltip(panel)
	panel.entry = nil
	CloseLocationsPicker()
	panel:Hide()
	if not (S.panel and S.panel:IsShown()) then
		F.SetNativeSchematicMasked(page, false)
	end
	for key, shown in pairs(panel.controls) do
		if page[key] then page[key]:SetShown(shown) end
	end
	if FR.navigation and FR.navigation.SyncSecureTargets then
		FR.navigation:SyncSecureTargets()
	end
	if page:IsVisible() then RefreshNavigation() end
end
