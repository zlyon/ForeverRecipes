-- ForeverRecipes | UI/DifficultySlider.lua
-- Difficulty threshold bar, recipe requirements, and hoverable estimate rows.

local ADDON, ns = ...
local L = ns.L
local FR, S, F = ns.FR, ns.state, ns.internal

function F.CreateDetailRow(parent, label, passive)
	local row = CreateFrame(passive and "Frame" or "Button", nil, parent)
	row:SetHeight(16)
	row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.label:SetPoint("LEFT", 0, 0)
	row.label:SetText(label)
	row.label:SetTextColor(1, 0.82, 0.2)
	row.value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.value:SetPoint("RIGHT", 0, 0)
	row.value:SetJustifyH("RIGHT")
	if not passive then row:EnableMouse(true) end
	return row
end

function F.CreateDifficultyBar(s)
	s.bar = CreateFrame("Frame", nil, s, "BackdropTemplate")
	if s.bar.SetRoundLayoutToNearestPixel then s.bar:SetRoundLayoutToNearestPixel(true) end
	if PixelUtil and PixelUtil.SetHeight then
		PixelUtil.SetHeight(s.bar, 18)
	else
		s.bar:SetHeight(18)
	end
	s.bar:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 12,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	s.bar:SetBackdropColor(0, 0, 0, 0.7)
	s.bar:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
	s.segs, s.nums = {}, {}
	for i = 1, 3 do
		local t = s.bar:CreateTexture(nil, "ARTWORK")
		if t.SetRoundLayoutToNearestPixel then t:SetRoundLayoutToNearestPixel(true) end
		t:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
		t:SetVertexColor(F.SEG_COLORS[i][1], F.SEG_COLORS[i][2], F.SEG_COLORS[i][3], 1)
		s.segs[i] = t
	end
	for i = 1, 4 do
		local n = s.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		n:SetPoint("TOP", s.bar, "BOTTOMLEFT", 0, -3)
		s.nums[i] = n
	end
	s.marker = s.bar:CreateTexture(nil, "OVERLAY")
	s.marker:SetSize(3, 22)
	s.marker:SetColorTexture(1, 1, 1, 1)
	s.marker:Hide()
	-- BackdropTemplate recalculates the edge texture coordinates on resize.
	s.bar:HookScript("OnSizeChanged", function() F.LayoutDifficultyBar(s) end)
end

local function GetSlider(page)
	if S.slider then return S.slider end
	F.HookEstimateTooltipFonts()
	local s = CreateFrame("Frame", nil, page)
	s:SetFrameLevel(page:GetFrameLevel() + 20)
	s:SetHeight(112)

	local requirement = F.CreateDetailRow(s, L["Required"])
	requirement.value:SetPoint("LEFT", requirement.label, "RIGHT", 8, 0)
	requirement.value:SetWordWrap(false)
	requirement:SetScript("OnEnter", function(self)
		if self.detail and FR.pendingRecipeDetails ~= page then F.ShowRequirementTooltip(self, self.detail) end
	end)
	requirement:SetScript("OnLeave", F.HidePanelTooltip)
	requirement:SetScript("OnHide", F.HidePanelTooltip)
	s.requirementRow = requirement

	local reputation = F.CreateDetailRow(s, L["Reputation"])
	reputation.value:SetPoint("LEFT", reputation.label, "RIGHT", 8, 0)
	reputation.value:SetWordWrap(false)
	reputation:SetScript("OnEnter", function(self)
		if self.detail and FR.pendingRecipeDetails ~= page and F.ShowReputationTooltip then
			F.ShowReputationTooltip(self, self.detail)
		end
	end)
	reputation:SetScript("OnLeave", F.HidePanelTooltip)
	reputation:SetScript("OnHide", F.HidePanelTooltip)
	reputation:Hide()
	s.reputationRow = reputation
	s.estimateRows = {}
	for i, label in ipairs({ L["Craft cost (est.)"], L["Skill-up chance (est.)"], L["DE value (est.)"], L["Best profit (est.)"] }) do
		local rowIndex = i
		local row = F.CreateDetailRow(s, label)
		row.tooltipIndex = i
		row:SetScript("OnEnter", function(self)
			s.activeEstimateRow = self
			self.activeSpell = s.currentSpell
			if self.detail then F.ESTIMATE_TOOLTIP[rowIndex](self, self.detail) end
		end)
		row:SetScript("OnLeave", function(self)
			if s.activeEstimateRow == self then s.activeEstimateRow = nil end
			self.activeSpell = nil
			F.HideEstimateTooltip()
		end)
		row:SetScript("OnHide", function(self)
			if s.activeEstimateRow == self then s.activeEstimateRow = nil end
			self.activeSpell = nil
			F.HidePanelTooltip(self)
		end)
		s.estimateRows[i] = row
	end
	F.CreateDifficultyBar(s)
	s.estimateRows[4]:Hide()
	F.LayoutEstimateRows(s)

	s.bar:EnableMouse(true)
	s.bar:SetScript("OnEnter", function(self)
		local c = s.thresholds
		if not c then return end
		local tip = F.OwnTooltip(self, "ANCHOR_TOP")
		if not tip then return end
		tip:SetText(L["Skill-up chance"], 1, 0.82, 0)
		local colors = F.SEG_COLORS
		if c[2] == c[4] then
			local orangeValue = c[1] > 0 and tostring(c[1]) or ("<" .. c[4])
			tip:AddDoubleLine(L["Orange"], orangeValue, colors[1][1], colors[1][2], colors[1][3], 1, 1, 1)
		else
			if c[1] > 0 then
				tip:AddDoubleLine(L["Orange"], tostring(c[1]), colors[1][1], colors[1][2], colors[1][3], 1, 1, 1)
			end
			tip:AddDoubleLine(L["Yellow"], tostring(c[2]), colors[2][1], colors[2][2], colors[2][3], 1, 1, 1)
			tip:AddDoubleLine(L["Green"], tostring(c[3]), colors[3][1], colors[3][2], colors[3][3], 1, 1, 1)
		end
		tip:AddDoubleLine(L["Trivial"], tostring(c[4]), colors[4][1], colors[4][2], colors[4][3], 1, 1, 1)
		if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(tip, 1) end
		tip:Show()
	end)
	s.bar:SetScript("OnLeave", function(self) F.HideOwnTooltip(self) end)
	s:Hide()
	S.slider = s
	return s
end


function F.HideSlider()
	if S.slider then
		F.HidePanelTooltip(S.slider.requirementRow)
		if S.slider.reputationRow then F.HidePanelTooltip(S.slider.reputationRow) end
		S.slider:Hide()
	end
	if S.sourcePanel then
		F.HidePanelTooltip(S.sourcePanel)
		F.CloseSpecializationPicker()
		S.sourcePanel:Hide()
	end
end

function F.PlaceSlider(page)
	if not S.slider or not S.slider:IsShown() then return end
	if FR.DeferDiagnosticRowRefresh and FR.DeferDiagnosticRowRefresh(page) then FR.pendingRecipeDetails = page; return end
	local linked = S.slider.linked
	if not linked then F.UpdateEnchantTarget(page) end
	for _, f in ipairs({ S.slider, S.sourcePanel }) do
		if f then f:SetFrameLevel(page.SchematicForm:GetFrameLevel() + 20) end
	end
	local lowest, anchor
	if not linked and S.panel and S.panel:IsShown() then
		lowest, anchor = F.LowestReagentBottom(page)
	else
		lowest, anchor = F.NativeContentBottom(page)
	end
	local top = anchor:GetTop()
	S.slider:ClearAllPoints()
	if lowest and top then
		local gap = (not linked and S.panel and S.panel:IsShown()) and 21.5 or 16
		S.slider:SetPoint("TOPLEFT", anchor, "TOPLEFT", 22, -(top - lowest) - gap)
	else
		S.slider:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT", 22, 8)
	end
	S.slider:SetPoint("RIGHT", anchor, "RIGHT", -22, 0)
	if F.SnapDifficultyBar then F.SnapDifficultyBar(S.slider) end
	F.PlaceSourcePanel(page)
	if F.WireGamepadDetailNav then F.WireGamepadDetailNav(page) end
end

local INSET = 4

-- Sized from the bar itself, so it stays correct when Blizzard finishes its layout after us.
function F.LayoutDifficultyBar(s)
	local st = s.layoutState
	if not st then return end
	if st.unknown or not s.bar:IsShown() then
		for _, segment in ipairs(s.segs) do segment:Hide() end
		for _, label in ipairs(s.nums) do label:Hide() end
		s.marker:Hide()
		return
	end
	if F.SnapDifficultyBar then F.SnapDifficultyBar(s) end
	local first, c, skill = st.first, st.c, st.skill
	local w = s.bar:GetWidth()
	if not w or w < 50 then return end
	local scale = s.bar.GetEffectiveScale and s.bar:GetEffectiveScale()
	local insetY = (PixelUtil and PixelUtil.GetNearestPixelSize and scale and scale > 0)
		and PixelUtil.GetNearestPixelSize(INSET, scale) or INSET
	local segW = (w - INSET * 2) / (4 - first)
	for i = 1, 3 do
		local seg = s.segs[i]
		if i < first then
			seg:Hide()
		else
			local pos = INSET + (i - first) * segW
			seg:ClearAllPoints()
			seg:SetPoint("TOPLEFT", s.bar, "TOPLEFT", pos, -insetY)
			seg:SetPoint("BOTTOMLEFT", s.bar, "BOTTOMLEFT", pos, insetY)
			seg:SetWidth(segW)
			seg:Show()
		end
	end
	for i = 1, 4 do
		local n = s.nums[i]
		if i < first then
			n:Hide()
		else
			local col = F.SEG_COLORS[i]
			n:ClearAllPoints()
			n:SetPoint("TOP", s.bar, "BOTTOMLEFT", INSET + (i - first) * segW, -2)
			n:SetText(c[i])
			n:SetTextColor(col[1], col[2], col[3])
			n:Show()
		end
	end

	-- Use the later threshold at a tie while keeping all displayed bands.
	local x
	if skill == c[4] then
		x = w - INSET
	elseif skill and skill >= c[first] and skill < c[4] then
		for i = first, 3 do
			if skill < c[i + 1] then
				local span = c[i + 1] - c[i]
				x = INSET + (i - first + (skill - c[i]) / span) * segW
				break
			end
		end
	end
	if x then
		s.marker:ClearAllPoints()
		s.marker:SetPoint("CENTER", s.bar, "LEFT", x, 0)
		s.marker:Show()
	else
		s.marker:Hide()
	end
end

local function UpdateRequirementRow(row, data, info, skill, required, linked, at300)
	local level = data.meta and data.meta.levelRequired
	local specID = data.meta and data.meta.requiredSpecialization
	local skillHidden = at300 and required and skill >= required
	if not F.PanelOptionEnabled("showPanelDifficulty") or (skillHidden and not level and not specID) then
		row.detail = nil
		row:Hide()
		return
	end
	local prof = info and info.professionName or L["Skill"]
	local unlock = F.SpecializationUnlock(specID)
	local specialization = specID and (F.SpecializationName(data) or (unlock and unlock.name) or L["Profession specialization"])
	local rankText = required and ("%s %d"):format(prof, required)
	local rankMet
	if required and not linked and info and type(info.skillLevel) == "number" then rankMet = skill >= required end
	local value = level and (L["Level "] .. level) or specialization or L["Learning requirement unknown"]
	if rankText and not skillHidden then
		local color = linked and "aaaaaa" or skill >= required and "40ff40" or "ff4040"
		value = ("%s %s"):format(prof, F.Colored(tostring(required), color))
	end
	row.value:SetText(value)
	row.detail = {
		rank = rankText, rankMet = rankMet, level = level, specialization = specialization,
		specializationID = specID,
	}
	row:Show()
end

local function UpdateReputationRow(row, spell, data, linked)
	if not row then return end
	local rep = F.PanelOptionEnabled("showPanelDifficulty") and F.RecipeReputationRequirement
		and F.RecipeReputationRequirement(spell, data, linked) or nil
	if not rep then
		row.detail = nil
		row:Hide()
		return
	end
	if rep.alternatives then
		row.value:SetText(L["Either faction"])
	else
		local color = linked and "aaaaaa" or (rep.met and "40ff40" or "ff4040")
		row.value:SetText(F.Colored(rep.factionName .. ": " .. rep.requiredLabel, color))
	end
	row.detail = rep
	row:Show()
end

local function UpdateSliderSources(page, spell, data, linked)
	local showSources = F.PanelOptionEnabled("showPanelSource")
	local specialization = showSources and F.SpecializationChip(data, linked)
	local recipeSources = showSources and not linked
	if recipeSources or specialization then
		local entries, faction = {}, nil
		if recipeSources then entries, faction = F.SourceEntries(spell, data) end
		local panel = F.GetSourcePanel(page)
		F.FillSourcePanel(panel, entries, faction, specialization, page.SchematicForm:GetWidth() - 44)
		panel:Show()
	elseif S.sourcePanel then
		F.HidePanelTooltip(S.sourcePanel)
		F.CloseSpecializationPicker()
		S.sourcePanel:Hide()
	end
end

function F.UpdateSlider(page, spell)
	if FR.DeferDiagnosticRowRefresh and FR.DeferDiagnosticRowRefresh(page) then FR.pendingRecipeDetails = page; return end
	local data = spell and ns.Recipes[spell]
	if not data then return F.HideSlider() end
	local s = GetSlider(page)
	local linked = not not F.IsLinkedView()
	if s.currentSpell ~= spell or s.linked ~= linked then
		F.HidePanelTooltip(s.requirementRow)
		if s.reputationRow then F.HidePanelTooltip(s.reputationRow) end
		if S.sourcePanel then F.HidePanelTooltip(S.sourcePanel) end
		F.CloseSpecializationPicker()
	end
	if s.activeEstimateRow and s.activeEstimateRow.activeSpell and s.activeEstimateRow.activeSpell ~= spell then
		F.HideEstimateTooltip()
		s.activeEstimateRow.activeSpell = nil
	end
	s.currentSpell, s.linked = spell, linked
	local required = F.RequiredSkill(spell)
	local info = FR.lastInfo
	local skill = info and info.skillLevel or 0
	local cap = info and (info.maxSkillLevel or info.skillMax or info.skillCap)
	local at300 = not linked and F.IsProfessionAt300(info)
	UpdateRequirementRow(s.requirementRow, data, info, skill, required, linked, at300)
	UpdateReputationRow(s.reputationRow, spell, data, linked)
	UpdateSliderSources(page, spell, data, linked)
	if linked then
		F.HidePanelTooltip(s.bar)
		s.bar:Hide()
		for _, row in ipairs(s.estimateRows) do row:Hide() end
		F.LayoutEstimateRows(s)
		local visible = s.hasContent or (S.sourcePanel and S.sourcePanel:IsShown()) or false
		s:SetShown(visible)
		if F.WireGamepadDetailNav and not visible then F.WireGamepadDetailNav(page) end
		F.PlaceSlider(page)
		if visible then C_Timer.After(0, function() F.PlaceSlider(page) end) end
		return
	end
	local showBar = not at300 and F.PanelOptionEnabled("showPanelDifficultyBar")
	local showSkillChance = not at300 and F.PanelOptionEnabled("showPanelSkillChance")
	local source = data[2]
	-- The trainer requirement is the authoritative start of the displayed range.
	-- Keep the generated yellow/green/grey thresholds unchanged.
	local c = { required or source[1], source[2], source[3], source[4] }
	s.thresholds = c
	s:Show()
	if not showBar then F.HidePanelTooltip(s.bar) end
	s.bar:SetShown(showBar)
	s.estimateRows[1]:SetShown(F.PanelOptionEnabled("showPanelCraftCost"))
	s.estimateRows[2]:SetShown(showSkillChance)
	-- Orange is unknown (0) for many recipes; the slider then starts at yellow.
	-- Yellow == grey means there is no yellow/green stage: orange straight to grey.
	local flat = c[2] == c[4]
	local first = (c[1] > 0 or flat) and 1 or 2
	local cost, _, missing, reagentBreakdown = ns.Crafting.Cost(data)
	local costRow = s.estimateRows[1]
	local costValue = cost and ns.Crafting.GoldIcons(cost) or L["Unavailable"]
	if #missing > 0 then costValue = costValue .. L[" (partial)"] end
	if linked and cost then costRow.label:SetText(L["Your craft cost (est.)"]) else costRow.label:SetText(L["Craft cost (est.)"]) end
	costRow.value:SetText(costValue)
	costRow.detail = { cost = cost, missing = missing, reagents = reagentBreakdown }

	local skillRow = s.estimateRows[2]
	if showSkillChance then
		local chance, chanceState, _, _, recipeChance = ns.Crafting.SkillUp(data, skill, required, cap, linked)
		local comparison, comparisonState = ns.Crafting.SkillUpComparison(data, skill, required, cap, linked)
		local chanceValue = L["Unavailable"]
		if chance ~= nil then chanceValue = ("%d%%"):format(math.floor((recipeChance or chance) * 100 + 0.5))
		elseif chanceState == "required" then chanceValue = L["Below requirement"] end
		skillRow.value:SetText(chanceValue)
		skillRow.detail = comparison or { state = comparisonState or chanceState }
	else
		skillRow.detail = nil
	end

	local deRow = s.estimateRows[3]
	local product = data[4]
	local deDetail = { label = L["This recipe has no disenchantable output."] }
	if product and product[1] then
		local expected, deState, materials, deMissing = ns.Crafting.ItemDEValue(product[1])
		local quantity = product[2] or 1
		deDetail = { itemID = product[1], quantity = quantity, value = expected,
			total = expected and math.floor(expected * quantity + 0.5) or nil,
			state = deState, materials = materials, missing = deMissing }
		if expected ~= nil then
			deRow.value:SetText(ns.Crafting.GoldIcons(deDetail.total))
			if deState == "auction" then deRow.value:SetText(ns.Crafting.GoldIcons(deDetail.total) .. L[" (partial)"]) end
		elseif deState == "excluded" or deState == "ineligible" then deRow.value:SetText(L["Not disenchantable"])
		elseif deState == "itemdata" then deRow.value:SetText(L["Loading item data"])
		else deRow.value:SetText(L["Unavailable"]) end
	else
		deRow.value:SetText(L["Not applicable"])
	end
	deRow.detail = deDetail
	if F.PanelOptionEnabled("showPanelDEValue") and deDetail.itemID and deDetail.state ~= "excluded" and deDetail.state ~= "ineligible" then
		deRow:Show()
	else
		if s.activeEstimateRow == deRow then
			s.activeEstimateRow, deRow.activeSpell = nil, nil
			F.HideEstimateTooltip()
		end
		deRow:Hide()
	end

	local profitRow = s.estimateRows[4]
	local profitDetail = ns.Crafting.ProfitComparison(spell, data, skill, required, cap, linked)
	profitRow.detail, profitRow.costDetail = profitDetail, costRow.detail
	if profitDetail.visible and F.PanelOptionEnabled("showPanelProfit") then
		local profit = profitDetail.profit
		local label = profit and profit < 0 and L["Lowest loss"] or L["Best profit"]
		if profitDetail.incomplete and profit ~= nil then label = profit < 0 and L["Lowest known loss"] or L["Best known profit"] end
		profitRow.label:SetText(label .. L[" (est.)"])
		profitRow.value:SetText(profit ~= nil and (F.ProfitIcons(profit) .. " |cffaaaaaa" .. L[profitDetail.source] .. "|r") or L["Unavailable"])
		if profit and profit > 0 then profitRow.value:SetTextColor(0.2, 1, 0.2)
		elseif profit and profit < 0 then profitRow.value:SetTextColor(1, 0.25, 0.25)
		else profitRow.value:SetTextColor(1, 1, 1) end
		profitRow:Show()
	else
		if s.activeEstimateRow == profitRow then
			s.activeEstimateRow, profitRow.activeSpell = nil, nil
			F.HideEstimateTooltip()
		end
		profitRow:Hide()
	end
	F.LayoutEstimateRows(s)
	F.PlaceSlider(page)
	-- Blizzard finishes laying out reagent slots after SelectRecipe returns.
	C_Timer.After(0, function() F.PlaceSlider(page) end)

	s.layoutState = { first = first, c = c, skill = skill, unknown = data.meta and not data.meta.thresholdsKnown }
	F.LayoutDifficultyBar(s)
	local activeRow = s.activeEstimateRow
	if activeRow and activeRow:IsShown() and activeRow:IsMouseOver() and activeRow.activeSpell == spell and activeRow.detail then
		F.ESTIMATE_TOOLTIP[activeRow.tooltipIndex](activeRow, activeRow.detail)
	end
end

