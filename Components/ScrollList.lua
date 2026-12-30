-- ForeverRecipes | Components/ScrollList.lua
-- Addon-owned C++ ScrollFrame overlay (FR.ScrollList) using native recipe row templates
-- (OnSmartNavClick + OnMouseUp, no insecure OnClick) for taint-free Gamepad support.

local ADDON, ns = ...
local L = ns.L
local FR, S, F = ns.FR, ns.state, ns.internal

FR.ScrollList = {}
;(function()
	local SL = FR.ScrollList
	local ROW_HEIGHT = 20
	local HEADER_HEIGHT = 25
	local CAT_TOP_PAD = 5
	local CAT_BOTTOM_PAD = 8
	local INITIAL_SYNC_ROWS = 24
	local CHUNK_ROWS = 16
	local NATIVE_BOX_SCALE = 0.01
	local NATIVE_BOX_WIDTH = 250
	local NATIVE_BOX_HEIGHT = 16000
	local difficulty = Enum.TradeskillRelativeDifficulty
	local skillUpAtlases = {
		[difficulty.Easy] = "Professions-Icon-Skill-Low",
		[difficulty.Medium] = "Professions-Icon-Skill-Medium",
		[difficulty.Optimal] = "Professions-Icon-Skill-High",
	}
	local rowState = setmetatable({}, { __mode = "k" })
	local nativeButtons = {}
	local boxOrigPoints, boxOrigScale, boxPrepared, overlayActive
	local cachedNativeSearch
	local topInset = 0
	local collapsed = {}
	local searchCollapsed, searchItems = {}, {}
	local searchRefreshRequest, searchItemsChanged
	local scrollFrame, scrollChild, scrollBar, scrollHint, recipeRows, headerRows, activePage
	local selectedRecipeID, selectedInFavorites, syncGeneration, buildGeneration = nil, false, 0, 0
	local pendingScrollToRecipe = nil
	local userSelected = nil
	local lastProfessionID, lastSearchText, lastStructureKey
	local lastExcludedSpecs
	local syncingBar = false
	local activeRecipeCount = 0
	local UpdateSelectionHighlight
	local HandleRowPostClick, HandleAddonSmartNavClick

	local function IsGamepad()
		return InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()
	end

	local function InCombat()
		return InCombatLockdown and InCombatLockdown()
	end

	-- Create pooled frames on UIParent first in Gamepad UI, then SetParent into ProfessionsFrame.
	-- Blizzard's SmartNavigation hooks CreateFrame and runs a full RefreshButtonGroups tree walk
	-- whenever parent belongs to an active panel, turning 500+ row creations into O(N^2) lag.
	-- GetParentPanelInfo(UIParent) returns nil in O(1), and FinishLayout syncs SmartNav once.
	local function CreateDetachedFrame(kind, targetParent, template)
		local useUIParent = IsGamepad() and _G.UIParent and targetParent ~= _G.UIParent and not InCombat()
		local initialParent = useUIParent and _G.UIParent or targetParent
		local ok, created
		if template then
			ok, created = pcall(CreateFrame, kind, nil, initialParent, template)
		else
			ok, created = pcall(CreateFrame, kind, nil, initialParent)
		end
		if not (ok and created) then return nil end
		if useUIParent and targetParent and created.SetParent then
			created:SetParent(targetParent)
		end
		return created
	end

	local function IsInsideCraftingPage(button, page)
		if not button or not page or not button.IsVisible or not button:IsVisible() then return false end
		local cur = button
		for _ = 1, 12 do
			if not cur then return false end
			if cur == page then return true end
			cur = cur.GetParent and cur:GetParent()
		end
		return false
	end

	local function PaintSkillUpArrows(btn, st, show, detail)
		st.skillUpArrow:Hide()
		st.skillUpCount:Hide()
		local isGathering = st.entry and st.entry.kind == "gathering"
		if not show or (not isGathering and not st.entry.learned) then return end

		local api = C_TradeSkillUI
		if (api.IsTradeSkillGuild and api.IsTradeSkillGuild())
			or (api.IsNPCCrafting and api.IsNPCCrafting())
			or (api.IsRuneforging and api.IsRuneforging()) then return end

		local info, rel, canSkill
		if isGathering then
			rel = detail and detail.relativeDifficulty
			canSkill = detail and detail.chance and detail.chance > 0
		else
			-- In-place refreshes can keep the same row even when its native difficulty changes.
			info = api.GetRecipeInfo(st.entry.recipeID) or st.entry.info
			if Professions and Professions.GetHighestLearnedRecipe then
				info = Professions.GetHighestLearnedRecipe(info) or info
			end
			if info and info.disabled then return end
			rel = (info and info.relativeDifficulty) or (detail and detail.relativeDifficulty) or st.entry.relativeDifficulty
			canSkill = (info and (info.canSkillUp or (info.numSkillUps or 0) > 0))
				or (detail and detail.chance and detail.chance > 0)
		end
		local atlas = rel and skillUpAtlases[rel]
		if not canSkill or not atlas then return end

		local optimal = rel == difficulty.Optimal
		st.skillUpArrow:ClearAllPoints()
		local hasAtlas = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) ~= nil
		if hasAtlas then
			st.skillUpArrow:SetAtlas(atlas, true)
			st.skillUpArrow:SetTexCoord(0, 1, 0, 1)
			st.skillUpArrow:SetVertexColor(1, 1, 1, 1)
			st.skillUpArrow:SetPoint("RIGHT", btn, "LEFT", 17, optimal and 0 or -1)
		else
			st.skillUpArrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
			st.skillUpArrow:SetTexCoord(0, 1, 1, 0)
			st.skillUpArrow:SetSize(10, 10)
			st.skillUpArrow:SetVertexColor(F.DifficultyColor(rel))
			st.skillUpArrow:SetPoint("RIGHT", btn, "LEFT", 17, 0)
		end
		st.skillUpArrow:Show()
		if optimal and info and (info.numSkillUps or 0) > 1 then
			st.skillUpCount:SetText(info.numSkillUps)
			if DIFFICULT_DIFFICULTY_COLOR then
				st.skillUpCount:SetTextColor(DIFFICULT_DIFFICULTY_COLOR:GetRGB())
			else
				st.skillUpCount:SetTextColor(F.DifficultyColor(difficulty.Optimal))
			end
			st.skillUpCount:Show()
		end
	end

	local function HideRowIconTooltip(holder, btn)
		if btn and btn.UnlockHighlight then btn:UnlockHighlight() end
		F.HideOwnTooltip(holder)
	end

	local function PaintRowIcons(btn, st, show, recipeID)
		local list = st.icons
		if not show then
			if list then
				for i = 1, #list do
					HideRowIconTooltip(list[i], btn)
					list[i].frLabel = nil
					list[i]:Hide()
				end
			end
			return 0
		end
		local icons = F.RecipeRowIcons and F.RecipeRowIcons(recipeID, ns.Recipes and ns.Recipes[recipeID]) or nil
		local count = icons and #icons or 0
		if count > 0 and not list then
			list = {}
			st.icons = list
		end
		local allowHover = not IsGamepad()
		for i = 1, count do
			local holder = list[i]
			if not holder then
				holder = CreateDetachedFrame("Frame", btn) or CreateFrame("Frame", nil, btn)
				holder:SetSize(14, 14)
				holder:SetPoint("LEFT", btn, "LEFT", 4 + (i - 1) * 16, 0)
				local tex = holder:CreateTexture(nil, "OVERLAY")
				tex:SetAllPoints(holder)
				tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
				holder.tex = tex
				holder:SetScript("OnEnter", function(self)
					if IsGamepad() or not self.frLabel then return end
					local tip = F.OwnTooltip(self, "ANCHOR_RIGHT")
					if not tip then return end
					if btn.LockHighlight then btn:LockHighlight() end
					tip:SetText(self.frLabel, 1, 0.82, 0)
					if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(tip, 1) end
					tip:Show()
				end)
				holder:SetScript("OnLeave", function(self) HideRowIconTooltip(self, btn) end)
				holder:SetScript("OnHide", function(self) HideRowIconTooltip(self, btn) end)
				list[i] = holder
			end
			local info = icons[i]
			holder.frLabel = info and info.label or nil
			local wantHover = allowHover and holder.frLabel ~= nil
			-- Use SetMouseMotionEnabled without EnableMouse so clicks pass straight through
			-- to the parent SecureActionButtonTemplate row.
			if holder.SetMouseMotionEnabled then
				holder:EnableMouse(false)
				holder:SetMouseMotionEnabled(wantHover)
			else
				holder:EnableMouse(wantHover)
			end
			holder.tex:SetTexture(info and info.icon or nil)
			holder:Show()
		end
		if list then
			for i = count + 1, #list do
				HideRowIconTooltip(list[i], btn)
				list[i].frLabel = nil
				list[i]:Hide()
			end
		end
		return count
	end

	local function LayoutRowLabel(btn, st)
		if not st or not st.label then return end
		local leftX = st.leftInset or 40
		local showCost = st.showCost and st.cost and st.cost:IsShown()
		local rightAnchor = showCost and st.cost or btn
		local rightPoint = showCost and "LEFT" or "RIGHT"
		local rightPad = -6
		local hasCount = st.count and st.count:IsShown() and (st.count:GetText() or "") ~= ""
		st.label:ClearAllPoints()
		st.label:SetWidth(0)
		st.label:SetPoint("LEFT", btn, "LEFT", leftX, 0)
		if hasCount then
			local countW = math.ceil(st.count:GetStringWidth() or 0)
			local costW = showCost and (math.ceil(st.cost:GetStringWidth() or 0) + 11) or 6
			local rowW = btn:GetWidth() or 240
			local availW = rowW - leftX - costW - countW - 2
			local nameW = math.ceil((st.label.GetUnboundedStringWidth and st.label:GetUnboundedStringWidth() or st.label:GetStringWidth()) or 0)
			st.count:ClearAllPoints()
			if nameW <= availW then
				st.label:SetWidth(math.max(1, nameW + 1))
				st.count:SetPoint("LEFT", st.label, "RIGHT", 0, 0)
			else
				st.count:SetPoint("RIGHT", rightAnchor, rightPoint, rightPad, 0)
				st.label:SetPoint("RIGHT", st.count, "LEFT", 0, 0)
			end
		else
			st.label:SetPoint("RIGHT", rightAnchor, rightPoint, rightPad, 0)
		end
	end

	local function ShowRowProfitTooltip(btn)
		if IsGamepad() and InCombatLockdown and InCombatLockdown() then return end
		local entry = rowState[btn].entry
		local spell = entry and entry.recipeID
		local data = spell and ns.Recipes[spell]
		local info = FR.lastInfo
		if not data or not info or F.IsLinkedView() then return end
		local detail = ns.Crafting.ProfitComparison(spell, data, info.skillLevel or 0, F.RequiredSkill(spell),
			info.maxSkillLevel or info.skillMax or info.skillCap, false)
		if detail.visible then F.ESTIMATE_TOOLTIP[4](btn, detail) end
	end

	local function SetRowProfitTooltip(btn, st, enabled)
		if st.showProfitTooltip == enabled then return end
		if st.showProfitTooltip then F.HidePanelTooltip(btn) end
		st.showProfitTooltip = enabled
		btn:SetScript("OnEnter", enabled and ShowRowProfitTooltip or nil)
		btn:SetScript("OnLeave", enabled and F.HidePanelTooltip or nil)
		btn.OnSmartNavSelect = enabled and st.showProfitOnFocus or st.onSmartNavSelect
		btn.OnSmartNavDeselect = enabled and st.hideProfitOnFocus or st.onSmartNavDeselect
	end

	local function PaintRowEstimate(btn)
		local st = rowState[btn]
		if not st or not st.entry or st.estimatePainted then return end
		st.estimatePainted = true
		local entry = st.entry
		if entry.kind == "gathering" then
			SetRowProfitTooltip(btn, st, false)
			PaintRowIcons(btn, st, false)
			local sortMode = F.ActiveSortMode()
			local displayMode = F.EffectiveRowMetricMode(sortMode)
			local showCost = displayMode == "ahPrice" and entry.itemID ~= nil
			if showCost then
				local price = entry.itemID and ns.Crafting and ns.Crafting.AuctionPrice and ns.Crafting.AuctionPrice(entry.itemID) or nil
				st.cost:SetText(F.CompactMoney and F.CompactMoney(price) or "")
				st.cost:SetTextColor(0.82, 0.78, 0.67)
				st.cost:Show()
			else
				st.cost:SetText("")
				st.cost:Hide()
			end
			local skillIndicator = F.EffectiveSkillIndicator(sortMode)
			local hideSkillIndicator = F.IsProfessionAt300(FR.lastInfo)
			local isLinked = F.IsLinkedView()
			local showIcons = skillIndicator == "icons"
			local showPercent = not hideSkillIndicator and skillIndicator == "percent" and not isLinked
			local showLevel = not hideSkillIndicator and skillIndicator == "level" and not isLinked
			local showArrows = not hideSkillIndicator and skillIndicator == "native" and not isLinked
			local detail = ns.Gathering and ns.Gathering.RowDetail and ns.Gathering.RowDetail(entry, FR.lastInfo) or nil
			PaintSkillUpArrows(btn, st, showArrows, detail)
			if showPercent or showLevel then
				local chanceText = ""
				if showLevel then
					if detail and detail.blockedRequirement then
						chanceText = ("|cffff4040%d|r"):format(detail.blockedRequirement)
					elseif detail and detail.requiredDisplay then
						chanceText = ("%d"):format(detail.requiredDisplay)
					end
				else
					if detail and detail.chance ~= nil then
						chanceText = ("%d%%"):format(math.floor(detail.chance * 100 + 0.5))
					elseif detail and detail.blockedRequirement then
						chanceText = ("|cffff4040%d|r"):format(detail.blockedRequirement)
					end
				end
				st.chance:SetText(chanceText)
				if detail and detail.relativeDifficulty then
					st.chance:SetTextColor(F.SkillIndicatorColor(detail, skillIndicator))
				else
					st.chance:SetTextColor(0.82, 0.78, 0.67)
				end
				st.chance:Show()
			else
				st.chance:SetText("")
				st.chance:Hide()
			end
			st.leftInset = (showPercent or showLevel) and 40 or showIcons and 38 or showArrows and 21 or 12
			st.showCost = showCost
			LayoutRowLabel(btn, st)
			return
		end
		local costText, detail = F.EstimateRowText(entry.recipeID)
		local sortMode = detail and detail.mode or F.ActiveSortMode()
		local displayMode = detail and detail.displayMode or F.EffectiveRowMetricMode(sortMode)
		SetRowProfitTooltip(btn, st, detail and detail.metric and detail.metric.masterChefUnconfirmed
			and (F.IsProfitSortMode(displayMode) or (displayMode ~= "skillCost" and FR.IsCostSortMode(displayMode))) or false)
		local showCost = displayMode ~= "off"
		if showCost then
			st.cost:SetText(costText or "")
			local rowProfit = F.EstimateProfit(detail)
			if rowProfit ~= nil then
				if rowProfit > 0 then st.cost:SetTextColor(0.2, 1, 0.2)
				elseif rowProfit < 0 then st.cost:SetTextColor(1, 0.25, 0.25)
				else st.cost:SetTextColor(0.82, 0.78, 0.67) end
			else
				st.cost:SetTextColor(0.82, 0.78, 0.67)
			end
			st.cost:Show()
		else
			st.cost:SetText("")
			st.cost:Hide()
		end
		local skillIndicator = F.EffectiveSkillIndicator(sortMode)
		local hideSkillIndicator = F.IsProfessionAt300(FR.lastInfo)
		local isLinked = detail and detail.state == "linked"
		local showIcons = skillIndicator == "icons"
		local showPercent = not hideSkillIndicator and skillIndicator == "percent" and not isLinked
		local showLevel = not hideSkillIndicator and skillIndicator == "level" and not isLinked
		local showArrows = not hideSkillIndicator and skillIndicator == "native"
		PaintSkillUpArrows(btn, st, showArrows, detail)
		local iconCount = PaintRowIcons(btn, st, showIcons, entry.recipeID)
		if showPercent or showLevel then
			local chanceText = ""
			if showLevel then
				if detail and detail.blockedRequirement then
					chanceText = ("|cffff4040%d|r"):format(detail.blockedRequirement)
				elseif detail and detail.requiredDisplay then
					chanceText = ("%d"):format(detail.requiredDisplay)
				end
			else
				if detail and detail.chance ~= nil then
					chanceText = ("%d%%"):format(math.floor(detail.chance * 100 + 0.5))
				elseif detail and detail.blockedRequirement then
					chanceText = ("|cffff4040%d|r"):format(detail.blockedRequirement)
				end
			end
			st.chance:SetText(chanceText)
			st.chance:SetTextColor(F.SkillIndicatorColor(detail, skillIndicator))
			st.chance:Show()
		else
			st.chance:SetText("")
			st.chance:Hide()
		end
		st.leftInset = (showPercent or showLevel) and 40 or showIcons and math.max(38, 4 + iconCount * 16 + 2) or showArrows and 21 or 12
		st.showCost = showCost
		LayoutRowLabel(btn, st)
	end

	local function PaintVisibleEstimates()
		if not scrollFrame or not recipeRows or activeRecipeCount == 0 then return end
		local top = scrollFrame:GetVerticalScroll() or 0
		local bottom = top + (scrollFrame:GetHeight() or 460) + ROW_HEIGHT * 2
		top = math.max(0, top - ROW_HEIGHT * 2)
		for i = 1, activeRecipeCount do
			local btn = recipeRows[i]
			local st = btn and rowState[btn]
			if st and st.y and st.y + ROW_HEIGHT >= top and st.y <= bottom then
				PaintRowEstimate(btn)
			end
		end
	end

	local function GetCraftableCount(entry)
		if not entry or not entry.learned or F.IsLinkedView() then return 0 end
		local info = entry.info
		if not info or not info.recipeID then return 0 end
		if C_TradeSkillUI and type(C_TradeSkillUI.GetCraftableCount) == "function" then
			local ok, count = pcall(C_TradeSkillUI.GetCraftableCount, info.recipeID)
			if ok and type(count) == "number" then return count end
		end
		if Professions and type(Professions.GetCraftableCount) == "function" then
			local ok, count = pcall(Professions.GetCraftableCount, info)
			if ok and type(count) == "number" then return count end
		end
		if type(info.numAvailable) == "number" then return info.numAvailable end
		local data = ns.Recipes and ns.Recipes[info.recipeID]
		local reagents = data and data[3]
		if type(reagents) == "table" and #reagents >= 2 and #reagents % 2 == 0 then
			local getCount = C_Item and C_Item.GetItemCount or GetItemCount
			if type(getCount) == "function" then
				local minCrafts = math.huge
				for i = 1, #reagents, 2 do
					local itemID, qty = reagents[i], reagents[i + 1]
					if type(itemID) ~= "number" or type(qty) ~= "number" or qty <= 0 then return 0 end
					local have = getCount(itemID, false) or 0
					local crafts = math.floor(have / qty)
					if crafts < minCrafts then minCrafts = crafts end
					if minCrafts == 0 then return 0 end
				end
				if minCrafts ~= math.huge then return minCrafts end
			end
		end
		return 0
	end

	local function PaintRowLabel(btn, st, entry, countsOnly)
		local info = entry and entry.info
		local gathering = entry and entry.kind == "gathering"
		local hideHover = gathering and not IsGamepad() or false
		local name = info and info.name
		if gathering and entry.itemID then
			name = ns.Gathering.ItemName(entry.itemID, name)
		end
		name = name or ""
		local count = GetCraftableCount(entry)
		local learned = entry and entry.learned == true or false
		if countsOnly and st.lastLabelName == name and st.lastCraftCount == count
			and st.lastCountLearned == learned and st.hideHover == hideHover then
			return
		end
		st.lastLabelName = name
		st.lastCraftCount = count
		st.lastCountLearned = learned
		if st.hideHover ~= hideHover then
			st.hoverTex:SetAlpha(hideHover and 0 or st.hoverAlpha)
			st.hideHover = hideHover
		end
		st.label:SetText(name)
		if st.count then
			if count > 0 then
				st.count:SetText(" [" .. count .. "]")
				if learned then
					st.count:SetTextColor(1, 1, 1)
				else
					st.count:SetTextColor(0.55, 0.55, 0.55)
				end
				st.count:Show()
			else
				st.count:SetText("")
				st.count:Hide()
			end
		end
		LayoutRowLabel(btn, st)
	end

	function SL.RefreshCounts()
		if not recipeRows or activeRecipeCount == 0 then return end
		for i = 1, activeRecipeCount do
			local btn = recipeRows[i]
			local st = btn and rowState[btn]
			if st and st.entry and st.label then
				PaintRowLabel(btn, st, st.entry, true)
			end
		end
	end

	function SL.RefreshEstimates()
		if not activePage or not activePage:IsVisible() or not recipeRows or activeRecipeCount == 0 then return end
		if InCombatLockdown and InCombatLockdown() then SL.pendingRefresh = activePage; return end
		for i = 1, activeRecipeCount do
			local btn = recipeRows[i]
			local st = btn and rowState[btn]
			if st then st.estimatePainted = false end
		end
		PaintVisibleEstimates()
	end

	function SL.SetSelectedRecipe(recipeID)
		if recipeID and FR.GatheringPanel and activePage then FR.GatheringPanel.Hide(activePage, true) end
		selectedRecipeID = recipeID
		if recipeID and recipeRows then
			local matchedExact, fallbackFav = false, nil
			for i = 1, activeRecipeCount do
				local btn = recipeRows[i]
				local st = btn and rowState[btn]
				local entry = st and st.entry
				if entry and entry.kind == "recipe" and entry.recipeID == recipeID then
					if (entry.isFavoriteSection == true) == selectedInFavorites then
						matchedExact = true
						break
					elseif fallbackFav == nil then
						fallbackFav = entry.isFavoriteSection == true
					end
				end
			end
			if not matchedExact and fallbackFav ~= nil then
				selectedInFavorites = fallbackFav
			end
		end
		UpdateSelectionHighlight()
	end

	local function ClampGamepadCursor()
		if not scrollFrame or not activePage or not activePage:IsVisible() then return end
		if not IsGamepad() or (InCombatLockdown and InCombatLockdown()) then return end
		local sn = _G.SmartNavigation
		if not sn or type(sn.GetCurrentButton) ~= "function" or type(sn.SetTargetButtonForFrame) ~= "function" then return end
		local curBtn = sn:GetCurrentButton()
		local curSt = curBtn and rowState[curBtn]
		if not curSt or not curSt.entry then return end
		local sLeft, sBottom, sWidth, sHeight = scrollFrame:GetScaledRect()
		local _, bCenterY = curBtn:GetCenter()
		local bLeft, bBottom, bWidth, bHeight = curBtn:GetScaledRect()
		if not (sBottom and sHeight and bBottom and bHeight) then return end
		local sTop = sBottom + sHeight
		local bMid = bBottom + bHeight * 0.5
		if bMid >= sBottom + 2 and bMid <= sTop - 2 then return end
		local targetY = (bMid > sTop) and (sTop - ROW_HEIGHT * 0.5) or (sBottom + ROW_HEIGHT * 0.5)
		local bestBtn, bestDist = nil, math.huge
		local function CheckPool(pool)
			if not pool then return end
			for i = 1, #pool do
				local btn = pool[i]
				if btn and btn:IsShown() then
					local _, rBottom, _, rHeight = btn:GetScaledRect()
					if rBottom and rHeight then
						local rMid = rBottom + rHeight * 0.5
						if rMid >= sBottom + 2 and rMid <= sTop - 2 then
							local dist = math.abs(rMid - targetY)
							if dist < bestDist then
								bestDist = dist
								bestBtn = btn
							end
						end
					end
				end
			end
		end
		CheckPool(recipeRows)
		CheckPool(headerRows)
		-- Calling SmartNavigation:SetTargetButtonForFrame from addon code taints
		-- frameInfo[ProfessionsFrame] on GAME_PAD_ACTIVE_CHANGED (TrySelectButton).
		local _ = bestBtn
	end

	local function UpdateScrollBar()
		if not scrollFrame or not scrollBar then return end
		local viewH = scrollFrame:GetHeight() or 1
		local maxScroll = scrollFrame:GetVerticalScrollRange() or 0
		local totalH = viewH + maxScroll
		local cur = scrollFrame:GetVerticalScroll() or 0
		local gamepad = IsGamepad()
		syncingBar = true
		scrollBar.fixedThumbExtent = gamepad and 23 or nil
		if maxScroll <= 0.5 then
			if scrollBar.SetVisibleExtentPercentage then pcall(scrollBar.SetVisibleExtentPercentage, scrollBar, 1) end
			if scrollBar.SetScrollPercentage then pcall(scrollBar.SetScrollPercentage, scrollBar, 0) end
			if scrollBar.SetHideIfUnscrollable then pcall(scrollBar.SetHideIfUnscrollable, scrollBar, true) end
			scrollBar:Hide()
			if scrollHint then scrollHint:Hide() end
		else
			scrollBar:Show()
			if scrollHint then scrollHint:SetShown(gamepad and true or false) end
			local thumb = (scrollBar.GetThumb and scrollBar:GetThumb()) or (scrollBar.Track and scrollBar.Track.Thumb)
			if thumb then
				local alpha = gamepad and 0 or 1
				if thumb.Begin and thumb.Begin.SetAlpha then thumb.Begin:SetAlpha(alpha) end
				if thumb.Middle and thumb.Middle.SetAlpha then thumb.Middle:SetAlpha(alpha) end
				if thumb.End and thumb.End.SetAlpha then thumb.End:SetAlpha(alpha) end
			end
			local extent = math.max(0.05, math.min(1, viewH / math.max(1, totalH)))
			local pct = math.max(0, math.min(1, cur / maxScroll))
			if scrollBar.SetVisibleExtentPercentage then pcall(scrollBar.SetVisibleExtentPercentage, scrollBar, extent) end
			if scrollBar.SetScrollPercentage then pcall(scrollBar.SetScrollPercentage, scrollBar, pct) end
		end
		syncingBar = false
	end

	local proxyState = {}

	local function ClearProxyForButton(nb, clearAnchor, clearJumps)
		if not nb then return end
		clearAnchor = clearAnchor or _G.SmartNavigation_SetCustomCursorAnchorPointForFrame
		clearJumps = clearJumps or _G.SmartNavigation_ClearJumpNavigationOverrides
		if type(clearAnchor) == "function" then pcall(clearAnchor, nb, nil) end
		if type(clearJumps) == "function" then pcall(clearJumps, nb) end
		proxyState[nb] = nil
	end

	local function ClearNativeProxies()
		if InCombat() then return end
		local clearAnchor = _G.SmartNavigation_SetCustomCursorAnchorPointForFrame
		local clearJumps = _G.SmartNavigation_ClearJumpNavigationOverrides
		for nb in pairs(proxyState) do
			ClearProxyForButton(nb, clearAnchor, clearJumps)
		end
	end

	local function WireNativeRowProxies()
		if not IsGamepad() or InCombat() then return end
		local DIR = _G.SMART_NAV_INPUT_DIRECTION
		local setAnchor = _G.SmartNavigation_SetCustomCursorAnchorPointForFrame
		local addJump = _G.SmartNavigation_AddJumpNavigationOverride
		local clearDir = _G.SmartNavigation_ClearJumpNavigationOverridesInDirection
		if not (DIR and type(setAnchor) == "function" and type(addJump) == "function" and type(CreateAnchor) == "function") then return end
		local sn = _G.SmartNavigation
		local ox = (sn and sn.cursorOffsetX) or 0
		local oy = (sn and sn.cursorOffsetY) or 0
		-- Collect all visible list rows (headers + recipes) in vertical order so that
		-- when Blizzard's Professions.RecipeSelected focuses a hidden nativeBtn securely,
		-- its cursor renders on our visible row and D-pad Up/Down/Right navigate cleanly
		-- without ever calling SetTargetButtonForFrame (which taints FrameControlsManager).
		local ordered = {}
		if headerRows then
			for i = 1, #headerRows do
				local b = headerRows[i]
				local s = b and rowState[b]
				if b and b:IsShown() and s and s.y ~= nil then ordered[#ordered + 1] = b end
			end
		end
		if recipeRows then
			for i = 1, activeRecipeCount do
				local b = recipeRows[i]
				local s = b and rowState[b]
				if b and b:IsShown() and s and s.y ~= nil then ordered[#ordered + 1] = b end
			end
		end
		table.sort(ordered, function(a, b)
			return (rowState[a].y or 0) < (rowState[b].y or 0)
		end)
		-- Resolve one winning row per native button (preferring the active Favorites/Category copy)
		-- and diff against proxyState so unchanged refreshes perform zero SetSecureValue calls.
		local chosenIndex = {}
		for idx = 1, #ordered do
			local s = rowState[ordered[idx]]
			local nb = s and s.nativeBtn
			if nb and (not chosenIndex[nb] or (s.entry and s.entry.recipeID == selectedRecipeID
				and (s.entry.isFavoriteSection == true) == selectedInFavorites)) then
				chosenIndex[nb] = idx
			end
		end
		local clearAnchor = _G.SmartNavigation_SetCustomCursorAnchorPointForFrame
		local clearJumps = _G.SmartNavigation_ClearJumpNavigationOverrides
		for nb in pairs(proxyState) do
			if not chosenIndex[nb] then
				ClearProxyForButton(nb, clearAnchor, clearJumps)
			end
		end
		for nb, idx in pairs(chosenIndex) do
			local b = ordered[idx]
			local s = rowState[b]
			local prevRow, nextRow = ordered[idx - 1], ordered[idx + 1]
			local rightTarget = s and s.jumpTarget or nil
			local prev = proxyState[nb]
			if not prev or prev.row ~= b or prev.ox ~= ox or prev.oy ~= oy then
				pcall(setAnchor, nb, CreateAnchor("RIGHT", b, "LEFT", ox, oy))
			end
			if not prev or prev.up ~= prevRow then
				if prevRow then pcall(addJump, nb, DIR.UP, prevRow)
				elseif type(clearDir) == "function" then pcall(clearDir, nb, DIR.UP) end
			end
			if not prev or prev.down ~= nextRow then
				if nextRow then pcall(addJump, nb, DIR.DOWN, nextRow)
				elseif type(clearDir) == "function" then pcall(clearDir, nb, DIR.DOWN) end
			end
			if not prev or prev.right ~= rightTarget then
				if rightTarget then pcall(addJump, nb, DIR.RIGHT, rightTarget)
				elseif type(clearDir) == "function" then pcall(clearDir, nb, DIR.RIGHT) end
			end
			if prev then
				prev.row, prev.ox, prev.oy = b, ox, oy
				prev.up, prev.down, prev.right = prevRow, nextRow, rightTarget
			else
				proxyState[nb] = { row = b, ox = ox, oy = oy, up = prevRow, down = nextRow, right = rightTarget }
			end
		end
	end

	local function RestoreGamepadScrollBar()
		if not scrollFrame or not activePage or not activePage:IsVisible() then return end
		if F.IsProfessionsSmartNavActive then
			if not F.IsProfessionsSmartNavActive() then return end
		elseif not IsGamepad() or (InCombatLockdown and InCombatLockdown()) then
			return
		end
		local frame = _G.ProfessionsFrame
		local sn = _G.SmartNavigation
		if not (frame and sn) then return end
		if type(sn.SetScrollFrameForFrame) == "function" then
			pcall(sn.SetScrollFrameForFrame, sn, frame, scrollFrame)
		end
	end

	function SL.SyncGamepadScrollBar()
		UpdateScrollBar()
		RestoreGamepadScrollBar()
	end

	local function SyncSmartNav()
		if not scrollFrame or not activePage or not activePage:IsVisible() then return end
		if InCombatLockdown and InCombatLockdown() then SL.pendingNav = true; return end
		SL.pendingNav = nil
		local frame = _G.ProfessionsFrame
		local box = activePage.RecipeList and activePage.RecipeList.ScrollBox
		if box and type(SmartNavigation_MarkFrameIgnored) == "function" then
			pcall(SmartNavigation_MarkFrameIgnored, box)
		end
		local bar = activePage.RecipeList and activePage.RecipeList.ScrollBar
		if bar and type(SmartNavigation_MarkFrameIgnored) == "function" then
			pcall(SmartNavigation_MarkFrameIgnored, bar)
		end
		if not IsGamepad() or not _G.SmartNavigation or not frame then return end
		if F.RefreshProfessionsSmartNav then
			if not F.RefreshProfessionsSmartNav() then return end
		elseif type(_G.SmartNavigation.RefreshButtonGroups) == "function" then
			pcall(_G.SmartNavigation.RefreshButtonGroups, _G.SmartNavigation, frame)
		end
		RestoreGamepadScrollBar()
	end

	UpdateSelectionHighlight = function()
		if not recipeRows then return end
		local gathering = FR.GatheringPanel and FR.GatheringPanel.Selected()
		for i = 1, activeRecipeCount do
			local btn = recipeRows[i]
			local st = btn and rowState[btn]
			if st and st.selectedTex then
				local entry = st.entry
				local selected = false
				if entry and entry.kind == "gathering" then
					local entryKey = ns.Gathering and ns.Gathering.EntryKey
					if entryKey then
						selected = gathering and gathering.line == entry.line and entryKey(gathering) == entryKey(entry) or false
					else
						selected = gathering and gathering.line == entry.line and gathering.itemID == entry.itemID or false
					end
				elseif entry and selectedRecipeID then
					selected = entry.recipeID == selectedRecipeID and (entry.isFavoriteSection == true) == selectedInFavorites
				end
				st.selectedTex:SetShown(selected)
			end
		end
	end

	local function SaveNativeBoxGeometry(box)
		if boxOrigPoints or not box then return end
		boxOrigScale = box.GetScale and box:GetScale() or 1
		if box.GetNumPoints and box.GetPoint then
			local pts = {}
			for i = 1, box:GetNumPoints() do
				pts[i] = { box:GetPoint(i) }
			end
			if #pts > 0 then boxOrigPoints = pts end
		end
	end

	-- Keep Blizzard's hidden ScrollBox large in local coordinates (and scaled down to 0.01
	-- behind FR.ScrollList) so Blizzard's own secure CraftingPage:Init materializes every
	-- learned recipe row with untainted OnClick handlers for SecureActionButton delegation.
	local function PrepareNativeBox(page)
		local list = page and page.RecipeList
		local box = list and list.ScrollBox
		if not box then return end
		if InCombat() then SL.pendingBoxPrepare = page; return end
		SL.pendingBoxPrepare = nil
		SaveNativeBoxGeometry(box)
		box:SetAlpha(0)
		box:EnableMouse(false)
		if type(SmartNavigation_MarkFrameIgnored) == "function" then
			pcall(SmartNavigation_MarkFrameIgnored, box)
			if list.ScrollBar then pcall(SmartNavigation_MarkFrameIgnored, list.ScrollBar) end
		end
		if box.SetScale and box.ClearAllPoints and box.SetSize and list.GetWidth then
			if not boxPrepared then
				box:SetScale(NATIVE_BOX_SCALE)
				box:ClearAllPoints()
				box:SetPoint("TOPLEFT", list, "TOPLEFT", 800, -3500)
				box:SetSize(NATIVE_BOX_WIDTH, NATIVE_BOX_HEIGHT)
				boxPrepared = true
			end
		end
	end

	local function RestoreNativeBox(page)
		local list = page and page.RecipeList
		local box = list and list.ScrollBox
		if not box then return end
		if not InCombat() and boxPrepared then
			boxPrepared = nil
			if type(SmartNavigation_ClearIgnoreStatus) == "function" then
				pcall(SmartNavigation_ClearIgnoreStatus, box)
				if list.ScrollBar then pcall(SmartNavigation_ClearIgnoreStatus, list.ScrollBar) end
			end
			if box.SetScale then box:SetScale(boxOrigScale or 1) end
			if box.ClearAllPoints then
				box:ClearAllPoints()
				if boxOrigPoints then
					for _, pt in ipairs(boxOrigPoints) do
						box:SetPoint(unpack(pt))
					end
				elseif list.GetWidth then
					box:SetPoint("TOPLEFT", list, "TOPLEFT", 8, -35)
					box:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -20, 5)
				end
			end
		end
		box:SetAlpha(1)
		box:EnableMouse(true)
	end

	local function ClearNativeButtons()
		ClearNativeProxies()
		for k in pairs(nativeButtons) do nativeButtons[k] = nil end
	end

	local function RefreshNativeButtons(page)
		for k in pairs(nativeButtons) do nativeButtons[k] = nil end
		local box = page and page.RecipeList and page.RecipeList.ScrollBox
		local activeFrames
		if box and box.GetFrames then
			local ok, list = pcall(box.GetFrames, box)
			if ok and type(list) == "table" then
				activeFrames = {}
				for _, frame in pairs(list) do
					local node = frame and frame.GetElementData and frame:GetElementData()
					local data = node and node.GetData and node:GetData()
					local info = data and data.recipeInfo
					if info and info.recipeID and info.learned then
						if not nativeButtons[info.recipeID] or not info.favoritesInstance then
							nativeButtons[info.recipeID] = frame
						end
					end
				end
				for _, frame in pairs(nativeButtons) do
					activeFrames[frame] = true
				end
			end
		end
		if next(proxyState) ~= nil and not InCombat() then
			local clearAnchor = _G.SmartNavigation_SetCustomCursorAnchorPointForFrame
			local clearJumps = _G.SmartNavigation_ClearJumpNavigationOverrides
			for nb in pairs(proxyState) do
				if not (activeFrames and activeFrames[nb]) then
					ClearProxyForButton(nb, clearAnchor, clearJumps)
				end
			end
		end
	end

	function SL.GetNativeButton(recipeID)
		return recipeID and nativeButtons[recipeID] or nil
	end

	function SL.GetScrollFrame()
		return scrollFrame
	end

	function SL.GetOrigBoxPoints()
		return boxOrigPoints
	end

	local function ApplyScrollFramePoints(page)
		if not scrollFrame or InCombat() then return end
		local list = page and page.RecipeList
		local box = list and list.ScrollBox
		if not list then return end
		scrollFrame:ClearAllPoints()
		if boxOrigPoints and #boxOrigPoints > 0 and list.GetWidth then
			for _, pt in ipairs(boxOrigPoints) do
				local point, rel, relPoint, x, y = unpack(pt)
				if rel == nil or rel == list then
					x = x or 0
					y = y or 0
					if type(point) == "string" then
						if point:find("TOP", 1, true) then y = y - topInset end
						if point:find("RIGHT", 1, true) then x = x - 4 end
					end
					scrollFrame:SetPoint(point, list, relPoint or point, x, y)
				end
			end
		elseif list.GetWidth then
			scrollFrame:SetPoint("TOPLEFT", list, "TOPLEFT", 8, -35 - topInset)
			scrollFrame:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -24, 5)
		elseif box then
			scrollFrame:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -topInset)
			scrollFrame:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -4, 0)
		end
	end

	function SL.SetTopInset(y)
		local nextInset = type(y) == "number" and y or 0
		if nextInset == topInset and scrollFrame then return end
		topInset = nextInset
		if scrollFrame and activePage and not InCombat() then
			ApplyScrollFramePoints(activePage)
			UpdateScrollBar()
			PaintVisibleEstimates()
		end
	end

	function SL.IsOverlayActive()
		return overlayActive == true or boxPrepared == true
	end

	function SL.PrepareNativeBox(page)
		if page and not F.IsLinkedView() then PrepareNativeBox(page) end
	end

	function SL.CacheNativeSearch(professionID, query, ids)
		if type(query) == "string" and query ~= "" and type(ids) == "table" then
			cachedNativeSearch = { profession = professionID, query = query, ids = ids }
		else
			cachedNativeSearch = nil
		end
	end

	local function FindRecipeRow(recipeID)
		if not (recipeID and recipeRows) then return nil, nil end
		local fallbackBtn, fallbackSt
		for i = 1, activeRecipeCount do
			local btn = recipeRows[i]
			local st = btn and rowState[btn]
			if st and st.entry and st.entry.kind == "recipe" and st.entry.recipeID == recipeID then
				if not st.entry.isFavoriteSection then return btn, st end
				if not fallbackBtn then fallbackBtn, fallbackSt = btn, st end
			end
		end
		return fallbackBtn, fallbackSt
	end

	local function ScrollRowIntoView(btn, st)
		if not (scrollFrame and st and st.y ~= nil) then return false end
		selectedRecipeID = st.entry.recipeID
		selectedInFavorites = st.entry.isFavoriteSection == true
		if InCombat() then
			pendingScrollToRecipe = st.entry.recipeID
			UpdateSelectionHighlight()
			return false
		end
		if scrollFrame.UpdateScrollChildRect then scrollFrame:UpdateScrollChildRect() end
		local viewH = scrollFrame:GetHeight() or 300
		local childH = scrollChild and scrollChild.GetHeight and scrollChild:GetHeight() or 0
		local maxScroll = math.max(scrollFrame:GetVerticalScrollRange() or 0, math.max(0, childH - viewH))
		local target = math.max(0, math.min(maxScroll, st.y - math.floor((viewH - ROW_HEIGHT) * 0.5)))
		scrollFrame:SetVerticalScroll(target)
		UpdateScrollBar()
		PaintVisibleEstimates()
		UpdateSelectionHighlight()
		RestoreGamepadScrollBar()
		return true
	end

	function SL.GetSelectedButton()
		if not (selectedRecipeID and recipeRows) then return nil end
		local btn = FindRecipeRow(selectedRecipeID)
		return btn and btn:IsShown() and btn or nil
	end

	function SL.ScrollToRecipe(recipeID)
		if not recipeID then pendingScrollToRecipe = nil; return false end
		local btn, st = FindRecipeRow(recipeID)
		if btn and st then
			pendingScrollToRecipe = nil
			return ScrollRowIntoView(btn, st)
		end
		-- Expand the recipe's category or sort section if it is currently collapsed (outside combat).
		if activePage and not InCombat() then
			local query = F.RecipeSearchText and F.RecipeSearchText(activePage) or ""
			local collapses = query ~= "" and searchCollapsed or collapsed
			local sortMode = F.ActiveSortMode and F.ActiveSortMode() or "categories"
			local sortKey = sortMode ~= "categories" and ("SORT:" .. sortMode) or nil
			local info = C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo
				and select(2, pcall(C_TradeSkillUI.GetRecipeInfo, recipeID))
			local data = ns.Recipes and ns.Recipes[recipeID]
			local catID = F.RecipeDisplayCategory and F.RecipeDisplayCategory(info or { recipeID = recipeID }, data)
			local unlearnedKey = catID and ("U" .. tostring(catID))
			if (sortKey and collapses[sortKey]) or (catID and (collapses[catID] or collapses[unlearnedKey])) then
				if sortKey then collapses[sortKey] = nil end
				if catID then
					collapses[catID] = nil
					collapses[unlearnedKey] = nil
				end
				pendingScrollToRecipe = recipeID
				SL.Refresh(activePage, true)
				return true
			end
		end
		-- Keep left-list selection in sync even when the destination is filtered out
		-- so the previously viewed row does not stay falsely highlighted.
		selectedRecipeID = recipeID
		UpdateSelectionHighlight()
		-- If background chunk creation is still building rows (e.g. first open of a
		-- switched profession), FinishLayout will scroll as soon as the row is placed.
		pendingScrollToRecipe = recipeID
		return false
	end

	local function BindRowSecurity(btn, entry)
		local st = rowState[btn]
		if not st then return end
		local nativeBtn = entry and entry.kind == "recipe" and entry.learned and nativeButtons[entry.recipeID] or nil
		st.nativeBtn = nativeBtn
		if not InCombat() and btn.SetAttribute then
			local wantType = nativeBtn and "click" or nil
			if st.boundType1 ~= wantType or st.boundNativeBtn ~= nativeBtn then
				btn:SetAttribute("type1", wantType)
				btn:SetAttribute("clickbutton1", nativeBtn)
				st.boundType1 = wantType
				st.boundNativeBtn = nativeBtn
			end
		end
		-- Omit OnSmartNavClick when bound to a native Blizzard row so Gamepad SmartNavigation
		-- activates the SecureActionButtonTemplate securely on A without tainting SchematicForm.
		if nativeBtn then
			btn.OnSmartNavClick = nil
		else
			btn.OnSmartNavClick = HandleAddonSmartNavClick
		end
	end

	local function RebindActiveRows()
		if not recipeRows or activeRecipeCount == 0 or InCombat() then return end
		for i = 1, activeRecipeCount do
			local btn = recipeRows[i]
			local st = btn and rowState[btn]
			if st and st.entry then BindRowSecurity(btn, st.entry) end
		end
	end

	local function ClearNavigationIfUser(isRestore)
		if isRestore then return end
		local navigation = FR.navigation
		if navigation and not navigation.selecting and not navigation.initializing then
			navigation.selected, navigation.pending = nil, nil
			navigation.pendingAsyncOpen = nil
			navigation.pendingFocusRecipe, navigation.pendingFocusLine = nil, nil
			navigation.generation = navigation.generation + 1
			navigation:UpdateBack()
		end
	end

	local function SyncAfterNativeClick(entry, rowBtn)
		if not activePage or not entry then return end
		ClearNavigationIfUser(false)
		pendingScrollToRecipe = nil
		local hadOverlay = (S.panel and S.panel:IsShown())
			or (FR.GatheringPanel and FR.GatheringPanel.Selected and FR.GatheringPanel.Selected())
		if FR.GatheringPanel then FR.GatheringPanel.Hide(activePage, true) end
		if S.panel and S.panel:IsShown() then
			F.HideForeverPanel(activePage, entry.info)
		end
		selectedRecipeID = entry.recipeID
		selectedInFavorites = entry.isFavoriteSection == true
		userSelected = {
			recipeID = entry.recipeID,
			line = S.currentLine,
			info = entry.info,
			isFavoriteSection = selectedInFavorites,
		}
		S.currentSpell = entry.recipeID
		UpdateSelectionHighlight()
		if hadOverlay then
			if FR.Favorites and FR.Favorites.UpdateDetails then FR.Favorites.UpdateDetails(activePage, entry.info) end
			if F.UpdateEnchantTarget then F.UpdateEnchantTarget(activePage) end
			if FR.navigation and FR.navigation.BindNative then FR.navigation:BindNative(activePage) end
			if C_Timer and C_Timer.After and F.PlaceSlider then
				local p = activePage
				C_Timer.After(0, function() F.PlaceSlider(p) end)
			end
		end
		FR.RefreshDiagnosticDetails(activePage, entry.info)
		RestoreGamepadScrollBar()
		if lastSearchText and lastSearchText ~= "" and FR.FlushSearchNativeHydrate
			and C_TradeSkillUI and C_TradeSkillUI.GetRecipeItemNameFilter
			and C_TradeSkillUI.GetRecipeItemNameFilter() ~= "" and C_Timer and C_Timer.After then
			local targetPage = activePage
			C_Timer.After(0, function()
				if targetPage and targetPage:IsVisible() and FR.FlushSearchNativeHydrate then
					FR.FlushSearchNativeHydrate(targetPage)
				end
			end)
		end
	end

	local function SelectAddonEntry(entry, isRestore)
		if not activePage or not entry then return end
		local gathering = FR.GatheringPanel
		if entry.kind == "gathering" then
			if not gathering or InCombat() then return end
		elseif entry.kind ~= "recipe" then return end
		ClearNavigationIfUser(isRestore)
		if not isRestore then pendingScrollToRecipe = nil end
		if entry.kind == "gathering" then
			selectedRecipeID, selectedInFavorites, userSelected = nil, false, nil
			S.currentSpell = nil
			F.HideForeverPanel(activePage, nil, true)
			gathering.Show(activePage, entry)
			UpdateSelectionHighlight()
			return
		end
		if gathering then gathering.Hide(activePage) end
		selectedRecipeID = entry.recipeID
		selectedInFavorites = entry.isFavoriteSection == true
		userSelected = {
			recipeID = entry.recipeID,
			line = S.currentLine,
			info = entry.info,
			isFavoriteSection = selectedInFavorites,
		}
		UpdateSelectionHighlight()
		local info = entry.info
		if not info then return end
		S.currentSpell = info.recipeID
		-- Never call Blizzard's page:SelectRecipe from addon Lua: doing so taints
		-- SchematicForm.currentRecipeInfo and breaks bag/bank actions (UseContainerItem).
		F.ShowForeverRecipe(activePage, info)
		FR.RefreshDiagnosticDetails(activePage, info)
		if not isRestore and lastSearchText and lastSearchText ~= "" and FR.FlushSearchNativeHydrate
			and C_TradeSkillUI and C_TradeSkillUI.GetRecipeItemNameFilter
			and C_TradeSkillUI.GetRecipeItemNameFilter() ~= "" and C_Timer and C_Timer.After then
			local targetPage = activePage
			C_Timer.After(0, function()
				if targetPage and targetPage:IsVisible() and FR.FlushSearchNativeHydrate then
					FR.FlushSearchNativeHydrate(targetPage)
				end
			end)
		end
	end

	function SL.GetUserSelected()
		return userSelected
	end

	function SL.ClearUserSelected()
		userSelected = nil
		if FR.GatheringPanel and activePage then FR.GatheringPanel.Hide(activePage) end
	end

	function SL.SetUserSelected(recipeID, info)
		if not recipeID then userSelected = nil; return end
		userSelected = {
			recipeID = recipeID,
			line = S.currentLine,
			info = info,
			isFavoriteSection = selectedInFavorites,
		}
	end

	function SL.RestoreUserSelected(page)
		local saved = userSelected
		if not saved or not page or saved.line ~= S.currentLine then return false end
		local info = saved.info
		if not info then return false end
		-- Blizzard's native previousRecipeID restores learned recipes securely on Init.
		-- Only restore addon-owned previews (unlearned recipes or learned fallback previews).
		local live = C_TradeSkillUI and type(C_TradeSkillUI.GetRecipeInfo) == "function"
			and select(2, pcall(C_TradeSkillUI.GetRecipeInfo, saved.recipeID))
		if type(live) == "table" and live.recipeID == saved.recipeID and live.learned then
			local current = page.SchematicForm and page.SchematicForm.GetRecipeInfo and page.SchematicForm:GetRecipeInfo()
			if current and current.recipeID == saved.recipeID then
				selectedRecipeID = saved.recipeID
				selectedInFavorites = saved.isFavoriteSection == true
				UpdateSelectionHighlight()
				return false
			end
			if nativeButtons[saved.recipeID] then
				return false
			end
			info = live
		end
		SelectAddonEntry({
			kind = "recipe",
			recipeID = saved.recipeID,
			info = info,
			isFavoriteSection = saved.isFavoriteSection,
		}, true)
		return true
	end

	local function GetHeaderRow(index)
		headerRows = headerRows or {}
		local btn = headerRows[index]
		if btn then return btn, false end
		local created = CreateDetachedFrame("Button", scrollChild, "ProfessionsRecipeListCategoryTemplate")
			or CreateDetachedFrame("Button", scrollChild, "ListHeaderVisualTemplate")
		if created then
			btn = created
			if btn.RankBar then btn.RankBar:Hide() end
			btn:SetScript("OnEnter", _G.ListHeaderMixin and _G.ListHeaderMixin.OnEnter or nil)
			btn:SetScript("OnLeave", _G.ListHeaderMixin and _G.ListHeaderMixin.OnLeave or nil)
		else
			btn = CreateDetachedFrame("Button", scrollChild) or CreateFrame("Button", nil, scrollChild)
			local bg = btn:CreateTexture(nil, "BACKGROUND")
			bg:SetAllPoints(btn)
			bg:SetColorTexture(0.16, 0.14, 0.10, 0.6)
		end
		btn:SetHeight(HEADER_HEIGHT)
		btn:EnableMouse(true)
		local label = btn.ButtonText or btn:GetFontString()
		if not label then
			label = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
			label:SetPoint("LEFT", btn, "LEFT", 10, 0)
			label:SetPoint("RIGHT", btn, "RIGHT", -24, 0)
			label:SetJustifyH("LEFT")
		end
		local collapseLabel
		if not btn.UpdateCollapsedState then
			collapseLabel = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
			collapseLabel:SetPoint("RIGHT", btn, "RIGHT", -8, 0)
		end
		rowState[btn] = { label = label, collapseLabel = collapseLabel, entry = nil }
		local function ToggleHeader(self)
			local st = rowState[self]
			local entry = st and st.entry
			if not entry then return true end
			local collapses = lastSearchText ~= "" and searchCollapsed or collapsed
			collapses[entry.categoryID] = not collapses[entry.categoryID]
			SL.Refresh(activePage, true)
			return true
		end
		btn.OnSmartNavClick = ToggleHeader
		btn:SetScript("OnClick", nil)
		btn:SetScript("OnMouseUp", function(self, mouseButton, upInside)
			if mouseButton == "LeftButton" and upInside ~= false then ToggleHeader(self) end
		end)
		headerRows[index] = btn
		return btn, true
	end

	local function HandleModifiedRecipeClick(entry)
		if IsModifiedClick and IsModifiedClick("CHATLINK") then
			local link
			if F.IsAuctionHouseLinkTarget and F.IsAuctionHouseLinkTarget() and F.ResolveAuctionRecipeLink then
				link = F.ResolveAuctionRecipeLink(entry.recipeID, entry.learned == true)
			end
			if not link and C_TradeSkillUI and type(C_TradeSkillUI.GetRecipeLink) == "function" then
				local ok, recipeLink = pcall(C_TradeSkillUI.GetRecipeLink, entry.recipeID)
				if ok and type(recipeLink) == "string" and recipeLink ~= "" then link = recipeLink end
			end
			if not link and C_Spell and type(C_Spell.GetSpellLink) == "function" then
				local ok, spellLink = pcall(C_Spell.GetSpellLink, entry.recipeID)
				if ok and type(spellLink) == "string" and spellLink ~= "" then link = spellLink end
			end
			if not link and type(GetSpellLink) == "function" then
				local ok, spellLink = pcall(GetSpellLink, entry.recipeID)
				if ok and type(spellLink) == "string" and spellLink ~= "" then link = spellLink end
			end
			if link then
				if HandleModifiedItemClick then
					if F.HandleModifiedLinkClick then F.HandleModifiedLinkClick(link)
					else HandleModifiedItemClick(link) end
				elseif F.InsertChatLink then
					F.InsertChatLink(link)
				elseif ChatEdit_InsertLink then
					ChatEdit_InsertLink(link)
				end
			end
			return true
		end
		if IsModifiedClick and IsModifiedClick("DRESSUP") then
			local itemLink
			if C_TradeSkillUI and type(C_TradeSkillUI.GetRecipeItemLink) == "function" then
				local ok, link = pcall(C_TradeSkillUI.GetRecipeItemLink, entry.recipeID)
				if ok and type(link) == "string" and link ~= "" then itemLink = link end
			end
			if not itemLink then
				local data = ns.Recipes and ns.Recipes[entry.recipeID]
				local outID = data and data[4] and data[4][1]
				local getInfo = outID and (C_Item and C_Item.GetItemInfo or GetItemInfo)
				if getInfo then
					local _, link = getInfo(outID)
					if type(link) == "string" and link ~= "" then itemLink = link end
				end
			end
			if itemLink then
				if HandleModifiedItemClick then
					HandleModifiedItemClick(itemLink)
				elseif DressUpItemLink then
					DressUpItemLink(itemLink)
				end
			end
			return true
		end
		return false
	end

	HandleAddonSmartNavClick = function(self)
		local st = rowState[self]
		local entry = st and st.entry
		if entry then SelectAddonEntry(entry) end
		return true
	end

	HandleRowPostClick = function(self, mouseButton)
		local st = rowState[self]
		local entry = st and st.entry
		if not entry then return end
		if entry.kind == "gathering" then
			if mouseButton == "LeftButton" then SelectAddonEntry(entry) end
			return
		end
		if mouseButton == "RightButton" then
			-- Use our addon-owned context popup in Mouse/Keyboard mode so Blizzard's
			-- MenuUtil manager is never entered from addon code. Gamepad uses native Y/More.
			if not IsGamepad() and FR.Favorites.Editable() and FR.Favorites.ShowContextMenu then
				FR.Favorites.ShowContextMenu(self, entry.info)
			end
			return
		end
		if mouseButton ~= "LeftButton" then return end
		if HandleModifiedRecipeClick(entry) then return end
		if st.nativeBtn then
			SyncAfterNativeClick(entry, self)
		else
			SelectAddonEntry(entry)
		end
	end

	local function GetRecipeRow(index)
		recipeRows = recipeRows or {}
		local btn = recipeRows[index]
		if btn then return btn, false end
		-- Use SecureActionButtonTemplate (no buttonContext, secure OnClick = SecureActionButton_OnClick)
		-- so learned recipe rows delegate LeftButton directly to Blizzard's materialized native row
		-- via type1="click" + clickbutton1 without ever calling page:SelectRecipe from addon Lua.
		local created = CreateDetachedFrame("Button", scrollChild, "SecureActionButtonTemplate")
		if created then
			btn = created
		else
			btn = CreateDetachedFrame("Button", scrollChild) or CreateFrame("Button", nil, scrollChild)
		end
		btn:SetHeight(ROW_HEIGHT)
		btn:EnableMouse(true)
		btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		if btn.SetAttribute and not InCombat() then
			btn:SetAttribute("useOnKeyDown", false)
			btn:SetAttribute("shift-type1", "")
			btn:SetAttribute("ctrl-type1", "")
			btn:SetAttribute("alt-type1", "")
		end
		local sel = btn:CreateTexture(nil, "OVERLAY", nil, 2)
		if sel.SetAtlas then
			sel:SetAtlas("Professions_Recipe_Active", true)
			sel:SetPoint("CENTER", btn, "CENTER", 0, -1)
		else
			sel:SetAllPoints(btn)
			sel:SetColorTexture(1, 0.82, 0, 0.22)
		end
		sel:Hide()
		local hl = btn:CreateTexture(nil, "HIGHLIGHT")
		if hl.SetAtlas then
			hl:SetAtlas("Professions_Recipe_Hover", true)
			hl:SetAlpha(0.5)
			hl:SetPoint("CENTER", btn, "CENTER", 0, -1)
		else
			hl:SetAllPoints(btn)
			hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
			hl:SetBlendMode("ADD")
		end
		local chance = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		chance:SetPoint("LEFT", btn, "LEFT", 2, 0)
		chance:SetWidth(36)
		chance:SetJustifyH("CENTER")
		local skillUpArrow = btn:CreateTexture(nil, "OVERLAY")
		skillUpArrow:Hide()
		local skillUpCount = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		skillUpCount:SetPoint("RIGHT", skillUpArrow, "LEFT", 0, 1)
		skillUpCount:Hide()
		local cost = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		cost:SetPoint("RIGHT", btn, "RIGHT", -5, 0)
		cost:SetJustifyH("RIGHT")
		local label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight_NoShadow")
		label:SetHeight(14)
		label:SetPoint("LEFT", btn, "LEFT", 40, 0)
		label:SetPoint("RIGHT", cost, "LEFT", -6, 0)
		label:SetJustifyH("LEFT")
		label:SetWordWrap(false)
		local count = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight_NoShadow")
		count:SetHeight(14)
		count:SetJustifyH("LEFT")
		count:SetWordWrap(false)
		count:Hide()
		rowState[btn] = {
			hoverTex = hl,
			hoverAlpha = hl.GetAlpha and hl:GetAlpha() or 1,
			selectedTex = sel,
			chance = chance,
			skillUpArrow = skillUpArrow,
			skillUpCount = skillUpCount,
			cost = cost,
			label = label,
			count = count,
			leftInset = 40,
			showCost = true,
			showProfitTooltip = false,
			onSmartNavSelect = btn.OnSmartNavSelect,
			onSmartNavDeselect = btn.OnSmartNavDeselect,
			entry = nil,
			nativeBtn = nil,
		}
		local st = rowState[btn]
		st.showProfitOnFocus = function(self, ...)
			if st.onSmartNavSelect then st.onSmartNavSelect(self, ...) end
			ShowRowProfitTooltip(self)
		end
		st.hideProfitOnFocus = function(self, ...)
			if st.onSmartNavDeselect then st.onSmartNavDeselect(self, ...) end
			F.HidePanelTooltip(self)
		end
		local onHide = btn.GetScript and btn:GetScript("OnHide")
		btn:SetScript("OnHide", function(self)
			if onHide then onHide(self) end
			if st.showProfitTooltip then F.HidePanelTooltip(self) end
		end)
		btn:SetScript("PostClick", HandleRowPostClick)
		recipeRows[index] = btn
		return btn, true
	end

	local function EnsureFrame(page)
		if scrollFrame and activePage == page then return scrollFrame end
		local list = page and page.RecipeList
		local box = list and list.ScrollBox
		if not list or not box then return nil end
		activePage = page
		SaveNativeBoxGeometry(box)
		scrollFrame = CreateFrame("ScrollFrame", nil, list)
		scrollFrame:SetFrameLevel(box:GetFrameLevel() + 5)
		scrollFrame:SetClipsChildren(true)
		ApplyScrollFramePoints(page)
		scrollFrame:EnableMouse(true)
		scrollFrame:EnableMouseWheel(true)
		scrollFrame:SetScript("OnMouseWheel", function(self, delta)
			if InCombat() then return end
			local current = self:GetVerticalScroll() or 0
			local maxScroll = self:GetVerticalScrollRange() or 0
			local nextScroll = math.max(0, math.min(maxScroll, current - delta * ROW_HEIGHT * 3))
			self:SetVerticalScroll(nextScroll)
		end)
		scrollFrame:SetScript("OnVerticalScroll", function()
			UpdateScrollBar()
			PaintVisibleEstimates()
			ClampGamepadCursor()
		end)
		scrollFrame:SetScript("OnScrollRangeChanged", function()
			UpdateScrollBar()
			PaintVisibleEstimates()
		end)
		scrollChild = CreateFrame("Frame", nil, scrollFrame)
		local initW = (list.GetWidth and list:GetWidth() and (list:GetWidth() - 32)) or (box.GetWidth and box:GetWidth()) or 240
		scrollChild:SetSize(math.max(180, initW - 4), 1)
		scrollFrame:SetScrollChild(scrollChild)
		local okBar, createdBar = pcall(CreateFrame, "EventFrame", nil, list, "MinimalScrollBar")
		if okBar and createdBar then
			scrollBar = createdBar
			scrollBar:Hide()
			scrollBar:SetFrameLevel(scrollFrame:GetFrameLevel() + 2)
			scrollBar:ClearAllPoints()
			scrollBar:SetPoint("TOPLEFT", scrollFrame, "TOPRIGHT", 4, 0)
			scrollBar:SetPoint("BOTTOMLEFT", scrollFrame, "BOTTOMRIGHT", 4, 0)
			-- Render the (R) thumb hint with an addon-owned texture instead of taking
			-- Blizzard's shared GamepadScrollBarHint singleton from active panels (AH/bags).
			local thumb = (scrollBar.GetThumb and scrollBar:GetThumb()) or (scrollBar.Track and scrollBar.Track.Thumb)
			if thumb and thumb.CreateTexture then
				scrollHint = thumb:CreateTexture(nil, "OVERLAY")
				scrollHint:SetPoint("CENTER", thumb, "CENTER", 0, 0)
				scrollHint:SetSize(48, 48)
				if scrollHint.SetAtlas then scrollHint:SetAtlas("gamepad-xbox1-stick-updown-flat-normal") end
				scrollHint:Hide()
			end
			if scrollBar.RegisterCallback then
				pcall(scrollBar.RegisterCallback, scrollBar, "OnScroll", function(_, pct)
					if syncingBar or not scrollFrame or InCombat() then return end
					local maxScroll = scrollFrame:GetVerticalScrollRange() or 0
					if maxScroll > 0 then
						scrollFrame:SetVerticalScroll(math.max(0, math.min(maxScroll, pct * maxScroll)))
					end
				end)
			end
		end
		PrepareNativeBox(page)
		if list.ScrollBar then
			list.ScrollBar:SetAlpha(0)
			list.ScrollBar:EnableMouse(false)
		end
		return scrollFrame
	end

	local function CompareBySkillDesc(a, b)
		local lr, rr = a.info, b.info
		local left, right = F.SkillKeys(lr), F.SkillKeys(rr)
		if left ~= right then
			if left == nil then return false end
			if right == nil then return true end
			return left > right
		end
		local names = strcmputf8i(lr.name or "", rr.name or "")
		if names ~= 0 then return names < 0 end
		return lr.recipeID < rr.recipeID
	end

	local function LearnedMatchesSlot(spell, data, slotMatches, matchesSlot)
		if not slotMatches then return true end
		if data then return matchesSlot(data) end
		local link = C_TradeSkillUI and C_TradeSkillUI.GetRecipeItemLink and C_TradeSkillUI.GetRecipeItemLink(spell)
		local itemID = type(link) == "string" and not F.IsSecretValue(link) and tonumber(link:match("item:(%d+)"))
		if not itemID then return false end
		return matchesSlot({ [4] = { itemID } })
	end

	local function SupplementalLearnedFilter()
		local api = C_TradeSkillUI
		local firstCraft = api.GetOnlyShowFirstCraftRecipes and api.GetOnlyShowFirstCraftRecipes()
		-- Keep Blizzard's results when an engine filter cannot be reproduced from recipe info.
		if (api.GetShowLearned and not api.GetShowLearned())
			or (firstCraft and not api.IsRecipeFirstCraft)
			or (api.AnyRecipeCategoriesFiltered and api.AnyRecipeCategoriesFiltered())
			or (Professions and Professions.AreAllSourcesUnfiltered and not Professions.AreAllSourcesUnfiltered())
			or (api.IsNPCCrafting and api.IsNPCCrafting()) then return end
		local profession = FR.lastInfo and FR.lastInfo.professionID
		return function(info, data)
			if data and data[1] ~= S.currentLine then return false end
			if profession and api.IsRecipeInSkillLine and not api.IsRecipeInSkillLine(info.recipeID, profession) then return false end
			if firstCraft and not api.IsRecipeFirstCraft(info.recipeID) then return false end
			return true
		end
	end

	local function CollectEntries(page, excludedSpecs)
		local entries = {}
		local catNames, catUIOrder, catOrder, catGroups = {}, {}, {}, {}
		local seenIDs = {}
		local linkedView = F.IsLinkedView()
		local mine = UnitFactionGroup and (UnitFactionGroup("player") == "Horde" and "H" or "A") or nil
		local hideMissing = ForeverRecipesDB and ForeverRecipesDB.showMissing == false
		local hideLearned = ForeverRecipesDB and ForeverRecipesDB.showLearned == false
		local sourceFilter = ForeverRecipesDB and ForeverRecipesDB.sourceFilter
		local appearanceFilter = F.ActiveAppearanceFilter()
		local alwaysShowLearned = ForeverRecipesDB and ForeverRecipesDB.alwaysShowLearned == true
		local matchesNative, slotMatches, matchesEnchantGroup, matchesMaterials, matchesSlot = F.NativeRecipeFilter()
		local onlyMakeable = not linkedView and F.OnlyShowMakeableRecipes()
		local onlySkillUp = not linkedView and F.OnlyShowSkillUpRecipes()
		local relaxedMaterials = FR.MaterialFilter and FR.MaterialFilter.Relaxed and FR.MaterialFilter.Relaxed()
			and onlyMakeable
		local box = page.RecipeList and page.RecipeList.ScrollBox
		local provider = box and box.GetDataProvider and box:GetDataProvider()
		local query = F.RecipeSearchText(page)
		local searching = query ~= ""
		local quotedSearch = F.IsQuotedTitleSearch and F.IsQuotedTitleSearch(query)
		local onlyFavorites = FR.RecipeFilters and FR.RecipeFilters.OnlyFavoritesEnabled and FR.RecipeFilters.OnlyFavoritesEnabled()
		if query ~= lastSearchText then searchCollapsed = {} end
		local categoryCollapses = searching and searchCollapsed or collapsed
		searchItems = {}
		searchItemsChanged = nil
		local matchesSearch = F.RecipeSearchMatcher(query, searchItems)

		local function IsWrongFactionVariant(data)
			local variant = data and data.meta and data.meta.variantFaction
			return variant and not linkedView and mine and variant ~= mine
		end

		local function EnsureCat(catID, name, uiOrder)
			local id = catID or 0
			if not catGroups[id] then
				catOrder[#catOrder + 1] = id
				catGroups[id] = {}
			end
			if name and not catNames[id] then catNames[id] = name end
			if uiOrder ~= nil and catUIOrder[id] == nil then catUIOrder[id] = uiOrder end
			return catGroups[id]
		end

		local allNodes = {}
		if provider and provider.EnumerateEntireRange then
			for _, node in provider:EnumerateEntireRange() do
				allNodes[#allNodes + 1] = node
			end
		end
		local isKnown = F.BuildKnownCheck(allNodes)
		local nativeKnown = {}

		local favorites = {}
		local function AddRecipe(info, data, learned)
			local spell = info.recipeID
			seenIDs[spell] = true
			local rel = data and not linkedView and F.RelativeDifficulty(data[2], page) or info.relativeDifficulty
			if not learned then info.relativeDifficulty = rel end
			local catID = F.RecipeDisplayCategory(info, data)
			if catID and catID > 0 and not catNames[catID] then
				local ok, ci = pcall(C_TradeSkillUI.GetCategoryInfo, catID)
				if ok and ci then EnsureCat(catID, ci.name, ci.uiOrder) end
			end
			local group = EnsureCat(catID)
			local item = { kind = "recipe", recipeID = spell, info = info, learned = learned, relativeDifficulty = rel }
			group[#group + 1] = item
			if FR.Favorites.Sync(info) then
				favorites[#favorites + 1] = {
					kind = "recipe",
					recipeID = spell,
					info = info,
					learned = learned,
					relativeDifficulty = rel,
					isFavoriteSection = true,
				}
			end
		end

		local api = C_TradeSkillUI
		local profession = FR.lastInfo and FR.lastInfo.professionID
		local lineKey = S.currentLine or profession
		local useCachedSearch = searching and cachedNativeSearch
			and cachedNativeSearch.profession == lineKey and cachedNativeSearch.query == query
		local nativeSearchMatches = not api.GetRecipeItemNameFilter
			or strtrim(api.GetRecipeItemNameFilter() or "") == query
		local requireSearchMatch = searching and not useCachedSearch
			and not nativeSearchMatches and not F.IsRecipeLevelSearch(query)

		local function AddLearned(info, supplemental)
			local spell = info.recipeID
			nativeKnown[spell] = true
			local data = ns.Recipes[spell]
			if hideLearned or seenIDs[spell] or IsWrongFactionVariant(data) or matchesEnchantGroup(data) == false then return end
			if (supplemental or quotedSearch or requireSearchMatch) and not matchesSearch(info, data) then return end
			if supplemental and not supplemental(info, data) then return end
			if not linkedView and slotMatches and not LearnedMatchesSlot(spell, data, slotMatches, matchesSlot) then return end
			if onlySkillUp then
				local meta = data and data.meta
				if data and (not meta or meta.thresholdsKnown) then
					if F.RelativeDifficulty(data[2]) == Enum.TradeskillRelativeDifficulty.Trivial then return end
				elseif not info.canSkillUp and (info.numSkillUps or 0) <= 0 then return end
			end
			if onlyFavorites and not FR.Favorites.IsFavorite(info) then return end
			if excludedSpecs and not F.MatchesSpecialization(data, excludedSpecs) then return end
			if FR.RecipeFilters and not FR.RecipeFilters.Matches(spell, data, true) then return end
			if not F.MatchesAppearanceFilter(spell, data, appearanceFilter) then return end
			if relaxedMaterials then
				if data then
					if not matchesMaterials(data) then return end
				elseif GetCraftableCount({ info = info, learned = true }) <= 0 then return end
			elseif onlyMakeable and GetCraftableCount({ info = info, learned = true }) <= 0 then return end
			if not alwaysShowLearned and not linkedView then
				if data then
					if not F.MatchesSourceFilter(spell, data, sourceFilter, true) then return end
				elseif sourceFilter ~= nil and sourceFilter.unknown ~= true then return end
			end
			AddRecipe(info, data, true)
		end

		local nativeInfo = {}
		local function ReadRecipe(spell)
			if nativeInfo[spell] == nil then
				local ok, info = pcall(api.GetRecipeInfo, spell)
				if not ok then info = nil end
				if info and info.previousRecipeID and Professions and Professions.GetFirstRecipe then
					info = Professions.GetFirstRecipe(info)
				end
				nativeInfo[spell] = info or false
			end
			return nativeInfo[spell]
		end
		-- This read also covers the interval before Blizzard installs its rebuilt provider.
		local filteredIDs
		if useCachedSearch then
			local allowed
			if api.GetFilteredRecipeIDs then
				local ok, cur = pcall(api.GetFilteredRecipeIDs)
				if ok and type(cur) == "table" then
					allowed = {}
					for _, id in ipairs(cur) do allowed[id] = true end
				end
			end
			if allowed then
				filteredIDs = {}
				for _, id in ipairs(cachedNativeSearch.ids) do
					if allowed[id] then filteredIDs[#filteredIDs + 1] = id end
				end
			else
				filteredIDs = cachedNativeSearch.ids
			end
		elseif (searching or (lineKey == lastProfessionID and lastSearchText and lastSearchText ~= ""
			and (not api.GetRecipeItemNameFilter or api.GetRecipeItemNameFilter() == "")))
			and api.GetFilteredRecipeIDs and api.GetRecipeInfo then
			local ok, ids = pcall(api.GetFilteredRecipeIDs)
			if ok and type(ids) == "table" then filteredIDs = ids end
		end
		for _, node in ipairs(allNodes) do
			local d = node and node.GetData and node:GetData()
			if d and d.categoryInfo and d.categoryInfo.categoryID ~= -1 then
				EnsureCat(d.categoryInfo.categoryID, d.categoryInfo.name, d.categoryInfo.uiOrder)
			elseif d and d.recipeInfo and not d.recipeInfo.favoritesInstance and d.recipeInfo.recipeID then
				if not d.recipeInfo.previousRecipeID then nativeInfo[d.recipeInfo.recipeID] = d.recipeInfo end
				if not filteredIDs and d.recipeInfo.learned then AddLearned(d.recipeInfo) end
			end
		end
		for _, spell in ipairs(filteredIDs or {}) do
			if searching or not profession or not api.IsRecipeInSkillLine or api.IsRecipeInSkillLine(spell, profession) then
				local info = ReadRecipe(spell)
				if info and info.recipeID and info.learned then AddLearned(info) end
			end
		end
		local nativeRelaxed = relaxedMaterials and api.GetOnlyShowMakeableRecipes and api.GetOnlyShowMakeableRecipes() == true
		if ((searching and not F.IsRecipeLevelSearch(query)) or nativeRelaxed) and S.currentLine and api.GetRecipeInfo then
			local supplemental = not hideLearned and SupplementalLearnedFilter()
			local ok, ids = pcall(api.GetAllRecipeIDs)
			if not ok or type(ids) ~= "table" or #ids == 0 then ids = F.GetLineList(S.currentLine) end
			for _, spell in ipairs(ids) do
				if not nativeKnown[spell] then
					local info = ReadRecipe(spell)
					if info and info.recipeID and info.learned then
						nativeKnown[spell] = true
						if supplemental then AddLearned(info, supplemental) end
					end
				end
			end
		end

		if S.currentLine and not hideMissing then
			for _, spell in ipairs(F.GetLineList(S.currentLine)) do
				local data = ns.Recipes[spell]
				if data and not seenIDs[spell] and not nativeKnown[spell] and not isKnown(spell) and not IsWrongFactionVariant(data) then
					if matchesNative(data)
						and (not excludedSpecs or F.MatchesSpecialization(data, excludedSpecs))
						and (not FR.RecipeFilters or FR.RecipeFilters.Matches(spell, data, false))
						and F.MatchesSourceFilter(spell, data, sourceFilter)
						and F.MatchesAppearanceFilter(spell, data, appearanceFilter) then
						local info = F.BuildRecipeInfo(spell, data)
						if (not onlyFavorites or FR.Favorites.IsFavorite(info)) and matchesSearch(info, data) then AddRecipe(info, data, false) end
					end
				end
			end
		end

		local sortMode = F.ActiveSortMode()
		S.sortComparatorMode = sortMode
		FR.sortComparatorKey = FR.SortMetricKey(sortMode)
		local keyParts = { "M" .. sortMode }
		local function EmitSection(key, name, list)
			if #list == 0 then return end
			local isCollapsed = categoryCollapses[key] == true
			keyParts[#keyParts + 1] = "C" .. tostring(key) .. (isCollapsed and "-" or "+")
			entries[#entries + 1] = {
				kind = "category",
				categoryID = key,
				name = name,
				collapsed = isCollapsed,
			}
			if not isCollapsed then
				local entryKey = ns.Gathering and ns.Gathering.EntryKey
				for _, item in ipairs(list) do
					keyParts[#keyParts + 1] = item.kind == "gathering"
						and ("G" .. tostring(entryKey and entryKey(item) or item.itemID or item.zoneID))
						or (tostring(item.recipeID) .. (item.learned and "1" or "0"))
					entries[#entries + 1] = item
				end
			end
		end

		local function EmitGathering()
			if ns.Gathering and FR.GatheringPanel and (not FR.GatheringPanel.IsEnabled or FR.GatheringPanel.IsEnabled()) and not linkedView then
				local matchName = searching and F.RecipeNameMatcher(query) or nil
				EmitSection("gathering" .. tostring(S.currentLine), L["Gathering"],
					ns.Gathering.Entries(S.currentLine, matchName, searchItems))
			end
		end

		if sortMode ~= "categories" then
			local playerSkill = FR.lastInfo and FR.lastInfo.skillLevel or 0
			local maxSkill = FR.lastInfo and (FR.lastInfo.maxSkillLevel or FR.lastInfo.skillMax or FR.lastInfo.skillCap)
			local needAH, needDE, needVendor = F.SortRecoveryRoutes(sortMode)
			local chanceSort, profitSort = sortMode == "chance", F.IsProfitSortMode(sortMode)
			local function AssignSortKeys(item, metric)
				item.sortEligible = true
				item.sortChance = F.SortChanceKey(sortMode, metric)
				if chanceSort then
					item.sortValue = metric and metric.costComplete and metric.cost or nil
				elseif profitSort then
					item.sortValue = metric and metric[sortMode] and -metric[sortMode] or nil
				else
					item.sortValue = FR.SortMetricValue(sortMode, metric)
				end
			end
			local function CompareSortItems(a, b)
				if (a.sortEligible == true) ~= (b.sortEligible == true) then
					return a.sortEligible == true
				end
				local lr, rr = a.info, b.info
				local result
				if chanceSort then
					result = F.CompareMetric(a.sortChance, b.sortChance)
					if result ~= nil then return result end
				end
				result = F.CompareMetric(a.sortValue, b.sortValue)
				if result ~= nil then return result end
				if not chanceSort then
					result = F.CompareMetric(a.sortChance, b.sortChance)
					if result ~= nil then return result end
				end
				local names = strcmputf8i(lr.name or "", rr.name or "")
				if names ~= 0 then return names < 0 end
				return lr.recipeID < rr.recipeID
			end
			local flat = {}
			for _, catID in ipairs(catOrder) do
				for _, item in ipairs(catGroups[catID] or {}) do
					local data = ns.Recipes[item.recipeID]
					local metric = data and ns.Crafting.Metrics(item.recipeID, data, playerSkill, F.RequiredSkill(item.recipeID),
							maxSkill, linkedView, needAH, needDE, needVendor)
					S.sortMetrics[item.recipeID] = metric
					if F.MatchesSortEligibility(sortMode, metric) then
						AssignSortKeys(item, metric)
						flat[#flat + 1] = item
					end
				end
			end
			for _, fav in ipairs(favorites) do
				local metric = S.sortMetrics[fav.recipeID]
				if F.MatchesSortEligibility(sortMode, metric) then
					AssignSortKeys(fav, metric)
				else
					fav.sortEligible = false
					fav.sortChance = nil
					fav.sortValue = nil
				end
			end
			if #favorites > 1 then table.sort(favorites, CompareSortItems) end
			EmitSection(-1, PROFESSIONS_CATEGORY_FAVORITE or L["Favorites"], favorites)
			table.sort(flat, CompareSortItems)
			if #flat > 0 then
				local headerName = sortMode
				for _, choice in ipairs(F.SORT_CHOICES or {}) do
					if choice[1] == sortMode then headerName = choice[2]; break end
				end
				EmitSection("SORT:" .. sortMode, headerName, flat)
			end
			EmitGathering()
			return entries, table.concat(keyParts, ","), query
		end

		if #favorites > 1 then table.sort(favorites, CompareBySkillDesc) end
		EmitSection(-1, PROFESSIONS_CATEGORY_FAVORITE or L["Favorites"], favorites)

		table.sort(catOrder, function(a, b)
			local oa, ob = catUIOrder[a] or 9999, catUIOrder[b] or 9999
			if oa ~= ob then return oa < ob end
			return strcmputf8i(catNames[a] or "", catNames[b] or "") < 0
		end)
		for _, catID in ipairs(catOrder) do
			local list = catGroups[catID]
			if list and #list > 1 then table.sort(list, CompareBySkillDesc) end
		end

		local splitLearnedFirst = F.LearnedCategoriesFirst()
		if splitLearnedFirst then
			local function EmitGroup(wantLearned)
				for _, catID in ipairs(catOrder) do
					local list = {}
					for _, item in ipairs(catGroups[catID] or {}) do
						if (item.learned == true) == wantLearned then list[#list + 1] = item end
					end
					local colKey = wantLearned and catID or ("U" .. tostring(catID))
					EmitSection(colKey, catNames[catID] or (L["Category "] .. tostring(catID)), list)
				end
			end
			EmitGroup(true)
			EmitGroup(false)
		else
			for _, catID in ipairs(catOrder) do
				EmitSection(catID, catNames[catID] or (L["Category "] .. tostring(catID)), catGroups[catID])
			end
		end
		EmitGathering()
		return entries, table.concat(keyParts, ","), query
	end

	local function SetOverlayActive(page, active)
		local list = page and page.RecipeList
		local bar = list and list.ScrollBar
		overlayActive = active == true
		if not active then
			buildGeneration = buildGeneration + 1
			syncGeneration = syncGeneration + 1
			SL.pendingRefresh = nil
			SL.pendingShowRefresh = nil
			SL.pendingNav = nil
			searchRefreshRequest, searchItems, searchItemsChanged = nil, {}, nil
			cachedNativeSearch = nil
			lastProfessionID = nil
			lastSearchText = nil
			lastStructureKey = nil
			lastExcludedSpecs = nil
			userSelected = nil
			ClearNativeButtons()
			if FR.GatheringPanel and page then FR.GatheringPanel.Hide(page) end
			activeRecipeCount = 0
			if not InCombat() then
				if scrollFrame then scrollFrame:Hide() end
				if scrollBar then scrollBar:Hide() end
			end
			RestoreNativeBox(page)
			if bar then
				bar:SetAlpha(1)
				bar:EnableMouse(true)
			end
			if page then F.HideForeverPanel(page, nil, true) end
			return
		end
		if scrollFrame and not InCombat() then scrollFrame:Show() end
		PrepareNativeBox(page)
		if bar then
			bar:SetAlpha(0)
			bar:EnableMouse(false)
		end
	end

	function SL.Attach(page)
		activePage = page
		if page and not F.IsLinkedView() then PrepareNativeBox(page) end
	end

	function SL.SearchItemLoaded(itemID)
		if not searchItems[itemID] then return end
		searchItems[itemID] = nil
		searchItemsChanged = true
		return true
	end

	local function SpecializationExclusionsChanged(excluded)
		if not excluded or not lastExcludedSpecs then return excluded ~= lastExcludedSpecs end
		for id in pairs(excluded) do
			if not lastExcludedSpecs[id] then return true end
		end
		for id in pairs(lastExcludedSpecs) do
			if not excluded[id] then return true end
		end
		return false
	end

	function SL.SpecializationFilterChanged()
		return SpecializationExclusionsChanged(F.SpecializationExclusions(S.currentLine))
	end

	function SL.QueueSearchRefresh(page)
		if not page or page ~= activePage or not page:IsVisible() or F.IsLinkedView() then return end
		if not searchItemsChanged and F.RecipeSearchText(page) == lastSearchText then return end
		local profession = S.currentLine or (FR.lastInfo and FR.lastInfo.professionID)
		if searchRefreshRequest and searchRefreshRequest.profession == profession then return end
		local request = { profession = profession }
		searchRefreshRequest = request
		C_Timer.After(0, function()
			if request ~= searchRefreshRequest then return end
			searchRefreshRequest = nil
			if page ~= activePage or not page:IsVisible() or F.IsLinkedView()
				or request.profession ~= (S.currentLine or (FR.lastInfo and FR.lastInfo.professionID)) then return end
			local query = F.RecipeSearchText(page)
			if query ~= lastSearchText then
				SL.Refresh(page, false)
			elseif searchItemsChanged then
				SL.Refresh(page, true)
			end
		end)
	end

	function SL.SyncNativeButtonsOnly(page, lineKey, query)
		if not page or page ~= activePage or not overlayActive or InCombat() or F.IsLinkedView() then return false end
		if not page:IsVisible() or not lastStructureKey then return false end
		if not (lineKey and lineKey == lastProfessionID and query and query ~= "" and query == lastSearchText) then return false end
		if not (cachedNativeSearch and cachedNativeSearch.profession == lineKey and cachedNativeSearch.query == query) then return false end
		RefreshNativeButtons(page)
		RebindActiveRows()
		WireNativeRowProxies()
		return true
	end

	function SL.Refresh(page, forceKeepScroll)
		if not page then return end
		if F.IsLinkedView() then
			SetOverlayActive(page, false)
			return
		end
		if not page:IsVisible() then
			SL.pendingShowRefresh = page
			return
		end
		SL.pendingShowRefresh = nil
		if InCombat() then SL.pendingRefresh = page; return end
		SL.pendingRefresh = nil
		local sf = EnsureFrame(page)
		if not sf then return end
		searchRefreshRequest = nil -- this build reads the current query and item data
		SetOverlayActive(page, true)
		RefreshNativeButtons(page)
		local width = math.max(180, sf:GetWidth() or 240)
		local rowWidth = math.max(160, width - 4)
		local excludedSpecs
		if ForeverRecipesDB and ForeverRecipesDB.onlyMySpecialization == true then
			excludedSpecs = F.SpecializationExclusions(S.currentLine)
		end
		local specializationChanged = SpecializationExclusionsChanged(excludedSpecs)
		lastExcludedSpecs = excludedSpecs
		local entries, structureKey, query = CollectEntries(page, excludedSpecs)
		local profID = S.currentLine or (FR.lastInfo and FR.lastInfo.professionID)
		if query ~= "" and FR.QueueSearchNativeHydrate then
			FR.QueueSearchNativeHydrate(page, query, profID)
		elseif FR.CancelSearchNativeHydrate then
			FR.CancelSearchNativeHydrate()
		end
		local professionChanged = profID ~= lastProfessionID
		local searchChanged = query ~= lastSearchText
		local structureChanged = professionChanged or searchChanged or (structureKey ~= lastStructureKey)
		lastProfessionID = profID
		lastSearchText = query
		lastStructureKey = structureKey
		local gathering = FR.GatheringPanel and FR.GatheringPanel.Selected()
		if gathering and (gathering.line ~= S.currentLine or (FR.GatheringPanel.IsEnabled and not FR.GatheringPanel.IsEnabled())) then
			FR.GatheringPanel.Hide(page)
			gathering = nil
		end
		if page.RecipeList and page.RecipeList.NoResultsText then
			page.RecipeList.NoResultsText:SetShown(#entries == 0)
		end

		-- Fast in-place update when list structure didn't change: eliminates background-update flashes.
		if not structureChanged then
			RebindActiveRows()
			WireNativeRowProxies()
			SL.RefreshCounts()
			SL.RefreshEstimates()
			UpdateSelectionHighlight()
			if FR.navigation and FR.navigation.SyncSecureTargets then
				FR.navigation:SyncSecureTargets()
			end
			if pendingScrollToRecipe then
				local targetID = pendingScrollToRecipe
				local btn, st = FindRecipeRow(targetID)
				if btn and st then
					pendingScrollToRecipe = nil
					ScrollRowIntoView(btn, st)
				end
			end
			return
		end

		-- Precompute exact Y offsets and total height immediately so scrollbar and layout never jump.
		local yOffsets = {}
		local y, prevKind = 0, nil
		for i = 1, #entries do
			local entry = entries[i]
			if entry.kind == "category" then
				if prevKind == "recipe" then y = y + CAT_BOTTOM_PAD end
				yOffsets[i] = y
				y = y + HEADER_HEIGHT
				if not entry.collapsed then y = y + CAT_TOP_PAD end
				prevKind = "category"
			else
				yOffsets[i] = y
				y = y + ROW_HEIGHT
				prevKind = "recipe"
			end
		end
		if prevKind == "recipe" then y = y + CAT_BOTTOM_PAD end
		local totalHeight = math.max(1, y)
		scrollChild:SetSize(width, totalHeight)
		sf:UpdateScrollChildRect()
		if not forceKeepScroll and (professionChanged or searchChanged) then
			sf:SetVerticalScroll(0)
		else
			local maxScroll = sf:GetVerticalScrollRange() or 0
			if (sf:GetVerticalScroll() or 0) > maxScroll then sf:SetVerticalScroll(maxScroll) end
		end

		buildGeneration = buildGeneration + 1
		local myBuild = buildGeneration
		local headerIdx, recipeIdx = 0, 0
		local firstRecipeBtn, selectedBtn = nil, nil

		local function PlaceEntry(i, rowWidth)
			local entry = entries[i]
			local yPos = yOffsets[i]
			if entry.kind == "category" then
				headerIdx = headerIdx + 1
				local btn, isNew = GetHeaderRow(headerIdx)
				local st = rowState[btn]
				st.entry = entry
				st.y = yPos
				btn:SetSize(rowWidth, HEADER_HEIGHT)
				btn:ClearAllPoints()
				btn:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -yPos)
				if btn.SetHeaderText then
					btn:SetHeaderText(entry.name)
				elseif btn.SetText then
					btn:SetText(entry.name)
				elseif st.label and st.label.SetText then
					st.label:SetText(entry.name)
				end
				if btn.SetTitleColor and _G.NORMAL_FONT_COLOR then
					pcall(btn.SetTitleColor, btn, false, _G.NORMAL_FONT_COLOR)
				end
				if btn.UpdateCollapsedState then
					pcall(btn.UpdateCollapsedState, btn, entry.collapsed)
				elseif st.collapseLabel then
					st.collapseLabel:SetText(entry.collapsed and "+" or "-")
				end
				btn:Show()
				return isNew
			else
				recipeIdx = recipeIdx + 1
				local btn, isNew = GetRecipeRow(recipeIdx)
				local st = rowState[btn]
				if not st.entry or st.entry.recipeID ~= entry.recipeID then SetRowProfitTooltip(btn, st, false) end
				st.entry = entry
				st.y = yPos
				st.estimatePainted = false
				BindRowSecurity(btn, entry)
				btn:SetSize(rowWidth, ROW_HEIGHT)
				btn:ClearAllPoints()
				btn:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -yPos)
				local info = entry.info
				st.cost:SetText("")
				st.chance:SetText("")
				st.skillUpArrow:Hide()
				st.skillUpCount:Hide()
				if entry.learned or entry.kind == "gathering" then
					st.label:SetTextColor(1, 1, 1)
				else
					st.label:SetTextColor(0.55, 0.55, 0.55)
				end
				PaintRowLabel(btn, st, entry)
				local direction = IsGamepad() and _G.SMART_NAV_INPUT_DIRECTION and _G.SMART_NAV_INPUT_DIRECTION.RIGHT
				if direction and type(SmartNavigation_AddJumpNavigationOverride) == "function"
					and not InCombat() then
					local target
					if entry.kind == "gathering" then target = FR.GatheringPanel.LocationsButton(page, entry)
					else target = FR.GetGamepadOutputButton(page) or (page.SchematicForm and page.SchematicForm.OutputIcon) end
					if st.jumpTarget ~= target then
						if st.jumpTarget and type(SmartNavigation_ClearJumpNavigationOverridesInDirection) == "function" then
							pcall(SmartNavigation_ClearJumpNavigationOverridesInDirection, btn, direction)
						end
						if target then pcall(SmartNavigation_AddJumpNavigationOverride, btn, direction, target) end
						st.jumpTarget = target
					end
				end
				if not firstRecipeBtn then firstRecipeBtn = btn end
				if selectedRecipeID and entry.recipeID == selectedRecipeID then selectedBtn = btn end
				if gathering and entry.kind == "gathering" then
					local entryKey = ns.Gathering and ns.Gathering.EntryKey
					if entryKey and entryKey(entry) == entryKey(gathering) or (not entryKey and entry.itemID == gathering.itemID) then
						selectedBtn = btn
					end
				end
				btn:Show()
				return isNew
			end
		end

		local function FinishLayout()
			activeRecipeCount = recipeIdx
			if headerRows then
				for i = headerIdx + 1, #headerRows do
					local btn = headerRows[i]
					if rowState[btn] then rowState[btn].entry = nil end
					btn:Hide()
				end
			end
			if recipeRows then
				for i = recipeIdx + 1, #recipeRows do
					local btn = recipeRows[i]
					local st = rowState[btn]
					if st then
						st.entry = nil
						st.nativeBtn = nil
					end
					if btn.SetAttribute and not InCombat() then
						if not st or st.boundType1 ~= nil or st.boundNativeBtn ~= nil then
							btn:SetAttribute("type1", nil)
							btn:SetAttribute("clickbutton1", nil)
							if st then st.boundType1, st.boundNativeBtn = nil, nil end
						end
					end
					btn:Hide()
				end
			end
			UpdateScrollBar()
			PaintVisibleEstimates()
			UpdateSelectionHighlight()
			if pendingScrollToRecipe then
				local targetID = pendingScrollToRecipe
				pendingScrollToRecipe = nil
				local btn, st = FindRecipeRow(targetID)
				if btn and st then
					ScrollRowIntoView(btn, st)
					selectedBtn = btn
				end
			end
			WireNativeRowProxies()
			if FR.navigation and FR.navigation.SyncSecureTargets then
				FR.navigation:SyncSecureTargets()
			end
			if structureChanged then
				syncGeneration = syncGeneration + 1
				local gen = syncGeneration
				C_Timer.After(0, function()
					if gen ~= syncGeneration then return end
					SyncSmartNav()
				end)
			end
		end

		-- Budget chunking by newly created frames (CreateFrame is the expensive work):
		-- repositioning already-pooled rows (such as collapsing/expanding categories near
		-- the bottom of a long profession list) finishes synchronously in one frame.
		local forceSync = specializationChanged and not professionChanged and not searchChanged
		local nextIdx, created = 1, 0
		while nextIdx <= #entries do
			if PlaceEntry(nextIdx, rowWidth) then created = created + 1 end
			nextIdx = nextIdx + 1
			if not forceSync and created >= INITIAL_SYNC_ROWS then break end
		end
		activeRecipeCount = recipeIdx
		if nextIdx > #entries then
			FinishLayout()
			return
		end
		-- Hide remaining stale rows from the prior view while background chunks create new frames.
		if headerRows then
			for i = headerIdx + 1, #headerRows do
				local btn = headerRows[i]
				if rowState[btn] then rowState[btn].entry = nil end
				btn:Hide()
			end
		end
		if recipeRows then
			for i = recipeIdx + 1, #recipeRows do
				local btn = recipeRows[i]
				if rowState[btn] then
					rowState[btn].entry = nil
					rowState[btn].nativeBtn = nil
				end
				btn:Hide()
			end
		end
		UpdateScrollBar()
		PaintVisibleEstimates()
		UpdateSelectionHighlight()
		if structureChanged and firstRecipeBtn then
			syncGeneration = syncGeneration + 1
			local gen = syncGeneration
			C_Timer.After(0, function()
				if gen ~= syncGeneration then return end
				SyncSmartNav(selectedBtn or firstRecipeBtn, professionChanged)
			end)
		end
		local function BuildChunk()
			if myBuild ~= buildGeneration or not page:IsVisible() then return end
			if InCombat() then
				lastStructureKey = nil
				SL.pendingRefresh = page
				return
			end
			-- Window expansion can resize the scroll child between batches.
			local chunkRowWidth = math.max(160, scrollChild:GetWidth() - 4)
			local chunkCreated = 0
			while nextIdx <= #entries do
				if PlaceEntry(nextIdx, chunkRowWidth) then chunkCreated = chunkCreated + 1 end
				nextIdx = nextIdx + 1
				if chunkCreated >= CHUNK_ROWS then break end
			end
			activeRecipeCount = recipeIdx
			if nextIdx <= #entries then
				C_Timer.After(0, BuildChunk)
			else
				FinishLayout()
			end
		end
		C_Timer.After(0, BuildChunk)
	end

	function SL.Resize(page)
		if not scrollFrame or not scrollChild or InCombat() then return end
		if page and activePage and page ~= activePage then return end
		local width = math.max(180, scrollFrame:GetWidth() or 240)
		local rowWidth = math.max(160, width - 4)
		scrollChild:SetWidth(width)
		if headerRows then
			for i = 1, #headerRows do
				local btn = headerRows[i]
				if btn then btn:SetWidth(rowWidth) end
			end
		end
		if recipeRows then
			for i = 1, #recipeRows do
				local btn = recipeRows[i]
				if btn then
					btn:SetWidth(rowWidth)
					local st = rowState[btn]
					if st and st.entry then LayoutRowLabel(btn, st) end
				end
			end
		end
		scrollFrame:UpdateScrollChildRect()
		UpdateScrollBar()
		PaintVisibleEstimates()
	end

	function SL.Flush()
		if InCombat() then return end
		if SL.pendingBoxPrepare then
			local bp = SL.pendingBoxPrepare
			SL.pendingBoxPrepare = nil
			if bp == FR.page and not F.IsLinkedView() then PrepareNativeBox(bp) end
		end
		local p = SL.pendingRefresh
		SL.pendingRefresh = nil
		if p and p == FR.page and p:IsVisible() then
			SL.Refresh(p, true)
		else
			if SL.pendingNav then
				SyncSmartNav(nil, false)
			end
			if pendingScrollToRecipe and activePage and activePage:IsVisible() then
				SL.ScrollToRecipe(pendingScrollToRecipe)
			end
		end
		if FR.navigation and FR.navigation.SyncSecureTargets then
			FR.navigation:SyncSecureTargets()
		end
	end

	function SL.OnHide(page)
		buildGeneration = buildGeneration + 1
		syncGeneration = syncGeneration + 1
		SL.pendingRefresh = nil
		SL.pendingShowRefresh = nil
		SL.pendingNav = nil
		searchRefreshRequest, searchItems, searchItemsChanged = nil, {}, nil
		if not (FR.navigation and FR.navigation.pendingAsyncOpen) then
			cachedNativeSearch = nil
		end
		if FR.CancelSearchNativeHydrate then FR.CancelSearchNativeHydrate() end
		lastProfessionID = nil
		lastSearchText = nil
		lastStructureKey = nil
		lastExcludedSpecs = nil
		userSelected = nil
		pendingScrollToRecipe = nil
		ClearNativeButtons()
		if FR.GatheringPanel then FR.GatheringPanel.Hide(page) end
		if FR.GamepadFilterMenu and FR.GamepadFilterMenu.Hide then FR.GamepadFilterMenu:Hide() end
		F.HideForeverPanel(page, nil, true)
		-- Ensure Blizzard's hidden ScrollBox is already sized for full materialization
		-- before the next own-profession CraftingPage:Init (e.g., after viewing a Linked link).
		if page and not boxPrepared and not InCombat() then
			PrepareNativeBox(page)
		end
	end
end)()

-- Trial75: Native-styled Gamepad Filter dropdown (matches Blizzard Menu visuals, zero Menu.lua taint).
