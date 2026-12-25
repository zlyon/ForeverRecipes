-- ForeverRecipes | Components/DestinationPicker.lua
-- Shared addon-owned scrollable picker (FR.DestinationPicker) for vendors, trainers,
-- drops, quests, and reagent craft choices (Mouse + Gamepad safe).

local ADDON, ns = ...
local L = ns.L
local FR, S, F = ns.FR, ns.state, ns.internal
local SetTooltipFieldText = F.USE_LOCALIZED_TOOLTIP_FONT and F.SetTooltipFieldText or function(field, text) field:SetText(text) end

local DESTINATION_COLUMN_GAP, DESTINATION_LINE_GAP, DESTINATION_ENTRY_GAP = 18, 1, 15
local DESTINATION_PLACE_GAP, DESTINATION_VENDOR_INDENT = 12, 6
local DESTINATION_EXAMPLE_INDENT = 12

local function RightColumnText(row)
	if row.levelRange then return row.levelRange end
	if row.loc and type(row.loc.x) == "number" and type(row.loc.y) == "number" then
		return ("(%d, %d)"):format(row.loc.x + 0.5, row.loc.y + 0.5)
	end
	return ""
end

function F.DestinationTextWidth(text)
	-- Pooled font strings can retain a previous menu's width constraint.
	text:SetWidth(0)
	local width = text.GetUnboundedStringWidth and text:GetUnboundedStringWidth() or text:GetStringWidth()
	return math.ceil(width) + (width > 0 and 2 or 0)
end

-- Addon-owned picker: native context menus hand focus to protected gamepad code.
-- Keep these frames outside Blizzard's menu manager and profession frame tree.
do
	local P = { scrollStep = 30, rowPaddingTop = 2, rowPaddingBottom = 1 }
	FR.DestinationPicker = P
	function P:RowText(text)
		if type(text) ~= "string" then return text end
		-- Match reagent-vendor coin art without changing quotes or cached rows.
		return (text:gsub("(|TInterface\\MoneyFrame\\[^:|]+):[^|]-|t", "%1:12:12:0:0|t"))
	end
	function P:HighlightRow(button, selected)
		-- One native highlight for mouse and controller; never stack a second fill.
		if selected then button:LockHighlight() else button:UnlockHighlight() end
	end
	function P:TextWidth(text, font)
		local measure = self.frame.measure
		font = font or GameTooltipText
		measure:SetFontObject(font)
		SetTooltipFieldText(measure, self:RowText(text) or "", font)
		return F.DestinationTextWidth(measure)
	end
	function P:Measure()
		self.priceWidth, self.coordinateWidth = 0, 0
		local nameWidth, zoneWidth, headingWidth = 0, 0, 0
		for _, row in ipairs(self.rows) do
			if row.header then
				headingWidth = math.max(headingWidth, self:TextWidth(row.text))
			else
				nameWidth = math.max(nameWidth, self:TextWidth(row.displayName or row.name or row.title or row.text))
			end
			zoneWidth = math.max(zoneWidth, self:TextWidth(F.LocationName(row.loc)))
			zoneWidth = math.max(zoneWidth, self:TextWidth(row.pickerRegion, GameTooltipHeaderText))
			self.priceWidth = math.max(self.priceWidth, self:TextWidth(not row.callback and row.extra))
			local right = RightColumnText(row)
			if right ~= "" then
				self.coordinateWidth = math.max(self.coordinateWidth, self:TextWidth(right))
			elseif row.extra then zoneWidth = math.max(zoneWidth, self:TextWidth(row.extra)) end
			if row.detail then
				zoneWidth = math.max(zoneWidth, self:TextWidth(row.detail) + DESTINATION_VENDOR_INDENT)
			end
			if row.examples then
				for _, name in ipairs(row.examples) do
					zoneWidth = math.max(zoneWidth, self:TextWidth(name) + DESTINATION_EXAMPLE_INDENT)
				end
			end
		end
		local columns = self.priceWidth + self.coordinateWidth + DESTINATION_COLUMN_GAP
		if self.priceWidth > 0 and self.coordinateWidth > 0 then columns = columns + DESTINATION_COLUMN_GAP end
		local width = nameWidth + columns + DESTINATION_VENDOR_INDENT
		width = math.max(220, width + 20, headingWidth + 20, zoneWidth + 20, self:TextWidth(self.group.subtitle) + 20)
		if self.group.note and self.group.note ~= "" then
			for line in (self.group.note .. "\n"):gmatch("(.-)\n") do
				if line ~= "" then width = math.max(width, self:TextWidth(line) + 20) end
			end
		end
		self.width = math.ceil(math.min(width + 20, UIParent.GetWidth and UIParent:GetWidth() - 30 or width + 20))
		self.priceWidth = math.min(self.priceWidth, math.max(80, math.floor((self.width - 20) * 0.45)))
	end
	function P:LayoutFooter(top, gamepad)
		local frame = self.frame
		local width = frame:GetWidth()
		if gamepad and InputPromptLegends and InputPromptLegends.CreateInputLegend and GAMEPAD_FACE_BOTTOM and GAMEPAD_FACE_RIGHT then
			if not frame.footer then
				-- Use the native visual legend without registering native bindings/focus.
				frame.footer = InputPromptLegends.CreateInputLegend(frame, "destinationFooter")
				frame.selectPrompt = frame.footer:GetOrCreatePromptFrameUsingTemplateAndInputs("StandardOneIcon", {GAMEPAD_FACE_BOTTOM})
				frame.selectPrompt:SetPromptText(ACTION_LABEL_SELECT or L["Select"])
				frame.backPrompt = frame.footer:GetOrCreatePromptFrameUsingTemplateAndInputs("StandardOneIcon", {GAMEPAD_FACE_RIGHT})
				frame.backPrompt:SetPromptText(FRAME_ACTION_BACK or L["Back"])
				frame.backPrompt:EnablePrompt()
			end
			frame.help:Hide()
			frame.footer:ClearAllPoints()
			frame.footer:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 0, -2)
			frame.footer.wrapAroundRowWidth = false
			frame.footer:InitializePrompts()
			if frame.footer:GetWidth() > width then
				frame.footer:SetLegendWidth(width)
				frame.footer:InitializePrompts()
			end
			frame.footer.promptContainerFrame:SetFrameLevel(frame:GetFrameLevel() + 2)
			frame.footer:Show()
			-- Clamp the picker and its external footer together at the screen edge.
			frame:SetClampRectInsets(0, 0, 0, -frame.footer:GetHeight() - 2)
			return 0
		end
		if frame.footer then frame.footer:Hide() end
		frame:SetClampRectInsets(0, 0, 0, 0)
		if not gamepad then frame.help:Hide(); return 0 end
		SetTooltipFieldText(frame.help, L["D-pad: choose   Right stick: scroll\nSelect: open   Back: close"], GameTooltipTextSmall)
		frame.help:ClearAllPoints()
		frame.help:SetWidth(width - 20)
		frame.help:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -top)
		frame.help:Show()
		return math.ceil(frame.help:GetStringHeight())
	end
	function P:LayoutExamples(button, examples, top)
		if not (button.examples or examples) then return 0 end
		button.examples = button.examples or {}
		local height = 0
		for i, name in ipairs(examples or {}) do
			local field = button.examples[i]
			if not field then
				field = button:CreateFontString(nil, "OVERLAY", "GameTooltipText")
				field:SetJustifyH("LEFT")
				field:SetTextColor(1, 1, 1)
				field:SetWordWrap(true)
				button.examples[i] = field
			end
			field:ClearAllPoints()
			field:SetPoint("TOPLEFT", DESTINATION_EXAMPLE_INDENT, -top - height - DESTINATION_LINE_GAP)
			field:SetWidth(math.max(80, self.width - 40 - DESTINATION_EXAMPLE_INDENT))
			SetTooltipFieldText(field, name, GameTooltipText)
			field:Show()
			height = height + math.ceil(field:GetStringHeight()) + DESTINATION_LINE_GAP
		end
		for i = (examples and #examples or 0) + 1, #button.examples do button.examples[i]:Hide() end
		return height
	end
	function P:Render()
		self.layoutActive = true
		local frame = self.frame
		local content = frame.content
		frame:SetWidth(self.width)
		frame.title:SetWidth(self.width - 44)
		frame.subtitle:SetWidth(self.width - 20)
		frame.subtitle:SetShown(self.group.subtitle ~= nil and self.group.subtitle ~= "")
		local y = 10 + math.ceil(frame.title:GetStringHeight()) + DESTINATION_ENTRY_GAP
		local hasNote = self.group.note ~= nil and self.group.note ~= ""
		if self.group.subtitle and self.group.subtitle ~= "" then
			y = y + math.ceil(frame.subtitle:GetStringHeight()) + (hasNote and 6 or DESTINATION_ENTRY_GAP)
		end
		local noteTop = y
		frame.note:SetShown(hasNote)
		frame.noteDivider:SetShown(hasNote)
		if hasNote then
			frame.note:ClearAllPoints()
			frame.note:SetPoint("TOPLEFT", 10, -noteTop)
			frame.note:SetWidth(self.width - 20)
			y = y + math.ceil(frame.note:GetStringHeight()) + 18
		end
		local top = y
		y = 0
		content:SetWidth(self.width - 40)
		for index = #frame.rows + 1, #self.rows do self:CreateRow(index) end
		local previousZone, previousRegion
		for index, button in ipairs(frame.rows) do
			local rowIndex = index
			local row = self.rows[rowIndex]
			button.rowIndex = rowIndex
			button:SetShown(row ~= nil)
			button.zone:Hide()
			button.region:Hide()
			if row then
				local startsRegion = row.pickerRegion and row.pickerRegion ~= previousRegion
				if row.pickerRegion and row.pickerRegion ~= previousRegion then
					if index > 1 then y = y + DESTINATION_PLACE_GAP end
					button.region:ClearAllPoints()
					button.region:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
					button.region:SetWidth(self.width - 40)
					SetTooltipFieldText(button.region, row.pickerRegion, GameTooltipHeaderText)
					button.region:Show()
					y = y + math.ceil(button.region:GetStringHeight()) + 10
					previousZone = nil
				end
				previousRegion = row.pickerRegion
				if row.header then
					if index > 1 then y = y + DESTINATION_PLACE_GAP end
					previousZone = nil
				end
				local zone = F.LocationName(row.loc)
				if zone and zone ~= "" and zone ~= previousZone then
					-- Region headings already provide the gap before their first area.
					if index > 1 and not startsRegion and not self.rows[index - 1].header then y = y + DESTINATION_PLACE_GAP end
					button.zone:ClearAllPoints()
					button.zone:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
					SetTooltipFieldText(button.zone, zone, GameTooltipText)
					button.zone:Show()
					y = y + math.ceil(button.zone:GetStringHeight()) + 2
				end
				previousZone = zone
				button.contentTop = y
				button:ClearAllPoints()
				button:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
				button:SetWidth(self.width - 40)
				button:GetHighlightTexture():SetAlpha(row.header and 0 or 1)
				local nameFont = row.header and GameTooltipHeaderText or GameTooltipText
				button.name:SetFontObject(nameFont)
				SetTooltipFieldText(button.name, row.displayName or row.name or row.title or row.text or "", nameFont)
				button.coordinates:SetText(RightColumnText(row))
				SetTooltipFieldText(button.price, self:RowText(not row.callback and row.extra) or "", GameTooltipText)
				button.price:SetWidth(math.max(1, self.priceWidth))
				button.coordinates:SetWidth(math.max(1, self.coordinateWidth))
				button.name:ClearAllPoints()
				button.price:ClearAllPoints()
				button.coordinates:ClearAllPoints()
				button.detail:ClearAllPoints()
				local detail = row.detail or (row.callback and row.extra) or ""
				local indent = row.header and 0 or DESTINATION_VENDOR_INDENT
				-- All pickers follow reagent vendors: compact rows and aligned columns.
				button.name:SetPoint("TOPLEFT", indent, -self.rowPaddingTop)
				local gaps = self.priceWidth > 0 and self.coordinateWidth > 0 and 2 or 1
				button.name:SetWidth(row.header and (self.width - 40) or
					math.max(80, self.width - 40 - self.priceWidth - self.coordinateWidth - DESTINATION_COLUMN_GAP * gaps - indent))
				-- Reused rows must measure wrapped text without their previous fixed height.
				button.name:SetHeight(0)
				button.price:SetHeight(0)
				button.coordinates:SetHeight(0)
				local firstHeight = math.ceil(math.max(button.name:GetStringHeight(), button.price:GetStringHeight(), button.coordinates:GetStringHeight()))
				if self.group.sourceType == "drop" then
					button.price:SetPoint("TOPRIGHT", 0, -self.rowPaddingTop)
					button.coordinates:SetPoint("TOPRIGHT", button.price, "TOPLEFT", -DESTINATION_COLUMN_GAP, 0)
				else
					button.coordinates:SetPoint("TOPRIGHT", 0, -self.rowPaddingTop)
					button.price:SetPoint("TOPRIGHT", button.coordinates, "TOPLEFT", -DESTINATION_COLUMN_GAP, 0)
				end
				local examplesHeight = self:LayoutExamples(button, row.examples, self.rowPaddingTop + firstHeight)
				SetTooltipFieldText(button.detail, detail, GameTooltipText)
				button.detail:SetWidth(math.max(80, self.width - 40 - indent))
				button.detail:SetPoint("TOPLEFT", indent, -self.rowPaddingTop - firstHeight - examplesHeight - DESTINATION_LINE_GAP)
				button.detail:SetShown(detail ~= "")
				button:SetHeight(firstHeight + examplesHeight + (row.header and 12 or self.rowPaddingTop + self.rowPaddingBottom) + (detail ~= "" and math.ceil(button.detail:GetStringHeight()) + DESTINATION_LINE_GAP or 0))
				button.name:SetHeight(firstHeight)
				button.price:SetHeight(firstHeight)
				button.coordinates:SetHeight(firstHeight)
				local enabled = row.callback ~= nil or (row.kind == "go" and row.loc ~= nil) or (row.kind == "item" and row.id ~= nil)
				if row.header then button.name:SetTextColor(1, 0.82, 0)
				elseif self.group.sourceType == "drop" then button.name:SetTextColor(1, 1, 1)
				else button.name:SetTextColor(enabled and 1 or 0.6, enabled and 1 or 0.6, enabled and 1 or 0.6) end
				self:HighlightRow(button, not row.header and rowIndex == self.selected)
				y = y + button:GetHeight()
			end
		end
		self.contentHeight = math.max(1, y)
		local maxHeight = math.min(360, (UIParent.GetHeight and UIParent:GetHeight() or 768) * 0.55)
		self.viewHeight = math.min(self.contentHeight, maxHeight)
		local scrolling = self.contentHeight > self.viewHeight
		-- Keep the content geometry; reserve the right-hand gutter only for a visible bar.
		frame:SetWidth(self.width - (scrolling and 0 or 20))
		frame.title:SetWidth(frame:GetWidth() - 44)
		frame.subtitle:SetWidth(frame:GetWidth() - 20)
		if hasNote then
			frame.note:SetWidth(frame:GetWidth() - 20)
			local dividerY = noteTop + math.ceil(frame.note:GetStringHeight()) + 8
			frame.noteDivider:ClearAllPoints()
			frame.noteDivider:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -dividerY)
			frame.noteDivider:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, -dividerY)
			top = dividerY + 10
		end
		content:SetHeight(self.contentHeight)
		frame.scroll:ClearAllPoints()
		frame.scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -top)
		frame.scroll:SetSize(self.width - 40, self.viewHeight)
		frame.scrollBar:SetShown(scrolling)
		local gamepad = InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled()
		frame.scrollHint:SetShown(scrolling and gamepad or false)
		-- Size the Gamepad thumb to its indicator, so both ends of the track
		-- are reachable without the hidden proportional thumb reserving space.
		frame.scrollBar.fixedThumbExtent = gamepad and 23 or nil
		frame.scrollBar:Update()
		-- Gamepad shows only the R indicator; retain the thumb's mouse hit area.
		local thumb = frame.scrollBar:GetThumb()
		for _, art in ipairs({thumb.Begin, thumb.Middle, thumb.End}) do art:SetAlpha(gamepad and 0 or 1) end
		local footerTop = top + self.viewHeight + DESTINATION_PLACE_GAP
		local footerHeight = self:LayoutFooter(footerTop, gamepad)
		frame:SetHeight(top + self.viewHeight + (footerHeight > 0 and DESTINATION_PLACE_GAP + footerHeight or 0) + 10)
		self.layoutActive = false
	end
	function P:UpdateSelection()
		for index, button in ipairs(self.frame.rows) do self:HighlightRow(button, self.rows[index] and not self.rows[index].header and index == self.selected or false) end
		if self.frame.selectPrompt then
			local row = self.rows and self.rows[self.selected]
			local enabled = row and (row.callback ~= nil or (row.kind == "go" and row.loc ~= nil) or (row.kind == "item" and row.id ~= nil))
			self.frame.selectPrompt:EnableOrDisablePrompt(enabled and true or false)
		end
	end
	function P:SyncSelection()
		if not self.rows or self.layoutActive then return end
		local offset = self.frame.scroll:GetVerticalScroll()
		local selected = self.frame.rows[self.selected]
		if selected and selected.contentTop >= offset and selected.contentTop + selected:GetHeight() <= offset + self.viewHeight then return end
		local best, distance
		for index = 1, #self.rows do
			local button = self.frame.rows[index]
			if not self.rows[index].header and button.contentTop >= offset and button.contentTop + button:GetHeight() <= offset + self.viewHeight then
				local d = math.abs(index - self.selected)
				if not distance or d < distance then best, distance = index, d end
			end
		end
		if best then self.selected = best; self:UpdateSelection() end
	end
	function P:ScrollBy(delta)
		local scroll = self.frame.scroll
		scroll:SetVerticalScroll(math.max(0, math.min(math.max(0, self.contentHeight - self.viewHeight), scroll:GetVerticalScroll() + delta)))
	end

	function P:Move(delta)
		local target = math.max(1, math.min(#self.rows, self.selected + delta))
		while self.rows[target].header do
			local nextIndex = target + (delta < 0 and -1 or 1)
			if nextIndex < 1 or nextIndex > #self.rows then target = self.selected; break end
			target = nextIndex
		end
		self.selected = target
		local button = self.frame.rows[self.selected]
		local scroll = self.frame.scroll
		local offset = scroll:GetVerticalScroll()
		if button.contentTop < offset then offset = button.contentTop
		elseif button.contentTop + button:GetHeight() > offset + self.viewHeight then
			offset = button.contentTop + button:GetHeight() - self.viewHeight
		end
		scroll:SetVerticalScroll(math.max(0, math.min(math.max(0, self.contentHeight - self.viewHeight), offset)))
		self:UpdateSelection()
	end
	function P:Pick(index)
		local row = self.rows[index or self.selected]
		if not row then return end
		if row.callback then
			self.frame:Hide()
			row.callback()
		elseif row.kind == "go" and row.loc then
			self.frame:Hide()
			F.GoTo(row.title or row.name, row.loc)
		elseif row.kind == "item" and row.id then
			local owner = self.owner
			self.frame:Hide()
			local tip = F.ItemTooltip and F.ItemTooltip(owner, "ANCHOR_RIGHT") or F.OwnTooltip(owner, "ANCHOR_RIGHT")
			if tip then
				tip:SetItemByID(row.id)
				tip:Show()
			end
		end
	end
	function P:Input(key)
		if key == "ESCAPE" or key == "PAD2" or key == GAMEPAD_FACE_RIGHT then self.frame:Hide()
		elseif key == "ENTER" or key == "SPACE" or key == "PAD1" or key == GAMEPAD_FACE_BOTTOM then self:Pick()
		elseif key == "UP" or key == "PADDUP" then self:Move(-1)
		elseif key == "DOWN" or key == "PADDDOWN" then self:Move(1)
		elseif key == "PAGEUP" or key == "PADLSHOULDER" then self:ScrollBy(-self.viewHeight)
		elseif key == "PAGEDOWN" or key == "PADRSHOULDER" then self:ScrollBy(self.viewHeight) end
	end
	function P:Create()
		local frame = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
		self.frame = frame
		frame:Hide()
		frame:SetSize(240, 100)
		frame:SetFrameStrata("FULLSCREEN_DIALOG")
		frame:SetClampedToScreen(true)
		frame:SetBackdrop({bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 16, insets = {left = 4, right = 4, top = 4, bottom = 4}})
		frame:SetBackdropColor(0, 0, 0, 0.9)
		frame:SetBackdropBorderColor(0.65, 0.5, 0.25, 1)
		frame:EnableMouse(true)
		frame:EnableMouseWheel(true)
		frame:EnableKeyboard(true)
		if frame.EnableGamePadButton then frame:EnableGamePadButton(true) end
		frame:SetPropagateKeyboardInput(false)
		frame:SetScript("OnKeyDown", function(_, key) self:Input(key) end)
		frame:SetScript("OnGamePadButtonDown", function(_, key) self:Input(key) end)
		frame:SetScript("OnMouseWheel", function(_, delta) self:ScrollBy(-delta * self.scrollStep) end)
		if frame.EnableGamePadStick then
			frame:SetScript("OnGamePadStick", function(_, stick, x, y)
				if stick ~= "Right" then return true end
				self.scrollSpeed = y * 300
				return false
			end)
			frame:SetScript("OnUpdate", function(_, elapsed)
				if self.scrollSpeed and self.scrollSpeed ~= 0 then self:ScrollBy(-self.scrollSpeed * elapsed) end
			end)
		end
		frame:SetScript("OnHide", function()
			if S.activeDestinationMenu == frame then S.activeDestinationMenu = nil end
			self.owner, self.rows, self.scrollSpeed = nil, nil, nil
			frame.scrollHint:Hide()
			if frame.EnableGamePadStick and not (InCombatLockdown and InCombatLockdown()) then frame:EnableGamePadStick(false) end
		end)
		frame:RegisterEvent("PLAYER_REGEN_DISABLED")
		frame:RegisterEvent("TRADE_SKILL_CLOSE")
		frame:RegisterEvent("TRADE_SKILL_DATA_SOURCE_CHANGING")
		frame:RegisterEvent("GLOBAL_MOUSE_DOWN")
		frame:SetScript("OnEvent", function(_, event)
			if not frame:IsShown() then return end
			local overFooter = frame.footer and frame.footer:IsShown() and frame.footer:IsMouseOver()
			if event ~= "GLOBAL_MOUSE_DOWN" or not (frame:IsMouseOver() or overFooter) then frame:Hide() end
		end)
		frame.title = frame:CreateFontString(nil, "OVERLAY", "GameTooltipHeaderText")
		frame.title:SetPoint("TOPLEFT", 10, -12)
		frame.title:SetTextColor(1, 0.82, 0)
		frame.subtitle = frame:CreateFontString(nil, "OVERLAY", "GameTooltipText")
		frame.subtitle:SetPoint("TOPLEFT", 10, -33)
		frame.subtitle:SetWidth(430)
		frame.subtitle:SetJustifyH("LEFT")
		frame.subtitle:SetTextColor(1, 1, 1)
		frame.subtitle:SetWordWrap(false)
		frame.note = frame:CreateFontString(nil, "OVERLAY", "GameTooltipText")
		frame.note:SetPoint("TOPLEFT", 10, -50)
		frame.note:SetWidth(430)
		frame.note:SetJustifyH("LEFT")
		frame.note:SetSpacing(3)
		frame.note:SetTextColor(0.85, 0.85, 0.85)
		frame.note:SetWordWrap(true)
		frame.note:Hide()
		frame.noteDivider = frame:CreateTexture(nil, "ARTWORK")
		frame.noteDivider:SetHeight(1)
		frame.noteDivider:SetColorTexture(0.55, 0.44, 0.25, 0.45)
		frame.noteDivider:Hide()
		local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", -2, -2)
		close:SetScript("OnClick", function() frame:Hide() end)
		frame.measure = frame:CreateFontString(nil, "OVERLAY", "GameTooltipText")
		frame.measure:Hide()
		frame.rows = {}
		frame.scroll = CreateFrame("ScrollFrame", nil, frame)
		frame.scroll:EnableMouse(true)
		frame.scroll:EnableMouseWheel(true)
		frame.content = CreateFrame("Frame", nil, frame.scroll)
		frame.content:SetSize(200, 1)
		frame.scroll:SetScrollChild(frame.content)
		frame.scrollBar = CreateFrame("EventFrame", nil, frame, "MinimalScrollBar")
		frame.scrollBar:SetPoint("TOPLEFT", frame.scroll, "TOPRIGHT", 10, 0)
		frame.scrollBar:SetPoint("BOTTOMLEFT", frame.scroll, "BOTTOMRIGHT", 10, 0)
		-- The profession list uses MinimalScrollBar in both UI modes. Keep input
		-- on this addon frame; no native menu/focus manager is needed for scrolling.
		ScrollUtil.InitScrollFrameWithScrollBar(frame.scroll, frame.scrollBar)
		-- Match GamepadScrollBarHintTemplate's artwork and size on our own thumb.
		-- A local texture follows dragging without taking the shared native hint.
		local thumb = frame.scrollBar:GetThumb()
		frame.scrollHint = thumb:CreateTexture(nil, "OVERLAY")
		frame.scrollHint:SetPoint("CENTER", thumb, "CENTER", 0, 0)
		frame.scrollHint:SetSize(48, 48)
		frame.scrollHint:SetAtlas("gamepad-xbox1-stick-updown-flat-normal")
		frame.scrollHint:Hide()
		frame.scroll:HookScript("OnVerticalScroll", function() self:SyncSelection() end)

		frame.help = frame:CreateFontString(nil, "OVERLAY", "GameTooltipTextSmall")
		frame.help:SetTextColor(0.7, 0.7, 0.7)
	end
	function P:CreateRow(index)
		local frame = self.frame
		local button = CreateFrame("Button", nil, frame.content)
		frame.rows[index] = button
		button:SetPoint("TOPLEFT", 12, -57 - (index - 1) * 51)
		button:SetSize(456, 49)
		button:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		button.name = button:CreateFontString(nil, "OVERLAY", "GameTooltipText")
		button.name:SetPoint("TOPLEFT", 6, -3)
		button.name:SetSize(444, 30)
		button.name:SetJustifyH("LEFT")
		button.name:SetJustifyV("MIDDLE")
		button.name:SetWordWrap(true)
		button.zone = frame.content:CreateFontString(nil, "OVERLAY", "GameTooltipText")
		button.zone:SetTextColor(0.4, 0.8, 1)
		button.region = frame.content:CreateFontString(nil, "OVERLAY", "GameTooltipHeaderText")
		button.region:SetJustifyH("LEFT")
		button.region:SetWordWrap(true)
		button.price = button:CreateFontString(nil, "OVERLAY", "GameTooltipText")
		button.price:SetJustifyH("RIGHT")
		button.price:SetJustifyV("MIDDLE")
		button.price:SetWordWrap(true)
		button.coordinates = button:CreateFontString(nil, "OVERLAY", "GameTooltipText")
		button.coordinates:SetJustifyH("RIGHT")
		button.coordinates:SetJustifyV("MIDDLE")
		button.coordinates:SetTextColor(1, 0.82, 0)
		button.detail = button:CreateFontString(nil, "OVERLAY", "GameTooltipText")
		button.detail:SetTextColor(0.4, 0.8, 1)
		button.detail:SetPoint("BOTTOMLEFT", 6, 2)
		button.detail:SetWidth(444)
		button.detail:SetJustifyH("LEFT")
		button.detail:SetWordWrap(false)
		button:SetScript("OnClick", function() self:Pick(button.rowIndex) end)
		button:SetScript("OnEnter", function()
			local row = self.rows and self.rows[button.rowIndex]
			if row and not row.header then self.selected = button.rowIndex; self:UpdateSelection() end
		end)
	end

	function P:Open(owner, group)
		if group.sourceType == "drop" then group = FR.DropPresentation(group) end
		if InCombatLockdown and InCombatLockdown() then F.Print(L["Cannot open destinations during combat."]); return end
		if not self.frame then self:Create() end
		self.owner, self.rows, self.selected, self.group = owner, group.lines, 1, group
		if group.regions and #group.regions > 0 then
			local rows, seen = {}, {}
			for _, region in ipairs(group.regions) do
				local label = "|cffffd100" .. region.name .. "|r"
				for _, source in ipairs(region.lines) do
					local row = {}
					for key, value in pairs(source) do row[key] = value end
					row.pickerRegion = label
					rows[#rows + 1], seen[source] = row, true
				end
			end
			for _, row in ipairs(group.lines) do if not seen[row] then rows[#rows + 1] = row end end
			self.rows = rows
		end
		-- Seller/trainer grouping copies cached rows; drop chance order stays intact.
		if group.sourceType == "vendor" or group.sourceType == "trainer" then
			local places, byZone = {}, {}
			for _, row in ipairs(self.rows) do
				local zone = (row.pickerRegion or "") .. ":" .. F.LocationName(row.loc)
				if not byZone[zone] then byZone[zone] = {}; places[#places + 1] = byZone[zone] end
				byZone[zone][#byZone[zone] + 1] = row
			end
			self.rows = {}
			for _, place in ipairs(places) do for _, row in ipairs(place) do self.rows[#self.rows + 1] = row end end
		end
		if #self.rows == 0 then self.frame:Hide(); return end
		for index, row in ipairs(self.rows) do if not row.header then self.selected = index; break end end
		SetTooltipFieldText(self.frame.title, group.label, GameTooltipHeaderText)
		local color = F.CHIP_COLORS[group.sourceType] or "ffd100"
		self.frame.title:SetTextColor(tonumber(color:sub(1, 2), 16) / 255, tonumber(color:sub(3, 4), 16) / 255, tonumber(color:sub(5, 6), 16) / 255)
		SetTooltipFieldText(self.frame.subtitle, group.subtitle or "", GameTooltipText)
		SetTooltipFieldText(self.frame.note, group.note or "", GameTooltipText)
		self:Measure()
		self.frame:ClearAllPoints()
		self.frame:SetPoint("TOPLEFT", owner, "TOPRIGHT", 8, 0)
		GameTooltip:Hide()
		S.activeDestinationMenu = self.frame
		self:Render()
		self.scrollSpeed = 0
		self.frame.scroll:SetVerticalScroll(0)
		if self.frame.EnableGamePadStick then
			self.frame:EnableGamePadStick(InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled() or false)
		end
		self:UpdateSelection()
		self.frame:Show()
	end
end

function F.ShowDestinationMenu(chip, g, forceMenu)
	if not g or not g.lines or #g.lines == 0 then return end
	local targets = 0
	for _, entry in ipairs(g.lines) do
		if entry.kind == "go" and entry.loc then targets = targets + 1 end
	end
	if targets == 1 and not forceMenu and g.loc and g.sourceType ~= "drop" then return F.GoTo(g.locName, g.loc) end
	return FR.DestinationPicker:Open(chip, g)
end

