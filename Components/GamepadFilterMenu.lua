-- ForeverRecipes | Components/GamepadFilterMenu.lua
-- Addon-owned Filter dropdown (FR.GamepadFilterMenu) used in both Mouse/Keyboard
-- and Gamepad UI so Blizzard's Menu.lua is never modified or tainted.

local ADDON, ns = ...
local L = ns.L
local FR, S, F = ns.FR, ns.state, ns.internal

function F.SetGamepadArrowArt(arrow, tex)
	-- Read Blizzard's native SmartNavigation.Pointer.Icon.Cursor art read-only.
	local copied = false
	local sn = _G.SmartNavigation
	local nativeCursor = sn and sn.Pointer and sn.Pointer.Icon and sn.Pointer.Icon.Cursor
	if nativeCursor then
		local atlas = nativeCursor.GetAtlas and nativeCursor:GetAtlas()
		if atlas and atlas ~= "" then
			tex:SetAtlas(atlas, false)
			copied = true
		elseif nativeCursor.GetTexture then
			local file = nativeCursor:GetTexture()
			if file then
				tex:SetTexture(file)
				if nativeCursor.GetTexCoord then
					local ulx, uly, llx, lly, urx, ury, lrx, lry = nativeCursor:GetTexCoord()
					if ulx then tex:SetTexCoord(ulx, uly, llx, lly, urx, ury, lrx, lry) end
				end
				copied = true
			end
		end
		if copied and nativeCursor.GetSize then
			local w, h = nativeCursor:GetSize()
			local scale = (sn.Pointer and sn.Pointer.GetScale and sn.Pointer:GetScale() or 1)
				* (sn.Pointer and sn.Pointer.Icon and sn.Pointer.Icon.GetScale and sn.Pointer.Icon:GetScale() or 1)
			if w and h and w > 0 and h > 0 then
				-- Match the rendered size of SmartNavigation's cursor (~22x36).
				local rw, rh = w * scale, h * scale
				if rh > 42 then local k = 38 / rh; rw, rh = rw * k, rh * k end
				arrow:SetSize(rw, rh)
			end
		end
		if copied and nativeCursor.GetVertexColor then
			local r, g, b, a = nativeCursor:GetVertexColor()
			if r and g and b and (r < 0.99 or g < 0.99 or b < 0.99) then
				tex:SetVertexColor(r, g, b, a or 1)
			else
				tex:SetVertexColor(1, 0.86, 0.12, 1)
			end
		end
	end
	if not copied then
		if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("common-dropdown-icon-next") then
			tex:SetAtlas("common-dropdown-icon-next", false)
			arrow:SetSize(16, 20)
		else
			tex:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
			arrow:SetSize(16, 20)
		end
		tex:SetVertexColor(1, 0.86, 0.12, 1)
	end
end

FR.GamepadFilterMenu = {}
;(function()
	local M = FR.GamepadFilterMenu
	local Guide = FR.FeatureGuide
	local LANGUAGE = "language"
	local MAPS_AND_VENDORS = "maps-vendors"
	local QOL = "qol"
	local GATHERING_HELPER = "gathering-helper"
	local CRAFTSMANS_WRITS = "craftsmans-writs"
	local REPUTATION = "reputation"
	local ROW_H = 22
	local TITLE_H = 22
	local DIVIDER_H = 9
	local PAD_X = 12
	local PAD_Y = 10
	local MIN_W = 196
	local COL_GAP = 16
	local SUB_INDENT = 14
	local mainPanel, subPanel, dismissFrame, footer, navArrow, activePanel, ownerBtn, activePage, activeRebuild, activeHistory
	local secureReloadBtn, secureReloadWatcher
	local pendingLanguageApply, pendingLanguageOverride
	local mainItems, subItems = {}, {}
	local mainIdx, subIdx = 1, 1
	local openSubKey = nil
	local sortPreviewGroup = nil
	local rowTooltip, focusedHelpRow
	local sortAt300
	local useGameLanguage = ns.localeOverride == nil
	local chosenLanguage = ns.locale or "enUS"

	local function IsGamepad()
		return InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled() == true
	end

	local function NormalizeFontPath(path)
		return type(path) == "string" and path:lower():gsub("/", "\\") or ""
	end

	-- Never call SetFont() on container.text: in WoW's client, a local SetFont()
	-- override on a FontString can remain sticky even after bouncing SetFontObject(),
	-- causing recycled rows (e.g. rows 10-13 after opening the Language submenu) to
	-- render in CJK/Korean/Cyrillic faces. Keep container.text pristine and isolate
	-- non-native script faces onto dedicated per-(fontObject, face) FontStrings.
	local function PrepareLabel(container, label, fontObject, locale)
		local target = _G[fontObject]
		local nativeFile, nativeSize, nativeFlags
		if target and target.GetFont then
			nativeFile, nativeSize, nativeFlags = target:GetFont()
		end
		local face = F.LocalizedTooltipFont and F.LocalizedTooltipFont(label, locale)
		if face and NormalizeFontPath(face) ~= NormalizeFontPath(nativeFile) then
			container.localeTexts = container.localeTexts or {}
			local cacheKey = fontObject .. "|" .. face
			local field = container.localeTexts[cacheKey]
			if not field then
				field = container:CreateFontString(nil, "OVERLAY", fontObject)
				field:SetJustifyH(container.textJustifyH or "LEFT")
				if not nativeSize and field.GetFont then
					nativeFile, nativeSize, nativeFlags = field:GetFont()
				end
				if nativeSize then
					field:SetFont(face, nativeSize, nativeFlags)
				end
				container.localeTexts[cacheKey] = field
			end
			if container.text then container.text:Hide() end
			if container.activeLocaleText and container.activeLocaleText ~= field then
				container.activeLocaleText:Hide()
			end
			container.activeLocaleText = field
			field:ClearAllPoints()
			field:SetWidth(0)
			field:SetWordWrap(false)
			field:SetText(F.LocalizedTooltipText and F.LocalizedTooltipText(label) or label)
			return field
		end
		if container.activeLocaleText then
			container.activeLocaleText:Hide()
			container.activeLocaleText = nil
		end
		local field = container.text
		field:SetFontObject(fontObject)
		field:ClearAllPoints()
		field:SetWidth(0)
		field:SetWordWrap(false)
		field:SetText(label)
		return field
	end

	local function CanReload()
		return not (InCombatLockdown and InCombatLockdown())
	end

	local function HideSecureReload()
		pendingLanguageApply = false
		if secureReloadBtn and not (InCombatLockdown and InCombatLockdown()) then
			secureReloadBtn:Hide()
		end
	end

	local function ShowRowTooltip(row, item)
		if not (item and item.tooltip) then return end
		if not rowTooltip then
			rowTooltip = CreateFrame("GameTooltip", "ForeverRecipesFilterTooltip", UIParent, "GameTooltipTemplate")
			rowTooltip:SetFrameStrata("TOOLTIP")
			rowTooltip:SetClampedToScreen(true)
			if F.ConfigureOwnTooltip then F.ConfigureOwnTooltip(rowTooltip) end
		end
		rowTooltip:SetOwner(row, "ANCHOR_RIGHT")
		item.tooltip(rowTooltip)
		if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(rowTooltip, 1) end
		rowTooltip:Show()
	end

	local function HideRowTooltip(row)
		if rowTooltip and (not row or rowTooltip:IsOwned(row)) then
			rowTooltip:Hide()
		end
	end

	local function HasAtlas(name)
		return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) ~= nil
	end

	local function StyleMenuBackdrop(f)
		f:SetBackdrop({
			bgFile = "Interface\\Buttons\\WHITE8X8",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 14,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		f:SetBackdropColor(0.03, 0.03, 0.03, 0.98)
		f:SetBackdropBorderColor(0.62, 0.54, 0.36, 0.95)
	end

	local function ApplyCheckArt(box, tick, checked, isRadio)
		box:SetTexCoord(0, 1, 0, 1)
		tick:SetTexCoord(0, 1, 0, 1)
		if isRadio then
			if HasAtlas("common-dropdown-c-button-radio-unchecked") and HasAtlas("common-dropdown-c-button-radio-checked") then
				box:SetAtlas(checked and "common-dropdown-c-button-radio-checked" or "common-dropdown-c-button-radio-unchecked", false)
				box:SetSize(16, 16)
				box:SetVertexColor(1, 1, 1, 1)
				tick:Hide()
			else
				box:SetTexture("Interface\\Buttons\\UI-RadioButton")
				box:SetTexCoord(0, 0.25, 0, 1)
				box:SetSize(16, 16)
				box:SetVertexColor(0.75, 0.72, 0.65, 1)
				if checked then
					tick:SetTexture("Interface\\Buttons\\UI-RadioButton")
					tick:SetTexCoord(0.25, 0.5, 0, 1)
					tick:SetSize(16, 16)
					tick:SetVertexColor(1, 0.82, 0, 1)
					tick:Show()
				else
					tick:Hide()
				end
			end
		else
			if HasAtlas("common-dropdown-ticksquare") then
				box:SetAtlas("common-dropdown-ticksquare", false)
				box:SetSize(16, 16)
				box:SetVertexColor(1, 1, 1, 1)
			else
				box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
				box:SetTexCoord(0.15, 0.85, 0.15, 0.85)
				box:SetSize(16, 16)
				box:SetVertexColor(0.85, 0.82, 0.75, 1)
			end
			if checked then
				if HasAtlas("common-dropdown-tick") then
					tick:SetAtlas("common-dropdown-tick", false)
					tick:SetSize(16, 16)
					tick:SetVertexColor(1, 0.82, 0, 1)
				else
					tick:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
					tick:SetSize(16, 16)
					tick:SetVertexColor(1, 0.82, 0, 1)
				end
				tick:Show()
			else
				tick:Hide()
			end
		end
	end

	local function CreateMenuPanel(isSub)
		local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
		f:SetFrameStrata("FULLSCREEN_DIALOG")
		f:SetFrameLevel(isSub and 220 or 200)
		f:SetClampedToScreen(true)
		f:EnableMouse(true)
		StyleMenuBackdrop(f)
		local glow = CreateFrame("Frame", nil, f, "BackdropTemplate")
		glow:SetPoint("TOPLEFT", f, "TOPLEFT", -3, 3)
		glow:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 3, -3)
		glow:SetFrameLevel(f:GetFrameLevel() + 1)
		glow:EnableMouse(false)
		glow:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 18 })
		glow:SetBackdropBorderColor(1, 0.9, 0.35, 0.8)
		if glow.SetBackdropBorderBlendMode then glow:SetBackdropBorderBlendMode("ADD") end
		glow:Hide()
		f.focusGlow = glow
		local colDiv = f:CreateTexture(nil, "ARTWORK")
		colDiv:SetWidth(1)
		colDiv:SetColorTexture(0.42, 0.38, 0.30, 0.55)
		colDiv:Hide()
		f.colDivider = colDiv
		f.rows = {}
		f.isSub = isSub
		if isSub then f:SetScript("OnHide", HideSecureReload) end
		f:Hide()
		return f
	end

	local function EnsureNavArrow()
		if navArrow then return navArrow end
		navArrow = CreateFrame("Frame", nil, UIParent)
		navArrow:SetFrameStrata("FULLSCREEN_DIALOG")
		navArrow:SetFrameLevel(250)
		navArrow:SetSize(22, 34)
		navArrow:EnableMouse(false)
		local tex = navArrow:CreateTexture(nil, "OVERLAY")
		tex:SetAllPoints(navArrow)
		F.SetGamepadArrowArt(navArrow, tex)
		local ag = tex:CreateAnimationGroup()
		ag:SetLooping("REPEAT")
		local fwd = ag:CreateAnimation("Translation")
		fwd:SetOrder(1)
		fwd:SetOffset(4, 0)
		fwd:SetDuration(0.75)
		fwd:SetSmoothing("IN_OUT")
		local back = ag:CreateAnimation("Translation")
		back:SetOrder(2)
		back:SetOffset(-4, 0)
		back:SetDuration(0.75)
		back:SetSmoothing("IN_OUT")
		navArrow.anim = ag
		navArrow:SetScript("OnShow", function(self) if self.anim and not self.anim:IsPlaying() then self.anim:Play() end end)
		navArrow:SetScript("OnHide", function(self) if self.anim then self.anim:Stop() end end)
		navArrow:Hide()
		return navArrow
	end

	local function GetRow(panel, index)
		local row = panel.rows[index]
		if row then return row end
		row = CreateFrame("Button", nil, panel)
		row:SetFrameLevel(panel:GetFrameLevel() + 2)
		row:EnableMouse(true)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		local hl = row:CreateTexture(nil, "BACKGROUND")
		hl:SetAllPoints(row)
		if HasAtlas("Professions_Recipe_Active") then
			hl:SetAtlas("Professions_Recipe_Active", false)
		else
			hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
			hl:SetBlendMode("ADD")
			hl:SetVertexColor(1, 0.88, 0.25, 0.5)
		end
		hl:Hide()
		row.focusBg = hl

		local box = row:CreateTexture(nil, "ARTWORK")
		box:SetSize(14, 14)
		box:SetPoint("LEFT", row, "LEFT", 4, 0)
		box:Hide()
		row.checkBox = box

		local tick = row:CreateTexture(nil, "OVERLAY")
		tick:SetSize(14, 14)
		tick:SetPoint("CENTER", box, "CENTER", 0, 0)
		tick:Hide()
		row.checkTick = tick

		local leadIcon = row:CreateTexture(nil, "ARTWORK")
		leadIcon:SetSize(16, 16)
		leadIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		leadIcon:Hide()
		row.leadIcon = leadIcon

		local arrow = row:CreateTexture(nil, "ARTWORK")
		arrow:SetSize(13, 13)
		arrow:SetPoint("RIGHT", row, "RIGHT", -3, 0)
		if HasAtlas("common-dropdown-icon-next") then
			arrow:SetAtlas("common-dropdown-icon-next", false)
		else
			arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
			arrow:SetVertexColor(1, 0.82, 0, 1)
		end
		arrow:Hide()
		row.arrow = arrow

		local icon = row:CreateTexture(nil, "OVERLAY")
		icon:SetSize(20, 20)
		icon:SetPoint("RIGHT", row, "RIGHT", -2, 0)
		icon:Hide()
		row.titleIcon = icon

		local div = row:CreateTexture(nil, "ARTWORK")
		div:SetHeight(1)
		div:SetPoint("LEFT", row, "LEFT", 2, 0)
		div:SetPoint("RIGHT", row, "RIGHT", -2, 0)
		div:SetColorTexture(0.42, 0.38, 0.30, 0.55)
		div:Hide()
		row.divider = div

		local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		text:SetJustifyH("LEFT")
		text:SetWordWrap(false)
		row.text = text

		panel.rows[index] = row
		return row
	end

	local function FirstSelectable(items, preferred)
		if preferred and items[preferred] and items[preferred].selectable then return preferred end
		for i = 1, #items do
			if items[i].selectable then return i end
		end
		return 1
	end

	local function NextSelectable(items, current, delta)
		local n = #items
		if n == 0 then return 1 end
		local idx = current
		for _ = 1, n do
			idx = idx + delta
			if idx < 1 then idx = n elseif idx > n then idx = 1 end
			if items[idx] and items[idx].selectable then return idx end
		end
		return current
	end

	local function ItemCol(item)
		return (item and item.col) or 1
	end

	local function HasSelectableInCol(items, col)
		for i = 1, #items do
			if items[i].selectable and ItemCol(items[i]) == col then return true end
		end
		return false
	end

	local function NextSelectableInCol(items, current, delta)
		local n = #items
		if n == 0 then return 1 end
		local targetCol = ItemCol(items[current])
		local idx = current
		for _ = 1, n do
			idx = idx + delta
			if idx < 1 then idx = n elseif idx > n then idx = 1 end
			if items[idx] and items[idx].selectable and ItemCol(items[idx]) == targetCol then return idx end
		end
		return current
	end

	local function SwitchColumn(items, current, targetCol)
		local curCol = ItemCol(items[current])
		local rank = 0
		for i = 1, (current or 0) do
			if items[i] and items[i].selectable and ItemCol(items[i]) == curCol then rank = rank + 1 end
		end
		local best, seen = nil, 0
		for i = 1, #items do
			if items[i] and items[i].selectable and ItemCol(items[i]) == targetCol then
				seen = seen + 1
				best = i
				if seen >= rank then return i end
			end
		end
		return best or current
	end

	local function UpdateFocusVisuals()
		local showSubmenu = subPanel and subPanel:IsShown()
		Guide.SetMenuTargets(mainPanel and mainPanel:IsShown() and mainPanel.guideMenuRows,
			showSubmenu and subPanel.guideSectionKey, showSubmenu and subPanel.guideSectionRow,
			showSubmenu and subPanel.guideSectionText)
		local gp = IsGamepad()
		local function Paint(panel, items, selIdx, isActive)
			if not panel then return end
			if panel.focusGlow then
				panel.focusGlow:SetShown(gp and panel:IsShown() and isActive)
			end
			for i = 1, #items do
				local row = panel.rows[i]
				if row and row.focusBg then
					local on = selIdx and (i == selIdx) and items[i].selectable
					row.focusBg:SetShown(on)
					row.focusBg:SetAlpha(isActive and 0.65 or 0.25)
				end
			end
		end
		Paint(mainPanel, mainItems, mainIdx, activePanel == mainPanel)
		if subPanel and subPanel:IsShown() then
			Paint(subPanel, subItems, subIdx, activePanel == subPanel)
		elseif subPanel and subPanel.focusGlow then
			subPanel.focusGlow:Hide()
		end
		local host = (activePanel == subPanel and showSubmenu) and subPanel or mainPanel
		local idx = (host == subPanel) and subIdx or mainIdx
		local items = (host == subPanel) and subItems or mainItems
		local focused = gp and host and host:IsShown() and idx and items[idx]
		local helpRow = focused and focused.focusHelp and host.rows[idx] or nil
		if focusedHelpRow ~= helpRow then
			if focusedHelpRow then HideRowTooltip(focusedHelpRow) end
			focusedHelpRow = helpRow
			if helpRow then ShowRowTooltip(helpRow, focused) end
		end
		if not gp then
			if navArrow then navArrow:Hide() end
			return
		end
		if footer and footer.selectPrompt and footer.selectPrompt.EnableOrDisablePrompt then
			footer.selectPrompt:EnableOrDisablePrompt(not (focused and focused.disabled))
		end
		local arrow = EnsureNavArrow()
		local row = host and host:IsShown() and host.rows[idx]
		if row and row:IsShown() then
			arrow:ClearAllPoints()
			arrow:SetPoint("RIGHT", row, "LEFT", -2, 0)
			arrow:Show()
		else
			arrow:Hide()
		end
	end

	local function UpdateFooter()
		if not IsGamepad() then
			if footer then footer:Hide() end
			return
		end
		local host = (activePanel == subPanel and subPanel and subPanel:IsShown()) and subPanel or mainPanel
		if not host or not host:IsShown() then
			if footer then footer:Hide() end
			return
		end
		if InputPromptLegends and InputPromptLegends.CreateInputLegend and GAMEPAD_FACE_BOTTOM and GAMEPAD_FACE_RIGHT then
			if not footer then
				-- Parent to our own addon panel instead of UIParent so SetParentKey never
				-- writes a tainted key onto UIParent.
				footer = InputPromptLegends.CreateInputLegend(mainPanel, "frGamepadFilterFooter")
				footer:SetFrameStrata("FULLSCREEN_DIALOG")
				footer:SetFrameLevel(240)
				footer.selectPrompt = footer:GetOrCreatePromptFrameUsingTemplateAndInputs("StandardOneIcon", { GAMEPAD_FACE_BOTTOM })
				footer.selectPrompt:SetPromptText(ACTION_LABEL_SELECT or L["Select"])
				footer.selectPrompt:EnablePrompt()
				footer.backPrompt = footer:GetOrCreatePromptFrameUsingTemplateAndInputs("StandardOneIcon", { GAMEPAD_FACE_RIGHT })
				footer.backPrompt:EnablePrompt()
			end
			footer.backPrompt:SetPromptText(activePanel == subPanel and (FRAME_ACTION_BACK or L["Back"]) or (CLOSE or L["Close"]))
			footer:ClearAllPoints()
			footer:SetPoint("TOPLEFT", host, "BOTTOMLEFT", 0, -3)
			footer.wrapAroundRowWidth = false
			footer:InitializePrompts()
			footer:Show()
		end
	end

	local function EnsureSecureReload()
		if secureReloadBtn or (InCombatLockdown and InCombatLockdown()) then return secureReloadBtn end
		local btn = CreateFrame("Button", "ForeverRecipesLanguageReloadButton", UIParent, "SecureActionButtonTemplate")
		btn:SetFrameStrata("FULLSCREEN_DIALOG")
		btn:SetFrameLevel(235)
		btn:EnableMouse(true)
		btn:RegisterForClicks("LeftButtonUp")
		if btn.SetAttribute then
			btn:SetAttribute("type", "macro")
			btn:SetAttribute("macrotext", "/stopmacro [combat]\n/reload")
			btn:SetAttribute("useOnKeyDown", false)
		end
		btn:SetScript("PreClick", function()
			if not CanReload() or not pendingLanguageApply then return end
			ForeverRecipesDB.language = pendingLanguageOverride
		end)
		btn:SetScript("PostClick", function()
			if M:IsShown() and not (InCombatLockdown and InCombatLockdown()) then
				M:Hide()
			end
		end)
		btn:SetScript("OnEnter", function(self)
			if not (self._frRow and subPanel and subPanel:IsShown()) then return end
			activePanel = subPanel
			subIdx = self._frRow.itemIndex
			UpdateFocusVisuals()
		end)
		btn:SetScript("OnLeave", function()
			if not IsGamepad() then
				subIdx = nil
				UpdateFocusVisuals()
			end
		end)
		btn:Hide()
		secureReloadBtn = btn
		if not secureReloadWatcher then
			secureReloadWatcher = CreateFrame("Frame")
			secureReloadWatcher:RegisterEvent("PLAYER_REGEN_ENABLED")
			secureReloadWatcher:SetScript("OnEvent", function()
				if secureReloadBtn and secureReloadBtn:IsShown()
					and not (subPanel and subPanel:IsShown() and openSubKey == LANGUAGE and pendingLanguageApply) then
					secureReloadBtn:Hide()
				end
			end)
		end
		return btn
	end

	local RenderPanel, OpenSubmenu, CloseSubmenu, BuildMainItems, BuildSubItems

	local function SyncSortPreview(group)
		if openSubKey ~= "sort" or not group or group == sortPreviewGroup then return end
		sortPreviewGroup = group
		subItems = BuildSubItems("sort")
		RenderPanel(subPanel, subItems, subIdx)
	end

	local function ActivateItem(panel, items, idx, button)
		local item = items[idx]
		if not item or not item.selectable or item.disabled then return end
		if button == "RightButton" and not item.allowRightClick then return end
		if item.submenu then
			OpenSubmenu(item.submenu, panel.rows[idx])
			return
		end
		if item.action then
			local close = item.action(button)
			if item.guideAction then Guide.Reach("section", item.guideAction) end
			if item.guideMenu then Guide.Reach("menu", item.guideMenu) end
			if close then M:Hide(); return end
			mainItems = BuildMainItems()
			RenderPanel(mainPanel, mainItems, mainIdx)
			if openSubKey and subPanel and subPanel:IsShown() then
				subItems = BuildSubItems(openSubKey)
				if IsGamepad() then subIdx = FirstSelectable(subItems, subIdx) end
				RenderPanel(subPanel, subItems, subIdx)
			end
			UpdateFocusVisuals()
			UpdateFooter()
		end
	end

	RenderPanel = function(panel, items, selIdx)
		panel.guideMenuRows = panel == mainPanel and {} or nil
		panel.guideSectionKey, panel.guideSectionRow, panel.guideSectionText = nil, nil, nil
		local twoCol = false
		for i = 1, #items do
			if items[i].col == 2 then twoCol = true; break end
		end
		local colW = { MIN_W, MIN_W }
		local colY = { PAD_Y, PAD_Y }
		local placements = {}
		local reloadRow
		local inset = PAD_X - 4
		local maxColumnWidth = twoCol and 280 or 300
		local function FitText(text, available, height)
			local width = text.GetUnboundedStringWidth and text:GetUnboundedStringWidth() or text:GetStringWidth() or 0
			if width <= available then return width, height end
			text:SetWidth(available)
			text:SetWordWrap(true)
			if text.SetNonSpaceWrap then text:SetNonSpaceWrap(true) end
			return width, math.max(height, math.ceil(text:GetStringHeight()) + 8)
		end
		for i = 1, #items do
			local item = items[i]
			local col = (twoCol and item.col == 2) and 2 or 1
			local row = GetRow(panel, i)
			row.itemIndex = i
			row.checkBox:Hide()
			row.checkTick:Hide()
			if row.leadIcon then row.leadIcon:Hide() end
			row.arrow:Hide()
			row.titleIcon:Hide()
			row.divider:Hide()
			row.text:Hide()
			if row.activeLocaleText then
				row.activeLocaleText:Hide()
				row.activeLocaleText = nil
			end
			if row.actionButton then row.actionButton:Hide() end
			row.text:ClearAllPoints()
			row.text:SetWidth(0)
			row.text:SetWordWrap(false)
			row.focusBg:Hide()
			local activeText = row.text
			local h = ROW_H
			if item.kind == "divider" then
				h = DIVIDER_H
				row.divider:Show()
			elseif item.kind == "title" then
				h = TITLE_H
				activeText = PrepareLabel(row, item.label or "", "GameFontNormal")
				activeText:SetTextColor(1, 0.82, 0)
				local extraW = 12
				if item.icon then
					local sz = item.iconSize or 20
					row.titleIcon:SetSize(sz, sz)
					row.titleIcon:SetAlpha(item.iconAlpha or 1)
					row.titleIcon:SetTexture(item.icon)
					row.titleIcon:Show()
					extraW = sz + 12
				end
				local textW
				textW, h = FitText(activeText, maxColumnWidth - inset * 2 - extraW, h)
				activeText:SetPoint("LEFT", row, "LEFT", 4, 0)
				activeText:Show()
				colW[col] = math.max(colW[col], math.ceil(textW) + PAD_X * 2 + extraW)
			elseif item.kind == "dialogAction" then
				if not row.actionButton then
					row.actionButton = F.CreateDialogActionButton(row)
					row.actionButton.textJustifyH = "CENTER"
					row.actionButton:SetPoint("CENTER", row, "CENTER")
					row.actionButton:EnableMouse(false)
				end
				local button = row.actionButton
				local btnText = PrepareLabel(button, item.label, "GameFontNormal")
				btnText:SetPoint("CENTER", button, "CENTER", 0, 0)
				btnText:SetTextColor(1, 0.82, 0)
				btnText:Show()
				local width = math.max(108, math.ceil(btnText:GetStringWidth()) + 20)
				button:SetWidth(width)
				button:SetAlpha(item.disabled and 0.5 or 1)
				button:Show()
				if item.secureReload then
					reloadRow = row
					pendingLanguageApply = not item.disabled
					pendingLanguageOverride = item.reloadOverride
				end
				colW[col] = math.max(colW[col], width + PAD_X * 2)
				h = 32
			else
				h = ROW_H
				activeText = PrepareLabel(row, item.label or "", "GameFontHighlight", item.locale)
				if item.disabled then
					activeText:SetTextColor(0.5, 0.5, 0.5)
				elseif item.color then
					activeText:SetTextColor(item.color[1], item.color[2], item.color[3])
				else
					activeText:SetTextColor(1, 1, 1)
				end
				local indent = item.indent and (type(item.indent) == "number" and item.indent or SUB_INDENT) or 0
				local leftPad = (item.leftPad or 6) + indent
				if item.kind == "checkbox" or item.kind == "radio" then
					row.checkBox:ClearAllPoints()
					row.checkBox:SetPoint("LEFT", row, "LEFT", 4 + indent, 0)
					row.checkBox:Show()
					ApplyCheckArt(row.checkBox, row.checkTick, item.checked and item.checked() == true, item.kind == "radio")
					if row.checkBox.SetAlpha then row.checkBox:SetAlpha(item.disabled and 0.5 or 1) end
					if row.checkTick.SetAlpha then row.checkTick:SetAlpha(item.disabled and 0.5 or 1) end
					leftPad = 24 + indent
				end
				if item.leadIcon and row.leadIcon then
					row.leadIcon:ClearAllPoints()
					row.leadIcon:SetPoint("LEFT", row, "LEFT", leftPad, 0)
					row.leadIcon:SetTexture(item.leadIcon)
					if row.leadIcon.SetDesaturated then
						row.leadIcon:SetDesaturated(item.disabled == true)
					end
					row.leadIcon:SetAlpha(item.disabled and 0.5 or 1)
					row.leadIcon:Show()
					leftPad = leftPad + 20
				end
				local rightPad = 8
				if item.submenu then
					row.arrow:Show()
					rightPad = 22
				end
				local textW
				textW, h = FitText(activeText, maxColumnWidth - inset * 2 - leftPad - rightPad, h)
				activeText:SetPoint("LEFT", row, "LEFT", leftPad, 0)
				activeText:SetPoint("RIGHT", row, "RIGHT", -rightPad, 0)
				activeText:Show()
				colW[col] = math.max(colW[col], math.ceil(textW) + PAD_X * 2 + leftPad + rightPad)
			end
			row:SetHeight(h)
			placements[i] = { row = row, col = col, y = colY[col] }
			if panel.guideMenuRows and (item.submenu or item.guideMenu) then panel.guideMenuRows[item.submenu or item.guideMenu] = row end
			if item.guideTarget and (not panel.guideSectionKey or Guide.IsActiveSection(item.guideTarget)) then
				panel.guideSectionKey, panel.guideSectionRow = item.guideTarget, row
				panel.guideSectionText = item.kind == "title" and activeText or nil
			end
			row:SetScript("OnEnter", function(self)
				ShowRowTooltip(self, item)
				if item.guideSection then Guide.Reach("section", item.guideSection) end
				if item.guideMenu then Guide.Reach("menu", item.guideMenu) end
				if panel == subPanel and item.sortGroup then
					SyncSortPreview(item.sortGroup)
				end
				if not item.selectable then return end
				if panel == mainPanel then
					activePanel = mainPanel
					mainIdx = self.itemIndex
					if item.submenu then
						if openSubKey ~= item.submenu or not (subPanel and subPanel:IsShown()) then
							OpenSubmenu(item.submenu, self, true)
						end
					elseif openSubKey and subPanel and subPanel:IsShown() then
						openSubKey = nil
						subPanel:Hide()
						UpdateFooter()
					end
				else
					activePanel = subPanel
					subIdx = self.itemIndex
				end
				UpdateFocusVisuals()
			end)
			row:SetScript("OnLeave", function(self)
				if focusedHelpRow ~= self then HideRowTooltip(self) end
				if not IsGamepad() then
					if panel == subPanel then
						subIdx = nil
						UpdateFocusVisuals()
					elseif panel == mainPanel and not (openSubKey and subPanel and subPanel:IsShown()) then
						mainIdx = nil
						UpdateFocusVisuals()
					end
				end
			end)
			row:SetScript("OnHide", HideRowTooltip)
			row:SetScript("OnClick", function(self, button)
				if not item.selectable or item.disabled then return end
				if button == "RightButton" and not item.allowRightClick then return end
				if panel == mainPanel then mainIdx = self.itemIndex else subIdx = self.itemIndex end
				ActivateItem(panel, items, self.itemIndex, button)
			end)
			row:Show()
			colY[col] = colY[col] + h
		end
		for i = #items + 1, #panel.rows do
			panel.rows[i]:Hide()
		end
		if twoCol then
			local w1 = math.min(maxColumnWidth, colW[1])
			local w2 = math.min(maxColumnWidth, colW[2])
			for i = 1, #placements do
				local p = placements[i]
				p.row:ClearAllPoints()
				if p.col == 1 then
					p.row:SetPoint("TOPLEFT", panel, "TOPLEFT", inset, -p.y)
					p.row:SetWidth(w1 - inset * 2)
				else
					p.row:SetPoint("TOPLEFT", panel, "TOPLEFT", w1 + COL_GAP + inset, -p.y)
					p.row:SetWidth(w2 - inset * 2)
				end
			end
			if panel.colDivider then
				local divX = w1 + math.floor(COL_GAP / 2)
				panel.colDivider:ClearAllPoints()
				panel.colDivider:SetPoint("TOP", panel, "TOPLEFT", divX, -PAD_Y)
				panel.colDivider:SetPoint("BOTTOM", panel, "BOTTOMLEFT", divX, PAD_Y)
				panel.colDivider:Show()
			end
			panel:SetSize(w1 + COL_GAP + w2, math.max(colY[1], colY[2]) + PAD_Y)
		else
			if panel.colDivider then panel.colDivider:Hide() end
			for i = 1, #placements do
				local p = placements[i]
				p.row:ClearAllPoints()
				p.row:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD_X - 4, -p.y)
				p.row:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -(PAD_X - 4), -p.y)
			end
			panel:SetSize(math.min(maxColumnWidth, colW[1]), colY[1] + PAD_Y)
		end
		if panel == subPanel then
			if reloadRow and pendingLanguageApply and not (InCombatLockdown and InCombatLockdown()) then
				local btn = EnsureSecureReload()
				if btn then
					btn._frRow = reloadRow
					btn:ClearAllPoints()
					btn:SetAllPoints(reloadRow.actionButton)
					btn:Show()
				end
			else
				HideSecureReload()
			end
		end
	end

	BuildMainItems = function()
		ForeverRecipesDB = ForeverRecipesDB or {}
		local list = {}
		if C_TradeSkillUI and type(C_TradeSkillUI.GetOnlyShowSkillUpRecipes) == "function"
			and type(C_TradeSkillUI.SetOnlyShowSkillUpRecipes) == "function" then
			list[#list + 1] = {
				kind = "checkbox", label = L["Has skill up"], selectable = true,
				checked = function() return F.OnlyShowSkillUpRecipes() end,
				action = function()
					F.SetOnlyShowSkillUpRecipes(not F.OnlyShowSkillUpRecipes())
					if activeRebuild then activeRebuild() end
				end,
			}
		end
		if C_TradeSkillUI and type(C_TradeSkillUI.GetOnlyShowMakeableRecipes) == "function"
			and type(C_TradeSkillUI.SetOnlyShowMakeableRecipes) == "function" then
			local makeable = F.OnlyShowMakeableRecipes()
			list[#list + 1] = {
				kind = "checkbox", label = L["Have Materials"], selectable = true,
				checked = function() return F.OnlyShowMakeableRecipes() end,
				action = function()
					F.SetOnlyShowMakeableRecipes(not F.OnlyShowMakeableRecipes())
					if activeRebuild then activeRebuild() end
				end,
			}
			local canIgnoreVendor = not F.IsLinkedView() and makeable
			list[#list + 1] = {
				kind = "checkbox", label = L["Ignore vendor reagents"], indent = true, selectable = canIgnoreVendor, disabled = not canIgnoreVendor,
				checked = function() return ForeverRecipesDB.ignoreVendorReagents == true end,
				action = function()
					if F.IsLinkedView() or not F.OnlyShowMakeableRecipes() then return end
					ForeverRecipesDB.ignoreVendorReagents = not ForeverRecipesDB.ignoreVendorReagents or nil
					activeRebuild()
				end,
				tooltip = function(tooltip)
					tooltip:AddLine(L["Ignore vendor reagents"], 1, 0.82, 0)
					tooltip:AddLine(L["Include recipes missing only vendor reagents."], 1, 1, 1, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Requires Have Materials to be checked."], 0.8, 0.8, 0.8, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Only confirmed unlimited-stock vendors for your faction count."], 0.8, 0.8, 0.8, true)
				end,
			}
		end
		if C_TradeSkillUI and type(C_TradeSkillUI.GetAllFilterableInventorySlotsCount) == "function"
			and C_TradeSkillUI.GetAllFilterableInventorySlotsCount() > 0 then
			list[#list + 1] = { kind = "button", label = L["Slots"], submenu = "slots", selectable = true }
		end
		list[#list + 1] = { kind = "divider" }
		list[#list + 1] = { kind = "title", label = L["Forever Recipes"], icon = "Interface\\AddOns\\ForeverRecipes\\Icon.png" }
		list[#list + 1] = {
			kind = "checkbox", label = L["Learned"], selectable = true,
			checked = function() return ForeverRecipesDB.showLearned ~= false end,
			action = function() ForeverRecipesDB.showLearned = ForeverRecipesDB.showLearned == false; activeRebuild() end,
		}
		list[#list + 1] = {
			kind = "checkbox", label = L["Missing"], selectable = true,
			checked = function() return ForeverRecipesDB.showMissing ~= false end,
			action = function() ForeverRecipesDB.showMissing = ForeverRecipesDB.showMissing == false; activeRebuild() end,
		}
		local line = S.currentLine
		local specializationIDs = F.ProfessionSpecializationIDs(line)
		if specializationIDs then
			local _, known = F.SpecializationExclusions(line)
			list[#list + 1] = {
				kind = "checkbox", label = L["My Specialization Only"],
				selectable = true, focusHelp = true, disabled = not known,
				checked = function() return known ~= nil and ForeverRecipesDB.onlyMySpecialization == true end,
				action = function()
					if S.currentLine ~= line or not F.SpecializationExclusions(line) then return end
					ForeverRecipesDB.onlyMySpecialization = not ForeverRecipesDB.onlyMySpecialization or nil
					if FR.WorldMapPins then FR.WorldMapPins.Invalidate() end
					activeRebuild()
				end,
				tooltip = function(tooltip)
					tooltip:AddLine(L["My Specialization Only"], 1, 0.82, 0)
					tooltip:AddLine(L["Keep general recipes and hide recipes from other specializations."], 1, 1, 1, true)
					if not known then
						tooltip:AddLine(" ")
						tooltip:AddLine(L["Learn a profession specialization to enable this filter."], 0.8, 0.8, 0.8, true)
					end
					tooltip:AddLine(" ")
					for _, id in ipairs(specializationIDs) do
						local unlock = F.SpecializationUnlock(id)
						local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id) or unlock.name
						local indent = unlock.parent and "    " or ""
						local label = ("%s|T%s:12:12|t %s"):format(indent, F.SpecializationIcon(id) or 134400, name)
						if known and known[id] then
							tooltip:AddLine(label .. " (" .. L["Learned"] .. ")", 0.45, 1, 0.45, true)
						else
							tooltip:AddLine(label, 0.8, 0.8, 0.8, true)
						end
					end
					if line == 164 then
						tooltip:AddLine(" ")
						tooltip:AddLine(L["Weaponsmiths can see all master branches until they choose one."], 0.8, 0.8, 0.8, true)
					end
				end,
			}
		end
		if not F.IsLinkedView() then
			list[#list + 1] = {
				kind = "checkbox", label = L["Favorites only"], selectable = true,
				checked = function() return ForeverRecipesDB.onlyFavorites == true end,
				action = function()
					ForeverRecipesDB.onlyFavorites = not (ForeverRecipesDB.onlyFavorites == true) or nil
					activeRebuild()
				end,
				tooltip = function(tooltip)
					tooltip:AddLine(L["Favorites only"], 1, 0.82, 0)
					tooltip:AddLine(L["Show only your favorited recipes."], 1, 1, 1, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Applies to learned and missing recipes and works with any sort."], 0.8, 0.8, 0.8, true)
				end,
			}
		end
		if F.ProfessionHasCraftsmansWrits and F.ProfessionHasCraftsmansWrits(line) then
			list[#list + 1] = {
				kind = "checkbox", label = L["Craftsman's Writs"],
				selectable = true, focusHelp = true, guideMenu = CRAFTSMANS_WRITS,
				checked = function() return ForeverRecipesDB.onlyCraftsmansWrits == true end,
				action = function()
					if S.currentLine ~= line or not F.ProfessionHasCraftsmansWrits(line) then return end
					ForeverRecipesDB.onlyCraftsmansWrits = not ForeverRecipesDB.onlyCraftsmansWrits or nil
					activeRebuild()
				end,
				tooltip = function(tooltip)
					tooltip:AddLine(L["Craftsman's Writs"], 1, 0.82, 0)
					tooltip:AddLine(L["Show only recipes that craft items required for Craftsman's Writs."], 1, 1, 1, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Applies to learned and missing recipes and works with any sort."], 0.8, 0.8, 0.8, true)
				end,
			}
		end
		list[#list + 1] = { kind = "button", label = L["Source"], submenu = "source", selectable = true }
		list[#list + 1] = { kind = "button", label = L["Sort"], submenu = "sort", selectable = true }
		list[#list + 1] = { kind = "button", label = L["Options"], submenu = "options", selectable = true }
		list[#list + 1] = { kind = "button", label = L["Language"], submenu = LANGUAGE, selectable = true }
		list[#list + 1] = {
			kind = "button", label = L["Changelog"], selectable = true,
			action = function()
				if activeHistory then C_Timer.After(0, activeHistory) end
				return true
			end,
		}
		return list
	end

	BuildSubItems = function(key)
		ForeverRecipesDB = ForeverRecipesDB or {}
		local list = {}
		if key == LANGUAGE then
			list[#list + 1] = {
				kind = "checkbox", label = L["Use the game language"], selectable = true,
				guideTarget = LANGUAGE, guideAction = LANGUAGE,
				checked = function() return useGameLanguage end,
				action = function() useGameLanguage = not useGameLanguage end,
			}
			list[#list + 1] = { kind = "divider" }
			for _, language in ipairs(ns.languages) do
				local locale, name = language[1], language[2]
				list[#list + 1] = {
					kind = "radio", label = name, locale = locale, selectable = not useGameLanguage, disabled = useGameLanguage,
					guideAction = LANGUAGE,
					checked = function() return not useGameLanguage and chosenLanguage == locale end,
					action = function() chosenLanguage = locale end,
				}
			end
			local override
			if not useGameLanguage then override = chosenLanguage end
			local canApply = override ~= ns.localeOverride and CanReload()
			list[#list + 1] = {
				kind = "dialogAction", label = L["Reload UI"], selectable = canApply, disabled = not canApply,
				secureReload = true, reloadOverride = override,
				action = function()
					if not CanReload() then return end
					ForeverRecipesDB.language = override
					if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
						DEFAULT_CHAT_FRAME:AddMessage("|cffffd100ForeverRecipes:|r " .. L["Reload UI"] .. " (/reload)")
					end
					return true
				end,
			}
		elseif key == "slots" then
			local count = C_TradeSkillUI and C_TradeSkillUI.GetAllFilterableInventorySlotsCount and C_TradeSkillUI.GetAllFilterableInventorySlotsCount() or 0
			list[#list + 1] = {
				kind = "button", label = CHECK_ALL or L["Check All"], selectable = true,
				action = function()
					F.ClearInventorySlotFilter()
					if activeRebuild then activeRebuild() end
				end,
			}
			list[#list + 1] = {
				kind = "button", label = UNCHECK_ALL or L["Uncheck All"], selectable = true,
				action = function()
					for i = 1, count do F.SetInventorySlotFilter(i, false) end
					if activeRebuild then activeRebuild() end
				end,
			}
			for i = 1, count do
				local slotIdx = i
				local name = C_TradeSkillUI.GetFilterableInventorySlotName and C_TradeSkillUI.GetFilterableInventorySlotName(slotIdx)
				if name then
					list[#list + 1] = {
						kind = "checkbox", label = name, selectable = true,
						checked = function()
							-- IsInventorySlotFiltered returns true when the slot is excluded.
							return not F.IsInventorySlotFiltered(slotIdx)
						end,
						action = function()
							local isChecked = not F.IsInventorySlotFiltered(slotIdx)
							F.SetInventorySlotFilter(slotIdx, not isChecked)
							if activeRebuild then activeRebuild() end
						end,
					}
				end
			end
		elseif key == "source" then
			list[#list + 1] = {
				kind = "checkbox", label = L["Always show learned recipes"], selectable = true,
				checked = function() return ForeverRecipesDB.alwaysShowLearned == true end,
				action = function() ForeverRecipesDB.alwaysShowLearned = not ForeverRecipesDB.alwaysShowLearned; activeRebuild() end,
				tooltip = function(tooltip)
					tooltip:AddLine(L["Always show learned recipes"], 1, 0.82, 0)
					tooltip:AddLine(L["Keep learned recipes visible regardless of source filters."], 1, 1, 1, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Requires Learned to be checked. Crafted-item binding, appearance filters, Level/Skill ranges, search, Blizzard's filters and sort eligibility still apply."], 0.8, 0.8, 0.8, true)
				end,
			}
			list[#list + 1] = { kind = "divider" }
			for _, s in ipairs(F.SOURCE_FILTERS) do
				local sk, sl = s.key, s.label
				local guideKey = sk == "sourceLocked" and sk or nil
				list[#list + 1] = {
					kind = "checkbox", label = sl, selectable = true,
					guideTarget = guideKey, guideSection = guideKey, guideAction = guideKey,
					checked = function() return FR.SourceIsChecked(sk) end,
					action = function()
						FR.ToggleSourceFilter(sk)
						activeRebuild()
					end,
				}
			end
			list[#list + 1] = { kind = "divider" }
			list[#list + 1] = { kind = "title", label = L["Reputation"], guideTarget = REPUTATION }
			for _, o in ipairs({
				{ "all", L["All"], L["Show recipes regardless of reputation requirements."], nil },
				{ "hide", L["No reputation"], L["Hide recipes that require faction reputation to buy, earn, or learn."], L["Recipes with a non-reputation source stay visible. Preserved across filter resets."] },
				{ "met", L["Met standing"], L["Keep recipes with no reputation requirement and recipes whose faction standing you already meet."], L["Hides reputation recipes above your current standing. Preserved across filter resets."] },
				{ "only", L["Reputation only"], L["Show only recipes that require faction reputation to obtain."], L["Preserved across filter resets."] },
			}) do
				local ok, ol, explanation, detail = o[1], o[2], o[3], o[4]
				list[#list + 1] = {
					kind = "radio", label = ol, selectable = true,
					guideSection = REPUTATION, guideAction = REPUTATION,
					checked = function() return FR.ReputationFilter() == ok end,
					action = function() FR.SetReputationFilter(ok); activeRebuild() end,
					tooltip = function(tooltip)
						tooltip:AddLine(ol, 1, 0.82, 0)
						tooltip:AddLine(explanation, 1, 1, 1, true)
						if detail then
							tooltip:AddLine(" ")
							tooltip:AddLine(detail, 0.8, 0.8, 0.8, true)
						end
					end,
				}
			end
			list[#list + 1] = { kind = "title", label = L["Crafted item"], col = 2 }
			for _, b in ipairs({
				{ false, L["All items"], L["Show recipes regardless of their crafted item's binding."] },
				{ "bop", L["BoP (Bind on pickup)"], L["Show recipes that craft bind-on-pickup items."] },
				{ "boe", L["BoE (Bind on equip)"], L["Show recipes that craft bind-on-equip items."] },
				{ "unbound", L["Unbound"], L["Show recipes that craft items with no binding."] },
			}) do
				local bk, bl, explanation = b[1], b[2], b[3]
				list[#list + 1] = {
					kind = "radio", label = bl, selectable = true, col = 2,
					checked = function() return (FR.RecipeFilters.Binding() or false) == bk end,
					action = function() ForeverRecipesDB.bindingFilter = bk or nil; activeRebuild() end,
					tooltip = function(tooltip)
						tooltip:AddLine(bl, 1, 0.82, 0)
						tooltip:AddLine(explanation, 1, 1, 1, true)
						if bk then
							tooltip:AddLine(" ")
							tooltip:AddLine(L["Applies to learned and missing recipes. Items with unknown binding and recipes without an item output are hidden."], 0.8, 0.8, 0.8, true)
						end
						if bk == "boe" or bk == "unbound" then
							tooltip:AddLine(" ")
							tooltip:AddLine(L["Binding alone does not guarantee an item can be sold on the Auction House."], 0.8, 0.8, 0.8, true)
						end
					end,
				}
			end
			list[#list + 1] = { kind = "divider", col = 2 }
			list[#list + 1] = { kind = "title", label = L["Recipe item"], col = 2 }
			for _, rb in ipairs({
				{ false, L["All"], L["Show recipes regardless of their teaching item's binding."] },
				{ "tradeable", L["Tradeable"], L["Show recipes taught by unbound items that can be traded or bought on the Auction House."] },
				{ "bop", L["Non-tradeable"], L["Show recipes taught by Binds when picked up items that cannot be traded."] },
			}) do
				local rbk, rbl, explanation = rb[1], rb[2], rb[3]
				list[#list + 1] = {
					kind = "radio", label = rbl, selectable = true, col = 2,
					checked = function() return (FR.RecipeFilters.RecipeItemBinding() or false) == rbk end,
					action = function() ForeverRecipesDB.recipeBindingFilter = rbk or nil; activeRebuild() end,
					tooltip = function(tooltip)
						tooltip:AddLine(rbl, 1, 0.82, 0)
						tooltip:AddLine(explanation, 1, 1, 1, true)
						if rbk then
							tooltip:AddLine(" ")
							tooltip:AddLine(L["Applies to learned and missing recipes. Recipes without a teaching item (such as trainer recipes) are hidden."], 0.8, 0.8, 0.8, true)
						end
					end,
				}
			end
			list[#list + 1] = { kind = "divider", col = 2 }
			list[#list + 1] = { kind = "title", label = L["Seasonal"], col = 2 }
			for _, o in ipairs({
				{ "active", L["Active seasonal only"], L["Show seasonal and Darkmoon Faire recipes only while their world event is active."], L["Default setting. Inactive event recipes are hidden even if their source type is checked."] },
				{ "all", L["All seasonal"], L["Show all seasonal and Darkmoon Faire recipes regardless of whether their world event is active."], L["Still respects your checked source types above."] },
				{ "hide", L["Hide seasonal"], L["Hide all seasonal and Darkmoon Faire recipes, even while their world event is active."], L["Overrides checked source types above for seasonal recipes."] },
			}) do
				local ok, ol, explanation, detail = o[1], o[2], o[3], o[4]
				list[#list + 1] = {
					kind = "radio", label = ol, selectable = true, col = 2,
					checked = function() return FR.SeasonalFilter() == ok end,
					action = function() FR.SetSeasonalFilter(ok); activeRebuild() end,
					tooltip = function(tooltip)
						tooltip:AddLine(ol, 1, 0.82, 0)
						tooltip:AddLine(explanation, 1, 1, 1, true)
						tooltip:AddLine(" ")
						tooltip:AddLine(detail, 0.8, 0.8, 0.8, true)
					end,
				}
			end
		elseif key == "sort" then
			local linked = F.IsLinkedView()
			local at300 = not linked and F.IsProfessionAt300(FR.lastInfo)
			sortAt300 = at300
			list[#list + 1] = {
				kind = "title",
				label = L["Categories"],
				sortGroup = "categories",
				icon = "Interface\\FriendsFrame\\InformationIcon",
				iconSize = 14,
				iconAlpha = 0.75,
				tooltip = function(tooltip)
					tooltip:AddLine(L["Categories"], 1, 0.82, 0)
					tooltip:AddLine(L["Group recipes by profession category."], 1, 1, 1, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Hover or select Categories to customize its left and right list columns in the second column."], 0.8, 0.8, 0.8, true)
				end,
			}
			for _, choice in ipairs(F.SORT_CHOICES) do
				local ck, cl = choice[1], choice[2]
				if ck == "chance" or ck == "profit" then
					if ck == "profit" then
						local canPer = not linked and not at300 and FR.IsCostSortMode(F.RequestedSortMode())
						list[#list + 1] = {
							kind = "checkbox", label = L["Per skill-up"], selectable = canPer, disabled = not canPer, sortGroup = "skillUp",
							checked = function() F.RequestedSortMode(); return F.CostPerSkillUp() end,
							action = function()
								if linked or F.IsProfessionAt300(FR.lastInfo) or not FR.IsCostSortMode(F.RequestedSortMode()) then return end
								F.SetCostPerSkillUp(not F.CostPerSkillUp())
								activeRebuild()
							end,
							tooltip = function(tooltip)
								tooltip:AddLine(L["Per skill-up"], 1, 0.82, 0)
								tooltip:AddLine(L["Show craft cost or net gold per skill point. The estimate accounts for your skill-up chance."], 1, 1, 1, true)
								tooltip:AddLine(" ")
								tooltip:AddLine(L["Recipes above your skill or level show the amount per craft."], 0.8, 0.8, 0.8, true)
								tooltip:AddLine(L["Available with Craft cost and Net gold sorts."], 0.8, 0.8, 0.8, true)
							end,
						}
					end
					list[#list + 1] = { kind = "divider" }
					local isSkillGroup = ck == "chance"
					local skillHelp = isSkillGroup and at300 and IsGamepad()
					list[#list + 1] = {
						kind = "title",
						label = isSkillGroup and L["Skill-up"] or L["Profit"],
						sortGroup = isSkillGroup and "skillUp" or "profit",
						selectable = skillHelp,
						focusHelp = skillHelp,
						icon = "Interface\\FriendsFrame\\InformationIcon",
						iconSize = 14,
						iconAlpha = 0.75,
						tooltip = function(tooltip)
							if isSkillGroup then
								tooltip:AddLine(L["Skill-up sorts"], 1, 0.82, 0)
								if at300 then
									tooltip:AddLine(L["Your profession is at 300/300. Crafting can no longer grant skill points."], 1, 1, 1, true)
									if F.IsChanceSortMode(F.RequestedSortMode()) then
										tooltip:AddLine(" ")
										tooltip:AddLine(L["You can keep your current sort until you choose another."], 0.8, 0.8, 0.8, true)
									end
								else
									tooltip:AddLine(L["Always use predefined skill-up % on the left and cost calculations on the right."], 1, 1, 1, true)
								end
							else
								tooltip:AddLine(L["Profit sorts"], 1, 0.82, 0)
								tooltip:AddLine(L["Always use predefined profit calculations on the right."], 1, 1, 1, true)
								tooltip:AddLine(" ")
								tooltip:AddLine(L["Hover or select any Profit sort to customize its left-side indicator in the second column."], 0.8, 0.8, 0.8, true)
							end
						end,
					}
				end
				local isSkillSort = F.IsChanceSortMode(ck)
				local dis = isSkillSort and (linked or at300)
				list[#list + 1] = {
					kind = "radio", label = cl, selectable = not dis, disabled = dis,
					sortGroup = F.SortDisplayGroup(ck),
					checked = function() return F.RequestedSortMode() == ck end,
					action = function()
						if isSkillSort and (linked or F.IsProfessionAt300(FR.lastInfo)) then return end
						F.SetSortMode(ck)
						sortPreviewGroup = F.SortDisplayGroup(ck)
						activeRebuild()
					end,
				}
				if ck == "categories" then
					local canCatGroup = F.RequestedSortMode() == "categories"
					list[#list + 1] = {
						kind = "checkbox", label = L["Learned categories first"], indent = true, selectable = canCatGroup, disabled = not canCatGroup, sortGroup = "categories",
						checked = function() return F.LearnedCategoriesFirst() end,
						action = function()
							if F.RequestedSortMode() ~= "categories" then return end
							F.SetLearnedCategoriesFirst(not F.LearnedCategoriesFirst())
							activeRebuild()
						end,
					}
				end
			end
			list[#list + 1] = { kind = "divider" }
			list[#list + 1] = {
				kind = "title",
				label = L["Appearance"],
				sortGroup = "appearance",
				icon = "Interface\\FriendsFrame\\InformationIcon",
				iconSize = 14,
				iconAlpha = 0.75,
				tooltip = function(tooltip)
					tooltip:AddLine(L["Appearance"], 1, 0.82, 0)
					tooltip:AddLine(L["Filter recipes by transmog appearance collection status."], 1, 1, 1, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Hover or select any Appearance filter to customize its left and right list columns in the second column."], 0.8, 0.8, 0.8, true)
				end,
			}
			local appAvail = not not F.AppearanceAPIsAvailable()
			for _, opt in ipairs(F.APPEARANCE_FILTERS) do
				local mode, al = opt[3], opt[2]
				list[#list + 1] = {
					kind = "radio", label = al, selectable = appAvail, disabled = not appAvail, sortGroup = "appearance",
					checked = function() return F.RequestedSortMode() == mode end,
					action = function()
						if not appAvail or F.RequestedSortMode() == mode then return end
						F.SetSortMode(mode)
						sortPreviewGroup = "appearance"
						activeRebuild()
					end,
				}
			end
			local activeGroup = sortPreviewGroup or F.SortDisplayGroup(F.RequestedSortMode())
			local showLeft = activeGroup ~= "skillUp"
			local showRight = activeGroup == "categories" or activeGroup == "appearance"
			if showLeft or showRight then
				local groupName = activeGroup == "appearance" and L["Appearance"] or activeGroup == "profit" and L["Profit"] or L["Categories"]
				if showLeft then
					list[#list + 1] = { kind = "title", label = groupName .. L[" (Left)"], col = 2 }
					for _, o in ipairs({
						{ "percent", L["Skill-up % (est.)"], L["Show estimated skill-up chance percentage, or red required skill/level when too high."], true },
						{ "level", L["Skill / Level req."], L["Show required profession skill (or character level for Poisons), colored by difficulty and red when above your current level."], true },
						{ "native", L["Native arrows"], L["Show Blizzard's colored skill-up arrows and multi-point counts."], true },
						{ "icons", L["Icons"], L["Show specialization, Craftsman's Writ, and vendor payment icons beside matching recipes."], false },
						{ "off", L["Off"], L["Hide the left-side skill-up indicator."], false },
					}) do
						local ok, ol, desc, hidesAt300 = o[1], o[2], o[3], o[4]
						local dis = hidesAt300 and at300
						list[#list + 1] = {
							kind = "radio", label = ol, selectable = true, disabled = dis, col = 2,
							focusHelp = hidesAt300,
							checked = function() return F.ListSkillIndicator(activeGroup, at300) == ok end,
							action = function()
								local isAt300 = not linked and F.IsProfessionAt300(FR.lastInfo)
								if hidesAt300 and isAt300 then return end
								F.SetListSkillIndicator(ok, activeGroup, isAt300)
							end,
							tooltip = function(tooltip)
								tooltip:AddLine(ol, 1, 0.82, 0)
								tooltip:AddLine(desc, 1, 1, 1, true)
								tooltip:AddLine(" ")
								tooltip:AddLine(L["Saved separately for "] .. groupName .. L[" views."], 0.8, 0.8, 0.8, true)
								if hidesAt300 then
									tooltip:AddLine(L["Automatically hidden at 300/300."], 0.8, 0.8, 0.8, true)
								end
							end,
						}
					end
				end
				if showRight then
					if showLeft then list[#list + 1] = { kind = "divider", col = 2 } end
					list[#list + 1] = { kind = "title", label = groupName .. L[" (Right)"], col = 2 }
					for _, o in ipairs({
						{ "cost", L["Craft cost"], L["Show estimated reagent crafting cost."] },
						{ "ahPrice", L["AH price"], L["Show estimated Auction House price of the item."] },
						{ "profit", L["AH profit"], L["Show estimated Auction House profit (output value minus craft cost)."] },
						{ "profitPercent", L["AH profit %"], L["Show estimated Auction House profit as a percentage of craft cost."] },
						{ "bestProfit", L["Best profit"], L["Show the highest estimated profit across AH, disenchanting, and vendor sell value."] },
						{ "off", L["Off"], L["Hide the right-side value column."] },
					}) do
						local ok, ol, desc = o[1], o[2], o[3]
						list[#list + 1] = {
							kind = "radio", label = ol, selectable = true, col = 2,
							checked = function() return F.ListValueMode(activeGroup) == ok end,
							action = function() F.SetListValueMode(ok, activeGroup) end,
							tooltip = function(tooltip)
								tooltip:AddLine(ol, 1, 0.82, 0)
								tooltip:AddLine(desc, 1, 1, 1, true)
								tooltip:AddLine(" ")
								tooltip:AddLine(L["Saved separately for "] .. groupName .. L[" views."], 0.8, 0.8, 0.8, true)
							end,
						}
					end
				end
			end
		elseif key == "options" then
			list[#list + 1] = { kind = "title", label = L["Craft panel"] }
			for _, o in ipairs({
				{ "showPanelDifficulty", L["Difficulty"], L["At 300/300, the Required row stays visible for specialization recipes."] },
				{ "showPanelCraftCost", L["Craft cost (est.)"] },
				{ "showPanelSkillChance", L["Skill-up chance (est.)"], L["Automatically hidden at 300/300."] },
				{ "showPanelDEValue", L["DE value (est.)"] }, { "showPanelProfit", L["Best profit (est.)"] },
				{ "showPanelDifficultyBar", L["Difficulty bar"], L["Automatically hidden at 300/300."] },
				{ "showPanelSource", L["Source"] }, { "showPanelEnchantTarget", L["Enchanting target"] },
			}) do
				local ok, ol, hint = o[1], o[2], o[3]
				list[#list + 1] = {
					kind = "checkbox", label = ol, selectable = true,
					focusHelp = hint ~= nil,
					tooltip = hint and function(tooltip)
						tooltip:AddLine(ol, 1, 0.82, 0)
						tooltip:AddLine(hint, 0.8, 0.8, 0.8, true)
					end,
					checked = function() return F.PanelOptionEnabled(ok) end,
					action = function()
						ForeverRecipesDB[ok] = not F.PanelOptionEnabled(ok)
						if S.currentSpell and activePage and activePage:IsVisible() then
							if S.panel and S.panel:IsShown() then F.RenderPanel(activePage, S.currentSpell) end
							F.UpdateSlider(activePage, S.currentSpell)
						end
					end,
				}
			end
			list[#list + 1] = { kind = "divider" }
			list[#list + 1] = { kind = "title", label = L["Item tooltips"] }
			for _, o in ipairs({
				{ "showTooltipCraftCost", L["Craft cost"] }, { "showTooltipDEValue", L["DE value"] },
				{ "showTooltipDEPossibilities", L["Disenchant possibilities"] },
				{ "showTooltipGathering", L["Gathering nodes"] },
			}) do
				local ok, ol = o[1], o[2]
				list[#list + 1] = {
					kind = "checkbox", label = ol, selectable = true,
					checked = function() return ForeverRecipesDB[ok] ~= false end,
					action = function() ForeverRecipesDB[ok] = ForeverRecipesDB[ok] == false end,
				}
			end
			list[#list + 1] = { kind = "divider" }
			list[#list + 1] = { kind = "title", label = L["QoL"], guideTarget = QOL }
			list[#list + 1] = {
				kind = "checkbox", label = L["Expand profession window"], selectable = true,
				guideSection = QOL,
				checked = function() return FR.WindowExpand and FR.WindowExpand.IsEnabled() end,
				action = function()
					if FR.WindowExpand then FR.WindowExpand.Toggle() end
				end,
				tooltip = function(tooltip)
					tooltip:AddLine(L["Expand profession window"], 1, 0.82, 0)
					tooltip:AddLine(L["Widen both the recipe list and detail panel across all professions and the Professions overview."], 1, 1, 1, true)
				end,
			}
			list[#list + 1] = {
				kind = "checkbox", label = L["Gathering helper"], selectable = true,
				guideTarget = GATHERING_HELPER, guideSection = GATHERING_HELPER, guideAction = GATHERING_HELPER,
				checked = function() return FR.GatheringPanel and FR.GatheringPanel.IsEnabled() or false end,
				action = function()
					ForeverRecipesDB.showGatheringHelper = not (ForeverRecipesDB.showGatheringHelper ~= false)
					if activePage and FR.GatheringPanel and not FR.GatheringPanel.IsEnabled() then
						FR.GatheringPanel.Hide(activePage)
					end
					if activeRebuild then activeRebuild() end
				end,
				tooltip = function(tooltip)
					tooltip:SetText(L["Gathering helper"], 1, 0.82, 0)
					tooltip:AddLine(L["Show the Gathering category with material requirements, locations, and skill-up details."], 1, 1, 1, true)
					tooltip:AddLine(" ")
					for _, prof in ipairs({
						{ 182, 2366, "Herbalism", "Interface\\Icons\\Trade_Herbalism" },
						{ 186, 2575, "Mining", "Interface\\Icons\\Trade_Mining" },
						{ 393, 8613, "Skinning", "Interface\\Icons\\INV_Misc_Pelt_Wolf_01" },
						{ 356, 7620, "Fishing", "Interface\\Icons\\Trade_Fishing" },
					}) do
						local name = (C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillDisplayName and C_TradeSkillUI.GetTradeSkillDisplayName(prof[1])) or L[prof[3]]
						local icon = (C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillTexture and C_TradeSkillUI.GetTradeSkillTexture(prof[1]))
							or (C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(prof[2]))
							or prof[4]
						tooltip:AddLine(("|T%s:16:16|t %s"):format(icon, name), 1, 1, 1)
					end
				end,
			}
			list[#list + 1] = {
				kind = "checkbox", label = L["Search tips"], selectable = true,
				checked = function() return ForeverRecipesDB.showSearchTips ~= false end,
				action = function()
					ForeverRecipesDB.showSearchTips = not (ForeverRecipesDB.showSearchTips ~= false)
					if ForeverRecipesDB.showSearchTips == false and F.HideSearchTipsTooltip then
						F.HideSearchTipsTooltip()
					end
				end,
				tooltip = function(tooltip)
					tooltip:AddLine(L["Search tips"], 1, 0.82, 0)
					tooltip:AddLine(L["Show a compact tooltip above the recipe search box with search examples when focused."], 1, 1, 1, true)
				end,
			}
			local function RefreshPricingOptions()
				if ns.Crafting and ns.Crafting.InvalidateMetrics then ns.Crafting.InvalidateMetrics() end
				S.sortMetrics = {}
				if F.ActiveSortMode and F.ActiveSortMode() ~= "categories" and activeRebuild then
					activeRebuild()
				else
					F.RefreshEstimateRows()
				end
				if S.currentSpell and activePage and activePage:IsVisible() then
					if S.panel and S.panel:IsShown() then F.RenderPanel(activePage, S.currentSpell) end
					F.UpdateSlider(activePage, S.currentSpell)
				end
			end
			local useSubcraft = ForeverRecipesDB.useSubcraftCost == true
			list[#list + 1] = { kind = "title", label = L["Craft cost"], col = 2 }
			list[#list + 1] = {
				kind = "checkbox", label = L["Craft reagents if cheaper"], selectable = true, col = 2,
				checked = function() return ForeverRecipesDB.useSubcraftCost == true end,
				action = function()
					ForeverRecipesDB.useSubcraftCost = not (ForeverRecipesDB.useSubcraftCost == true) or nil
					RefreshPricingOptions()
				end,
				tooltip = function(tooltip)
					tooltip:AddLine(L["Craft reagents if cheaper"], 1, 0.82, 0)
					tooltip:AddLine(L["Calculate reagent costs by crafting them from base materials when cheaper than buying from vendors or the Auction House."], 1, 1, 1, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Includes multi-step chains and divides by output quantity (such as Bronze Bar x2)."], 0.8, 0.8, 0.8, true)
				end,
			}
			list[#list + 1] = {
				kind = "checkbox", label = L["Only my professions"], indent = true, selectable = useSubcraft, disabled = not useSubcraft, col = 2,
				checked = function() return ForeverRecipesDB.subcraftOwnProfessionsOnly == true end,
				action = function()
					if ForeverRecipesDB.useSubcraftCost ~= true then return end
					ForeverRecipesDB.subcraftOwnProfessionsOnly = not (ForeverRecipesDB.subcraftOwnProfessionsOnly == true) or nil
					RefreshPricingOptions()
				end,
				tooltip = function(tooltip)
					tooltip:AddLine(L["Only my professions"], 1, 0.82, 0)
					tooltip:AddLine(L["Only use crafted reagent costs for professions this character has learned."], 1, 1, 1, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Requires Craft reagents if cheaper to be checked."], 0.8, 0.8, 0.8, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Reagents from other professions fall back to vendor or Auction House prices."], 0.8, 0.8, 0.8, true)
				end,
			}
			list[#list + 1] = {
				kind = "checkbox", label = L["Include cooldown recipes"], indent = true, selectable = useSubcraft, disabled = not useSubcraft, col = 2,
				checked = function() return ForeverRecipesDB.subcraftIncludeCooldowns == true end,
				action = function()
					if ForeverRecipesDB.useSubcraftCost ~= true then return end
					ForeverRecipesDB.subcraftIncludeCooldowns = not (ForeverRecipesDB.subcraftIncludeCooldowns == true) or nil
					RefreshPricingOptions()
				end,
				tooltip = function(tooltip)
					tooltip:AddLine(L["Include cooldown recipes"], 1, 0.82, 0)
					tooltip:AddLine(L["Allow crafted reagent alternatives that have an internal crafting cooldown (such as Transmutes and Mooncloth)."], 1, 1, 1, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Requires Craft reagents if cheaper to be checked."], 0.8, 0.8, 0.8, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["When unchecked, cooldown-gated reagents use vendor or Auction House prices."], 0.8, 0.8, 0.8, true)
				end,
			}
			list[#list + 1] = { kind = "divider", col = 2 }
			list[#list + 1] = { kind = "title", label = L["Auction House"], col = 2 }
			list[#list + 1] = {
				kind = "checkbox", label = L["Deduct 5% AH cut"], selectable = true, col = 2,
				checked = function() return ForeverRecipesDB.deductAuctionCut == true end,
				action = function()
					ForeverRecipesDB.deductAuctionCut = not (ForeverRecipesDB.deductAuctionCut == true) or nil
					RefreshPricingOptions()
				end,
				tooltip = function(tooltip)
					tooltip:AddLine(L["Deduct 5% AH cut"], 1, 0.82, 0)
					tooltip:AddLine(L["Subtract the 5% faction Auction House cut from AH and disenchant return estimates."], 1, 1, 1, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Applies to AH and DE returns in profit and Net gold estimates."], 0.8, 0.8, 0.8, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Listing deposits are refunded on sale and are not deducted."], 0.8, 0.8, 0.8, true)
				end,
			}
			local installedProviders = ns.Crafting and ns.Crafting.InstalledPriceProviders and ns.Crafting.InstalledPriceProviders() or {}
			local pricePref = ns.Crafting and ns.Crafting.GetPriceSourcePreference and ns.Crafting.GetPriceSourcePreference() or "auto"
			local activeProvider = ns.Crafting and ns.Crafting.ActivePriceProvider and ns.Crafting.ActivePriceProvider() or "scan"
			if #installedProviders >= 2 or pricePref ~= "auto" then
				local prefLabel = ns.Crafting.PriceProviderLabel(pricePref)
				list[#list + 1] = {
					kind = "button", label = ns.Format("Price source: %s", prefLabel),
					selectable = true, allowRightClick = true, col = 2,
					action = function(button)
						if not (ns.Crafting and ns.Crafting.CyclePriceSource) then return end
						ns.Crafting.CyclePriceSource(button == "RightButton" and -1 or 1)
						RefreshPricingOptions()
					end,
					tooltip = function(tooltip)
						tooltip:AddLine(L["Price source"], 1, 0.82, 0)
						tooltip:AddLine(L["Choose which installed auction addon supplies prices for craft costs, profits, and disenchant estimates."], 1, 1, 1, true)
						tooltip:AddLine(" ")
						tooltip:AddLine(L["Only the selected addon is queried; missing item prices are not filled from another addon."], 0.8, 0.8, 0.8, true)
						tooltip:AddLine(" ")
						if IsGamepad() then
							tooltip:AddLine(L["Press Select to cycle installed providers."], 0.8, 0.8, 0.8, true)
						else
							tooltip:AddLine(L["|cffffd100Left-Click|r or |cffffd100Right-Click|r to cycle installed providers."], 0.8, 0.8, 0.8, true)
						end
					end,
				}
			end
			if activeProvider == "scan" and ns.AuctionScan then
				list[#list + 1] = {
					kind = "checkbox", label = L["Hide AH scan button"], selectable = true, col = 2,
					checked = function() return ns.AuctionScan.IsButtonHidden() end,
					action = function()
						ns.AuctionScan.SetButtonHidden(not ns.AuctionScan.IsButtonHidden())
					end,
					tooltip = function(tooltip)
						tooltip:AddLine(L["Hide AH scan button"], 1, 0.82, 0)
						tooltip:AddLine(L["Hide the built-in Scan prices button at the Auction House to avoid overlapping tabs from other addons."], 1, 1, 1, true)
						tooltip:AddLine(" ")
						tooltip:AddLine(L["Uncheck this option anytime to show the button again."], 0.8, 0.8, 0.8, true)
					end,
				}
			end
			local mapPinsEnabled = not (FR.WorldMapPins and not FR.WorldMapPins.IsEnabled())
			local minimapPinsEnabled = not (FR.MinimapPins and not FR.MinimapPins.IsEnabled())
			local vendorHoverEnabled = not (FR.WorldMapPins and not FR.WorldMapPins.IsVendorHoverEnabled())
			local learnableSelectable = mapPinsEnabled or minimapPinsEnabled or vendorHoverEnabled
			local mapScalePct = math.floor((FR.WorldMapPins and FR.WorldMapPins.GetScale and FR.WorldMapPins.GetScale() or 1) * 100 + 0.5)
			local minimapScalePct = math.floor((FR.MinimapPins and FR.MinimapPins.GetScale and FR.MinimapPins.GetScale() or 1) * 100 + 0.5)
			local pinProfessions = FR.WorldMapPins and FR.WorldMapPins.GetLearnedPinProfessions and FR.WorldMapPins.GetLearnedPinProfessions()
			local hasPinProfessions = pinProfessions and #pinProfessions > 0
			list[#list + 1] = { kind = "divider", col = 2 }
			list[#list + 1] = { kind = "title", label = L["Maps & vendors"], col = 2, guideTarget = MAPS_AND_VENDORS }
			local firstMapSetting = #list + 1
			list[#list + 1] = {
				kind = "checkbox", label = L["Vendor hover recipes"], selectable = true, col = 2,
				checked = function() return FR.WorldMapPins and FR.WorldMapPins.IsVendorHoverEnabled() or false end,
				action = function()
					if FR.WorldMapPins then
						FR.WorldMapPins.SetVendorHoverEnabled(not FR.WorldMapPins.IsVendorHoverEnabled())
					end
				end,
				tooltip = function(tooltip)
					tooltip:AddLine(L["Vendor hover recipes"], 1, 0.82, 0)
					tooltip:AddLine(L["Append unlearned recipes for your learned professions to the unit tooltip when hovering a recipe vendor."], 1, 1, 1, true)
				end,
			}
			list[#list + 1] = {
				kind = "checkbox", label = L["Azeroth map"], selectable = true, col = 2,
				guideAction = MAPS_AND_VENDORS,
				checked = function() return FR.WorldMapPins and FR.WorldMapPins.IsAzerothPinsEnabled() or false end,
				action = function()
					if FR.WorldMapPins then
						FR.WorldMapPins.SetAzerothPinsEnabled(not FR.WorldMapPins.IsAzerothPinsEnabled())
					end
				end,
				tooltip = function(tooltip)
					tooltip:AddLine(L["Azeroth map"], 1, 0.82, 0)
					tooltip:AddLine(L["Show vendor recipe pins on the zoomed-out Azeroth map."], 1, 1, 1, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Hover a pin to see its recipes; |cffffd100Click|r to set a waypoint or zoom to a zone cluster."], 0.8, 0.8, 0.8, true)
				end,
			}
			list[#list + 1] = {
				kind = "checkbox", label = L["Continent maps"], selectable = true, col = 2,
				guideAction = MAPS_AND_VENDORS,
				checked = function() return FR.WorldMapPins and FR.WorldMapPins.IsContinentPinsEnabled() or false end,
				action = function()
					if FR.WorldMapPins then
						FR.WorldMapPins.SetContinentPinsEnabled(not FR.WorldMapPins.IsContinentPinsEnabled())
					end
				end,
				tooltip = function(tooltip)
					tooltip:AddLine(L["Continent maps"], 1, 0.82, 0)
					tooltip:AddLine(L["Show vendor recipe pins on Continent maps (Kalimdor and Eastern Kingdoms)."], 1, 1, 1, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Hover a pin to see its recipes; |cffffd100Click|r to set a waypoint or zoom to a zone cluster."], 0.8, 0.8, 0.8, true)
				end,
			}
			list[#list + 1] = {
				kind = "checkbox", label = L["Zone maps"], selectable = true, col = 2,
				guideAction = MAPS_AND_VENDORS,
				checked = function() return FR.WorldMapPins and FR.WorldMapPins.IsZonePinsEnabled() or false end,
				action = function()
					if FR.WorldMapPins then
						FR.WorldMapPins.SetZonePinsEnabled(not FR.WorldMapPins.IsZonePinsEnabled())
					end
				end,
				tooltip = function(tooltip)
					tooltip:AddLine(L["Zone maps"], 1, 0.82, 0)
					tooltip:AddLine(L["Show vendor recipe pins on individual Zone and city maps."], 1, 1, 1, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Hover a pin to see its recipes; |cffffd100Click|r to set a waypoint or zoom to a zone cluster."], 0.8, 0.8, 0.8, true)
				end,
			}
			list[#list + 1] = {
				kind = "button", label = ns.Format("World Map pin size: %d%%", mapScalePct), leftPad = 24,
				selectable = mapPinsEnabled, disabled = not mapPinsEnabled, allowRightClick = true, col = 2,
				action = function(button)
					if not (FR.WorldMapPins and FR.WorldMapPins.IsEnabled() and FR.WorldMapPins.CycleScale) then return end
					FR.WorldMapPins.CycleScale(button == "RightButton" and -1 or 1)
				end,
				tooltip = function(tooltip)
					tooltip:AddLine(L["World Map pin size"], 1, 0.82, 0)
					tooltip:AddLine(L["Adjust the size of vendor recipe pins on the World Map."], 1, 1, 1, true)
					tooltip:AddLine(" ")
					if IsGamepad() then
						tooltip:AddLine(L["Press Select to cycle sizes (75% to 175%)."], 0.8, 0.8, 0.8, true)
					else
						tooltip:AddLine(L["|cffffd100Left-Click|r to increase, |cffffd100Right-Click|r to decrease (75% to 175%)."], 0.8, 0.8, 0.8, true)
					end
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Requires Azeroth map, Continent maps, or Zone maps to be checked."], 0.8, 0.8, 0.8, true)
				end,
			}
			list[#list + 1] = {
				kind = "checkbox", label = L["Minimap pins"], selectable = true, col = 2,
				checked = function() return FR.MinimapPins and FR.MinimapPins.IsEnabled() or false end,
				action = function()
					if FR.MinimapPins then
						FR.MinimapPins.SetEnabled(not FR.MinimapPins.IsEnabled())
					end
				end,
				tooltip = function(tooltip)
					tooltip:AddLine(L["Minimap pins"], 1, 0.82, 0)
					tooltip:AddLine(L["Show nearby vendors selling unlearned recipes for your learned professions on the Minimap."], 1, 1, 1, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Hover a pin to see its recipes."], 0.8, 0.8, 0.8, true)
				end,
			}
			list[#list + 1] = {
				kind = "button", label = ns.Format("Minimap pin size: %d%%", minimapScalePct), leftPad = 24,
				selectable = minimapPinsEnabled, disabled = not minimapPinsEnabled, allowRightClick = true, col = 2,
				action = function(button)
					if not (FR.MinimapPins and FR.MinimapPins.IsEnabled() and FR.MinimapPins.CycleScale) then return end
					FR.MinimapPins.CycleScale(button == "RightButton" and -1 or 1)
				end,
				tooltip = function(tooltip)
					tooltip:AddLine(L["Minimap pin size"], 1, 0.82, 0)
					tooltip:AddLine(L["Adjust the size of vendor recipe pins on the Minimap."], 1, 1, 1, true)
					tooltip:AddLine(" ")
					if IsGamepad() then
						tooltip:AddLine(L["Press Select to cycle sizes (75% to 175%)."], 0.8, 0.8, 0.8, true)
					else
						tooltip:AddLine(L["|cffffd100Left-Click|r to increase, |cffffd100Right-Click|r to decrease (75% to 175%)."], 0.8, 0.8, 0.8, true)
					end
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Requires Minimap pins to be checked."], 0.8, 0.8, 0.8, true)
				end,
			}
			list[#list + 1] = {
				kind = "checkbox", label = L["Learnable now only"], selectable = learnableSelectable, disabled = not learnableSelectable, col = 2,
				checked = function() return FR.WorldMapPins and FR.WorldMapPins.IsLearnableOnly() or false end,
				action = function()
					if not (FR.WorldMapPins and (FR.WorldMapPins.IsEnabled() or (FR.MinimapPins and FR.MinimapPins.IsEnabled()) or FR.WorldMapPins.IsVendorHoverEnabled())) then return end
					FR.WorldMapPins.SetLearnableOnly(not FR.WorldMapPins.IsLearnableOnly())
				end,
				tooltip = function(tooltip)
					tooltip:AddLine(L["Learnable now only"], 1, 0.82, 0)
					tooltip:AddLine(L["Only show recipes you currently meet the skill, level, and specialization requirements to learn on map pins and vendor hover tooltips."], 1, 1, 1, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Requires World Map pins, Minimap pins, or Vendor hover recipes to be checked."], 0.8, 0.8, 0.8, true)
				end,
			}
			local pinProfSelectable = mapPinsEnabled or minimapPinsEnabled
			list[#list + 1] = {
				kind = "checkbox", label = L["BoP recipes only"], selectable = pinProfSelectable, disabled = not pinProfSelectable, col = 2,
				guideAction = MAPS_AND_VENDORS,
				checked = function() return FR.WorldMapPins and FR.WorldMapPins.IsBopOnly() or false end,
				action = function()
					if not (FR.WorldMapPins and (FR.WorldMapPins.IsEnabled() or (FR.MinimapPins and FR.MinimapPins.IsEnabled()))) then return end
					FR.WorldMapPins.SetBopOnly(not FR.WorldMapPins.IsBopOnly())
				end,
				tooltip = function(tooltip)
					tooltip:AddLine(L["BoP recipes only"], 1, 0.82, 0)
					tooltip:AddLine(L["Only show bind-on-pickup recipe items on World Map and Minimap pins."], 1, 1, 1, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Hides tradeable vendor recipes. Does not affect Vendor hover recipes."], 0.8, 0.8, 0.8, true)
					tooltip:AddLine(" ")
					tooltip:AddLine(L["Requires World Map pins or Minimap pins to be checked."], 0.8, 0.8, 0.8, true)
				end,
			}
			if hasPinProfessions then
				list[#list + 1] = { kind = "title", label = L["Map pin professions"], col = 2 }
				for _, prof in ipairs(pinProfessions) do
					local line, profName = prof.line, prof.name
					list[#list + 1] = {
						kind = "checkbox", label = profName, leadIcon = prof.icon,
						selectable = pinProfSelectable, disabled = not pinProfSelectable, col = 2,
						guideAction = MAPS_AND_VENDORS,
						checked = function() return FR.WorldMapPins and FR.WorldMapPins.IsProfessionEnabled(line) or false end,
						action = function()
							if not (FR.WorldMapPins and (FR.WorldMapPins.IsEnabled() or (FR.MinimapPins and FR.MinimapPins.IsEnabled()))) then return end
							FR.WorldMapPins.SetProfessionEnabled(line, not FR.WorldMapPins.IsProfessionEnabled(line))
						end,
						tooltip = function(tooltip)
							tooltip:AddLine(profName, 1, 0.82, 0)
							tooltip:AddLine(L["Show World Map and Minimap vendor pins for this profession on this character."], 1, 1, 1, true)
							tooltip:AddLine(" ")
							tooltip:AddLine(L["Saved separately for each character. Does not affect Vendor hover recipes."], 0.8, 0.8, 0.8, true)
							tooltip:AddLine(" ")
							tooltip:AddLine(L["Requires World Map pins or Minimap pins to be checked."], 0.8, 0.8, 0.8, true)
						end,
					}
				end
			end
			for i = firstMapSetting, #list do
				list[i].guideSection = MAPS_AND_VENDORS
			end
		end
		return list
	end

	OpenSubmenu = function(key, anchorRow, keepMainActive)
		if not subPanel then subPanel = CreateMenuPanel(true) end
		openSubKey = key
		sortPreviewGroup = (key == "sort") and F.SortDisplayGroup(F.RequestedSortMode()) or nil
		subItems = BuildSubItems(key)
		subIdx = IsGamepad() and FirstSelectable(subItems, 1) or nil
		if IsGamepad() and key == "sort" and subIdx and subItems[subIdx] and subItems[subIdx].sortGroup then
			sortPreviewGroup = subItems[subIdx].sortGroup
			subItems = BuildSubItems(key)
		end
		RenderPanel(subPanel, subItems, subIdx)
		subPanel:ClearAllPoints()
		subPanel:SetPoint("TOPLEFT", anchorRow or mainPanel, "TOPRIGHT", 6, 8)
		subPanel:Show()
		activePanel = keepMainActive and mainPanel or subPanel
		Guide.Reach("menu", key)
		UpdateFocusVisuals()
		UpdateFooter()
	end

	CloseSubmenu = function()
		openSubKey = nil
		if subPanel then subPanel:Hide() end
		activePanel = mainPanel
		UpdateFocusVisuals()
		UpdateFooter()
	end

	function M:RefreshSortAvailability()
		if openSubKey ~= "sort" or not (subPanel and subPanel:IsShown()) then return end
		if IsGamepad() and InCombatLockdown and InCombatLockdown() then return end
		if (not F.IsLinkedView() and F.IsProfessionAt300(FR.lastInfo)) == sortAt300 then return end
		HideRowTooltip()
		focusedHelpRow = nil
		if ItemCol(subItems[subIdx]) == 2 then subIdx = nil end
		subItems = BuildSubItems("sort")
		if IsGamepad() then subIdx = FirstSelectable(subItems, subIdx) end
		RenderPanel(subPanel, subItems, subIdx)
		UpdateFocusVisuals()
	end

	function M:Hide()
		local wasShown = self:IsShown()
		openSubKey = nil
		HideRowTooltip()
		focusedHelpRow = nil
		if subPanel then subPanel:Hide() end
		if dismissFrame then dismissFrame:Hide() end
		if mainPanel then
			if not (InCombatLockdown and InCombatLockdown()) then
				mainPanel:EnableGamePadButton(false)
			end
			mainPanel:Hide()
		end
		if footer then footer:Hide() end
		if navArrow then navArrow:Hide() end
		activePanel = nil
		Guide.SetMenuTargets()
		if wasShown and IsGamepad() and not (InCombatLockdown and InCombatLockdown())
			and _G.SmartNavigation and type(_G.SmartNavigation.ShowCursor) == "function"
			and (not F.IsProfessionsSmartNavActive or F.IsProfessionsSmartNavActive()) then
			pcall(_G.SmartNavigation.ShowCursor, _G.SmartNavigation, false)
		end
	end

	function M:IsShown()
		return mainPanel and mainPanel:IsShown() or false
	end

	local function VisitFocusedSetting()
		local item = activePanel == subPanel and subItems[subIdx] or activePanel == mainPanel and mainItems[mainIdx]
		if item and item.guideSection then Guide.Reach("section", item.guideSection) end
		if item and item.guideMenu then Guide.Reach("menu", item.guideMenu) end
	end

	function M:Toggle(owner, page, rebuildFn, historyFn)
		if self:IsShown() and ownerBtn == owner then self:Hide(); return end
		local gp = IsGamepad()
		local inCombat = InCombatLockdown and InCombatLockdown()
		if gp and inCombat then return end
		ownerBtn, activePage, activeRebuild, activeHistory = owner, page, rebuildFn, historyFn
		if not dismissFrame then
			dismissFrame = CreateFrame("Button", nil, UIParent)
			dismissFrame:SetAllPoints(UIParent)
			dismissFrame:SetFrameStrata("FULLSCREEN_DIALOG")
			dismissFrame:SetFrameLevel(190)
			dismissFrame:EnableMouse(true)
			dismissFrame:RegisterForClicks("LeftButtonDown", "RightButtonDown", "MiddleButtonDown")
			if not inCombat and type(SmartNavigation_MarkFrameIgnored) == "function" then
				pcall(SmartNavigation_MarkFrameIgnored, dismissFrame)
			end
			dismissFrame:SetScript("OnMouseDown", function() M:Hide() end)
			dismissFrame:Hide()
		end
		if not mainPanel then
			mainPanel = CreateMenuPanel(false)
			mainPanel:SetScript("OnGamePadButtonDown", function(_, button)
				if not M:IsShown() then return end
				if button == "PADDDOWN" then
					if activePanel == subPanel then
						subIdx = NextSelectableInCol(subItems, subIdx or 1, 1)
						local focused = subItems[subIdx]
						if focused and focused.sortGroup then SyncSortPreview(focused.sortGroup) end
						VisitFocusedSetting()
					else
						mainIdx = NextSelectable(mainItems, mainIdx or 1, 1)
					end
					UpdateFocusVisuals()
				elseif button == "PADDUP" then
					if activePanel == subPanel then
						subIdx = NextSelectableInCol(subItems, subIdx or 1, -1)
						local focused = subItems[subIdx]
						if focused and focused.sortGroup then SyncSortPreview(focused.sortGroup) end
						VisitFocusedSetting()
					else
						mainIdx = NextSelectable(mainItems, mainIdx or 1, -1)
					end
					UpdateFocusVisuals()
				elseif button == "PADDRIGHT" then
					if activePanel == mainPanel and mainIdx and mainItems[mainIdx] and mainItems[mainIdx].submenu then
						OpenSubmenu(mainItems[mainIdx].submenu, mainPanel.rows[mainIdx])
					elseif activePanel == subPanel and subIdx and ItemCol(subItems[subIdx]) == 1 and HasSelectableInCol(subItems, 2) then
						subIdx = SwitchColumn(subItems, subIdx, 2)
						VisitFocusedSetting()
						UpdateFocusVisuals()
					end
				elseif button == "PADDLEFT" then
					if activePanel == subPanel then
						if subIdx and ItemCol(subItems[subIdx]) == 2 and HasSelectableInCol(subItems, 1) then
							subIdx = SwitchColumn(subItems, subIdx, 1)
							UpdateFocusVisuals()
						else
							CloseSubmenu()
						end
					end
				elseif button == "PAD1" then
					if activePanel == subPanel and subIdx then ActivateItem(subPanel, subItems, subIdx)
					elseif mainIdx then ActivateItem(mainPanel, mainItems, mainIdx) end
				elseif button == "PAD2" then
					if activePanel == subPanel then CloseSubmenu() else M:Hide() end
				elseif button == "PADFORWARD" then
					M:Hide()
				end
			end)
		end
		openSubKey = nil
		if subPanel then subPanel:Hide() end
		mainItems = BuildMainItems()
		mainIdx = gp and FirstSelectable(mainItems, 1) or nil
		RenderPanel(mainPanel, mainItems, mainIdx)
		mainPanel:ClearAllPoints()
		mainPanel:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
		dismissFrame:Show()
		mainPanel:Show()
		if gp and not inCombat then
			mainPanel:EnableGamePadButton(true)
			if _G.SmartNavigation and type(_G.SmartNavigation.HideCursor) == "function" then
				pcall(_G.SmartNavigation.HideCursor, _G.SmartNavigation)
			end
		end
		activePanel = mainPanel
		Guide.Reach("filter")
		UpdateFocusVisuals()
		UpdateFooter()
	end
end)()

