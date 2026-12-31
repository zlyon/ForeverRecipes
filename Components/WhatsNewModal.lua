-- ForeverRecipes | Components/WhatsNewModal.lua
-- Player-facing UPDATE_HISTORY (latest 5 releases), WHATS_NEW_ID announcement gate,
-- and the addon-owned What's New modal dialog (Mouse + Gamepad scrollbars).

local ADDON, ns = ...
local L = ns.L
local FR, S, F = ns.FR, ns.state, ns.internal

local WHATS_NEW_ID = "reputation-filter-guide-2.15.8"

local olderGuides = {
	{ id = "maps-vendors-guide-2.15.5", menu = "options", section = "maps-vendors" },
	{ id = "source-locked-guide-2.12.0", menu = "source", section = "sourceLocked" },
	{ id = "gathering-helper-guide-2.11.0", menu = "options", section = "gathering-helper" },
	{ id = "craftsmans-writs-guide-2.9.0", menu = "craftsmans-writs" },
}

local ALERT_ICON = "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew"

local currentUpdate = {
	title = L["Reputation"],
	guide = { id = WHATS_NEW_ID, menu = "source", section = "reputation" },
	highlights = { L["REPUTATION_FILTER_ANNOUNCEMENT"] },
}

-- Newest first. Keep only the latest five versions with brief player-facing highlights,
-- independently of the detailed release notes in CHANGELOG.md.
-- Update-history-only locale strings use UPDATE_<major>_<minor>_<patch>_TITLE and
-- UPDATE_<major>_<minor>_<patch>_HIGHLIGHT_<n> keys; prune dropped versions from all Locales/*.lua.
local UPDATE_HISTORY = {
	{
		version = "2.15.9",
		title = L["UPDATE_2_15_9_TITLE"],
		highlights = { L["UPDATE_2_15_9_HIGHLIGHT_1"], L["UPDATE_2_15_9_HIGHLIGHT_2"], L["UPDATE_2_15_9_HIGHLIGHT_3"], L["UPDATE_2_15_9_HIGHLIGHT_4"] },
	},
	{
		version = "2.15.8",
		title = L["UPDATE_2_15_8_TITLE"],
		highlights = { L["UPDATE_2_15_8_HIGHLIGHT_1"], L["UPDATE_2_15_8_HIGHLIGHT_2"], L["UPDATE_2_15_8_HIGHLIGHT_3"], L["UPDATE_2_15_8_HIGHLIGHT_4"], L["UPDATE_2_15_8_HIGHLIGHT_5"] },
	},
	{
		version = "2.15.7",
		title = L["UPDATE_2_15_7_TITLE"],
		highlights = { L["UPDATE_2_15_7_HIGHLIGHT_1"], L["UPDATE_2_15_7_HIGHLIGHT_2"], L["UPDATE_2_15_7_HIGHLIGHT_3"], L["UPDATE_2_15_7_HIGHLIGHT_4"] },
	},
	{
		version = "2.15.6",
		title = L["UPDATE_2_15_6_TITLE"],
		highlights = { L["UPDATE_2_15_6_HIGHLIGHT_1"], L["UPDATE_2_15_6_HIGHLIGHT_2"], L["UPDATE_2_15_6_HIGHLIGHT_3"] },
	},
	{
		version = "2.15.5",
		title = L["UPDATE_2_15_5_TITLE"],
		highlights = { L["UPDATE_2_15_5_HIGHLIGHT_1"] },
	},
}

-- Dark pill action button shared by the changelog and the Filter menu.
function F.CreateDialogActionButton(parent)
	local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
	btn:SetSize(108, 28)
	btn:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 12,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	btn:SetBackdropColor(0.08, 0.065, 0.05, 0.96)
	btn:SetBackdropBorderColor(0.62, 0.52, 0.32, 0.95)
	local btnHl = btn:CreateTexture(nil, "HIGHLIGHT")
	btnHl:SetPoint("TOPLEFT", 3, -3)
	btnHl:SetPoint("BOTTOMRIGHT", -3, 3)
	btnHl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
	btnHl:SetBlendMode("ADD")
	btnHl:SetVertexColor(1, 0.86, 0.25, 0.45)
	local btnText = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	btnText:SetPoint("CENTER", 0, 0)
	btnText:SetTextColor(1, 0.82, 0)
	btn.text = btnText
	return btn
end

function F.HookWhatsNew(page, frame, filterDropdown)
	local card, history
	local Guide = FR.FeatureGuide
	Guide.Attach(page, filterDropdown, currentUpdate.guide, olderGuides, function()
		return (card and card:IsShown()) or (history and history:IsShown())
	end)
	local function IsGamepadUI()
		return InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()
	end
	local function CreateStyledDialog(name, width, titleText)
		-- Parent to UIParent at FULLSCREEN_DIALOG (never UISpecialFrames) so Gamepad B
		-- is intercepted cleanly before ProfessionsFrame's B Back binding without taint.
		local d = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
		d:Hide()
		d:SetWidth(width)
		d:SetPoint("CENTER", frame, "CENTER")
		d:SetFrameStrata("FULLSCREEN_DIALOG")
		d:SetFrameLevel(210)
		d:SetToplevel(true)
		d:SetClampedToScreen(true)
		d:EnableMouse(true)
		d:SetBackdrop({
			bgFile = "Interface\\Buttons\\WHITE8X8",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 16,
			insets = { left = 4, right = 4, top = 4, bottom = 4 },
		})
		d:SetBackdropColor(0.08, 0.065, 0.05, 0.97)
		d:SetBackdropBorderColor(0.68, 0.56, 0.34, 1)

		-- Warm bronze/brown title bar matching ProfessionsFrame.
		local header = d:CreateTexture(nil, "ARTWORK")
		header:SetPoint("TOPLEFT", d, "TOPLEFT", 5, -5)
		header:SetPoint("TOPRIGHT", d, "TOPRIGHT", -5, -5)
		header:SetHeight(28)
		header:SetColorTexture(0.16, 0.125, 0.085, 0.96)
		local sep = d:CreateTexture(nil, "OVERLAY")
		sep:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, 0)
		sep:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, 0)
		sep:SetHeight(1)
		sep:SetColorTexture(0.58, 0.48, 0.28, 0.85)
		local title = d:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		title:SetPoint("CENTER", header, "CENTER", 0, 0)
		title:SetWidth(width - 40)
		title:SetText(titleText)
		title:SetTextColor(1, 0.82, 0)
		d.TitleText = title

		-- Inset content backdrop matching ProfessionsFrame's dark interior.
		local inset = CreateFrame("Frame", nil, d, "BackdropTemplate")
		inset:SetPoint("TOPLEFT", d, "TOPLEFT", 12, -40)
		inset:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", -12, 14)
		inset:SetBackdrop({
			bgFile = "Interface\\Buttons\\WHITE8X8",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 12,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		inset:SetBackdropColor(0.055, 0.045, 0.038, 0.92)
		inset:SetBackdropBorderColor(0.42, 0.35, 0.22, 0.8)
		d.inset = inset

		d.frActionButton = F.CreateDialogActionButton(d)
		d.frActionButton:SetPoint("TOP", d, "BOTTOM", 0, -4)
		return d
	end

	local function AttachGamepadDialog(dialog, scrollFrame, acknowledge)
		local function Close(self)
			if acknowledge then acknowledge() end
			self:Hide()
		end
		local function InCombat()
			return InCombatLockdown and InCombatLockdown()
		end
		local function EnsureKeyHandler(self)
			if self.frKeyHandlerAttached or InCombat() then return end
			self.frKeyHandlerAttached = true
			self:SetScript("OnKeyDown", function(f, key)
				local inCombat = InCombat()
				if key == "ESCAPE" then
					if not inCombat and f.SetPropagateKeyboardInput then
						pcall(f.SetPropagateKeyboardInput, f, false)
					end
					Close(f)
				elseif not inCombat and f.SetPropagateKeyboardInput then
					pcall(f.SetPropagateKeyboardInput, f, true)
				end
			end)
			if self.SetPropagateKeyboardInput then
				pcall(self.SetPropagateKeyboardInput, self, true)
			end
		end
		if type(SmartNavigation_MarkFrameIgnored) == "function" and not InCombat() then
			pcall(SmartNavigation_MarkFrameIgnored, dialog)
		end
		dialog:SetScript("OnGamePadButtonDown", function(self, button)
			if not self:IsShown() then return end
			if button == "PAD2" or (acknowledge and button == "PAD1") then
				Close(self)
			elseif scrollFrame and (button == "PADDDOWN" or button == "PADDUP") then
				local step = button == "PADDDOWN" and 56 or -56
				local cur = scrollFrame:GetVerticalScroll() or 0
				local maxScroll = scrollFrame:GetVerticalScrollRange() or 0
				scrollFrame:SetVerticalScroll(math.max(0, math.min(maxScroll, cur + step)))
			end
		end)
		EnsureKeyHandler(dialog)
		if scrollFrame then
			dialog.stickY = 0
			dialog:SetScript("OnGamePadStick", function(self, stick, x, y)
				if stick == "Right" then self.stickY = (y and math.abs(y) > 0.18) and y or 0 end
			end)
			dialog:SetScript("OnUpdate", function(self, elapsed)
				if not self.stickY or self.stickY == 0 then return end
				local cur = scrollFrame:GetVerticalScroll() or 0
				local maxScroll = scrollFrame:GetVerticalScrollRange() or 0
				if maxScroll > 0 then
					scrollFrame:SetVerticalScroll(math.max(0, math.min(maxScroll, cur - self.stickY * 360 * elapsed)))
				end
			end)
		end
		dialog:HookScript("OnShow", function(self)
			Guide.QueueRefresh()
			local gp = IsGamepadUI()
			local inCombat = InCombat()
			if not inCombat then
				EnsureKeyHandler(self)
				if self.SetPropagateKeyboardInput then
					pcall(self.SetPropagateKeyboardInput, self, true)
				end
			end
			if self.frActionButton then self.frActionButton:SetShown(not gp) end
			if gp then
				if not inCombat then
					self:EnableGamePadButton(true)
					if scrollFrame then self:EnableGamePadStick(true) end
				end
				if scrollFrame then self.stickY = 0 end
				if not inCombat
					and _G.SmartNavigation and type(_G.SmartNavigation.HideCursor) == "function" then
					pcall(_G.SmartNavigation.HideCursor, _G.SmartNavigation)
				end
				if InputPromptLegends and InputPromptLegends.CreateInputLegend and GAMEPAD_FACE_RIGHT then
					if not self.frFooter then
						local legend = InputPromptLegends.CreateInputLegend(self, (self:GetName() or "frDialog") .. "Footer")
						legend:SetFrameStrata("FULLSCREEN_DIALOG")
						legend:SetFrameLevel(self:GetFrameLevel() + 5)
						if acknowledge and GAMEPAD_FACE_BOTTOM then
							local okP = legend:GetOrCreatePromptFrameUsingTemplateAndInputs("StandardOneIcon", { GAMEPAD_FACE_BOTTOM })
							okP:SetPromptText(L["Got it"])
							okP:EnablePrompt()
						end
						local closeP = legend:GetOrCreatePromptFrameUsingTemplateAndInputs("StandardOneIcon", { GAMEPAD_FACE_RIGHT })
						closeP:SetPromptText(CLOSE or L["Close"])
						closeP:EnablePrompt()
						self.frFooter = legend
					end
					self.frFooter:ClearAllPoints()
					self.frFooter:SetPoint("TOP", self, "BOTTOM", 0, -4)
					self.frFooter.wrapAroundRowWidth = false
					self.frFooter:InitializePrompts()
					self.frFooter:Show()
				end
			else
				if not inCombat then
					self:EnableGamePadButton(false)
					if scrollFrame then self:EnableGamePadStick(false) end
				end
				if scrollFrame then self.stickY = 0 end
				if self.frFooter then self.frFooter:Hide() end
			end
		end)
		dialog:HookScript("OnHide", function(self)
			Guide.QueueRefresh()
			local inCombat = InCombat()
			if not inCombat then
				self:EnableGamePadButton(false)
				if scrollFrame then self:EnableGamePadStick(false) end
				if self.frKeyHandlerAttached and self.SetPropagateKeyboardInput and C_Timer and C_Timer.After then
					C_Timer.After(0, function()
						if not InCombat() and self.SetPropagateKeyboardInput then
							pcall(self.SetPropagateKeyboardInput, self, true)
						end
					end)
				end
			end
			if scrollFrame then self.stickY = 0 end
			if self.frFooter then self.frFooter:Hide() end
			if IsGamepadUI() and not inCombat
				and not (FR.GamepadFilterMenu and FR.GamepadFilterMenu:IsShown())
				and _G.SmartNavigation and type(_G.SmartNavigation.ShowCursor) == "function"
				and (not F.IsProfessionsSmartNavActive or F.IsProfessionsSmartNavActive()) then
				pcall(_G.SmartNavigation.ShowCursor, _G.SmartNavigation, false)
			end
		end)
	end
	local function RenderHighlights(parent, highlights, leftX, width, bottom)
		for _, entry in ipairs(highlights) do
			if type(entry) == "table" then
				local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
				box:SetPoint("TOPLEFT", leftX, -bottom)
				box:SetWidth(width)
				box:SetBackdrop({
					bgFile = "Interface\\Buttons\\WHITE8X8",
					edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
					tile = true, tileSize = 16, edgeSize = 10,
					insets = { left = 3, right = 3, top = 3, bottom = 3 },
				})
				box:SetBackdropColor(0.14, 0.11, 0.05, 0.72)
				box:SetBackdropBorderColor(0.78, 0.62, 0.24, 0.85)
				local icon = box:CreateTexture(nil, "OVERLAY")
				icon:SetSize(22, 22)
				icon:SetPoint("TOPLEFT", 10, -10)
				icon:SetTexture(entry.icon or ALERT_ICON)
				local title = box:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
				title:SetPoint("TOPLEFT", 38, -12)
				title:SetWidth(width - 48)
				title:SetJustifyH("LEFT")
				title:SetText(entry.title or "")
				local titleH = title:GetStringHeight() or 16
				local body = box:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
				body:SetPoint("TOPLEFT", 38, -(12 + titleH + 6))
				body:SetWidth(width - 48)
				body:SetJustifyH("LEFT")
				body:SetText(entry.text or "")
				local bodyH = body:GetStringHeight() or 14
				local boxH = math.max(42, 12 + titleH + 6 + bodyH + 12)
				box:SetHeight(boxH)
				bottom = bottom + boxH + 14
			else
				local bullet = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
				bullet:SetPoint("TOPLEFT", leftX, -bottom)
				bullet:SetText("•")
				local body = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
				body:SetPoint("TOPLEFT", leftX + 16, -bottom)
				body:SetWidth(width - 16)
				body:SetJustifyH("LEFT")
				body:SetText(entry)
				bottom = bottom + body:GetStringHeight() + 14
			end
		end
		return bottom
	end
	local function ShowCard()
		if not frame:IsVisible() then return end
		if history and history:IsShown() then return end
		if not page:IsVisible() or (InCombatLockdown and InCombatLockdown()) then return end
		if ForeverRecipesDB and ForeverRecipesDB.seenAnnouncement == WHATS_NEW_ID then return end
		if not card then
			card = CreateStyledDialog("ForeverRecipesWhatsNew", 460, L["What's new in ForeverRecipes"])
			local heading = card.inset:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
			heading:SetPoint("TOPLEFT", 16, -14)
			heading:SetWidth(404)
			heading:SetJustifyH("LEFT")
			heading:SetText(currentUpdate.title)
			local bottom = RenderHighlights(card.inset, currentUpdate.highlights, 16, 404, 14 + heading:GetStringHeight() + 16)
			card.frActionButton.text:SetText(L["Got it"])
			card:SetHeight(bottom + 64)
			local function Acknowledge()
				if not (page:IsVisible() and frame:IsVisible()) then return end
				ForeverRecipesDB = ForeverRecipesDB or {}
				ForeverRecipesDB.seenAnnouncement = WHATS_NEW_ID
				if currentUpdate.guide then Guide.Start() end
			end
			card.frActionButton:SetScript("OnClick", function()
				Acknowledge()
				card:Hide()
			end)
			AttachGamepadDialog(card, nil, Acknowledge)
		end
		card:Show()
	end
	local function ShowHistory()
		if not frame:IsVisible() then return end
		if not history then
			history = CreateStyledDialog("ForeverRecipesChangelog", 500, L["ForeverRecipes changelog"])
			local scroll = CreateFrame("ScrollFrame", "ForeverRecipesChangelogScroll", history.inset)
			scroll:SetPoint("TOPLEFT", 12, -10)
			scroll:SetPoint("BOTTOMRIGHT", -24, 10)
			scroll:SetClipsChildren(true)
			scroll:EnableMouseWheel(true)
			local sb, scrollHint
			local okBar, createdBar = pcall(CreateFrame, "EventFrame", nil, history.inset, "MinimalScrollBar")
			if okBar and createdBar then
				sb = createdBar
				sb:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 6, 0)
				sb:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 6, 0)
				local thumb = sb.GetThumb and sb:GetThumb()
				if thumb then
					scrollHint = thumb:CreateTexture(nil, "OVERLAY")
					scrollHint:SetPoint("CENTER", thumb, "CENTER", 0, 0)
					scrollHint:SetSize(48, 48)
					if scrollHint.SetAtlas then scrollHint:SetAtlas("gamepad-xbox1-stick-updown-flat-normal") end
					scrollHint:Hide()
				end
			end
			local syncing = false
			local function SyncBar()
				if not sb then return end
				local viewH = scroll:GetHeight() or 1
				local maxScroll = scroll:GetVerticalScrollRange() or 0
				local scrolling = maxScroll > 0.5
				local gamepad = IsGamepadUI()
				syncing = true
				sb.fixedThumbExtent = gamepad and 23 or nil
				if not scrolling then
					sb:Hide()
					if scrollHint then scrollHint:Hide() end
				else
					sb:Show()
					if scrollHint then scrollHint:SetShown(gamepad and true or false) end
					local thumb = sb.GetThumb and sb:GetThumb()
					if thumb then
						for _, art in ipairs({ thumb.Begin, thumb.Middle, thumb.End }) do
							if art then art:SetAlpha(gamepad and 0 or 1) end
						end
					end
					if sb.SetVisibleExtentPercentage then pcall(sb.SetVisibleExtentPercentage, sb, math.max(0.08, math.min(1, viewH / (viewH + maxScroll)))) end
					if sb.SetScrollPercentage then pcall(sb.SetScrollPercentage, sb, math.max(0, math.min(1, (scroll:GetVerticalScroll() or 0) / maxScroll))) end
				end
				syncing = false
			end
			if sb and sb.RegisterCallback then
				pcall(sb.RegisterCallback, sb, "OnScroll", function(_, pct)
					if syncing then return end
					local maxScroll = scroll:GetVerticalScrollRange() or 0
					if maxScroll > 0 then scroll:SetVerticalScroll(math.max(0, math.min(maxScroll, pct * maxScroll))) end
				end)
			end
			scroll:SetScript("OnMouseWheel", function(self, delta)
				local cur = self:GetVerticalScroll() or 0
				local maxScroll = self:GetVerticalScrollRange() or 0
				self:SetVerticalScroll(math.max(0, math.min(maxScroll, cur - delta * 42)))
			end)
			scroll:SetScript("OnVerticalScroll", SyncBar)
			scroll:SetScript("OnScrollRangeChanged", SyncBar)
			local content = CreateFrame("Frame", nil, scroll)
			content:SetWidth(432)
			local bottom = 4
			for _, update in ipairs(UPDATE_HISTORY) do
				local version = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
				version:SetPoint("TOPLEFT", 0, -bottom)
				version:SetWidth(432)
				version:SetJustifyH("LEFT")
				version:SetText(L["Update "] .. update.version)
				bottom = bottom + version:GetStringHeight() + 8
				local heading = content:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
				heading:SetPoint("TOPLEFT", 0, -bottom)
				heading:SetWidth(432)
				heading:SetJustifyH("LEFT")
				heading:SetText(update.title)
				bottom = bottom + heading:GetStringHeight() + 16
				bottom = RenderHighlights(content, update.highlights, 0, 432, bottom)
				bottom = bottom + 12
			end
			content:SetHeight(bottom)
			history:SetHeight(math.min(500, bottom + 76))
			scroll:SetScrollChild(content)
			history.scroll = scroll
			history.syncBar = SyncBar
			history.frActionButton.text:SetText(L["Close"])
			history.frActionButton:SetScript("OnClick", function() history:Hide() end)
			AttachGamepadDialog(history, scroll, false)
		end
		history.scroll:SetVerticalScroll(0)
		history:Show()
		if history.syncBar then history.syncBar() end
		-- Browsing history does not acknowledge the separate automatic card.
		if card then card:Hide() end
	end
	-- Never build or show the card inside Blizzard's opening path: its Gamepad
	-- cursor/navigation setup there taints the native recipe selection that follows.
	-- Defer to a separate execution once the native opening has completed.
	local cardQueued = false
	local function QueueCard()
		if cardQueued then return end
		cardQueued = true
		C_Timer.After(0, function()
			cardQueued = false
			ShowCard()
		end)
	end
	page:HookScript("OnShow", QueueCard)
	frame:HookScript("OnShow", QueueCard)
	local function HideDialogs()
		if card then card:Hide() end
		if history then history:Hide() end
	end
	page:HookScript("OnHide", HideDialogs)
	frame:HookScript("OnHide", HideDialogs)
	QueueCard()
	return ShowHistory
end

-- Trial31: defer addon paint only; native construction remains untouched.
