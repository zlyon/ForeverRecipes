-- ForeverRecipes | Filters/RecipeFilters.lua
-- Account-wide level/skill range filters (FR.RecipeFilters), crafted-item binding filter
-- (BoP/BoE/Unbound), and range filter bar UI.

local ADDON, ns = ...
local L = ns.L
local FR, S, I = ns.FR, ns.state, ns.internal

FR.RecipeFilters = {}
do
	local F = FR.RecipeFilters
	local RANGE_ROW_HEIGHT, RANGE_ROW_GAP = 22, 5
	local outputLevels, outputBindings = {}, {}
	local row, refreshQueued
	local function Copy(value)
		if type(value) ~= "table" then return value end
		local copy = {}
		for k, v in pairs(value) do copy[k] = Copy(v) end
		return copy
	end
	local function Clamp(value, lo, hi)
		value = tonumber(value)
		if not value or value ~= value then return lo end
		return math.max(lo, math.min(hi, math.floor(value)))
	end
	function F.Settings()
		ForeverRecipesDB = ForeverRecipesDB or {}
		local db = ForeverRecipesDB
		if not db.recipeRanges then
			db.recipeRanges = { level = { min = 1, max = 60, follow = db.withinMyLevel == true },
				skills = {}, initialSkillFollow = db.onlyReachable == true }
			db.onlyReachable, db.withinMyLevel = nil, nil
		end
		return db.recipeRanges
	end
	function F.Bounds(kind)
		-- Forever's supported profession ceiling is 300, including lower trained tiers.
		return (kind == "level" or S.currentLine == 40) and 60 or 300
	end
	function F.Range(kind)
		local settings = F.Settings()
		local range = settings.level
		local cap = F.Bounds(kind)
		if kind == "skill" then
			local key = S.currentLine or 0
			range = settings.skills[key]
			if not range then
				range = { min = 1, max = cap, follow = settings.initialSkillFollow == true }
				settings.skills[key] = range
			end
		end
		range.max = Clamp(range.max or cap, 1, cap)
		range.min = Clamp(range.min or 1, 1, cap)
		return range, cap
	end
	function F.Current(kind)
		if I.IsLinkedView() then return end
		local value
		if kind == "level" or S.currentLine == 40 then
			value = UnitLevel and UnitLevel("player")
		else
			value = FR.lastInfo and FR.lastInfo.skillLevel
		end
		if type(value) == "number" and value > 0 then return Clamp(value, 1, F.Bounds(kind)) end
	end
	function F.Effective(kind)
		local range, cap = F.Range(kind)
		local maximum = range.max
		if range.follow and not I.IsLinkedView() then maximum = F.Current(kind) or cap end
		local minimum = math.min(range.min, maximum)
		return minimum, maximum, minimum > 1 or maximum < cap or (range.follow and not I.IsLinkedView())
	end
	function F.Binding()
		local value = ForeverRecipesDB and ForeverRecipesDB.bindingFilter
		if value == "bop" or value == "boe" or value == "unbound" then return value end
	end
	function F.RecipeItemBinding()
		local value = ForeverRecipesDB and ForeverRecipesDB.recipeBindingFilter
		if value == "bop" or value == "tradeable" then return value end
	end
	function F.OnlyFavoritesEnabled()
		return not I.IsLinkedView() and ForeverRecipesDB and ForeverRecipesDB.onlyFavorites == true or false
	end
	function F.Active()
		local _, _, level = F.Effective("level")
		local _, _, skill = F.Effective("skill")
		return level or skill or F.Binding() ~= nil or F.RecipeItemBinding() ~= nil or F.OnlyFavoritesEnabled()
			or (I.CraftsmansWritsFilterEnabled and I.CraftsmansWritsFilterEnabled())
	end
	function F.RangesAreDefault()
		for _, kind in ipairs({ "level", "skill" }) do
			local range, cap = F.Range(kind)
			if range.min ~= 1 or range.max ~= cap or range.follow then return false end
		end
		return true
	end
	function F.CaptureRanges() return Copy(F.Settings()) end
	function F.RestoreRanges(value) ForeverRecipesDB.recipeRanges = Copy(value) end
	function F.ClearRanges()
		if row then
			for _, group in pairs(row.groups) do
				for _, endpoint in ipairs({ "min", "max" }) do
					local edit = group[endpoint].edit
					edit.dirty = nil
					edit:ClearFocus()
				end
			end
		end
		local settings = F.Settings()
		settings.level = { min = 1, max = 60, follow = false }
		settings.skills[S.currentLine or 0] = { min = 1, max = F.Bounds("skill"), follow = false }
		settings.initialSkillFollow = false
	end
	function F.QueueRefresh()
		if F.UpdateControls then F.UpdateControls() end
		if refreshQueued then return end
		refreshQueued = true
		local page, line = FR.page, S.currentLine
		C_Timer.After(0, function()
			refreshQueued = false
			if FR.page == page and S.currentLine == line and page and page:IsVisible() and FR.Rebuild then FR.Rebuild() end
		end)
	end
	function F.Edit(kind, endpoint, value)
		local range, cap = F.Range(kind)
		local minimum, maximum = F.Effective(kind)
		if endpoint == "max" then
			range.follow = false
			range.min = minimum
			range.max = Clamp(value, minimum, cap)
		else
			range.min = Clamp(value, 1, maximum)
		end
		F.QueueRefresh()
	end
	function F.Toggle(kind)
		local current = F.Current(kind)
		if not current then return end
		local range = F.Range(kind)
		range.follow = not range.follow
		range.min = math.min(range.min, range.follow and current or range.max)
		F.QueueRefresh()
	end
	local function OutputLevel(itemID)
		local getInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
		local name, _, _, _, required
		if getInfo then name, _, _, _, required = getInfo(itemID) end
		if name and type(required) == "number" then return required end
		I.RequestItemData(itemID, "ranges")
	end
	local function OutputBinding(itemID)
		local getInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
		local name, _, _, _, _, _, _, _, _, _, _, _, _, binding
		if getInfo then name, _, _, _, _, _, _, _, _, _, _, _, _, binding = getInfo(itemID) end
		if name and type(binding) == "number" then return binding end
		I.RequestItemData(itemID, "ranges")
	end
	function F.MatchesBinding(spell, data)
		local selected = F.Binding()
		if not selected then return true end
		local itemID = data and data[4] and data[4][1]
		if not data and C_TradeSkillUI.GetRecipeItemLink then
			local ok, link = pcall(C_TradeSkillUI.GetRecipeItemLink, spell)
			if ok and type(link) == "string" then itemID = tonumber(link:match("item:(%d+)")) end
		end
		if not itemID then return false end
		local binding = outputBindings[itemID]
		if binding == nil or (binding == false and not (I.IsItemDataPending and I.IsItemDataPending(itemID))) then
			binding = OutputBinding(itemID)
			if binding == nil then outputBindings[itemID] = false else outputBindings[itemID] = binding end
		end
		return binding == (selected == "bop" and 1 or selected == "boe" and 2 or 0)
	end
	function F.MatchesRecipeItemBinding(spell, data)
		local selected = F.RecipeItemBinding()
		if not selected then return true end
		local teach = data and data[5]
		if not teach or not ns.RecipeItemBinding then return false end
		local wanted = selected == "bop" and "onPickup" or "none"
		if ns.RecipeItemBinding[teach] == wanted then return true end
		local items = ns.RecipeItems and ns.RecipeItems[spell]
		if items and #items > 1 then
			for _, item in ipairs(items) do
				if ns.RecipeItemBinding[item] == wanted then return true end
			end
		end
		return false
	end
	function F.Matches(spell, data, known)
		if I.CraftsmansWritsFilterEnabled and I.CraftsmansWritsFilterEnabled()
			and not I.IsCraftsmansWritRecipe(spell, data) then return false end
		if not F.MatchesBinding(spell, data) then return false end
		if not F.MatchesRecipeItemBinding(spell, data) then return false end
		local lo, hi, active = F.Effective("skill")
		if active then
			local meta = data and data.meta
			local required = S.currentLine == 40 and meta and meta.levelRequired or I.RequiredSkill(spell)
			if meta and meta.requirementKnown == false then required = nil end
			if not data and C_TradeSkillUI.GetRecipeInfo then
				local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, spell)
				if ok and info and type(info.requiredSkill) == "number" and info.requiredSkill > 0 then required = info.requiredSkill end
			end
			if not required or required < lo or required > hi then return false end
			local range = F.Range("skill")
			local current = range.follow and not I.IsLinkedView() and F.Current("skill")
			if current and not known and not I.RecipeReachable(spell, current) then return false end
		end
		lo, hi, active = F.Effective("level")
		if active then
			local itemID = data and data[4] and data[4][1]
			if not data and C_TradeSkillUI.GetRecipeItemLink then
				local ok, link = pcall(C_TradeSkillUI.GetRecipeItemLink, spell)
				if ok and type(link) == "string" then itemID = tonumber(link:match("item:(%d+)")) end
			end
			if itemID then
				local required = outputLevels[itemID]
				if required == nil or (required == false and not (I.IsItemDataPending and I.IsItemDataPending(itemID))) then
					required = OutputLevel(itemID)
					if required == nil then outputLevels[itemID] = false else outputLevels[itemID] = required end
				end
				if type(required) == "number" then return (required >= lo or lo == 1 and required == 0) and required <= hi end
			end
		end
		return true
	end
	function F.RefreshItemData(items, refreshView)
		local levelChanged, bindingChanged = false, false
		local selected = refreshView and F.Binding()
		local wantedBinding = selected and (selected == "bop" and 1 or selected == "boe" and 2 or 0)
		for itemID in pairs(items) do
			if outputLevels[itemID] == false then
				local required = OutputLevel(itemID)
				if required ~= nil then outputLevels[itemID] = required; levelChanged = true end
			end
			if outputBindings[itemID] == false then
				local binding = OutputBinding(itemID)
				if binding ~= nil then
					outputBindings[itemID] = binding
					if binding == wantedBinding then bindingChanged = true end
				end
			end
		end
		if refreshView and (bindingChanged or (levelChanged and select(3, F.Effective("level")))) then F.QueueRefresh() end
	end
	function F.Reset() outputLevels, outputBindings = {}, {} end
	function F.QueueProgressRefresh()
		if I.IsLinkedView() or not (FR.page and FR.page:IsVisible()) then return end
		local level, skill = F.Range("level"), F.Range("skill")
		if level.follow or skill.follow then F.QueueRefresh() end
	end
	local function Tooltip(owner, kind, endpoint)
		local tip = I.OwnTooltip(owner, "ANCHOR_RIGHT")
		if not tip then return end
		local poison = kind == "skill" and S.currentLine == 40
		tip:SetText(kind == "level" and L["Item required level"] or poison and L["Recipe learning level"] or L["Recipe profession skill"], 1, 0.82, 0)
		if endpoint == "follow" then
			local text = (kind == "level" or poison) and L["Toggle to use your current level as the maximum."]
				or L["Toggle to use your current profession skill as the maximum."]
			if I.IsLinkedView() then text = L["Personal maximums are unavailable while viewing another character."] end
			tip:AddLine(text, 1, 1, 1, true)
		else
			tip:AddLine(L["Set the "] .. (endpoint == "min" and L["minimum"] or L["maximum"]) .. ".", 1, 1, 1)
			tip:AddLine(" ")
			tip:AddLine(L["• Type a number."], 1, 1, 1)
			tip:AddLine(L["• Enter applies; Escape cancels."], 1, 1, 1)
			tip:AddLine(L["• Tab moves between fields."], 1, 1, 1)
			if endpoint == "max" then tip:AddLine(L["• Editing turns off following."], 1, 1, 1) end
		end
		if I.USE_LOCALIZED_TOOLTIP_FONT then I.ApplyLocalizedTooltipFonts(tip, 1) end
		tip:Show()
	end
	local function Hover(widget, kind, endpoint)
		widget:SetScript("OnEnter", function(self) Tooltip(self, kind, endpoint) end)
		widget:SetScript("OnLeave", function(self) I.HideOwnTooltip(self) end)
		widget:HookScript("OnHide", function(self) I.HideOwnTooltip(self) end)
	end
	function F.Attach(page)
		if row then return end
		local list = page.RecipeList
		row = CreateFrame("Frame", nil, list)
		row:SetHeight(RANGE_ROW_HEIGHT)
		local function AnchorRow()
			local gamepad = InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled()
			row:ClearAllPoints()
			local anchorBox = (FR.ScrollList and FR.ScrollList.GetScrollFrame and FR.ScrollList.GetScrollFrame()) or list.ScrollBox
			if gamepad and anchorBox then
				row:SetPoint("TOP", list.SearchBox, "BOTTOM", 0, -RANGE_ROW_GAP)
				row:SetPoint("LEFT", anchorBox, "LEFT", 0, 0)
			else
				row:SetPoint("TOPLEFT", list.SearchBox, "BOTTOMLEFT", -5, -RANGE_ROW_GAP)
			end
			row:SetPoint("RIGHT", list.FilterDropdown, "RIGHT", 0, 0)
		end
		row.anchorRow = AnchorRow
		AnchorRow()
		row.groups, row.anchors = {}, {}
		local origBoxPoints = FR.ScrollList and FR.ScrollList.GetOrigBoxPoints and FR.ScrollList.GetOrigBoxPoints()
		for _, frame in ipairs({ list.ScrollBox, list.ScrollBar }) do
			local anchors = {}
			if frame == list.ScrollBox and origBoxPoints and #origBoxPoints > 0 then
				for i, pt in ipairs(origBoxPoints) do anchors[i] = pt end
			else
				for i = 1, frame:GetNumPoints() do anchors[i] = { frame:GetPoint(i) } end
			end
			row.anchors[#row.anchors + 1] = { frame = frame, points = anchors }
		end
		for index, kind in ipairs({ "level", "skill" }) do
			local group = CreateFrame("Frame", nil, row)
			row.groups[kind] = group
			group:SetHeight(22)
			group:SetPoint("LEFT", row, "LEFT", 0, 0)
			-- Preserve the shared native input; only the middle label gets Filter material.
			group.bar = CreateFrame("EditBox", nil, group, "InputBoxTemplate")
			group.bar:SetHeight(20)
			group.bar:SetPoint("LEFT", group, "LEFT", index == 1 and 5 or 9, 0)
			group.bar:SetPoint("RIGHT", group, "RIGHT", index == 1 and -4 or 0, 0)
			group.bar:SetAutoFocus(false)
			group.bar:EnableMouse(false)
			group.bar:EnableKeyboard(false)
			if type(SmartNavigation_MarkFrameIgnored) == "function" and not (InCombatLockdown and InCombatLockdown()) then
				pcall(SmartNavigation_MarkFrameIgnored, group.bar, true)
			end
			group.followBorder = CreateFrame("Frame", nil, group.bar, "BackdropTemplate")
			group.followBorder:SetPoint("TOPLEFT", group.bar, "TOPLEFT", -8, 5.25)
			group.followBorder:SetPoint("BOTTOMRIGHT", group.bar, "BOTTOMRIGHT", 4, -3.75)
			group.followBorder:SetFrameLevel(group.bar:GetFrameLevel() + 4)
			group.followBorder:EnableMouse(false)
			-- A native rounded border supplies corners without copying/stretching input art.
			group.followBorder:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 20 })
			group.followBorder:SetBackdropBorderColor(1, 0.92, 0.08, 1)
			if group.followBorder.SetBackdropBorderBlendMode then group.followBorder:SetBackdropBorderBlendMode("ADD") end
			group.followBorder:Hide()
			group.label = CreateFrame("Button", nil, group.bar)
			group.label:SetHeight(20)
			group.label:SetPoint("LEFT", group.bar, "LEFT", 38, 0)
			group.label:SetPoint("RIGHT", group.bar, "RIGHT", -38, 0)
			local background = group.label:CreateTexture(nil, "BACKGROUND")
			group.label.background = background
			background:SetPoint("TOPLEFT", 1, -1.65)
			background:SetPoint("BOTTOMRIGHT", -1, 2.25)
			local nativeBackground = list.FilterDropdown.Background
			local atlas = nativeBackground and nativeBackground:GetAtlas() or "common-dropdown-classic-b-button"
			background:SetAtlas(atlas or "common-dropdown-classic-b-button")
			local left, top, _, bottom, right = background:GetTexCoord()
			background:SetTexCoord(left + (right - left) * 0.3, left + (right - left) * 0.55,
				top + (bottom - top) * 0.35, top + (bottom - top) * 0.65)
			-- Keep the native horizontal strips and use clear square vertical separators.
			local searchBorder = list.SearchBox.Middle or group.bar.Middle
			local borderFile = searchBorder and searchBorder:GetTexture() or "Interface\\Common\\Common-Input-Border"
			local u1, v1, v2, u2 = 0.0625, 0, 0.625, 0.9375
			if searchBorder then u1, v1, _, v2, u2 = searchBorder:GetTexCoord() end
			local spanU, spanV = u2 - u1, v2 - v1
			u1, u2 = u1 + spanU * 0.45, u1 + spanU * 0.55
			group.label.borders = {}
			-- Preserve the earlier height and translate the decoration up by 0.25.
			local middleTop, middleBottom = -0.75, 0.25
			for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
				local edge = group.label:CreateTexture(nil, "ARTWORK")
				group.label.borders[side] = edge
				edge:SetTexture(borderFile)
				local topEdge, bottomEdge = v1 + spanV * 0.75, v1 + spanV * 0.9
				if side == "TOP" or side == "BOTTOM" then
					edge:SetHeight(2)
					local inset = side == "TOP" and middleTop or middleBottom
					edge:SetPoint(side .. "LEFT", group.label, side .. "LEFT", 0, inset)
					edge:SetPoint(side .. "RIGHT", group.label, side .. "RIGHT", 0, inset)
					edge:SetTexCoord(u1, u2, topEdge, bottomEdge)
				else
					edge:SetWidth(1)
					edge:SetPoint("TOP" .. side, group.label, "TOP" .. side, 0, middleTop)
					edge:SetPoint("BOTTOM" .. side, group.label, "BOTTOM" .. side, 0, middleBottom)
					edge:SetColorTexture(0.5, 0.43, 0.33, 1)
				end
			end
			group.label.text = group.label:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
			group.label.text:SetAllPoints()
			group.label.text:SetJustifyH("CENTER")
			group.label:SetScript("OnClick", function() F.Toggle(kind) end)
			group.label:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
			group.label:GetHighlightTexture():SetAlpha(0.15)
			if group.label.SetMotionScriptsWhileDisabled then group.label:SetMotionScriptsWhileDisabled(true) end
			Hover(group.label, kind, "follow")
			for _, endpoint in ipairs({ "min", "max" }) do
				local control = CreateFrame("Frame", nil, group.bar)
				group[endpoint] = control
				control:SetSize(36, 20)
				local side = endpoint == "min" and "LEFT" or "RIGHT"
				control:SetPoint(side, group.bar, side, endpoint == "min" and 2 or -2, 0)
				local edit = CreateFrame("EditBox", nil, control)
				control.edit = edit
				edit:SetSize(36, 20); edit:SetPoint("CENTER")
				edit:SetAutoFocus(false); edit:SetNumeric(true); edit:SetMaxLetters(3)
				edit:SetFontObject("GameFontHighlightSmall"); edit:SetJustifyH("CENTER"); edit:SetTextInsets(0, 0, 0, 0)
				local function Commit(self)
					if not self.dirty then return end
					self.dirty = nil
					local value = self:GetText()
					if value:match("^%d+$") then F.Edit(kind, endpoint, tonumber(value)) else F.UpdateControls() end
				end
				edit:SetScript("OnTextChanged", function(self, user) if user then self.dirty = true end end)
				edit:SetScript("OnEditFocusLost", Commit)
				edit:SetScript("OnEnterPressed", function(self) Commit(self); self:ClearFocus() end)
				edit:SetScript("OnEscapePressed", function(self) self.dirty = nil; self:ClearFocus(); F.UpdateControls() end)
				edit:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
				edit:SetScript("OnTabPressed", function(self)
					Commit(self); self:ClearFocus()
					local sequence = { row.groups.level.min.edit, row.groups.level.max.edit, row.groups.skill.min.edit, row.groups.skill.max.edit }
					for i, field in ipairs(sequence) do if field == self then sequence[(i - 1 + (IsShiftKeyDown() and 3 or 1)) % 4 + 1]:SetFocus(); break end end
				end)
				Hover(edit, kind, endpoint)
			end
		end
		row:HookScript("OnSizeChanged", function() F.UpdateControls() end)
		F.UpdateControls()
	end
	function F.UpdateControls()
		if not row then return end
		local linked = I.IsLinkedView()
		row:SetShown(not linked)
		local overlayActive = FR.ScrollList and FR.ScrollList.IsOverlayActive and FR.ScrollList.IsOverlayActive()
		if overlayActive and FR.ScrollList.SetTopInset then
			FR.ScrollList.SetTopInset(linked and 0 or (RANGE_ROW_HEIGHT + RANGE_ROW_GAP + 1))
		else
			if FR.ScrollList and FR.ScrollList.SetTopInset then FR.ScrollList.SetTopInset(0) end
			-- Reapply the captured baseline, never an already-offset anchor.
			for _, entry in ipairs(row.anchors) do
				entry.frame:ClearAllPoints()
				for _, point in ipairs(entry.points) do
					local anchor, relative, relativePoint, x, y = unpack(point)
					if not linked and anchor:find("TOP") and relative ~= FR.page.RecipeList.ScrollBox then y = y - (RANGE_ROW_HEIGHT + RANGE_ROW_GAP + 1) end
					entry.frame:SetPoint(anchor, relative, relativePoint, x, y)
				end
			end
		end
		if linked then return end
		if row.anchorRow then row.anchorRow() end
		for index, kind in ipairs({ "level", "skill" }) do
			local group = row.groups[kind]
			group:SetWidth(row:GetWidth() / 2)
			group:ClearAllPoints(); group:SetPoint("LEFT", row, "LEFT", (index - 1) * row:GetWidth() / 2, 0)
			local range, cap = F.Range(kind)
			local lo, hi = F.Effective(kind)
			local following = range.follow and not I.IsLinkedView()
			group.label.text:SetText(kind == "level" and L["Level"] or S.currentLine == 40 and L["Learn"] or L["Skill"])
			group.label:SetEnabled(F.Current(kind) ~= nil)
			group.label.text:SetTextColor(I.IsLinkedView() and 0.5 or 1, I.IsLinkedView() and 0.5 or 0.82, I.IsLinkedView() and 0.5 or 0)
			group.followBorder:SetShown(following)
			for _, endpoint in ipairs({ "min", "max" }) do
				local control = group[endpoint]
				if not control.edit:HasFocus() then control.edit:SetText(endpoint == "min" and lo or hi) end
				control.edit:SetTextColor(1, endpoint == "max" and following and 0.82 or 1, endpoint == "max" and following and 0 or 1)
			end
		end
	end
end

-- Source filter model: nil = all sources checked (unfiltered); table = explicit checked set
-- ({} = none checked -> empty list).
