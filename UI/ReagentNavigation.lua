-- ForeverRecipes | UI/ReagentNavigation.lua
-- Clickable reagent-to-recipe/vendor navigation (FR.navigation) and Back history stack
-- preserving selection, search, and filters across profession switches.

local ADDON, ns = ...
local L = ns.L
local FR, S, F = ns.FR, ns.state, ns.internal

----------------------------------------------------------------------
-- Reagent recipe navigation (no saved state or changes to list filters)
----------------------------------------------------------------------
do
	local navigation = { history = {}, generation = 0 }
	FR.navigation = navigation
	local vendorAvailability, vendorGroups = {}, {}
	local function AddReagentHint(text, tip)
		tip = tip or GameTooltip
		tip:AddLine(text, 0.2, 1, 0.2)
		if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(tip, tip:NumLines()) end
	end
	function navigation:HintText(itemID)
		if not itemID then return nil end
		local isGamepad = InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()
		if #self:Candidates(itemID) > 0 then
			return isGamepad and L["Select to open crafting recipe"] or L["Left-click to open crafting recipe"]
		end
		if self:HasVendors(itemID) then
			return isGamepad and L["Select to view vendors"] or L["Left-click to view vendors"]
		end
		return nil
	end
	function navigation:AppendTooltipHint(owner, itemID)
		if not (owner and itemID) then return end
		local parent = owner.GetParent and owner:GetParent()
		local ownTip = F.GetOwnTooltip and F.GetOwnTooltip()
		local tip
		if ownTip and ownTip.IsOwned and (ownTip:IsOwned(owner) or (parent and ownTip:IsOwned(parent))) then
			tip = ownTip
		elseif GameTooltip and GameTooltip.IsOwned and (GameTooltip:IsOwned(owner) or (parent and GameTooltip:IsOwned(parent))) then
			tip = GameTooltip
		end
		if tip then
			local hint = self:HintText(itemID)
			if hint then AddReagentHint(hint, tip); tip:Show() end
		end
	end
	local function VendorSide()
		return UnitFactionGroup("player") == "Horde" and "H" or "A"
	end
	local function VendorAllowed(seller, side)
		local npc = ns.Npcs and ns.Npcs[seller.npc]
		-- Only confirmed unlimited-stock offers receive generated copper prices.
		-- A source membership alone does not establish purchase availability.
		if not npc or type(seller.price) ~= "number" or seller.price <= 0 or
			not ns.Crafting.IsVendorSellerEligible(seller, side) then return false end
		for i = 3, #npc do
			local location = npc[i]
			if location[2] and type(location[3]) == "number" and type(location[4]) == "number" then return true end
		end
		return false
	end
	function navigation:InvalidateVendors()
		vendorAvailability, vendorGroups = {}, {}
	end
	function navigation:HasVendors(itemID)
		local side = VendorSide()
		local key = side .. ":" .. itemID
		if vendorAvailability[key] ~= nil then return vendorAvailability[key] end
		for _, seller in ipairs(ns.VendorSellers and ns.VendorSellers[itemID] or {}) do
			if VendorAllowed(seller, side) then vendorAvailability[key] = true; return true end
		end
		vendorAvailability[key] = false
		return false
	end
	function navigation:VendorGroup(itemID)
		local side = VendorSide()
		local key = side .. ":" .. itemID
		if vendorGroups[key] then return vendorGroups[key] end
		local group = { sourceType = "vendor", label = F.SourceGroupLabel("vendor"), lines = {} }
		local seen = {}
		for _, seller in ipairs(ns.VendorSellers and ns.VendorSellers[itemID] or {}) do
			if VendorAllowed(seller, side) and not seen[seller.npc] then
				seen[seller.npc] = true
				local npc = ns.Npcs and ns.Npcs[seller.npc]
				local name = npc and (F.LocalizedNpcName and F.LocalizedNpcName(seller.npc, npc[1]) or npc[1]) or (L["Vendor "] .. seller.npc)
				local faction = (npc and npc[2]) or seller.faction
				local locations = {}
				for i = 3, #(npc or {}) do
					local location = npc[i]
					if location[2] and type(location[3]) == "number" and type(location[4]) == "number" then
							local loc = { zone = location[1], mapID = location[2], x = location[3], y = location[4], approximate = location.approximate }
						local locationKey = loc.mapID .. ":" .. loc.x .. ":" .. loc.y
						if not locations[locationKey] then
							locations[locationKey] = true
							group.lines[#group.lines + 1] = { name = name, title = name, loc = loc, kind = "go", npcID = seller.npc, faction = faction,
								seller = seller }
						end
					end
				end
			end
		end
		table.sort(group.lines, function(a, b)
			local az, bz = a.loc and a.loc.zone or "", b.loc and b.loc.zone or ""
			if az ~= bz then return az < bz end
			if a.name ~= b.name then return a.name < b.name end
			local al, bl = a.loc or {}, b.loc or {}
			if (al.mapID or 0) ~= (bl.mapID or 0) then return (al.mapID or 0) < (bl.mapID or 0) end
			if (al.x or 0) ~= (bl.x or 0) then return (al.x or 0) < (bl.x or 0) end
			return (al.y or 0) < (bl.y or 0)
		end)
		vendorGroups[key] = group
		return group
	end
	function navigation:OpenVendors(owner, itemID)
		if not self:HasVendors(itemID) then return false end
		local snapshot = F.Proximity:Snapshot()
		local rows = F.Proximity:Order(self:VendorGroup(itemID).lines, snapshot, true, true)
		local linked = F.IsLinkedView and F.IsLinkedView()
		for i, row in ipairs(rows) do
			local amount, quantity = ns.Crafting.ReagentVendorOffer(itemID, row.seller, linked)
			local price = ns.Crafting.GoldIcons(amount)
			if quantity > 1 then price = price .. " / " .. quantity end
			rows[i] = { name = row.name, title = row.title, loc = row.loc, kind = row.kind, npcID = row.npcID,
				faction = row.faction, extra = price, price = amount, quantity = quantity }
		end
		local subtitle = F.Proximity:Summary(#rows, "vendor", snapshot)
		F.ShowDestinationMenu(owner, { sourceType = "vendor", label = F.SourceGroupLabel("vendor"), lines = rows, subtitle = subtitle }, true)
		return true
	end
	local professionSpells = { [164] = 2018, [165] = 2108, [171] = 2259, [185] = 2550,
		[182] = 2366, [186] = 2575, [197] = 3908, [202] = 4036, [333] = 7411, [356] = 7620, [393] = 8613, [129] = 3273, [40] = 2842 }
	local filterKeys = { "RecipeItemNameFilter", "OnlyShowMakeableRecipes", "OnlyShowSkillUpRecipes",
		"OnlyShowFirstCraftRecipes", "ShowLearned" }
	function navigation:CaptureFilters()
		local filters = {}
		for _, key in ipairs(filterKeys) do
			local get, set = C_TradeSkillUI["Get" .. key], C_TradeSkillUI["Set" .. key]
			if get and set then
				local ok, value = pcall(get)
				if ok then filters[key] = value end
			end
		end
		if FR.RecipeFilters and FR.RecipeFilters.CaptureRanges then filters.ForeverRanges = FR.RecipeFilters.CaptureRanges() end
		filters.ForeverSortLine = S.currentLine
		filters.ForeverLearnedCategoriesFirst = F.LearnedCategoriesFirst and F.LearnedCategoriesFirst() or false
		filters.ForeverIgnoreVendorReagents = ForeverRecipesDB and ForeverRecipesDB.ignoreVendorReagents == true or false
		filters.ForeverOnlyMySpecialization = ForeverRecipesDB and ForeverRecipesDB.onlyMySpecialization == true or false
		filters.ForeverOnlyCraftsmansWrits = ForeverRecipesDB and ForeverRecipesDB.onlyCraftsmansWrits == true or false
		filters.ForeverOnlyMakeable = F.OnlyShowMakeableRecipes and F.OnlyShowMakeableRecipes() or false
		filters.ForeverOnlySkillUp = F.OnlyShowSkillUpRecipes and F.OnlyShowSkillUpRecipes() or false
		return filters
	end
	function navigation:RestoreFilters(filters)
		if filters and filters.ForeverOnlyMakeable ~= nil and F.SetOnlyShowMakeableRecipes then
			F.SetOnlyShowMakeableRecipes(filters.ForeverOnlyMakeable)
		end
		if filters and filters.ForeverOnlySkillUp ~= nil and F.SetOnlyShowSkillUpRecipes then
			F.SetOnlyShowSkillUpRecipes(filters.ForeverOnlySkillUp)
		end
		if filters and filters.ForeverOnlyCraftsmansWrits ~= nil then
			ForeverRecipesDB = ForeverRecipesDB or {}
			ForeverRecipesDB.onlyCraftsmansWrits = filters.ForeverOnlyCraftsmansWrits or nil
		end
		if filters and filters.ForeverOnlyMySpecialization ~= nil then
			ForeverRecipesDB = ForeverRecipesDB or {}
			ForeverRecipesDB.onlyMySpecialization = filters.ForeverOnlyMySpecialization or nil
		end
		if filters and filters.ForeverIgnoreVendorReagents ~= nil then
			ForeverRecipesDB = ForeverRecipesDB or {}
			ForeverRecipesDB.ignoreVendorReagents = filters.ForeverIgnoreVendorReagents or nil
			if FR.MaterialFilter then FR.MaterialFilter.Sync() end
		end
		if filters and filters.ForeverLearnedCategoriesFirst ~= nil and F.SetLearnedCategoriesFirst then
			F.SetLearnedCategoriesFirst(filters.ForeverLearnedCategoriesFirst, filters.ForeverSortLine)
		end
		if filters and filters.ForeverRanges and FR.RecipeFilters and FR.RecipeFilters.RestoreRanges then
			FR.RecipeFilters.RestoreRanges(filters.ForeverRanges)
		end
		local searchBox = FR.page and FR.page.RecipeList and FR.page.RecipeList.SearchBox
		local emptySearchBox = searchBox and searchBox.GetText and searchBox:GetText() == ""
		for key, value in pairs(filters or {}) do
			local get, set = C_TradeSkillUI["Get" .. key], C_TradeSkillUI["Set" .. key]
			if get and set then
				if key == "RecipeItemNameFilter" and emptySearchBox and value ~= "" then
					-- Blizzard cleared the visible SearchBox (e.g. via OpenRecipe on a profession
					-- switch); never re-apply a hidden name filter behind an empty SearchBox.
					local ok, current = pcall(get)
					if ok and current ~= "" then pcall(set, "") end
				else
					local ok, current = pcall(get)
					if ok and current ~= value then pcall(set, value) end
				end
			end
		end
	end
	local function ProfessionNames()
		local names = {}
		if GetProfessions and GetProfessionInfo then
			for _, index in pairs({ GetProfessions() }) do
				local name, _, _, _, _, _, line = GetProfessionInfo(index)
				if line then names[line] = name end
			end
		end
		return names
	end
	function navigation:Candidates(itemID)
		local recipes = ns.Crafting.OutputRecipes(itemID)
		if #recipes == 0 then return {} end
		local candidates, names = {}, ProfessionNames()
		for _, recipe in ipairs(recipes) do
			local line = recipe.data[1]
			if line == S.currentLine or (not F.IsLinkedView() and
				(names[line] or (professionSpells[line] and F.SpellKnown(professionSpells[line])))) then
				local info = F.BuildRecipeInfo(recipe.id, recipe.data)
				local learned = F.SpellKnown(recipe.id) or false
				if line == S.currentLine and C_TradeSkillUI.GetRecipeInfo then
					local ok, real = pcall(C_TradeSkillUI.GetRecipeInfo, recipe.id)
					if ok and real then learned = real.learned == true end
				end
				local spell = professionSpells[line] and C_Spell.GetSpellInfo(professionSpells[line])
				candidates[#candidates + 1] = { id = recipe.id, line = line, name = info.name,
					profession = names[line] or (spell and spell.name) or tostring(line), learned = learned }
			end
		end
		table.sort(candidates, function(a, b)
			if (a.line == S.currentLine) ~= (b.line == S.currentLine) then return a.line == S.currentLine end
			if a.learned ~= b.learned then return a.learned end
			if a.name ~= b.name then return a.name < b.name end
			return a.id < b.id
		end)
		return candidates
	end
	local function SecureTargetForItem(itemID)
		if not (itemID and FR.ScrollList and FR.ScrollList.GetNativeButton) then return nil, nil end
		local candidates = navigation:Candidates(itemID)
		if #candidates ~= 1 then return nil, nil end
		local target = candidates[1]
		if target.line ~= S.currentLine or not target.learned then return nil, nil end
		local nativeBtn = FR.ScrollList.GetNativeButton(target.id)
		if not nativeBtn then return nil, nil end
		return target, nativeBtn
	end
	local function BindSecureButton(btn, nativeBtn)
		if not btn or (InCombatLockdown and InCombatLockdown()) then return end
		if btn.SetAttribute then
			if nativeBtn then
				btn:SetAttribute("type1", "click")
				btn:SetAttribute("clickbutton1", nativeBtn)
			else
				btn:SetAttribute("type1", nil)
				btn:SetAttribute("clickbutton1", nil)
			end
		end
	end
	local function PositionOverlayToTarget(overlay, parent, target, secondary)
		if not (overlay and parent and target) or (InCombatLockdown and InCombatLockdown()) then return false end
		local pL = parent.GetLeft and parent:GetLeft()
		local pT = parent.GetTop and parent:GetTop()
		if not (pL and pT) then return false end
		local pScale = (parent.GetEffectiveScale and parent:GetEffectiveScale()) or 1
		if pScale <= 0 then pScale = 1 end
		local minL, maxR, maxT, minB
		local function Include(region)
			if not region then return end
			local rL = region.GetLeft and region:GetLeft()
			local rT = region.GetTop and region:GetTop()
			local rW = region.GetWidth and region:GetWidth()
			local rH = region.GetHeight and region:GetHeight()
			if not (rL and rT and rW and rH and rW > 0 and rH > 0) then return end
			local rScale = (region.GetEffectiveScale and region:GetEffectiveScale()) or pScale
			local l, t = rL * rScale, rT * rScale
			local r, b = (rL + rW) * rScale, (rT - rH) * rScale
			if not minL or l < minL then minL = l end
			if not maxR or r > maxR then maxR = r end
			if not maxT or t > maxT then maxT = t end
			if not minB or b < minB then minB = b end
		end
		Include(target)
		if secondary then Include(secondary) end
		if not (minL and maxR and maxT and minB) then return false end
		local x = (minL - pL * pScale) / pScale
		local y = (maxT - pT * pScale) / pScale
		local w = math.max(1, (maxR - minL) / pScale)
		local h = math.max(1, (maxT - minB) / pScale)
		if overlay.frPosParent ~= parent or overlay.frPosX ~= x or overlay.frPosY ~= y
			or overlay.frPosW ~= w or overlay.frPosH ~= h then
			overlay.frPosParent, overlay.frPosX, overlay.frPosY, overlay.frPosW, overlay.frPosH = parent, x, y, w, h
			overlay:ClearAllPoints()
			overlay:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
			overlay:SetSize(w, h)
		end
		return true
	end
	local function ReagentHitVisible(button)
		if not (button and button:IsVisible()) then return false end
		local inDetail = S.panel and button:GetParent() == S.panel
		if inDetail then return S.panel:IsShown() end
		if S.panel and S.panel:IsShown() then return false end
		if FR.GatheringPanel and FR.GatheringPanel.Selected and FR.GatheringPanel.Selected() then return false end
		return true
	end
	function navigation:SyncSecureTargets()
		if InCombatLockdown and InCombatLockdown() then return end
		if self.pendingHitBinds then
			for button, pending in pairs(self.pendingHitBinds) do
				self.pendingHitBinds[button] = nil
				if not (self.boundButtons and self.boundButtons[button]) then
					self:Bind(button, pending.resolve, pending.name)
				end
			end
		end
		if self.back then
			local target = self.history[#self.history]
			local nativeBtn = target and target.line == S.currentLine
				and FR.ScrollList and FR.ScrollList.GetNativeButton
				and FR.ScrollList.GetNativeButton(target.id) or nil
			self.back.frNativeTarget = nativeBtn and target or nil
			BindSecureButton(self.back, nativeBtn)
		end
		if self.boundButtons then
			for button, hit in pairs(self.boundButtons) do
				local visible = ReagentHitVisible(button)
				if visible then
					local hitParent = hit:GetParent()
					PositionOverlayToTarget(hit, hitParent, button, hit.frNameRegion)
					if hit.SetFrameLevel then
						local btnLvl = button.GetFrameLevel and button:GetFrameLevel() or 10
						local parLvl = hitParent and hitParent.GetFrameLevel and hitParent:GetFrameLevel() or 10
						hit:SetFrameLevel(math.max(btnLvl + 2, parLvl + 4))
					end
				end
				hit:SetShown(visible)
				local getID = self.reagentResolvers and self.reagentResolvers[button]
				local itemID = visible and getID and getID()
				local target, nativeBtn = SecureTargetForItem(itemID)
				hit.frNativeTarget = target
				BindSecureButton(hit, nativeBtn)
			end
		end
		if self.gamepadButtons then
			for button, gpHit in pairs(self.gamepadButtons) do
				local visible = ReagentHitVisible(button)
				if visible then
					PositionOverlayToTarget(gpHit, gpHit:GetParent(), button)
				end
				gpHit:SetShown(visible)
				local getID = self.reagentResolvers and self.reagentResolvers[button]
				local itemID = visible and getID and getID()
				local target, nativeBtn = SecureTargetForItem(itemID)
				gpHit.frNativeTarget = target
				BindSecureButton(gpHit, nativeBtn)
				gpHit.OnSmartNavClick = nativeBtn and nil or gpHit.frAddonSmartNavClick
			end
		end
	end
	local function IsModifiedMouseClick()
		return (IsModifiedClick and IsModifiedClick()) or
			(IsShiftKeyDown and IsShiftKeyDown()) or (IsControlKeyDown and IsControlKeyDown()) or
			(IsAltKeyDown and IsAltKeyDown())
	end
	function navigation:BeginNativeJump(owner, mouseButton, isBack)
		if mouseButton ~= "LeftButton" or (not isBack and IsModifiedMouseClick()) then
			self.pendingNativeJump = nil
			return
		end
		local target = owner and owner.frNativeTarget
		if not target then
			self.pendingNativeJump = nil
			return
		end
		if isBack then
			local top = self.history[#self.history]
			if not (top and top.id == target.id and top.line == target.line) then
				self.pendingNativeJump = nil
				return
			end
		end
		local origin = not isBack and S.currentSpell and ns.Recipes[S.currentSpell]
			and { id = S.currentSpell, line = ns.Recipes[S.currentSpell][1] } or nil
		self.generation = self.generation + 1
		self.pending = nil
		self.selected = nil
		self.pendingAsyncOpen = nil
		self.pendingNativeJump = { target = target, origin = origin, isBack = isBack == true }
		self.selecting = true
	end
	function navigation:CompleteNativeJump(target, isBack, savedOrigin)
		local page = FR.page
		if not page or not target then
			self.selecting = nil
			return
		end
		local origin = savedOrigin
		if not isBack and not origin and S.currentSpell and ns.Recipes[S.currentSpell] then
			origin = { id = S.currentSpell, line = ns.Recipes[S.currentSpell][1] }
		end
		self.generation = self.generation + 1
		self.pending = nil
		self.pendingAsyncOpen = nil
		self.selecting = true
		local hadOverlay = (S.panel and S.panel:IsShown())
			or (FR.GatheringPanel and FR.GatheringPanel.Selected and FR.GatheringPanel.Selected())
		local hadPanel = S.panel and S.panel:IsShown()
		if FR.GatheringPanel then FR.GatheringPanel.Hide(page, true) end
		local targetInfo = target and target.id and C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(target.id) or nil
		if hadPanel then F.HideForeverPanel(page, targetInfo) end
		S.currentSpell = target.id
		self.pendingFocusRecipe = target.id
		self.pendingFocusLine = target.line
		if FR.ScrollList and FR.ScrollList.ScrollToRecipe then
			if FR.ScrollList.ScrollToRecipe(target.id) then
				self.pendingFocusRecipe = nil
				self.pendingFocusLine = nil
			end
			if C_Timer and C_Timer.After then
				local focusID = target.id
				C_Timer.After(0, function()
					if (S.currentSpell == focusID or self.pendingFocusRecipe == focusID)
						and FR.ScrollList and FR.ScrollList.ScrollToRecipe then
						if FR.ScrollList.ScrollToRecipe(focusID) and self.pendingFocusRecipe == focusID then
							self.pendingFocusRecipe = nil
							self.pendingFocusLine = nil
						end
					end
				end)
			end
		elseif FR.ScrollList and FR.ScrollList.SetSelectedRecipe then
			FR.ScrollList.SetSelectedRecipe(target.id)
		end
		local info = page.SchematicForm and page.SchematicForm.GetRecipeInfo and page.SchematicForm:GetRecipeInfo()
		if FR.ScrollList and FR.ScrollList.SetUserSelected then
			FR.ScrollList.SetUserSelected(target.id, info)
		end
		if hadOverlay and info then
			if FR.Favorites and FR.Favorites.UpdateDetails then FR.Favorites.UpdateDetails(page, info) end
			if F.UpdateEnchantTarget then F.UpdateEnchantTarget(page) end
			self:BindNative(page)
		end
		FR.RefreshDiagnosticDetails(page, info)
		self.selecting = nil
		-- Blizzard's native SchematicForm owns learned recipe persistence across Init;
		-- leaving navigation.selected set can yank back to an older recipe on later Init ticks.
		self.selected = nil
		if isBack then
			table.remove(self.history)
		elseif origin and (origin.line ~= target.line or origin.id ~= target.id) then
			self.history[#self.history + 1] = origin
		end
		self:UpdateBack()
		self:SyncSecureTargets()
	end
	function navigation:UpdateBack()
		local page = FR.page
		if not page then return end
		local inCombat = InCombatLockdown and InCombatLockdown()
		if not self.back then
			if inCombat then return end
			local okBtn, button = pcall(CreateFrame, "Button", nil, page, "SecureActionButtonTemplate, UIPanelButtonTemplate")
			if not (okBtn and button) then
				okBtn, button = pcall(CreateFrame, "Button", nil, page, "UIPanelButtonTemplate")
			end
			if not (okBtn and button) then button = CreateFrame("Button", nil, page) end
			button:SetSize(60, 18)
			-- The upper-left inset above the recipe title leaves the native target untouched.
			button:SetPoint("TOPLEFT", page.SchematicForm, "TOPLEFT", 22, 0)
			button:SetText(L["< Back"])
			button:RegisterForClicks("LeftButtonUp")
			if button.SetAttribute then
				button:SetAttribute("useOnKeyDown", false)
			end
			button:SetScript("PreClick", function(owner, mouseButton)
				self:BeginNativeJump(owner, mouseButton, true)
			end)
			button:SetScript("PostClick", function(owner)
				local jump = self.pendingNativeJump
				self.pendingNativeJump = nil
				if jump then
					self:CompleteNativeJump(jump.target, true, jump.origin)
					return
				end
				self.selecting = nil
				local target = self.history[#self.history]
				if not target then return end
				if owner.frNativeTarget and owner.frNativeTarget.id == target.id and owner.frNativeTarget.line == target.line then
					self:CompleteNativeJump(target, true)
					return
				end
				self:Go(target, true)
			end)
			self.back = button
		end
		local wasShown = self.back:IsShown()
		if not inCombat then
			local formLevel = page.SchematicForm and page.SchematicForm.GetFrameLevel and page.SchematicForm:GetFrameLevel() or 10
			local panelLevel = S.panel and S.panel.GetFrameLevel and S.panel:GetFrameLevel() or formLevel
			if self.back.SetFrameLevel then
				self.back:SetFrameLevel(math.max(formLevel + 25, panelLevel + 10))
			end
			self.back:SetShown(#self.history > 0)
			self.back:SetEnabled(not self.pending)
			local target = self.history[#self.history]
			local nativeBtn = target and target.line == S.currentLine
				and FR.ScrollList and FR.ScrollList.GetNativeButton
				and FR.ScrollList.GetNativeButton(target.id) or nil
			self.back.frNativeTarget = nativeBtn and target or nil
			BindSecureButton(self.back, nativeBtn)
		end
		if wasShown ~= self.back:IsShown() and not inCombat then
			if F.RefreshProfessionsSmartNav then
				F.RefreshProfessionsSmartNav()
			elseif InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()
				and _G.SmartNavigation and type(_G.SmartNavigation.RefreshButtonGroups) == "function"
				and _G.ProfessionsFrame and _G.ProfessionsFrame:IsVisible() then
				pcall(_G.SmartNavigation.RefreshButtonGroups, _G.SmartNavigation, _G.ProfessionsFrame)
			end
		end
	end
	function navigation:Clear()
		self.generation = self.generation + 1
		self.pending, self.selected = nil, nil
		self.pendingAsyncOpen = nil
		self.pendingFocusRecipe, self.pendingFocusLine = nil, nil
		self.history = {}
		self:UpdateBack()
	end
	function navigation:Select(target)
		local page = FR.page
		if not page or not page:IsVisible() or S.currentLine ~= target.line then return false end
		local info
		local provider = page.RecipeList.ScrollBox:GetDataProvider()
		if provider then
			for _, node in provider:EnumerateEntireRange() do
				local data = node:GetData()
				if data and data.recipeInfo and data.recipeInfo.recipeID == target.id then info = data.recipeInfo; break end
			end
		end
		if not info then
			info = F.BuildRecipeInfo(target.id, ns.Recipes[target.id])
		end
		-- Never call Blizzard's page:SelectRecipe from addon Lua (taints SchematicForm.currentRecipeInfo
		-- and propagates into ContainerFrameSettingsManager.bagsShown / BankPanel.bankType).
		self.selecting = true
		local keepSelected = false
		local ok = pcall(function()
			local current = page.SchematicForm and page.SchematicForm.GetRecipeInfo and page.SchematicForm:GetRecipeInfo()
			local targetLearned = (current and current.recipeID == target.id and current.learned == true)
				or (info and info.learned == true) or target.learned == true or F.SpellKnown(target.id)
			local hadPanel = S.panel and S.panel:IsShown()
			self.pendingFocusRecipe = target.id
			self.pendingFocusLine = target.line
			local usingAsyncOpen = false
			if current and current.recipeID == target.id and targetLearned then
				if FR.GatheringPanel then FR.GatheringPanel.Hide(page, true) end
				F.HideForeverPanel(page, current)
				S.currentSpell = target.id
				if hadPanel then
					if FR.Favorites and FR.Favorites.UpdateDetails then FR.Favorites.UpdateDetails(page, current) end
					if F.UpdateEnchantTarget then F.UpdateEnchantTarget(page) end
					self:BindNative(page)
				end
				FR.RefreshDiagnosticDetails(page, current)
			elseif targetLearned and C_TradeSkillUI and type(C_TradeSkillUI.OpenRecipe) == "function" then
				if FR.GatheringPanel then FR.GatheringPanel.Hide(page, true) end
				local targetInfo = C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(target.id) or nil
				F.HideForeverPanel(page, targetInfo)
				S.currentSpell = target.id
				usingAsyncOpen = true
				local savedSearch = F.RecipeSearchText and F.RecipeSearchText(page) or ""
				local token = { id = target.id, line = target.line, savedSearch = savedSearch }
				self.pendingAsyncOpen = token
				local hydrated = FR.FlushSearchNativeHydrate and FR.FlushSearchNativeHydrate(page) or false
				pcall(C_TradeSkillUI.OpenRecipe, target.id)
				if C_Timer and C_Timer.After then
					local openID, openLine = target.id, target.line
					local fallbackSource = targetInfo or info
					local function VerifyOpen(allowRetry)
						if self.pendingAsyncOpen ~= token then return end
						if not (page and page:IsVisible()) or S.currentLine ~= openLine then
							self.pendingAsyncOpen = nil
							return
						end
						if self.pending or (S.panel and S.panel:IsShown()) then return end
						if FR.GatheringPanel and FR.GatheringPanel.Selected and FR.GatheringPanel.Selected() then
							self.pendingAsyncOpen = nil
							return
						end
						local cur = page.SchematicForm and page.SchematicForm.GetRecipeInfo and page.SchematicForm:GetRecipeInfo()
						if cur and cur.recipeID == openID then
							self.pendingAsyncOpen = nil
							return
						end
						if allowRetry then
							S.currentSpell = openID
							pcall(C_TradeSkillUI.OpenRecipe, openID)
							C_Timer.After(0.6, function() VerifyOpen(false) end)
							return
						end
						self.pendingAsyncOpen = nil
						local fallbackInfo = (C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo
							and select(2, pcall(C_TradeSkillUI.GetRecipeInfo, openID))) or fallbackSource
						if fallbackInfo then
							self.selecting = true
							self.selected = { id = openID, line = openLine }
							F.ShowForeverRecipe(page, fallbackInfo)
							FR.RefreshDiagnosticDetails(page, fallbackInfo)
							self.selecting = nil
							self:UpdateBack()
							self:SyncSecureTargets()
						end
					end
					-- Wait for Blizzard's OPEN_RECIPE_RESPONSE round-trip before retrying or falling back.
					C_Timer.After(hydrated and 0.15 or 0.6, function() VerifyOpen(hydrated) end)
				end
			else
				self.pendingAsyncOpen = nil
				keepSelected = true
				if FR.GatheringPanel then FR.GatheringPanel.Hide(page) end
				S.currentSpell = info and info.recipeID or target.id
				F.ShowForeverRecipe(page, info)
				FR.RefreshDiagnosticDetails(page, info)
			end
			if FR.ScrollList and FR.ScrollList.ScrollToRecipe then
				if FR.ScrollList.ScrollToRecipe(target.id) and not usingAsyncOpen then
					self.pendingFocusRecipe = nil
					self.pendingFocusLine = nil
				end
				if C_Timer and C_Timer.After then
					local focusID = target.id
					C_Timer.After(0, function()
						if (S.currentSpell == focusID or self.pendingFocusRecipe == focusID)
							and FR.ScrollList and FR.ScrollList.ScrollToRecipe then
							if FR.ScrollList.ScrollToRecipe(focusID) and self.pendingFocusRecipe == focusID and not usingAsyncOpen then
								self.pendingFocusRecipe = nil
								self.pendingFocusLine = nil
							end
						end
					end)
				end
			elseif FR.ScrollList and FR.ScrollList.SetSelectedRecipe then
				FR.ScrollList.SetSelectedRecipe(target.id)
			end
			if FR.ScrollList and FR.ScrollList.SetUserSelected then
				FR.ScrollList.SetUserSelected(target.id, info)
			end
		end)
		self.selecting = nil
		if not ok then return false end
		self.selected = keepSelected and { id = target.id, line = target.line } or nil
		return true
	end
	function navigation:Complete(request)
		if self.pending ~= request or S.currentLine ~= request.target.line then return end
		if not self:Select(request.target) then
			self.pending = nil
			self:UpdateBack()
			F.Print(L["Could not open the reagent recipe."])
			return
		end
		self.pending = nil
		self.generation = self.generation + 1
		if request.back then
			table.remove(self.history)
		elseif request.origin then
			self.history[#self.history + 1] = request.origin
		end
		self:UpdateBack()
	end
	function navigation:ProfessionTab(line)
		local frame = _G.ProfessionsFrame
		for _, tab in ipairs(frame and frame.rightProfessionTabs or {}) do
			if tab.skillLine == line and tab:IsShown() and type(tab.OnClick) == "function" then return tab end
		end
	end
	function navigation:Go(target, back)
		local data = target and ns.Recipes[target.id]
		if self.pending or not data then return end
		local isLearned = target.learned == true or F.SpellKnown(target.id)
		-- Reagent clicks and Back both resolve the destination from its recipe ID.
		-- A window's cached profession is not authoritative during a switch.
		target = { id = target.id, line = data[1], learned = isLearned }
		if target.line == S.currentLine and target.id == S.currentSpell then
			if back then table.remove(self.history); self:UpdateBack() end
			return
		end
		local switching = target.line ~= S.currentLine
		local tab = switching and self:ProfessionTab(target.line)
		local canOpenRecipe = isLearned and C_TradeSkillUI and type(C_TradeSkillUI.OpenRecipe) == "function"
		if switching and (F.IsLinkedView() or (not canOpenRecipe and not tab and not C_TradeSkillUI.OpenTradeSkill) or
			(InCombatLockdown and InCombatLockdown())) then
			F.Print(L["Cannot switch professions for this reagent right now."])
			return
		end
		self.generation = self.generation + 1
		local request = { target = target, back = back, filters = switching and self:CaptureFilters() or nil,
			origin = S.currentSpell and ns.Recipes[S.currentSpell] and { id = S.currentSpell, line = ns.Recipes[S.currentSpell][1] } }
		self.pending = request
		self.pendingFocusRecipe = target.id
		self.pendingFocusLine = target.line
		if not switching then self:Complete(request); return end
		-- For learned recipes in another profession, C_TradeSkillUI.OpenRecipe switches
		-- professions and selects the recipe natively in Blizzard's untainted SchematicForm
		-- (real Create/Create All controls, zero addon SelectRecipe taint).
		-- For unlearned targets (or fallback), Forever's side tabs cast the profession spell.
		local ok, result
		if canOpenRecipe then
			request.usingOpenRecipe = true
			ok, result = pcall(C_TradeSkillUI.OpenRecipe, target.id)
		end
		if not ok or result == false then
			request.usingOpenRecipe = nil
			if tab then ok, result = pcall(tab.OnClick, tab)
			else ok, result = pcall(C_TradeSkillUI.OpenTradeSkill, target.line) end
		end
		if not ok or result == false then
			if self.pending == request then self.pending = nil end
			self:UpdateBack()
			F.Print(L["Could not switch to the reagent's profession."])
			return
		end
		-- Keep the clicked button enabled until the profession action is dispatched.
		-- Pending already prevents a duplicate request during the click callback.
		self:UpdateBack()
		-- Init may run synchronously or later. Its deferred callback completes the request.
		C_Timer.After(5, function()
			if self.pending == request then
				self.pending = nil
				self:UpdateBack()
				F.Print(L["The reagent's profession did not become available. Try again."])
			end
		end)
	end
	function navigation:Open(owner, itemID)
		local candidates = self:Candidates(itemID)
		if #candidates == 0 then return self:OpenVendors(owner, itemID) end
		if #candidates == 1 then self:Go(candidates[1]); return true end
		local lines = {}
		for _, candidate in ipairs(candidates) do
			local target = candidate
			lines[#lines + 1] = {name = target.name, extra = target.profession .. " (" ..
				(target.learned and L["Learned"] or L["Missing"]) .. ")", callback = function() self:Go(target) end}
		end
		FR.DestinationPicker:Open(owner, {label = L["Craft reagent"], lines = lines})
		return true
	end
	local reagentResolvers = setmetatable({}, { __mode = "k" })
	local reagentClickScript = setmetatable({}, { __mode = "k" })
	local reagentEnterScript = setmetatable({}, { __mode = "k" })
	local reagentNameHits = setmetatable({}, { __mode = "k" })
	local reagentGamepadHits = setmetatable({}, { __mode = "k" })
	navigation.reagentResolvers = reagentResolvers
	navigation.boundButtons = reagentNameHits
	navigation.gamepadButtons = reagentGamepadHits
	navigation.pendingHitBinds = setmetatable({}, { __mode = "k" })
	function navigation:Bind(button, resolve, name)
		if not button or not button.HookScript then return end
		reagentResolvers[button] = resolve
		-- Native SchematicForm:Init calls SetScript on reused slots, which clears
		-- prior HookScripts. Re-attach post-hooks whenever Blizzard installs a new script.
		local curClick = button.GetScript and button:GetScript("OnClick")
		if curClick ~= reagentClickScript[button] or not reagentClickScript[button] then
			button:HookScript("OnClick", function(owner, mouseButton)
				local modified = (IsModifiedClick and IsModifiedClick()) or
					(IsShiftKeyDown and IsShiftKeyDown()) or (IsControlKeyDown and IsControlKeyDown()) or
					(IsAltKeyDown and IsAltKeyDown())
				local getID = reagentResolvers[owner]
				local itemID = getID and getID()
				if mouseButton == "LeftButton" and not modified and itemID then
					self:Open(owner, itemID)
				end
			end)
			reagentClickScript[button] = button.GetScript and button:GetScript("OnClick") or true
		end
		local curEnter = button.GetScript and button:GetScript("OnEnter")
		if curEnter ~= reagentEnterScript[button] or not reagentEnterScript[button] then
			button:HookScript("OnEnter", function(owner)
				self.enterHintRan = true
				local getID = reagentResolvers[owner]
				local itemID = getID and getID()
				if itemID then self:AppendTooltipHint(owner, itemID) end
			end)
			reagentEnterScript[button] = button.GetScript and button:GetScript("OnEnter") or true
		end
		if not reagentNameHits[button] then
			if InCombatLockdown and InCombatLockdown() then
				self.pendingHitBinds[button] = { resolve = resolve, name = name }
			else
				self.pendingHitBinds[button] = nil
				-- Parent SecureActionButtonTemplate to FR.page (never S.panel) and position over
				-- BOTH the reagent icon (`button`) and its text label (`name`) via numeric offsets:
				-- clicking either icon or name runs Blizzard's secure click path into nativeBtn,
				-- avoids anchoring a protected frame inside SchematicForm.Reagents, and keeps
				-- S.panel unprotected so unlearned previews can show/hide freely during combat.
				local btnParent = button.GetParent and button:GetParent()
				local hitParent = FR.page or UIParent
				local okHit, hit = pcall(CreateFrame, "Button", nil, hitParent, "SecureActionButtonTemplate")
				if not (okHit and hit) then hit = CreateFrame("Button", nil, hitParent) end
				hit.frNameRegion = name
				if not PositionOverlayToTarget(hit, hitParent, button, name) and C_Timer and C_Timer.After then
					C_Timer.After(0, function()
						if FR.navigation and FR.navigation.SyncSecureTargets then FR.navigation:SyncSecureTargets() end
					end)
				end
				hit:SetFrameLevel((button.GetFrameLevel and button:GetFrameLevel() or 10) + 2)
				hit:RegisterForClicks("LeftButtonUp", "RightButtonUp")
				if hit.SetAttribute then
					hit:SetAttribute("useOnKeyDown", false)
					hit:SetAttribute("shift-type1", "")
					hit:SetAttribute("ctrl-type1", "")
					hit:SetAttribute("alt-type1", "")
				end
				-- Keep the name-text hit area clickable by mouse, but hide it from
				-- SmartNavigation so each reagent has only one focus target on Gamepad.
				if type(SmartNavigation_MarkFrameIgnored) == "function" then
					pcall(SmartNavigation_MarkFrameIgnored, hit)
				end
				hit:SetScript("PreClick", function(owner, mouseButton)
					if not ReagentHitVisible(button) then
						self.pendingNativeJump = nil
						return
					end
					self:BeginNativeJump(owner, mouseButton, false)
				end)
				hit:SetScript("PostClick", function(owner, mouseButton)
					local jump = self.pendingNativeJump
					self.pendingNativeJump = nil
					if jump then
						self:CompleteNativeJump(jump.target, false, jump.origin)
						return
					end
					if not ReagentHitVisible(button) then
						self.selecting = nil
						return
					end
					self.selecting = nil
					local modified = IsModifiedMouseClick()
					if mouseButton == "LeftButton" and not modified then
						if owner.frNativeTarget then
							self:CompleteNativeJump(owner.frNativeTarget, false)
							return
						end
						local getID = reagentResolvers[button]
						local itemID = getID and getID()
						if itemID and self:Open(button, itemID) then return end
					end
					local nativeClick = button:GetScript("OnClick")
					if nativeClick then return nativeClick(button, mouseButton) end
				end)
				hit:SetScript("OnEnter", function()
					if not ReagentHitVisible(button) then return end
					self.enterHintRan = false
					local enter = button:GetScript("OnEnter")
					if enter then enter(button) end
					if not self.enterHintRan then
						local getID = reagentResolvers[button]
						local itemID = getID and getID()
						if itemID then self:AppendTooltipHint(button, itemID) end
					end
				end)
				hit:SetScript("OnLeave", function()
					local leave = button:GetScript("OnLeave")
					if leave then leave(button) end
				end)
				local function SyncHitVis()
					if not (InCombatLockdown and InCombatLockdown()) then
						local vis = ReagentHitVisible(button)
						if vis then
							PositionOverlayToTarget(hit, hitParent, button, hit.frNameRegion)
							if hit.SetFrameLevel then
								local btnLvl = button.GetFrameLevel and button:GetFrameLevel() or 10
								local parLvl = hitParent and hitParent.GetFrameLevel and hitParent:GetFrameLevel() or 10
								hit:SetFrameLevel(math.max(btnLvl + 2, parLvl + 4))
							end
						end
						hit:SetShown(vis)
					end
				end
				button:HookScript("OnShow", SyncHitVis)
				button:HookScript("OnHide", SyncHitVis)
				if btnParent and btnParent ~= hitParent and btnParent.HookScript then
					btnParent:HookScript("OnShow", SyncHitVis)
					btnParent:HookScript("OnHide", SyncHitVis)
				end
				reagentNameHits[button] = hit
				hit:SetShown(ReagentHitVisible(button))
			end
		end
		if reagentNameHits[button] and not (InCombatLockdown and InCombatLockdown()) then
			local hit = reagentNameHits[button]
			hit.frNameRegion = name
			local visible = ReagentHitVisible(button)
			if visible then PositionOverlayToTarget(hit, hit:GetParent(), button, name) end
			hit:SetShown(visible)
			local target, nativeBtn = SecureTargetForItem(visible and resolve and resolve())
			hit.frNativeTarget = target
			BindSecureButton(hit, nativeBtn)
		end
	end
	function navigation:GetGamepadReagentButton(slotButton)
		return slotButton and reagentGamepadHits[slotButton] or nil
	end
	-- Blizzard's enchant flyout is built from our tainted recipe. Focusing one of its buttons
	-- (mouse or D-pad) runs a Lua IsEnabled that reads a tainted field, tainting every gamepad
	-- binding group. In Gamepad UI, choose the target from our own picker instead.
	local enchantGamepadHit, enchantSlotForm, enchantPickerGen = nil, nil, 0
	local function EnchantAllocationsModified(form)
		local mixin = ProfessionsRecipeSchematicFormMixin
		if mixin and mixin.Event and form and form.TriggerEvent then
			form:TriggerEvent(mixin.Event.AllocationsModified)
		end
	end
	local function ClearEnchantTarget(form, slot)
		if not (form and form.transaction and slot) then return end
		if form.transaction.ClearEnchantAllocations then form.transaction:ClearEnchantAllocations() end
		if slot.ClearReagent then slot:ClearReagent() end
		EnchantAllocationsModified(form)
	end
	local function FormatEnchantItemName(item, itemID)
		local name = item.GetItemName and item:GetItemName()
		if name and name ~= "" then
			local color = item.GetItemQualityColor and item:GetItemQualityColor()
			if color and color.hex then return color.hex .. name .. "|r" end
			return name
		end
		return F.QualityColored(itemID)
	end
	function navigation:GetGamepadEnchantButton()
		return enchantGamepadHit and enchantGamepadHit:IsShown() and enchantGamepadHit:IsVisible() and enchantGamepadHit or nil
	end
	function navigation:OpenEnchantTargets(form)
		if F.IsLinkedView() then return end
		if enchantGamepadHit and F.HideOwnTooltip then F.HideOwnTooltip(enchantGamepadHit) end
		local slot, transaction = form and form.enchantSlot, form and form.transaction
		if not (slot and slot:IsVisible() and transaction and C_TradeSkillUI.GetEnchantItems) then return end
		local ok, items = pcall(function()
			local guids = C_TradeSkillUI.GetEnchantItems(transaction:GetRecipeID(), transaction:CreateCraftingReagentInfoTbl())
			return ItemUtil and ItemUtil.TransformItemGUIDsToItems and ItemUtil.TransformItemGUIDsToItems(guids) or {}
		end)
		local candidates = ok and items or {}
		if #candidates == 0 then
			F.Print(PROFESSIONS_PICKER_NO_AVAILABLE_REAGENTS or L["No items can be enchanted."])
			return
		end
		enchantPickerGen = enchantPickerGen + 1
		local gen = enchantPickerGen
		local function BuildAndOpen()
			if gen ~= enchantPickerGen or F.IsLinkedView() then return end
			if form.transaction ~= transaction or not slot:IsVisible() then return end
			local lines = {}
			for _, candidate in ipairs(candidates) do
				local item = candidate
				local guid = item.GetItemGUID and item:GetItemGUID()
				local itemID = item.GetItemID and item:GetItemID()
				if guid and itemID then
					local location = C_Item.GetItemLocation and C_Item.GetItemLocation(guid)
					local equipped = location and location.IsEquipmentSlot and location:IsEquipmentSlot()
					lines[#lines + 1] = {
						name = FormatEnchantItemName(item, itemID),
						extra = equipped and (CURRENTLY_EQUIPPED or L["Equipped"]) or nil,
						callback = function()
							-- The recipe or inventory may have changed while the picker was open.
							if form.transaction ~= transaction or not slot:IsVisible() then return end
							if C_Item.IsItemGUIDInInventory and not C_Item.IsItemGUIDInInventory(guid) then return end
							transaction:SetEnchantAllocation(item)
							slot:SetItem(item)
							EnchantAllocationsModified(form)
						end,
					}
				end
			end
			if #lines == 0 then
				F.Print(PROFESSIONS_PICKER_NO_AVAILABLE_REAGENTS or L["No items can be enchanted."])
				return
			end
			if transaction.GetEnchantAllocation and transaction:GetEnchantAllocation() then
				lines[#lines + 1] = {
					name = "|cffaaaaaa" .. L["Clear target"] .. "|r",
					callback = function()
						if form.transaction ~= transaction or not slot:IsVisible() then return end
						ClearEnchantTarget(form, slot)
					end,
				}
			end
			FR.DestinationPicker:Open(slot.Button, {
				label = PROFESSIONS_REAGENT_CONTAINER_ENCHANT_LABEL or L["Enchanting target"],
				lines = lines,
			})
		end
		if ContinuableContainer and ContinuableContainer.Create then
			local container = ContinuableContainer:Create()
			local added = 0
			for _, candidate in ipairs(candidates) do
				if candidate and candidate.ContinueOnItemLoad then
					container:AddContinuable(candidate)
					added = added + 1
				end
			end
			if added > 0 then
				container:ContinueOnLoad(BuildAndOpen)
				return
			end
		end
		BuildAndOpen()
	end
	local function BindEnchantSlot(form)
		local slot = form and form.enchantSlot
		if not (slot and slot.Button) then return end
		enchantSlotForm = form
		local isGamepad = InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()
		if not isGamepad or F.IsLinkedView() then
			if enchantGamepadHit then enchantGamepadHit:Hide() end
			return
		end
		local inCombat = InCombatLockdown and InCombatLockdown()
		if not inCombat and type(SmartNavigation_MarkFrameIgnored) == "function" then
			pcall(SmartNavigation_MarkFrameIgnored, slot.Button)
		end
		local created = not enchantGamepadHit
		if created then
			local hit = CreateFrame("Button", nil, slot)
			hit:SetAllPoints(slot.Button)
			hit:SetFrameLevel((slot.Button:GetFrameLevel() or 1) + 10)
			hit:EnableMouse(true)
			hit:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			local hl = hit:CreateTexture(nil, "HIGHLIGHT")
			hl:SetAllPoints(hit)
			hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
			hl:SetBlendMode("ADD")
			hl:SetVertexColor(1, 0.85, 0.2, 0.5)
			hit:SetScript("OnEnter", function(owner)
				local activeForm = enchantSlotForm or form
				local item = activeForm.transaction and activeForm.transaction:GetEnchantAllocation()
				local guid = item and item:GetItemGUID()
				local tip = F.OwnTooltip and F.OwnTooltip(owner, "ANCHOR_RIGHT") or GameTooltip
				if not tip then return end
				if tip == GameTooltip and tip.SetOwner then tip:SetOwner(owner, "ANCHOR_RIGHT") end
				if guid and tip.SetItemByGUID then
					tip:SetItemByGUID(guid)
					tip:AddLine(ENCHANT_TARGET_TOOLTIP_CLICK_TO_REPLACE or L["Enchanting target"], 0.2, 1, 0.2, true)
				else
					tip:SetText(ENCHANT_TARGET_TOOLTIP_CLICK_TO_ADD or L["Enchanting target"], 0.2, 1, 0.2)
				end
				tip:Show()
			end)
			hit:SetScript("OnLeave", function(owner)
				if F.HideOwnTooltip then F.HideOwnTooltip(owner)
				elseif GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(owner) then GameTooltip:Hide() end
			end)
			hit:SetScript("OnHide", function(owner)
				if F.HideOwnTooltip then F.HideOwnTooltip(owner)
				elseif GameTooltip and GameTooltip.IsOwned and GameTooltip:IsOwned(owner) then GameTooltip:Hide() end
			end)
			hit:SetScript("OnClick", function(_, mouseButton)
				local activeForm = enchantSlotForm or form
				if mouseButton == "RightButton" then
					ClearEnchantTarget(activeForm, slot)
					return
				end
				navigation:OpenEnchantTargets(activeForm)
			end)
			hit.OnSmartNavClick = function()
				navigation:OpenEnchantTargets(enchantSlotForm or form)
				return true
			end
			slot.Button:HookScript("OnShow", function()
				local gp = InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()
				if gp and not F.IsLinkedView() then hit:Show() else hit:Hide() end
			end)
			slot.Button:HookScript("OnHide", function() hit:Hide() end)
			enchantGamepadHit = hit
		end
		enchantGamepadHit:SetShown(slot.Button:IsShown())
		if created and not inCombat then
			if F.RefreshProfessionsSmartNav then
				F.RefreshProfessionsSmartNav()
			elseif _G.SmartNavigation and type(_G.SmartNavigation.RefreshButtonGroups) == "function"
				and _G.ProfessionsFrame and _G.ProfessionsFrame:IsVisible() then
				pcall(_G.SmartNavigation.RefreshButtonGroups, _G.SmartNavigation, _G.ProfessionsFrame)
			end
		end
	end
	function navigation:BindNative(page)
		local form = page.SchematicForm
		BindEnchantSlot(form)
		local basic = Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
		local slots = basic and form.reagentSlots and form.reagentSlots[basic] or {}
		local isGamepad = InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()
		local inCombat = InCombatLockdown and InCombatLockdown()
		local needsNavRefresh = false
		for _, slot in ipairs(slots) do
			local reagentSlot = slot
			local resolve = function()
				-- A recycled slot may now be optional: verify membership on every use.
				local active = form.reagentSlots and form.reagentSlots[basic] or {}
				for _, current in ipairs(active) do
					if current == reagentSlot then
						local schematic = reagentSlot.GetReagentSlotSchematic and reagentSlot:GetReagentSlotSchematic() or reagentSlot.reagentSlotSchematic
						local reagent = schematic and schematic.reagents and schematic.reagents[1]
						return reagent and reagent.itemID
					end
				end
			end
			self:Bind(slot.Button, resolve, slot.Name)
			if isGamepad and slot.Button then
				-- Hide Blizzard's reagent button from SmartNavigation and overlay a plain addon
				-- Button so pressing Y never opens MenuUtil.CreateContextMenu (SuspendCursor taint),
				-- while pressing A still opens craftable recipes and vendor lists cleanly.
				if not inCombat and type(SmartNavigation_MarkFrameIgnored) == "function" then
					pcall(SmartNavigation_MarkFrameIgnored, slot.Button)
				end
				local gpHit = reagentGamepadHits[slot.Button]
				if not gpHit and not inCombat then
					-- Parent to FR.page and position with numeric offsets relative to gpParent
					-- so we never anchor a protected frame to anything inside SchematicForm.Reagents.
					local gpParent = page or FR.page or UIParent
					local okGp, createdGp = pcall(CreateFrame, "Button", nil, gpParent, "SecureActionButtonTemplate")
					gpHit = (okGp and createdGp) or CreateFrame("Button", nil, gpParent)
					PositionOverlayToTarget(gpHit, gpParent, slot.Button)
					gpHit:SetFrameLevel((slot.Button:GetFrameLevel() or 1) + 4)
					gpHit:EnableMouse(true)
					gpHit:RegisterForClicks("LeftButtonUp")
					if gpHit.SetAttribute then gpHit:SetAttribute("useOnKeyDown", false) end
					local hl = gpHit:CreateTexture(nil, "HIGHLIGHT")
					hl:SetAllPoints(gpHit)
					hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
					hl:SetBlendMode("ADD")
					hl:SetVertexColor(1, 0.85, 0.2, 0.5)
					gpHit:SetScript("OnEnter", function(owner)
						local getID = reagentResolvers[slot.Button]
						local itemID = getID and getID()
						if not itemID then return end
						local tip = F.ItemTooltip and F.ItemTooltip(owner, "ANCHOR_RIGHT") or F.OwnTooltip(owner, "ANCHOR_RIGHT")
						if not tip then return end
						tip:SetItemByID(itemID)
						local hint = self:HintText(itemID)
						if hint then AddReagentHint(hint, tip) end
						tip:Show()
					end)
					gpHit.UpdateTooltip = gpHit:GetScript("OnEnter")
					gpHit:SetScript("OnLeave", function(owner)
						if F.HidePanelTooltip then F.HidePanelTooltip(owner) else F.HideOwnTooltip(owner) end
					end)
					local function ActivateReagent(owner)
						local jump = self.pendingNativeJump
						self.pendingNativeJump = nil
						if jump then
							self:CompleteNativeJump(jump.target, false, jump.origin)
							return
						end
						self.selecting = nil
						if owner and owner.frNativeTarget then
							self:CompleteNativeJump(owner.frNativeTarget, false)
							return
						end
						local getID = reagentResolvers[slot.Button]
						local itemID = getID and getID()
						if itemID then self:Open(slot.Button, itemID) end
					end
					gpHit:SetScript("PreClick", function(owner, mouseButton)
						self:BeginNativeJump(owner, mouseButton, false)
					end)
					gpHit:SetScript("PostClick", ActivateReagent)
					gpHit.frAddonSmartNavClick = function(owner)
						ActivateReagent(owner)
						return true
					end
					gpHit.OnSmartNavClick = gpHit.frAddonSmartNavClick
					local function SyncGpVis()
						if not (InCombatLockdown and InCombatLockdown()) then
							local vis = ReagentHitVisible(slot.Button)
							if vis then PositionOverlayToTarget(gpHit, gpParent, slot.Button) end
							gpHit:SetShown(vis)
						end
					end
					slot.Button:HookScript("OnShow", SyncGpVis)
					slot.Button:HookScript("OnHide", SyncGpVis)
					if reagentSlot and reagentSlot.HookScript then
						reagentSlot:HookScript("OnShow", SyncGpVis)
						reagentSlot:HookScript("OnHide", SyncGpVis)
					end
					reagentGamepadHits[slot.Button] = gpHit
					needsNavRefresh = true
				end
				if gpHit and not inCombat then
					local visible = ReagentHitVisible(slot.Button)
					if visible then PositionOverlayToTarget(gpHit, gpHit:GetParent(), slot.Button) end
					gpHit:SetShown(visible)
					local target, nativeBtn = SecureTargetForItem(visible and resolve())
					gpHit.frNativeTarget = target
					BindSecureButton(gpHit, nativeBtn)
					gpHit.OnSmartNavClick = nativeBtn and nil or gpHit.frAddonSmartNavClick
				end
			end
		end
		if not inCombat and not self.syncQueued and C_Timer and C_Timer.After then
			self.syncQueued = true
			C_Timer.After(0, function()
				self.syncQueued = nil
				if FR.navigation and FR.navigation.SyncSecureTargets then
					FR.navigation:SyncSecureTargets()
				end
			end)
		end
		if isGamepad and not inCombat and needsNavRefresh then
			if F.RefreshProfessionsSmartNav then
				F.RefreshProfessionsSmartNav()
			elseif _G.SmartNavigation and type(_G.SmartNavigation.RefreshButtonGroups) == "function"
				and _G.ProfessionsFrame and _G.ProfessionsFrame:IsVisible() then
				pcall(_G.SmartNavigation.RefreshButtonGroups, _G.SmartNavigation, _G.ProfessionsFrame)
			end
		end
	end
end

