-- ForeverRecipes | Components/SourceHovers.lua
-- Scrollable drop hover (with top-5 creature shortlist), compact native quest hover,
-- and source chip OnEnter/OnClick handlers.

local ADDON, ns = ...
local L = ns.L
local FR, S, F = ns.FR, ns.state, ns.internal

FR.DestinationHint = L["|cffffd100Click|r to choose a destination"]

local SetTooltipFieldText = F.USE_LOCALIZED_TOOLTIP_FONT and F.SetTooltipFieldText or function(field, text) field:SetText(text) end

-- A dedicated scrollable source hover keeps every drop accessible without changing
-- the shared item/estimate tooltip. Plain names and waypoint titles stay untouched.
local function ShowDropHover(chip, group, preserveScroll)
	if not (CreateFrame and UIParent) then return false end
	local display = FR.DropPresentation(group)
	local scrollOffset = preserveScroll and S.dropHover and S.dropHover.scroll:GetVerticalScroll() or 0
	if not S.dropHover then
		local f = CreateFrame("Frame", "ForeverRecipesDropHover", UIParent, "BackdropTemplate")
		f:SetFrameStrata("TOOLTIP")
		f:SetClampedToScreen(true)
		f:EnableMouse(true)
		f:SetBackdrop({bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true, tileSize = 16, edgeSize = 16, insets = {left = 4, right = 4, top = 4, bottom = 4}})
		f:SetBackdropColor(0, 0, 0, 0.9)
		f:SetBackdropBorderColor(0.65, 0.5, 0.25, 1)
		f.title = f:CreateFontString(nil, "OVERLAY", "GameTooltipHeaderText")
		f.title:SetPoint("TOPLEFT", 10, -12)
		f.title:SetTextColor(1, 106 / 255, 77 / 255)
		f.subtitle = f:CreateFontString(nil, "OVERLAY", "GameTooltipText")
		f.subtitle:SetPoint("TOPLEFT", 10, -33)
		f.subtitle:SetTextColor(1, 1, 1)
		f.scroll = CreateFrame("ScrollFrame", "ForeverRecipesDropHoverScroll", f, "UIPanelScrollFrameTemplate")
		f.scroll:SetPoint("TOPLEFT", 10, -68)
		f.content = CreateFrame("Frame", nil, f.scroll)
		f.scroll:SetScrollChild(f.content)
		f.footer = f:CreateFontString(nil, "OVERLAY", "GameTooltipText")
		f.footer:SetPoint("BOTTOMLEFT", 10, 12)
		f.footer:SetTextColor(0.7, 0.7, 0.7)
		f.rows = {}
		f.scroll:EnableMouse(true)
		f.scroll:EnableMouseWheel(true)
		f.scroll:SetScript("OnMouseWheel", function(self, delta)
			local maximum = math.max(0, f.content:GetHeight() - self:GetHeight())
			self:SetVerticalScroll(math.max(0, math.min(maximum, self:GetVerticalScroll() - delta * 42)))
		end)
		f:SetScript("OnUpdate", function(self, elapsed)
			local current = self.owner and self.owner.group
			if not self.owner or not self.owner:IsVisible() or not current or current.sourceType ~= "drop" or current.spellID ~= self.spellID then
				self:Hide(); return
			end
			-- Routine price/item updates rebuild the source group without changing
			-- its recipe. Keep the open hover and its scroll position through those.
			self.group = current
			local bar = self.scroll.ScrollBar or _G.ForeverRecipesDropHoverScrollScrollBar
			local focused = _G.SmartNavigation and type(_G.SmartNavigation.IsCurrentButton) == "function" and _G.SmartNavigation:IsCurrentButton(self.owner)
			if focused or self:IsMouseOver() or self.scroll:IsMouseOver() or self.content:IsMouseOver() or
				(bar and bar:IsMouseOver()) or self.owner:IsMouseOver() then self.away = 0
			else self.away = (self.away or 0) + elapsed; if self.away > 0.2 then self:Hide() end end
		end)
		S.dropHover = f
	end
	local f = S.dropHover
	f.owner, f.group, f.spellID, f.sourceCount, f.away = chip, group, group.spellID, group.count, 0
	-- Keep the hover outside the profession's clipping/layer hierarchy. Ownership
	-- still follows the chip through its hide hook and the visible-hover check.
	f:SetParent(UIParent)
	f:SetFrameStrata("TOOLTIP")
	local level = GameTooltip.GetFrameLevel and GameTooltip:GetFrameLevel() or 0
	local parent = chip
	while parent do
		level = math.max(level, parent:GetFrameLevel())
		for _, layer in pairs({parent.NineSlice, parent.TitleContainer, parent.CloseButton}) do
			if layer.GetFrameLevel then level = math.max(level, layer:GetFrameLevel()) end
		end
		parent = parent:GetParent()
	end
	f:SetFrameLevel(level + 20)
	f.scroll:SetFrameLevel(f:GetFrameLevel() + 1)
	f.content:SetFrameLevel(f:GetFrameLevel() + 2)
	local scrollBar = f.scroll.ScrollBar or _G.ForeverRecipesDropHoverScrollScrollBar
	if scrollBar then scrollBar:SetFrameLevel(f:GetFrameLevel() + 3) end
	f:ClearAllPoints()
	f:SetPoint("TOPLEFT", chip, "TOPRIGHT", 4, 12)
	SetTooltipFieldText(f.title, group.label, GameTooltipHeaderText)
	SetTooltipFieldText(f.subtitle, display.subtitle, GameTooltipText)
	f.subtitle:SetWidth(0)
	local nameWidth, rightWidth, coordinateWidth, headingWidth = 0, 0, 0, 0
	for i, entry in ipairs(display.lines) do
		local row = f.rows[i]
		if not row then
			row = {}
			for _, key in ipairs({"left", "right", "where", "coordinates"}) do
				row[key] = f.content:CreateFontString(nil, "OVERLAY", "GameTooltipText")
				row[key]:SetJustifyH((key == "right" or key == "coordinates") and "RIGHT" or "LEFT")
			end
			f.rows[i] = row
		end
		local nameFont = entry.header and GameTooltipHeaderText or GameTooltipText
		row.left:SetFontObject(nameFont)
		SetTooltipFieldText(row.left, entry.text or entry.name or "", nameFont)
		row.left:SetTextColor(1, entry.header and 0.82 or 1, entry.header and 0 or 1)
		SetTooltipFieldText(row.right, entry.extra or "", GameTooltipText)
		local loc = entry.loc
		entry.zoneName = F.LocationName(loc)
		SetTooltipFieldText(row.where, entry.zoneName, GameTooltipText)
		row.where:SetTextColor(0.4, 0.8, 1)
		row.coordinates:SetText(loc and type(loc.x) == "number" and type(loc.y) == "number"
			and ("(%d, %d)"):format(loc.x + 0.5, loc.y + 0.5) or "")
		row.coordinates:SetTextColor(1, 0.82, 0)
		for _, field in pairs(row) do field:SetWidth(0); field:Show() end
		if entry.header then headingWidth = math.max(headingWidth, row.left:GetStringWidth())
		else nameWidth = math.max(nameWidth, row.left:GetStringWidth()) end
		rightWidth = math.max(rightWidth, row.right:GetStringWidth())
		coordinateWidth = math.max(coordinateWidth, row.coordinates:GetStringWidth())
		headingWidth = math.max(headingWidth, row.where:GetStringWidth())
	end
	local width = math.min(560, math.max(240, nameWidth + rightWidth + coordinateWidth + 82, headingWidth + 40, f.subtitle:GetStringWidth() + 40))
	width = math.min(width, math.max(100, UIParent:GetWidth() - 24))
	local contentWidth, bottom, previousZone = width - 40, 0, nil
	f.content:SetWidth(contentWidth)
	for i, entry in ipairs(display.lines) do
		local row = f.rows[i]
		for _, field in pairs(row) do field:ClearAllPoints(); field:SetHeight(0) end
		if entry.header then
			if i > 1 then bottom = bottom + 12 end
			previousZone = nil
		end
		local zone = entry.zoneName
		if zone and zone ~= "" and zone ~= previousZone then
			if i > 1 and not display.lines[i - 1].header then bottom = bottom + 12 end
			row.where:SetPoint("TOPLEFT", 0, -bottom)
			row.where:SetWidth(contentWidth)
			row.where:SetWordWrap(true)
			bottom = bottom + math.ceil(row.where:GetStringHeight()) + 2
		else row.where:Hide() end
		previousZone = zone
		local indent = entry.header and 0 or 6
		row.left:SetPoint("TOPLEFT", indent, -bottom - 2)
		row.left:SetWidth(entry.header and contentWidth or math.max(40, contentWidth - rightWidth - coordinateWidth - 42))
		row.left:SetWordWrap(true)
		row.coordinates:SetPoint("TOPRIGHT", row.right, "TOPLEFT", -18, 0)
		row.coordinates:SetWidth(math.max(1, coordinateWidth))
		row.coordinates:SetWordWrap(false)
		row.right:SetPoint("TOPRIGHT", 0, -bottom - 2)
		row.right:SetWidth(math.max(1, rightWidth))
		row.right:SetWordWrap(false)
		bottom = bottom + math.ceil(math.max(row.left:GetStringHeight(), row.right:GetStringHeight(), row.coordinates:GetStringHeight())) + (entry.header and 12 or 3)
	end
	for i = #display.lines + 1, #f.rows do
		for _, field in pairs(f.rows[i]) do field:Hide() end
	end
	f.content:SetHeight(math.max(1, bottom))
	f.subtitle:SetWidth(contentWidth)
	f.title:SetWidth(contentWidth)
	local top = 54 + math.ceil(f.subtitle:GetStringHeight())
	-- Native source hovers insert one blank body-text line before this instruction.
	SetTooltipFieldText(f.footer, FR.DestinationHint, GameTooltipText)
	local instructionSpace = 12 + 2 * math.ceil(f.footer:GetStringHeight())
	local footerSpace = group.loc and instructionSpace or 10
	local viewport = math.min(bottom, 360, math.max(80, UIParent:GetHeight() - top - footerSpace - 12))
	if bottom > viewport and not group.loc then
		-- A scroll instruction still needs space even without a mapped destination.
		footerSpace = instructionSpace
		viewport = math.min(bottom, 360, math.max(80, UIParent:GetHeight() - top - footerSpace - 12))
	end
	f:SetSize(width - (bottom > viewport and 0 or 20), viewport + top + footerSpace)
	f.scroll:ClearAllPoints()
	f.scroll:SetPoint("TOPLEFT", 10, -top)
	f.scroll:SetSize(contentWidth, viewport)
	local footerText = bottom > viewport and L["Scroll to see all drops"] or (group.loc and FR.DestinationHint or "")
	SetTooltipFieldText(f.footer, footerText, GameTooltipText)
	f.footer:SetShown(footerText ~= "")
	f.scroll:SetVerticalScroll(math.min(scrollOffset, math.max(0, bottom - viewport)))
	if scrollBar then scrollBar:SetShown(bottom > viewport) end
	F.HideOwnTooltip()
	f:Show()
	return true
end

local function QuestRequirementColor(met)
	return met == true and "66dd66" or met == false and "ff6666" or "aaaaaa"
end

local questProgressPriority = {["66dd66"] = 3, ["66ccff"] = 2, ["ffd100"] = 1}
local function QuestStepState(entry)
	local state = entry.state or F.QuestState(entry.questId, entry.questStep)
	for i = 2, #(entry.questVariants or {}) do
		local variant = entry.questVariants[i]
		local candidate = F.QuestState(variant.questId, variant.questStep)
		if (questProgressPriority[candidate.color] or 0) > (questProgressPriority[state.color] or 0) then
			state = candidate
		end
	end
	return state
end

local questPrefixMeasure, questPrefixOwner
local function IndentQuestStatus(tip, prefix, questName)
	if prefix == "" or not tip or not tip.AddTexture or not tip.CreateFontString then return end
	if not questPrefixMeasure or questPrefixOwner ~= tip then
		questPrefixMeasure = tip:CreateFontString(nil, "ARTWORK", "GameTooltipText")
		questPrefixMeasure:Hide()
		questPrefixOwner = tip
	end
	if F.USE_LOCALIZED_TOOLTIP_FONT then
		local file, size, flags = GameTooltipText:GetFont()
		if file and size then questPrefixMeasure:SetFont(F.LocalizedTooltipFont(questName) or file, size, flags) end
	end
	-- Include the visible gap after the number in case the font measure trims trailing spaces.
	questPrefixMeasure:SetText(prefix .. "0")
	local width = questPrefixMeasure:GetStringWidth()
	questPrefixMeasure:SetText("0")
	width = width - questPrefixMeasure:GetStringWidth()
	if width > 0 then
		tip:AddTexture("Interface\\Buttons\\WHITE8X8", {
			width = width, height = 1,
			margin = {left = 0, right = 0, top = 0, bottom = 0},
			vertexColor = {r = 1, g = 1, b = 1, a = 0},
		})
	end
end

local function ShowQuestHover(chip, group)
	local tip = F.GetOwnTooltip()
	if not tip or not tip.CreateFontString then return false end
	F.RestoreEstimateTooltipFonts()
	tip = F.OwnTooltip(chip, "ANCHOR_RIGHT")
	tip:SetText(group.title or L["Quest"], 1, 0.82, 0)
	local function line(text, color, indent)
		color = color or {1, 1, 1}
		tip:AddLine((indent and "  " or "") .. text, color[1], color[2], color[3], true)
	end
	local function questName(name, color)
		-- A non-wrapping title lets the tooltip size to the full quest name and step number.
		tip:AddLine(F.Colored(name, color), 1, 1, 1, false)
	end
	for index, entry in ipairs(group.lines) do
		if entry.requirements then
			if entry.name then questName(entry.name, "ffd100") end
			for _, value in ipairs(entry.requirements) do line(L["Requires "] .. value) end
		elseif entry.questSummary then
			questName(entry.name, "ffd100")
			local requirements = {requiredLevel = 0}
			local skills = {}
			for _, step in ipairs(entry.steps or {}) do
				local q = step.questStep
				if type(q.requiredLevel) == "number" then requirements.requiredLevel = math.max(requirements.requiredLevel, q.requiredLevel) end
				if type(q.requiredSkill) == "table" then
					local id, rank = q.requiredSkill[1], q.requiredSkill[2]
					if type(id) == "number" and type(rank) == "number" then skills[id] = math.max(skills[id] or 0, rank) end
				end
			end
			local values = {}
			for _, req in ipairs(F.QuestState(entry.questId, requirements, true).requirements) do
				values[#values + 1] = F.Colored(req.text, QuestRequirementColor(req.met))
			end
			local ids = {}
			for id in pairs(skills) do ids[#ids + 1] = id end
			table.sort(ids)
			for _, id in ipairs(ids) do
				-- The summary above already includes the quest's reputation requirement.
				for _, req in ipairs(F.QuestState(nil, {requiredSkill = {id, skills[id]}}, true).requirements) do
					values[#values + 1] = F.Colored(req.text, QuestRequirementColor(req.met))
				end
			end
			for _, value in ipairs(values) do line(L["Requires "] .. value) end
		elseif entry.questStep then
			if index > 1 and group.lines[index - 1].questStep then tip:AddLine(" ") end
			local state = QuestStepState(entry)
			local prefix = entry.stepNumber and (entry.stepNumber .. ". ") or ""
			local name = entry.introduction and ns.Format("%s (introduction)", entry.name) or entry.name
			local color = state.color
			if entry.showCompletion and state.completed ~= nil then
				color = state.completed and "66dd66" or "ff6666"
			end
			questName(prefix .. name, color)
			if not entry.hideStatus then
				line(F.Colored(state.label, state.color))
				IndentQuestStatus(tip, prefix, name)
			end
			if not entry.stepNumber and type(entry.questStep.previous) == "table" and #entry.questStep.previous > 0 then
				local names, relation = {}, entry.questStep.previous[1].relation or L["Earlier quests"]
				for _, pre in ipairs(entry.questStep.previous) do names[#names + 1] = pre.name or (L["Quest "] .. pre.questId) end
				line(relation .. ": " .. table.concat(names, ", "), nil, true)
			end
		elseif entry.text then
			if entry.header then tip:AddLine(" "); line(F.Colored(entry.text, "ffd100"))
			else line(entry.text, entry.dimmed and {0.7, 0.7, 0.7} or nil, true) end
		elseif entry.thresholds then
			tip:AddLine(" ")
			tip:AddDoubleLine(L["Creature level"], L["Required"], 1, 0.82, 0, 1, 0.82, 0)
			for _, threshold in ipairs(entry.thresholds) do
				local levels = tostring(threshold.firstLevel)
				if threshold.firstLevel ~= threshold.lastLevel then levels = levels .. "–" .. threshold.lastLevel end
				tip:AddDoubleLine(levels, F.Colored(tostring(threshold.required), QuestRequirementColor(threshold.met)), 1, 1, 1)
			end
		elseif entry.name then
			tip:AddLine(" ")
			line(entry.name)
			local loc = entry.loc
			if loc then
				if loc.mapID then
					tip:AddDoubleLine("  " .. F.LocationName(loc), ("(%d, %d)"):format(loc.x + 0.5, loc.y + 0.5), 0.4, 0.8, 1, 1, 0.82, 0)
				else line(F.LocationName(loc), {0.4, 0.8, 1}, true) end
			end
		end
	end
	if group.loc then
		tip:AddLine(" ")
		line(FR.DestinationHint, {0.7, 0.7, 0.7})
	end
	-- Match the other source hovers: native fonts, natural width and no table-row padding.
	if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(tip, 1) end
	tip:Show()
	return true
end

local function BuildUnlockStep(step, linked)
	local starts, selected, priority = {}, nil, 0
	local options = {allFactions = linked}
	for _, quest in ipairs(step) do
		local id, fallbackName, fallbackStarter = unpack(quest)
		local q = F.QuestDetails(id, false, options)
		local current = F.QuestState(id, q)
		local starters = q.start and {q.start} or q.starts
		if not starters or #starters == 0 then starters = {{name = fallbackStarter}} end
		for _, starter in ipairs(starters) do
			local name = starter.name or fallbackStarter
			starts[#starts + 1] = {name = L["Start: "] .. name, title = name,
				loc = F.QuestStarterLocation(starter.location)}
		end
		local score = questProgressPriority[current.color] or 0
		if not selected or score > priority then
			selected = {name = F.QuestName(id, q.name or fallbackName), questId = id, questStep = q,
				state = current, hideStatus = linked}
			priority = score
		end
	end
	return selected, starts
end

local function AddUnlockRoute(lines, route, linked, requirements)
	local steps, starts, startIndex = {}, {}, {}
	for index, alternatives in ipairs(route) do
		local step, questStarts = BuildUnlockStep(alternatives, linked)
		step.stepNumber = index
		steps[index] = step
		for _, start in ipairs(questStarts) do
			local prior = startIndex[start.name]
			if not prior then
				starts[#starts + 1] = start
				startIndex[start.name] = #starts
			elseif start.loc and (not starts[prior].loc or (start.loc.mapID and not starts[prior].loc.mapID)) then
				starts[prior] = start
			end
		end
	end
	lines[#lines + 1] = {name = steps[#steps].name, requirements = requirements or {}}
	for _, start in ipairs(starts) do lines[#lines + 1] = start end
	lines[#lines + 1] = {text = #steps > 1 and L["Quest chain"] or L["Quest status"], header = true}
	for _, step in ipairs(steps) do lines[#lines + 1] = step end
end

local function AddUnlockRoutes(lines, unlock, faction, linked, requirements)
	for _, side in ipairs({"Alliance", "Horde"}) do
		if unlock[side] and (linked or not faction or faction == side) then
			if linked or not faction then lines[#lines + 1] = {text = L[side], header = true} end
			AddUnlockRoute(lines, unlock[side], linked, requirements)
		end
	end
end

function F.ShowRequirementTooltip(row, detail)
	local linked = F.IsLinkedView()
	local lines, recipeRequirements = {}, {}
	if detail.rank then recipeRequirements[1] = F.Colored(detail.rank, QuestRequirementColor(detail.rankMet)) end
	if detail.level then
		for _, requirement in ipairs(F.QuestState(nil, {requiredLevel = detail.level}, true).requirements) do
			recipeRequirements[#recipeRequirements + 1] = F.Colored(requirement.text, QuestRequirementColor(requirement.met))
		end
	end
	if not (detail.rank or detail.level) then
		lines[1] = {text = L["Learning requirement unknown"], dimmed = true}
	end
	if detail.specialization then
		local known
		if not linked and detail.specializationID then known = F.SpellKnown(detail.specializationID) end
		recipeRequirements[#recipeRequirements + 1] = F.Colored(detail.specialization, QuestRequirementColor(known))
		local unlock = F.SpecializationUnlock(detail.specializationID)
		if unlock then
			local level = F.QuestState(nil, {requiredLevel = unlock.level}, true).requirements[1]
			if level then
				local value = F.Colored(level.text, QuestRequirementColor(level.met))
				recipeRequirements[#recipeRequirements + 1] = ns.Format("%s to unlock %s", value, detail.specialization)
			end
		end
	end
	if #recipeRequirements > 0 then
		lines[#lines + 1] = {requirements = recipeRequirements}
	end
	if detail.thresholds and #detail.thresholds > 0 then
		lines[#lines + 1] = {thresholds = detail.thresholds}
	end
	ShowQuestHover(row, {title = detail.title or L["Recipe requirements"], lines = lines})
end

local function AddReputationStanding(tip, rep)
	tip:AddLine(ns.Format("Requires %s with %s.", rep.requiredLabel, rep.factionName), 1, 1, 1, true)
	tip:AddLine(" ")
	if rep.linked then
		tip:AddLine(L["Character status unavailable"], 0.7, 0.7, 0.7, true)
	elseif rep.currentLabel then
		local status
		if rep.currentValue and rep.maxValue then
			status = ns.Format("Your standing: %s (%d / %d)", rep.currentLabel, rep.currentValue, rep.maxValue)
		else
			status = ns.Format("Your standing: %s", rep.currentLabel)
		end
		if rep.met then
			tip:AddLine(status, 0.35, 0.9, 0.35, true)
		else
			tip:AddLine(status, 1, 0.35, 0.35, true)
		end
	else
		tip:AddLine(ns.Format("Your standing: %s", L["Undiscovered"]), 1, 0.35, 0.35, true)
	end
end

function F.ShowReputationTooltip(row, rep)
	if not rep then return end
	local tip = F.OwnTooltip(row, "ANCHOR_RIGHT")
	if not tip then return end
	tip:SetText(L["Reputation requirement"], 1, 0.82, 0)
	if rep.alternatives then
		tip:AddLine(L["Either faction"], 1, 1, 1)
		for _, option in ipairs(rep.alternatives) do
			tip:AddLine(" ")
			AddReputationStanding(tip, option)
		end
	else
		AddReputationStanding(tip, rep)
	end
	if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(tip, 1) end
	tip:Show()
end

local function SpecializationQuestLines(group)
	local unlock, linked = group.unlock, group.linked
	local faction = not linked and UnitFactionGroup and UnitFactionGroup("player")
	if faction ~= "Alliance" and faction ~= "Horde" then faction = nil end
	local lines, requirements = {}, {}
	local parent = unlock.parent and F.SpecializationUnlock(unlock.parent)
	local gate = {requiredLevel = unlock.level, requiredSkill = {group.skillLine, unlock.rank}}
	for _, requirement in ipairs(F.QuestState(nil, gate, true).requirements) do
		requirements[#requirements + 1] = F.Colored(requirement.text, QuestRequirementColor(requirement.met))
	end
	if parent then
		local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(unlock.parent) or parent.name
		local known
		if not linked then known = F.SpellKnown(unlock.parent) end
		requirements[#requirements + 1] = F.Colored(name, QuestRequirementColor(known))
	end
	if not faction then
		lines[1] = {requirements = requirements}
		requirements = nil
	end
	if parent and faction then
		local route = {unpack(parent[faction])}
		for _, step in ipairs(unlock.shared) do route[#route + 1] = step end
		AddUnlockRoute(lines, route, linked, requirements)
	elseif parent then
		AddUnlockRoutes(lines, parent, faction, linked)
		AddUnlockRoute(lines, unlock.shared, linked)
	else
		AddUnlockRoutes(lines, unlock, faction, linked, requirements)
	end
	return lines
end

local function SpecializationDestinations(group, lines)
	if group.linked then return end
	local targets, seen = {}, {}
	for _, entry in ipairs(lines) do
		local loc = entry.loc
		if entry.title and loc and type(loc.mapID) == "number" and loc.mapID > 0
			and loc.x >= 0 and loc.x <= 100 and loc.y >= 0 and loc.y <= 100 then
			local key = ("%s:%d:%.6f:%.6f"):format(entry.title, loc.mapID, loc.x, loc.y)
			if not seen[key] then
				seen[key] = true
				targets[#targets + 1] = {name = entry.title, title = entry.title, kind = "go", loc = loc}
			end
		end
	end
	local first = targets[1]
	if first then
		return {label = group.label, sourceType = group.sourceType, lines = targets, loc = first.loc, locName = first.title}
	end
end

function F.ChipEnter(chip)
	if S.activeDestinationMenu and S.activeDestinationMenu:IsShown() then return end
	local g = chip.group
	if S.dropHover and S.dropHover:IsShown() and S.dropHover.owner == chip and g.sourceType == "drop" and
		S.dropHover.spellID == g.spellID and S.dropHover.sourceCount == g.count then
		ShowDropHover(chip, g, true)
		return
	end
	if S.dropHover then S.dropHover:Hide() end
	if g.sourceType == "specialization" then
		if FR.pendingRecipeDetails then return end
		local lines = SpecializationQuestLines(g)
		local destinations = SpecializationDestinations(g, lines)
		ShowQuestHover(chip, {title = ns.Format("Unlock %s", g.label), lines = lines, loc = destinations and destinations.loc})
		return
	end
	if g.sourceType == "drop" and not g.reportNote and ShowDropHover(chip, g) then return end
	if g.sourceType == "quest" then
		-- Quest progress changes independently of recipe selection. Read live state on
		-- each hover rather than caching it in the source-panel groups.
		local data = g.spellID and ns.Recipes[g.spellID]
		if data then
			for _, fresh in ipairs(F.GroupEntries(F.SourceEntries(g.spellID, data))) do
				if fresh.sourceType == "quest" then g = fresh; break end
			end
		end
		if ShowQuestHover(chip, g) then return end
	end
	if g.item then
		local tip = F.ItemTooltip and F.ItemTooltip(chip, "ANCHOR_RIGHT") or F.OwnTooltip(chip, "ANCHOR_RIGHT")
		if not tip then return end
		tip:SetItemByID(g.item)
		local craft = g.teachingItemCraft
		local name = craft and (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(craft)
			or ns.RecipeNames and ns.RecipeNames[craft])
		if name then
			tip:AddLine(" ")
			tip:AddLine(L["Craft via "] .. name, 1, 1, 1, true)
		end
		tip:Show()
		return
	end
	local tip = F.OwnTooltip(chip, "ANCHOR_RIGHT")
	if not tip then return end
	local color = F.CHIP_COLORS[g.sourceType] or "ffffff"
	local r, gg, b = tonumber(color:sub(1, 2), 16) / 255, tonumber(color:sub(3, 4), 16) / 255, tonumber(color:sub(5, 6), 16) / 255
	if g.sourceType == "crafted" and g.teachingItemCraft then
		local craft = g.teachingItemCraft
		local craftData = ns.Recipes and ns.Recipes[craft]
		local linked = g.linked or (F.IsLinkedView and F.IsLinkedView())
		local profName = craftData and C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillDisplayName
			and C_TradeSkillUI.GetTradeSkillDisplayName(craftData[1])
		local craftName = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(craft))
			or (ns.RecipeNames and ns.RecipeNames[craft]) or tostring(craft)
		local reqSkill = craftData and craftData[2] and craftData[2][1]
		local specID = craftData and craftData.meta and craftData.meta.requiredSpecialization
		local title = profName and profName ~= "" and (L["Crafted by "] .. profName) or L["Crafted"]
		tip:SetText(title, 1, 0.82, 0)
		tip:AddLine(L["Craft via "] .. craftName .. ".", 1, 1, 1, true)
		local reqLines = {}
		if craftData and reqSkill and reqSkill > 0 and F.QuestState then
			for _, req in ipairs(F.QuestState(nil, { requiredSkill = { craftData[1], reqSkill } }, true).requirements) do
				reqLines[#reqLines + 1] = L["Requires "] .. F.Colored(req.text, QuestRequirementColor(req.met))
			end
		end
		if specID then
			local specName = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(specID))
				or (FR.SpecializationRequirement and FR.SpecializationRequirement(craftData))
			if specName then
				specName = specName:gsub("^Requires ", "")
				local known
				if not linked and F.SpellKnown then known = F.SpellKnown(specID) == true end
				reqLines[#reqLines + 1] = L["Requires "] .. F.Colored(specName, QuestRequirementColor(known))
			end
		end
		if #reqLines > 0 then
			tip:AddLine(" ")
			for _, text in ipairs(reqLines) do
				tip:AddLine(text, 1, 1, 1, true)
			end
		end
		if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(tip, 1) end
		tip:Show()
		return
	end
	if g.reportNote then
		tip:SetText(g.label, 1, 0.82, 0)
		tip:AddLine(g.reportNote, 1, 1, 1, true)
		if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(tip, 1) end
		tip:Show()
		return
	end
	tip:SetText(g.label, r, gg, b)
	if g.locked then tip:AddLine(L["Source locked"], 1, 0.82, 0) end
	tip:AddLine(" ", 1, 1, 1)
	if g.requirement then
		tip:AddLine(g.requirement, 0.7, 0.7, 0.7, true)
		tip:AddLine(" ", 1, 1, 1)
	end
	local unconfirmedVendorShown = false
	local distinguishVendors = false
	if g.sourceType == "vendor" then
		for _, entry in ipairs(g.lines) do
			if entry.limitedStock or entry.vendorRequirement or entry.detail then distinguishVendors = true; break end
		end
	end
	local function PlaceRows(rows)
		local places, byName = {}, {}
		for _, entry in ipairs(rows) do
			local name = F.LocationName(entry.loc)
			local place = byName[name]
			if not place then
				place = { name = name ~= "" and name or L["Location unavailable"], entries = {} }
				byName[name] = place
				places[#places + 1] = place
			end
			place.entries[#place.entries + 1] = entry
		end
		for index, place in ipairs(places) do
			if index > 1 then tip:AddLine(" ", 1, 1, 1) end
			tip:AddLine(place.name, 0.4, 0.8, 1)
			for vendorIndex, entry in ipairs(place.entries) do
				if distinguishVendors and vendorIndex > 1 then tip:AddLine(" ", 1, 1, 1) end
				local right = entry.extra or ""
				local loc = entry.loc
				if loc and loc.mapID and type(loc.x) == "number" and type(loc.y) == "number" then
					if right ~= "" then right = right .. "   " end
					right = right .. ("|cffffd100(%d, %d)|r"):format(loc.x + 0.5, loc.y + 0.5)
				end
				tip:AddDoubleLine("  " .. (entry.name or entry.title or ""), right, 1, 1, 1, 1, 1, 1)
				if entry.detail then tip:AddLine("  " .. entry.detail:gsub("\n", "\n  "), 0.8, 0.8, 0.8, true) end
				if entry.vendorRequirement then
					tip:AddLine("  " .. entry.vendorRequirement, 0.8, 0.8, 0.8, true)
				end
				if entry.limitedStock == "confirmed" then
					tip:AddLine(L["  Limited supply"], 0.8, 0.8, 0.8, true)
				elseif entry.limitedStock then
					tip:AddLine(L["  Availability unconfirmed"], 1, 0.82, 0, true)
					unconfirmedVendorShown = true
				end
			end
		end
	end
	local function Groupable(entry)
		return entry and not entry.text and entry.name and
			(g.sourceType == "vendor" or g.sourceType == "trainer" or g.sourceType == "interactable" or
				(g.sourceType == "drop" and (entry.npcID or entry.loc)))
	end
	local i = 1
	while i <= #g.lines do
		local e = g.lines[i]
		if Groupable(e) then
			local rows = {}
			repeat
				rows[#rows + 1] = g.lines[i]
				i = i + 1
			until not Groupable(g.lines[i])
			PlaceRows(rows)
		else
			if e.text then
				if e.header then
					if i > 1 then tip:AddLine(" ", 1, 1, 1) end
					tip:AddLine(e.text, 1, 0.82, 0)
				else
					tip:AddLine(e.text, 0.8, 0.8, 0.8, true)
				end
			else
				local name = e.name or ""
				tip:AddDoubleLine(name, e.extra or "", 1, 1, 1, 1, 1, 1)
				local loc = e.loc
				if loc then
					local where = F.LocationName(loc)
					if loc.mapID then
						tip:AddDoubleLine(where, ("(%d, %d)"):format(loc.x + 0.5, loc.y + 0.5), 0.4, 0.8, 1, 1, 0.82, 0)
					else
						tip:AddLine(where, 0.4, 0.8, 1)
					end
				end
				if i < #g.lines and g.lines[i + 1].name and not g.lines[i + 1].text then
					tip:AddLine(" ", 1, 1, 1)
				end
			end
			i = i + 1
		end
	end
	if unconfirmedVendorShown then
		tip:AddLine(" ", 1, 1, 1)
		tip:AddLine(L["WoW Forever changed how some limited-stock recipes are obtained. Yellow marks unconfirmed vendors."], 1, 1, 1, true)
		tip:AddLine(L["Found it there? Tell me in CurseForge comments (recipe + vendor)."], 0.8, 0.8, 0.8, true)
	end
	if g.loc then
		tip:AddLine(" ", 1, 1, 1)
		tip:AddLine(FR.DestinationHint, 0.7, 0.7, 0.7)
	end
	if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(tip, 1) end
	tip:Show()
end

function F.ChipClick(chip, button)
	local g = chip.group
	local sourceType = g and g.sourceType
	if not g or g.locked or sourceType == "automatic" or sourceType == "sourceLocked" then return end
	if g.reportNote then return end
	if g.item then
		if button and button ~= "LeftButton" then return end
		local isChatLink = (IsModifiedClick and IsModifiedClick("CHATLINK"))
			or (not IsModifiedClick and IsShiftKeyDown and IsShiftKeyDown())
		if not isChatLink then return end
		local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
		local _, link
		if getInfo then _, link = getInfo(g.item) end
		if link then
			if HandleModifiedItemClick then
				if F.HandleModifiedLinkClick then F.HandleModifiedLinkClick(link)
				else HandleModifiedItemClick(link) end
			elseif F.InsertChatLink then
				F.InsertChatLink(link)
			elseif ChatEdit_InsertLink then
				ChatEdit_InsertLink(link)
			end
		elseif F.RequestItemData then
			F.RequestItemData(g.item, "details")
		end
		return
	end
	if S.dropHover then S.dropHover:Hide() end
	if sourceType == "specialization" then
		if g.linked then return end
		if InCombatLockdown and InCombatLockdown() then F.Print(L["Cannot open destinations during combat."]); return end
		if FR.pendingRecipeDetails then return end
		local destinations = SpecializationDestinations(g, SpecializationQuestLines(g))
		if destinations then F.ShowDestinationMenu(chip, destinations) end
		return
	end
	if (sourceType == "trainer" or sourceType == "vendor") and S.currentSpell and ns.Recipes[S.currentSpell] then
		local snapshot = F.Proximity:Snapshot()
		for _, group in ipairs(F.GroupEntries(F.SourceEntries(S.currentSpell, ns.Recipes[S.currentSpell], snapshot, true))) do
			if group.sourceType == sourceType then
				g = group
				g.regions = F.Proximity:Regions(g.lines, snapshot)
				local count = snapshot and 0 or #g.lines
				if snapshot then
					for _, region in ipairs(g.regions) do
						if region.current then count = count + #region.lines end
					end
				end
				g.subtitle = F.Proximity:Summary(count, sourceType == "trainer" and "trainer" or "vendor", snapshot)
				break
			end
		end
	end
	-- Hover retains its unranked source rows, even after a proximity-sorted click.
	F.ShowDestinationMenu(chip, g)
end

