-- ForeverRecipes | UI/WindowExpand.lua
-- Optional account-wide Professions window width expansion (FR.WindowExpand).
-- Expands both CraftingPage panels (3:4 ratio: +90px left, +120px right = +210px total)
-- and BookPage (main Professions overview, +210px primary / +70px per secondary card)
-- using pure hooksecurefunc post-hooks and C++ SetWidth outside combat (zero taint).

local ADDON, ns = ...
local FR, S, F = ns.FR, ns.state, ns.internal

FR.WindowExpand = {}
do
	local WE = FR.WindowExpand
	local DELTA_LEFT = 90
	local DELTA_RIGHT = 120
	local DELTA_TOTAL = DELTA_LEFT + DELTA_RIGHT

	local baseWidth = setmetatable({}, { __mode = "k" })
	local basePoint1 = setmetatable({}, { __mode = "k" })
	local basePoints = setmetatable({}, { __mode = "k" })
	local baseLeft = setmetatable({}, { __mode = "k" })
	local hooked, applying, applyingDesc, pendingApply = false, false, false, false
	local appliedExpanded, craftingExpanded, bookExpanded, deferredQueued = false, false, false, false
	local lastReagentLayout = nil

	local function IsGamepad()
		return InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()
	end

	local function CaptureWidth(region)
		if not region or not region.GetWidth then return nil end
		local saved = baseWidth[region]
		if saved then return saved end
		local w = region:GetWidth()
		if type(w) == "number" and w > 0 then
			baseWidth[region] = w
			return w
		end
		return nil
	end

	local function CapturePoint1(region)
		if not region or not region.GetNumPoints or region:GetNumPoints() < 1 then return nil end
		local saved = basePoint1[region]
		if saved then return saved end
		local point, relTo, relPoint, x, y = region:GetPoint(1)
		if point then
			saved = { point, relTo, relPoint, x or 0, y or 0 }
			basePoint1[region] = saved
			return saved
		end
		return nil
	end

	local function CaptureAllPoints(region)
		if not region or not region.GetNumPoints then return nil end
		local saved = basePoints[region]
		if saved then return saved end
		local n = region:GetNumPoints()
		if n < 1 then return nil end
		saved = {}
		for i = 1, n do
			local point, relTo, relPoint, x, y = region:GetPoint(i)
			if point then
				saved[#saved + 1] = { point, relTo, relPoint, x or 0, y or 0 }
			end
		end
		if #saved > 0 then
			basePoints[region] = saved
			return saved
		end
		return nil
	end

	local function RestoreAllPoints(region)
		local pts = basePoints[region]
		if not pts then return end
		region:ClearAllPoints()
		for i = 1, #pts do
			local pt = pts[i]
			region:SetPoint(pt[1], pt[2], pt[3], pt[4], pt[5])
		end
	end

	local function CaptureLeft(region)
		if not region or not region.GetLeft then return 0 end
		local saved = baseLeft[region]
		if saved ~= nil then return saved end
		local left = region:GetLeft()
		if type(left) == "number" then
			baseLeft[region] = left
			return left
		end
		local pt = CapturePoint1(region)
		return pt and pt[4] or 0
	end

	local function HasHorizontalStretch(region)
		if not region or not region.GetNumPoints then return false end
		local n = region:GetNumPoints()
		if n < 2 then return false end
		local hasLeft, hasRight = false, false
		for i = 1, n do
			local pt = region:GetPoint(i)
			if type(pt) == "string" then
				if pt:find("LEFT", 1, true) then hasLeft = true end
				if pt:find("RIGHT", 1, true) then hasRight = true end
			end
		end
		return hasLeft and hasRight
	end

	local function CaptureBookBaselines(bookPage, baseTotal)
		if not bookPage or not baseTotal then return end
		local content = bookPage.ProfessionsContentFrame or bookPage
		if not content.GetChildren then return end
		for _, child in ipairs({ content:GetChildren() }) do
			if child and child.GetWidth then
				local w = CaptureWidth(child)
				CapturePoint1(child)
				CaptureLeft(child)
				if w and w >= baseTotal * 0.20 then
					if child.GetChildren then
						for _, sub in ipairs({ child:GetChildren() }) do
							if sub and sub.GetObjectType and sub:GetObjectType() == "StatusBar" then
								CaptureWidth(sub)
							end
						end
					end
					if child.GetRegions then
						for _, reg in ipairs({ child:GetRegions() }) do
							if reg and reg.GetObjectType and reg:GetObjectType() == "FontString" then
								local rw = reg:GetWidth()
								if type(rw) == "number" and rw >= 120 then
									CaptureWidth(reg)
								end
							end
						end
					end
				end
			end
		end
	end

	local function CaptureCraftingBaselines(frame, baseTotal)
		local page = frame and frame.CraftingPage
		if not page or not page:IsVisible() or not baseTotal then return end
		local list = page.RecipeList
		local listBase
		if list then
			listBase = CaptureWidth(list)
			if list.SearchBox then CaptureWidth(list.SearchBox) end
			if list.ScrollBox then CaptureWidth(list.ScrollBox) end
		end
		local form = page.SchematicForm
		if form then
			local maxFormBase = listBase and math.max(200, baseTotal - listBase - 9) or nil
			local formBase = CaptureWidth(form)
			if formBase and maxFormBase and formBase > maxFormBase + 1 then
				baseWidth[form] = maxFormBase
			end
			CapturePoint1(form)
		end
		if page.RankBar then
			CaptureWidth(page.RankBar)
			CapturePoint1(page.RankBar)
		end
		if page.CreateAllButton then CaptureAllPoints(page.CreateAllButton) end
		if page.CreateMultipleInputBox then CaptureAllPoints(page.CreateMultipleInputBox) end
		if page.GetRegions then
			for _, reg in ipairs({ page:GetRegions() }) do
				if reg and reg.GetObjectType and reg:GetObjectType() == "Texture" and not HasHorizontalStretch(reg) then
					local rw = reg:GetWidth()
					if type(rw) == "number" and rw >= baseTotal * 0.90 then
						CaptureWidth(reg)
					end
				end
			end
		end
	end

	local function CaptureAllBaselines(frame)
		local baseTotal = CaptureWidth(frame)
		if not baseTotal then return nil end
		if frame.CraftingPage and frame.CraftingPage:IsVisible() then
			CaptureCraftingBaselines(frame, baseTotal)
		end
		if frame.BookPage and frame.BookPage:IsVisible() then
			CaptureBookBaselines(frame.BookPage, baseTotal)
		end
		return baseTotal
	end

	local function SetShiftPoint1(region, dx)
		local pt = CapturePoint1(region)
		if not pt then return end
		if region:GetNumPoints() == 1 then
			region:ClearAllPoints()
			region:SetPoint(pt[1], pt[2], pt[3], pt[4] + dx, pt[5])
		end
	end

	local function ApplyFormDescription(form, expanded)
		if applyingDesc or not form or not form.Description or HasHorizontalStretch(form.Description) then return end
		local formW = form.GetWidth and form:GetWidth() or (expanded and 480 or 360)
		local target = math.max(200, formW - 44)
		if math.abs((form.Description:GetWidth() or 0) - target) > 1 then
			applyingDesc = true
			form.Description:SetWidth(target)
			applyingDesc = false
		end
	end

	function WE.GetReagentSlotWidth(formWidth, columns, gap)
		local availableWidth = math.max(300, formWidth - 42)
		return math.floor((availableWidth - gap * (columns - 1)) / columns)
	end

	local function IsFormExpanded(formWidth)
		if not WE.IsEnabled() then return false end
		local form = FR.page and FR.page.SchematicForm
		local formBase = form and baseWidth[form]
		local w = formWidth or (form and form.GetWidth and form:GetWidth())
		if formBase and w then return w >= formBase + DELTA_RIGHT * 0.5 end
		if w then return w >= 500 end
		return craftingExpanded
	end

	function WE.GetReagentLayoutMetrics(formWidth)
		local expanded = IsFormExpanded(formWidth)
		local cols = expanded and 3 or 2
		local slot = lastReagentLayout and lastReagentLayout.slots and lastReagentLayout.slots[1]
		local slotBase = slot and (baseWidth[slot] or (slot.GetWidth and slot:GetWidth())) or nil
		if not slotBase or slotBase <= 0 then slotBase = 160 end
		local slotHeight = slot and slot.GetHeight and slot:GetHeight() or nil
		if not slotHeight or slotHeight <= 0 then slotHeight = 50 end
		local gapX = (lastReagentLayout and lastReagentLayout.spacingX) or 5
		local gapY = (lastReagentLayout and lastReagentLayout.spacingY ~= nil) and lastReagentLayout.spacingY or -5
		local bottomOffset = 44.5
		if slot and slot.Button and slot.Button.GetTop and slot.GetBottom then
			local btnTop, slotBot = slot.Button:GetTop(), slot:GetBottom()
			if btnTop and slotBot and btnTop > slotBot then
				bottomOffset = btnTop - slotBot
			end
		end
		local nameBase = slot and slot.Name and (baseWidth[slot.Name] or (slot.Name.GetWidth and slot.Name:GetWidth())) or nil
		if not nameBase or nameBase <= 0 then nameBase = 108 end
		local slotW, nameW = slotBase, nameBase
		if expanded then
			gapX = math.min(gapX, 8)
			local maxSlotW = WE.GetReagentSlotWidth(formWidth or 480, cols, gapX)
			if slotBase > maxSlotW then
				local shrink = slotBase - maxSlotW
				slotW = maxSlotW
				if nameBase > shrink + 50 then
					nameW = nameBase - shrink
				end
			end
		end
		return {
			cols = cols,
			slotWidth = slotW,
			cellWidth = slotW + gapX,
			slotHeight = slotHeight,
			spacingY = gapY,
			bottomOffset = bottomOffset,
			nameWidth = nameW,
		}
	end

	function WE.LayoutReagents(slots, container, spacingX, spacingY)
		if not slots or not container or not (GridLayoutMixin and AnchorUtil and CreateAnchor) then return false end
		local form = container.GetParent and container:GetParent()
		local formW = form and form.GetWidth and form:GetWidth() or 480
		local expanded = IsFormExpanded(formW)
		local cols = expanded and 3 or 2
		local gapX = spacingX or 8
		if expanded then
			gapX = math.min(gapX, 8)
			local maxSlotW = WE.GetReagentSlotWidth(formW, cols, gapX)
			for _, slot in ipairs(slots) do
				local slotBase = CaptureWidth(slot)
				if slotBase and slotBase > maxSlotW then
					local shrink = slotBase - maxSlotW
					slot:SetWidth(maxSlotW)
					if slot.Name and not HasHorizontalStretch(slot.Name) then
						local nameBase = CaptureWidth(slot.Name)
						if nameBase and nameBase > shrink + 50 then
							slot.Name:SetWidth(nameBase - shrink)
						end
					end
				end
			end
		else
			for _, slot in ipairs(slots) do
				local slotBase = baseWidth[slot]
				if slotBase then slot:SetWidth(slotBase) end
				if slot.Name then
					local nameBase = baseWidth[slot.Name]
					if nameBase then slot.Name:SetWidth(nameBase) end
				end
			end
		end
		lastReagentLayout = { slots = slots, container = container, spacingX = spacingX, spacingY = spacingY }
		local layout = AnchorUtil.CreateGridLayout(GridLayoutMixin.Direction.TopLeftToBottomRight, cols, gapX, spacingY)
		local anchor = CreateAnchor("TOPLEFT", container, "TOPLEFT", 1, -20)
		AnchorUtil.GridLayout(slots, anchor, layout)
		FR.CallNative(container.Layout, container)
		if FR.navigation and FR.navigation.SyncSecureTargets then
			FR.navigation:SyncSecureTargets()
		end
		if IsGamepad() and F.WireGamepadDetailNav and FR.page then
			F.WireGamepadDetailNav(FR.page)
		end
		return true
	end

	local hookedGuard = setmetatable({}, { __mode = "k" })

	local function HookWidthGuard(region, getTarget, includeAtlas)
		if not region or hookedGuard[region] then return end
		hookedGuard[region] = true
		local function Enforce()
			if applying or not WE.IsEnabled() or (InCombatLockdown and InCombatLockdown()) then return end
			local target = getTarget()
			if target and math.abs((region:GetWidth() or 0) - target) > 1 then
				applying = true
				region:SetWidth(target)
				applying = false
			end
		end
		if type(region.SetWidth) == "function" then hooksecurefunc(region, "SetWidth", Enforce) end
		if type(region.SetSize) == "function" then hooksecurefunc(region, "SetSize", Enforce) end
		if includeAtlas and type(region.SetAtlas) == "function" then hooksecurefunc(region, "SetAtlas", Enforce) end
	end

	local function ApplyFullWidthTextures(owner, baseTotal, expanded)
		if not owner or not owner.GetRegions then return end
		for _, reg in ipairs({ owner:GetRegions() }) do
			if reg and reg.GetObjectType and reg:GetObjectType() == "Texture" and not HasHorizontalStretch(reg) then
				local rw = baseWidth[reg]
				if rw and rw >= baseTotal * 0.90 then
					HookWidthGuard(reg, function()
						local w = baseWidth[reg]
						return w and (w + DELTA_TOTAL) or nil
					end, true)
					local target = expanded and (rw + DELTA_TOTAL) or rw
					if math.abs((reg:GetWidth() or 0) - target) > 1 then
						reg:SetWidth(target)
					end
				end
			end
		end
	end

	local function ApplyCraftButtons(page, form, expanded)
		local createBtn = page.CreateButton
		local allBtn = page.CreateAllButton
		local inputBox = page.CreateMultipleInputBox
		if not (createBtn and allBtn and form) then return end
		if expanded then
			CaptureAllPoints(allBtn)
			if inputBox then CaptureAllPoints(inputBox) end
			allBtn:ClearAllPoints()
			allBtn:SetPoint("LEFT", form, "LEFT", 0, 0)
			allBtn:SetPoint("BOTTOM", createBtn, "BOTTOM", 0, 0)
			if inputBox then
				local formW = form:GetWidth()
				if not formW or formW <= 0 then formW = 480 end
				local allW = allBtn:GetWidth()
				if not allW or allW <= 0 then allW = 90 end
				local crW = createBtn:GetWidth()
				if not crW or crW <= 0 then crW = 80 end
				local midOffset = -math.floor((formW - allW - crW) / 2)
				inputBox:ClearAllPoints()
				inputBox:SetPoint("CENTER", createBtn, "LEFT", midOffset, 0)
			end
		else
			RestoreAllPoints(allBtn)
			if inputBox then RestoreAllPoints(inputBox) end
		end
	end

	local function ApplyCraftingPage(frame, expanded, refreshWidgets)
		local page = frame.CraftingPage
		if not page then return end
		local list = page.RecipeList
		if list then
			local listBase = CaptureWidth(list)
			if listBase and not HasHorizontalStretch(list) then
				local target = expanded and (listBase + DELTA_LEFT) or listBase
				if math.abs((list:GetWidth() or 0) - target) > 1 then
					list:SetWidth(target)
				end
			end
			if list.SearchBox and not HasHorizontalStretch(list.SearchBox) then
				local sbBase = CaptureWidth(list.SearchBox)
				if sbBase then
					local target = expanded and (sbBase + DELTA_LEFT) or sbBase
					if math.abs((list.SearchBox:GetWidth() or 0) - target) > 1 then
						list.SearchBox:SetWidth(target)
					end
				end
			end
			if list.ScrollBox and not HasHorizontalStretch(list.ScrollBox)
				and not (FR.ScrollList and FR.ScrollList.IsOverlayActive and FR.ScrollList.IsOverlayActive()) then
				local bxBase = CaptureWidth(list.ScrollBox)
				if bxBase then
					local target = expanded and (bxBase + DELTA_LEFT) or bxBase
					if math.abs((list.ScrollBox:GetWidth() or 0) - target) > 1 then
						list.ScrollBox:SetWidth(target)
					end
				end
			end
		end
		local form = page.SchematicForm
		if form then
			local formBase = CaptureWidth(form)
			if formBase and not HasHorizontalStretch(form) then
				local target = expanded and (formBase + DELTA_RIGHT) or formBase
				if math.abs((form:GetWidth() or 0) - target) > 1 then
					form:SetWidth(target)
				end
			end
			local pt = CapturePoint1(form)
			if pt and pt[2] ~= list then
				SetShiftPoint1(form, expanded and DELTA_LEFT or 0)
			end
			ApplyFormDescription(form, expanded)
		end
		if page.RankBar and not HasHorizontalStretch(page.RankBar) then
			local pt = CapturePoint1(page.RankBar)
			if pt and type(pt[1]) == "string" and pt[1]:find("LEFT", 1, true) then
				SetShiftPoint1(page.RankBar, expanded and math.floor(DELTA_TOTAL / 2) or 0)
			end
		end
		ApplyCraftButtons(page, form, expanded)
		if not refreshWidgets then return end
		if lastReagentLayout and form and form:IsVisible() and lastReagentLayout.container == form.Reagents
			and lastReagentLayout.slots and lastReagentLayout.slots[1] and lastReagentLayout.slots[1]:IsShown() then
			WE.LayoutReagents(lastReagentLayout.slots, lastReagentLayout.container, lastReagentLayout.spacingX, lastReagentLayout.spacingY)
		end
		if FR.ScrollList and FR.ScrollList.Resize then
			FR.ScrollList.Resize(page)
		end
		if FR.RecipeFilters and FR.RecipeFilters.UpdateControls then
			FR.RecipeFilters.UpdateControls()
		end
		if page:IsVisible() and S.currentSpell then
			if S.panel and S.panel:IsShown() and F.RenderPanel then
				F.RenderPanel(page, S.currentSpell)
			end
			if FR.Favorites and FR.Favorites.UpdateDetails then
				local info = (S.panel and S.panel:IsShown() and S.panel.frRecipeInfo)
					or (form and form.GetRecipeInfo and form:GetRecipeInfo())
				if info then FR.Favorites.UpdateDetails(page, info, (S.panel and S.panel:IsShown()) and S.panel or nil) end
			end
			if F.UpdateSlider then
				F.UpdateSlider(page, S.currentSpell)
			end
		end
	end

	local function ApplyBookPage(frame, baseTotal, expanded)
		local bookPage = frame.BookPage
		if not bookPage then return end
		local content = bookPage.ProfessionsContentFrame or bookPage
		if not content.GetChildren then return end
		local primary, secondary = {}, {}
		for _, child in ipairs({ content:GetChildren() }) do
			if child and child.GetWidth then
				local w = baseWidth[child]
				if w then
					if w >= baseTotal * 0.70 then
						primary[#primary + 1] = child
					elseif w >= baseTotal * 0.22 and w <= baseTotal * 0.42 then
						secondary[#secondary + 1] = child
					end
				end
			end
		end
		for _, row in ipairs(primary) do
			local rw = baseWidth[row]
			if rw and not HasHorizontalStretch(row) then
				row:SetWidth(expanded and (rw + DELTA_TOTAL) or rw)
			end
			if row.GetChildren then
				for _, sub in ipairs({ row:GetChildren() }) do
					if sub and sub.GetObjectType and sub:GetObjectType() == "StatusBar" and not HasHorizontalStretch(sub) then
						local sw = baseWidth[sub]
						if sw and sw >= 180 then
							sub:SetWidth(expanded and (sw + DELTA_TOTAL) or sw)
						end
					end
				end
			end
		end
		if #secondary > 0 then
			table.sort(secondary, function(a, b)
				return (baseLeft[a] or 0) < (baseLeft[b] or 0)
			end)
			local cardDelta = math.floor(DELTA_TOTAL / #secondary)
			for i, card in ipairs(secondary) do
				local cw = baseWidth[card]
				if cw and not HasHorizontalStretch(card) then
					card:SetWidth(expanded and (cw + cardDelta) or cw)
				end
				if i > 1 then
					local pt = basePoint1[card]
					if pt and (pt[2] == content or pt[2] == bookPage or pt[2] == frame) then
						SetShiftPoint1(card, expanded and ((i - 1) * cardDelta) or 0)
					end
				end
				if card.GetChildren then
					for _, sub in ipairs({ card:GetChildren() }) do
						if sub and sub.GetObjectType and sub:GetObjectType() == "StatusBar" and not HasHorizontalStretch(sub) then
							local sw = baseWidth[sub]
							if sw and sw >= 100 then
								sub:SetWidth(expanded and (sw + cardDelta) or sw)
							end
						end
					end
				end
				if card.GetRegions then
					for _, reg in ipairs({ card:GetRegions() }) do
						if reg and reg.GetObjectType and reg:GetObjectType() == "FontString" and not HasHorizontalStretch(reg) then
							local rw = baseWidth[reg]
							if rw and rw >= 120 then
								reg:SetWidth(expanded and (rw + cardDelta) or rw)
							end
						end
					end
				end
			end
		end
	end

	function WE.IsEnabled()
		return ForeverRecipesDB ~= nil and ForeverRecipesDB.expandedWindow == true
	end

	function WE.Apply(forceRefresh)
		local frame = _G.ProfessionsFrame
		if not frame then return end
		local expanded = WE.IsEnabled()
		if not expanded and not appliedExpanded and not craftingExpanded and not bookExpanded then return end
		if InCombatLockdown and InCombatLockdown() then
			pendingApply = true
			return
		end
		pendingApply = nil
		if applying then return end
		if not frame:IsVisible() then return end
		local baseTotal = CaptureAllBaselines(frame)
		if not baseTotal then return end
		local stateChanged = (appliedExpanded ~= expanded) or (forceRefresh == true)
		applying = true
		local targetW = expanded and (baseTotal + DELTA_TOTAL) or baseTotal
		if math.abs((frame:GetWidth() or 0) - targetW) > 1 then
			frame:SetWidth(targetW)
		end
		if frame.CraftingPage and (frame.CraftingPage:IsVisible() or (not expanded and craftingExpanded)) then
			ApplyFullWidthTextures(frame.CraftingPage, baseTotal, expanded)
			ApplyCraftingPage(frame, expanded, stateChanged or craftingExpanded ~= expanded)
			craftingExpanded = expanded
		end
		if frame.BookPage and (frame.BookPage:IsVisible() or (not expanded and bookExpanded)) then
			ApplyBookPage(frame, baseTotal, expanded)
			bookExpanded = expanded
		end
		appliedExpanded = expanded
		applying = false
		if stateChanged and frame:IsVisible() and IsGamepad()
			and _G.SmartNavigation and type(_G.SmartNavigation.RefreshButtonGroups) == "function" then
			pcall(_G.SmartNavigation.RefreshButtonGroups, _G.SmartNavigation, frame)
		end
		if stateChanged and frame:IsVisible() and IsGamepad() and F.WireGamepadDetailNav and frame.CraftingPage then
			F.WireGamepadDetailNav(frame.CraftingPage)
		end
	end

	local function ApplyOrQueue()
		if not WE.IsEnabled() and not appliedExpanded and not craftingExpanded and not bookExpanded then return end
		local frame = _G.ProfessionsFrame
		if frame and baseWidth[frame] then
			WE.Apply(false)
			return
		end
		if deferredQueued then return end
		deferredQueued = true
		C_Timer.After(0, function()
			deferredQueued = false
			WE.Apply(true)
		end)
	end

	function WE.Toggle()
		ForeverRecipesDB = ForeverRecipesDB or {}
		ForeverRecipesDB.expandedWindow = not (ForeverRecipesDB.expandedWindow == true) or nil
		WE.Apply(true)
	end

	function WE.Flush()
		if not pendingApply then return end
		local frame = _G.ProfessionsFrame
		if frame and frame:IsVisible() then
			WE.Apply(true)
		else
			pendingApply = nil
		end
	end

	function WE.Hook()
		if hooked then return end
		local frame = _G.ProfessionsFrame
		if not frame then return end
		hooked = true
		frame:HookScript("OnShow", ApplyOrQueue)
		HookWidthGuard(frame, function()
			local baseTotal = baseWidth[frame]
			return baseTotal and (baseTotal + DELTA_TOTAL) or nil
		end, false)
		if type(frame.SetTab) == "function" then
			hooksecurefunc(frame, "SetTab", ApplyOrQueue)
		end
		if type(frame.SetProfessionInfo) == "function" then
			hooksecurefunc(frame, "SetProfessionInfo", ApplyOrQueue)
		end
		if frame.BookPage then
			frame.BookPage:HookScript("OnShow", ApplyOrQueue)
		end
		if frame.CraftingPage then
			frame.CraftingPage:HookScript("OnShow", ApplyOrQueue)
			local list = frame.CraftingPage.RecipeList
			if list then
				HookWidthGuard(list, function()
					local listBase = baseWidth[list]
					return listBase and (listBase + DELTA_LEFT) or nil
				end, false)
			end
			local form = frame.CraftingPage.SchematicForm
			if form then
				HookWidthGuard(form, function()
					local formBase = baseWidth[form]
					return formBase and (formBase + DELTA_RIGHT) or nil
				end, false)
			end
			if form and type(form.Init) == "function" then
				hooksecurefunc(form, "Init", function(self)
					if WE.IsEnabled() and not (InCombatLockdown and InCombatLockdown()) then
						ApplyFormDescription(self, true)
					end
				end)
			end
			if form and form.Description then
				local desc = form.Description
				if type(desc.SetWidth) == "function" then
					hooksecurefunc(desc, "SetWidth", function()
						if applyingDesc or not WE.IsEnabled() or (InCombatLockdown and InCombatLockdown()) then return end
						ApplyFormDescription(form, true)
					end)
				end
				if type(desc.SetText) == "function" then
					hooksecurefunc(desc, "SetText", function()
						if applyingDesc or not WE.IsEnabled() or (InCombatLockdown and InCombatLockdown()) then return end
						ApplyFormDescription(form, true)
					end)
				end
			end
		end
		if frame:IsShown() and WE.IsEnabled() then
			ApplyOrQueue()
		end
	end
end
