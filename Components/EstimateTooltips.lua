-- ForeverRecipes | Components/EstimateTooltips.lua
-- Shared table-aligned estimate tooltips for Craft Cost, Skill-up Chance, Disenchant
-- value, and Profit, with safe GameTooltip font restoration on hide.

local ADDON, ns = ...
local L = ns.L
local FR, S, F = ns.FR, ns.state, ns.internal

----------------------------------------------------------------------
-- Difficulty slider (thresholds, requirement, and three hoverable estimate rows)
----------------------------------------------------------------------


F.SEG_COLORS = { { 1, 0.5, 0.25 }, { 1, 1, 0 }, { 0.25, 0.75, 0.25 }, { 0.5, 0.5, 0.5 } }
local DETAIL_BAR_GAP = 4
local DETAIL_BAR_SPACE = 36
F.DETAIL_BOTTOM_PADDING = 9

local function EstimatePercent(value)
	local percent = (value or 0) * 100
	local rounded = math.floor(percent * 10 + 0.5) / 10
	return (rounded == math.floor(rounded)) and ("%d%%"):format(rounded) or ("%.1f%%"):format(rounded)
end

local function EstimatePoints(value)
	local rounded = math.floor((value or 0) * 1000 + 0.5) / 10
	return (rounded == math.floor(rounded)) and ("%d"):format(rounded) or ("%.1f"):format(rounded)
end

local ESTIMATE_TOOLTIP_NAME = "ForeverRecipesEstimateTooltip"
local estimateTip
local costTooltipColumns = {}
local estimateTooltipFonts = setmetatable({}, { __mode = "k" })
local estimateTooltipHideHooked
local estimateTooltipOriginalWidth
local estimateTooltipOriginalHeight
local estimateTooltipDirty
local costTooltipHiddenLines = {}

function F.HideEstimateTooltip()
	if estimateTip and estimateTip:IsShown() then estimateTip:Hide() end
end

local function GetEstimateTooltip()
	if not estimateTip then
		estimateTip = CreateFrame("GameTooltip", ESTIMATE_TOOLTIP_NAME, UIParent, "GameTooltipTemplate")
		if estimateTip.SetFrameStrata then estimateTip:SetFrameStrata("TOOLTIP") end
		if SharedTooltip_SetBackdropStyle and GAME_TOOLTIP_BACKDROP_STYLE_DEFAULT then
			SharedTooltip_SetBackdropStyle(estimateTip, GAME_TOOLTIP_BACKDROP_STYLE_DEFAULT)
		end
		if F.ConfigureOwnTooltip then F.ConfigureOwnTooltip(estimateTip) end
		estimateTip:HookScript("OnHide", F.RestoreEstimateTooltipFonts)
		estimateTip:HookScript("OnTooltipCleared", F.RestoreEstimateTooltipFonts)
	end
	return estimateTip
end

function F.RestoreEstimateTooltipFonts()
	if not estimateTooltipDirty or not estimateTip then return end
	estimateTooltipDirty = nil
	for line, alpha in pairs(costTooltipHiddenLines) do line:SetAlpha(alpha) end
	wipe(costTooltipHiddenLines)
	for fontString, original in pairs(estimateTooltipFonts) do
		if fontString and original then
			F.RestoreTooltipFontString(fontString, original[1], original[2], original[3], original[4])
		end
	end
	wipe(estimateTooltipFonts)
	for _, fields in pairs(costTooltipColumns) do
		for _, field in ipairs(fields) do field:Hide() end
	end
	if estimateTooltipOriginalWidth then
		estimateTip:SetWidth(estimateTooltipOriginalWidth)
		estimateTooltipOriginalWidth = nil
	end
	if estimateTooltipOriginalHeight then
		estimateTip:SetHeight(estimateTooltipOriginalHeight)
		estimateTooltipOriginalHeight = nil
	end
	if estimateTip.SetMinimumWidth then estimateTip:SetMinimumWidth(0) end
end

function F.HookEstimateTooltipFonts()
	if estimateTooltipHideHooked then return end
	estimateTooltipHideHooked = true
	if GameTooltip and GameTooltip.HookScript then
		GameTooltip:HookScript("OnShow", F.HideEstimateTooltip)
	end
end

local function FinishEstimateTooltip()
	local tip = GetEstimateTooltip()
	estimateTooltipDirty = true
	if F.USE_LOCALIZED_TOOLTIP_FONT then
		for index = 1, tip:NumLines() do
			for _, fontString in ipairs({ _G[ESTIMATE_TOOLTIP_NAME .. "TextLeft" .. index], _G[ESTIMATE_TOOLTIP_NAME .. "TextRight" .. index] }) do
				if fontString and fontString.GetFont and fontString.SetFont then
					local original = estimateTooltipFonts[fontString]
					if not original then
						local file, size, flags = fontString:GetFont()
						local fontObject = fontString.GetFontObject and fontString:GetFontObject()
						if file and size then
							original = { file, size, flags, fontObject }
							estimateTooltipFonts[fontString] = original
						end
					end
					if original then
						local value = fontString:IsShown() and fontString:GetText()
						local font = value and F.LocalizedTooltipFont(value) or original[1]
						if value then
							local display = F.LocalizedTooltipText(value)
							if display ~= value then fontString:SetText(display) end
						end
						fontString:SetFont(font, original[2], original[3])
					end
				end
			end
		end
	end
	tip:Show()
end

local function AuctionAgeText(age)
	if type(age) ~= "number" or age < 0 then return end
	if age < 1 / 24 then return L["under 1 hour ago"] end
	if age < 1 then
		local hours = math.floor(age * 24 + 0.5)
		return ns.Format(hours == 1 and "%d hour ago" or "%d hours ago", hours)
	end
	local days = math.floor(age + 0.5)
	return ns.Format(days == 1 and "%d day ago" or "%d days ago", days)
end

local function AddAuctionAgeSummary(ages, compact)
	local tip = GetEstimateTooltip()
	local newest, oldest
	for _, age in ipairs(ages or {}) do
		if type(age) == "number" then
			newest = not newest and age or math.min(newest, age)
			oldest = not oldest and age or math.max(oldest, age)
		end
	end
	if newest == nil then
		tip:AddLine(compact and L["Auction data: age unavailable"] or L["Auction price data age: unavailable"], 0.7, 0.7, 0.7)
	elseif newest == oldest then
		tip:AddLine((compact and L["Auction data: "] or L["Auction price data: "]) .. AuctionAgeText(newest), 0.75, 0.85, 1)
	else
		tip:AddLine((compact and L["Auction data: "] or L["Auction price data ages: "]) ..
			("%s – %s"):format(AuctionAgeText(newest), AuctionAgeText(oldest)), 0.75, 0.85, 1, true)
	end
end

local function TooltipItemIcon(itemID)
	local icon = itemID and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(itemID)
	return icon and ("|T%s:18:18|t "):format(icon) or ""
end

local function TooltipItemName(itemID, fallback)
	return (itemID and C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)) or fallback or (L["Item "] .. tostring(itemID))
end

local function CostColumnGoldIcons(copper)
	copper = math.max(0, math.floor((copper or 0) + 0.5))
	local gold, silver, cents = math.floor(copper / 10000), math.floor((copper % 10000) / 100), copper % 100
	local icons = {
		"|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:0:0|t",
		"|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:0:0|t",
		"|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:0:0|t",
	}
	if gold > 0 then return gold .. " " .. icons[1] .. " " .. ("%02d"):format(silver) .. " " .. icons[2] end
	if silver > 0 then return silver .. " " .. icons[2] .. " " .. ("%02d"):format(cents) .. " " .. icons[3] end
	return cents .. " " .. icons[3]
end

local function NewCostTooltipField(index, suffix, text, color, fontObject)
	local tip = GetEstimateTooltip()
	local key = index .. suffix
	local fields = costTooltipColumns[key]
	if not fields then
		fields = { tip:CreateFontString(nil, "OVERLAY") }
		costTooltipColumns[key] = fields
	end
	local field = fields[1]
	fontObject = fontObject or GameTooltipText
	field:SetFontObject(fontObject)
	if F.USE_LOCALIZED_TOOLTIP_FONT then
		F.SetTooltipFieldText(field, text or "", fontObject)
	else
		field:SetText(text or "")
	end
	field:SetTextColor(color[1], color[2], color[3])
	field:Show()
	return field
end

local function AddCostTooltipGridRow(text, unitValue, totalValue, color)
	local tip = GetEstimateTooltip()
	tip:AddLine("|c00000000.|r")
	local index = tip:NumLines()
	NewCostTooltipField(index, "label", text, color, GameTooltipText)
	NewCostTooltipField(index, "unit", unitValue, color, GameTooltipText)
	NewCostTooltipField(index, "total", totalValue, color, GameTooltipText)
end

local function AddCostTooltipDetail(text, color)
	local tip = GetEstimateTooltip()
	tip:AddLine("|c00000000.|r")
	local index = tip:NumLines()
	NewCostTooltipField(index, "detail", text, color, GameTooltipText)
end

local function LayoutCostTooltipFields()
	local tip = GetEstimateTooltip()
	-- One layout owns every row and the final size. Tooltip coordinates already
	-- use UI units; mixing them with effective scale created expanding gaps.
	local y = 10
	local columns = { { "label", 12, 210 }, { "unit", 230, 100 }, { "total", 348, 100 },
		{ "detail", 34, 414 }, { "full", 12, 436 } }
	for index = 1, tip:NumLines() do
		local original = _G[ESTIMATE_TOOLTIP_NAME .. "TextLeft" .. index]
		local hasFields = false
		for _, column in ipairs(columns) do
			local fields = costTooltipColumns[index .. column[1]]
			if fields and fields[1]:IsShown() then hasFields = true end
		end
		local spacer = not hasFields and original and original:GetText() == "|c00000000.|r"
		if not hasFields and not spacer and original then
			local r, g, b = original:GetTextColor()
			local text = original:GetText()
			local copy = NewCostTooltipField(index, "full", text, { r, g, b })
			local file, size, flags = original:GetFont()
			copy:SetFont((F.USE_LOCALIZED_TOOLTIP_FONT and F.LocalizedTooltipFont(text)) or file, size, flags)
		end
		if original then
			if costTooltipHiddenLines[original] == nil then costTooltipHiddenLines[original] = original:GetAlpha() end
			original:SetAlpha(0)
		end
		local height = 0
		for _, column in ipairs(columns) do
			local fields = costTooltipColumns[index .. column[1]]
			local field = fields and fields[1]
			if field and field:IsShown() then
				field:ClearAllPoints()
				field:SetPoint("TOPLEFT", tip, "TOPLEFT", column[2], -y)
				field:SetWidth(column[3])
				field:SetJustifyH((column[1] == "unit" or column[1] == "total") and "RIGHT" or "LEFT")
				field:SetWordWrap(true)
				height = math.max(height, field:GetStringHeight())
			end
		end
		y = y + (spacer and 8 or math.max(height, 14) + 2)
	end
	tip:SetHeight(y + 8)
end

local function FinishTableEstimateTooltip()
	local tip = GetEstimateTooltip()
	FinishEstimateTooltip()
	if tip.SetMinimumWidth then tip:SetMinimumWidth(440) end
	tip:SetWidth(440)
	tip:Show()
	LayoutCostTooltipFields()
end

local function CollectReagentAuctionPrices(reagents, ages, sources)
	for _, row in ipairs(reagents or {}) do
		if row.subcraft and row.subcraft.reagents then
			CollectReagentAuctionPrices(row.subcraft.reagents, ages, sources)
		elseif row.source and row.source.kind ~= "vendor" and row.source.kind ~= "craft" then
			if sources then sources[row.source.kind] = true end
			if ages and row.source.age then ages[#ages + 1] = row.source.age end
		end
	end
end

local function AddSubcraftChildren(reagents, depth)
	local indent = ("  "):rep(depth)
	for _, sub in ipairs(reagents or {}) do
		if sub.subcraft then
			local sc = sub.subcraft
			local tags = {}
			if sc.outputQty and sc.outputQty > 1 then tags[#tags + 1] = "÷" .. sc.outputQty end
			local cd = ns.Crafting.CooldownText and ns.Crafting.CooldownText(sc.cooldownSeconds)
			if cd then tags[#tags + 1] = cd end
			local suffix = #tags > 0 and (" (" .. table.concat(tags, " · ") .. ")") or ""
			AddCostTooltipDetail(("%s· %s × %d (%s): %s%s"):format(
				indent, sub.name, sub.quantity, CostColumnGoldIcons(sub.subtotal), sc.recipeName, suffix), { 0.78, 0.86, 0.96 })
			AddSubcraftChildren(sc.reagents, depth + 1)
		else
			local src = (sub.source and sub.source.kind == "vendor") and (sub.source.name or L["Vendor"]) or L["AH"]
			AddCostTooltipDetail(("%s· %s × %d (%s · %s)"):format(
				indent, sub.name, sub.quantity, CostColumnGoldIcons(sub.subtotal), src), { 0.72, 0.72, 0.72 })
		end
	end
end

local function ShowCraftCostTooltip(owner, detail)
	if not detail then return end
	local tip = GetEstimateTooltip()
	F.RestoreEstimateTooltipFonts()
	tip:SetOwner(owner, "ANCHOR_RIGHT")
	if not estimateTooltipOriginalWidth then estimateTooltipOriginalWidth = tip:GetWidth() end
	if not estimateTooltipOriginalHeight then estimateTooltipOriginalHeight = tip:GetHeight() end
	tip:SetText(L["Craft cost breakdown"], 1, 0.82, 0)
	local cost, missing = detail.cost, detail.missing or {}
	local incomplete = #missing > 0
	tip:AddLine((incomplete and L["Known subtotal: "] or L["One craft: "]) .. ns.Crafting.GoldIcons(cost or 0) .. (incomplete and L["  |cffff8040(incomplete)|r"] or L["  |cffaaaaaa(estimate)|r"]), 1, 1, 1)
	local ages = {}
	CollectReagentAuctionPrices(detail.reagents, ages)
	if #ages > 0 then AddAuctionAgeSummary(ages, true) end
	tip:AddLine("|c00000000.|r")
	AddCostTooltipGridRow(L["Reagent"], L["Unit price"], L["Total"], { 1, 0.82, 0 })
	for _, row in ipairs(detail.reagents or {}) do
		if row.excluded == "bop" then
			AddCostTooltipGridRow(TooltipItemIcon(row.itemID) .. row.name .. " × " .. row.quantity,
				L["Bind on pickup"], L["Excluded"], { 0.7, 0.7, 0.7 })
		elseif row.missing then
			AddCostTooltipGridRow(TooltipItemIcon(row.itemID) .. row.name .. " × " .. row.quantity,
				L["Price unavailable"], "—", { 1, 0.45, 0.35 })
		else
			AddCostTooltipGridRow(TooltipItemIcon(row.itemID) .. row.name .. " × " .. row.quantity,
				CostColumnGoldIcons(row.unit), CostColumnGoldIcons(row.subtotal), { 1, 1, 1 })
			if row.subcraft then
				local sc = row.subcraft
				local notes = {}
				if sc.outputQty and sc.outputQty > 1 then notes[#notes + 1] = "÷" .. sc.outputQty end
				local cd = ns.Crafting.CooldownText and ns.Crafting.CooldownText(sc.cooldownSeconds)
				if cd then notes[#notes + 1] = cd end
				if sc.directUnit then
					local saved = sc.directUnit - sc.unit
					local vsLabel = (sc.directSource and sc.directSource.kind == "vendor") and L["Vendor"] or L["AH"]
					if saved >= 0.5 then
						notes[#notes + 1] = ns.Format("saves %s/ea vs %s", CostColumnGoldIcons(saved), vsLabel)
					end
				else
					notes[#notes + 1] = L["AH unavailable"]
				end
				local header = L["Craft via "] .. sc.recipeName .. (#notes > 0 and (" (" .. table.concat(notes, " · ") .. ")") or "")
				AddCostTooltipDetail(header, { 0.45, 0.9, 0.6 })
				AddSubcraftChildren(sc.reagents, 1)
			elseif row.discount then
				local discount = row.discount
				local seller = row.source and row.source.name or row.sourceText or L["Vendor"]
				AddCostTooltipDetail(seller, { 0.78, 0.78, 0.78 })
				if discount.reported then
					AddCostTooltipDetail(L["Reported vendor price; discount basis unknown"], { 0.72, 0.72, 0.72 })
				elseif discount.observed then
					local barteringPercent = math.floor((discount.barteringPercent or 0) * 100 + 0.5)
					AddCostTooltipDetail(ns.Format("Reputation + Bartering discounts already included · Bartering −%d%%", barteringPercent), { 0.72, 0.72, 0.72 })
				else
					local repText
					if discount.repUnknown then
						repText = L["Reputation discount unknown"]
					else
						local standing = ({ [5] = L["Friendly"], [6] = L["Honored"], [7] = L["Revered"], [8] = L["Exalted"] })[discount.repReaction]
						local percent = math.floor((discount.repDiscount or 0) * 100 + 0.5)
						repText = ns.Format("%s%s reputation −%d%%", discount.repName and (discount.repName .. " · ") or "",
							standing and (standing .. " · ") or "", percent)
						if discount.known and discount.reputation > 0 then
							repText = repText .. L[" (saves "] .. ns.Crafting.GoldIcons(discount.reputation) .. ")"
						end
					end
					AddCostTooltipDetail(repText, { 0.72, 0.72, 0.72 })
					local barterPercent = math.floor((discount.barteringPercent or 0) * 100 + 0.5)
					local barterText = ns.Format("Bartering −%d%%", barterPercent)
					if discount.known and discount.bartering > 0 then
						barterText = barterText .. L[" (saves "] .. ns.Crafting.GoldIcons(discount.bartering) .. ")"
					end
					AddCostTooltipDetail(barterText .. L[" · discounts estimated"], { 0.72, 0.72, 0.72 })
				end
			end
		end
	end
	if incomplete then
		tip:AddLine(L["Missing prices: "] .. table.concat(missing, ", "), 1, 0.45, 0.35, true)
	end
	FinishTableEstimateTooltip()
end

local function AddWorkingOvertimeHeader(tip, detail)
	local active = (detail.currentRank or 0) > 0
	local talentColor = active and { 0.4, 0.87, 0.4 } or { 1, 0.4, 0.4 }
	tip:AddLine(ns.Format("Working Overtime · Rank %d/5", detail.currentRank),
		talentColor[1], talentColor[2], talentColor[3])
	tip:AddLine(active and ns.Format("+%d%% bonus to your base chance",
		math.floor((detail.currentBonus or 0) * 100 + 0.5)) or L["No legacy talent bonus"], 0.72, 0.72, 0.72)
	if detail.capped then
		tip:AddLine(L["Profession capped: raise your skill cap to gain skill."], 1, 0.75, 0.4, true)
	end
	return active, talentColor
end

local function AddSkinningSkillExamples(tip, detail)
	AddWorkingOvertimeHeader(tip, detail)
	tip:AddLine(" ")
	tip:AddDoubleLine(L["Creature level"], L["Chance"], 1, 0.82, 0, 1, 0.82, 0)
	local colors = F.SEG_COLORS
	for _, example in ipairs(ns.Gathering.SkinningSkillUpExamples(detail)) do
		local targetLevel = example.level == detail.level
		local label = example.level == detail.characterLevel and ns.Format("%d (your level)", example.level)
			or tostring(example.level)
		local chance = example.belowRequirement and L["Below requirement"] or EstimatePercent(example.chance)
		local color = example.belowRequirement and { 1, 0.4, 0.35 }
			or example.base == 0 and colors[4] or example.base == 1 and colors[1]
			or example.base > 0.5 and colors[2] or colors[3]
		tip:AddDoubleLine(label, chance, 1, targetLevel and 0.82 or 1, targetLevel and 0 or 1,
			color[1], color[2], color[3])
	end
	tip:AddLine(" ")
	tip:AddLine(L["Colors and chances use assumed Skinning thresholds."], 0.72, 0.72, 0.72, true)
end

local function ShowSkillChanceTooltip(owner, detail)
	if not detail then return end
	local tip = GetEstimateTooltip()
	F.RestoreEstimateTooltipFonts()
	tip:SetOwner(owner, "ANCHOR_RIGHT")
	if not estimateTooltipOriginalWidth then estimateTooltipOriginalWidth = tip:GetWidth() end
	if not estimateTooltipOriginalHeight then estimateTooltipOriginalHeight = tip:GetHeight() end
	tip:SetText(L["Skill-up chance calculation"], 1, 0.82, 0)
	if detail.skinning then
		AddSkinningSkillExamples(tip, detail)
	elseif detail.state == "linked" then
		tip:AddLine(L["Unavailable: the linked player's legacy talents are unknown."], 1, 0.55, 0.4, true)
	elseif detail.state == "required" then
		tip:AddLine(L["Unavailable below the recipe's required skill."], 1, 0.55, 0.4, true)
	elseif detail.state == "talents" then
		tip:AddLine(L["Unavailable until committed legacy talent ranks load."], 1, 0.55, 0.4, true)
	elseif detail.state == "requirement" then
		tip:AddLine(L["Unavailable: the learning requirement or skill thresholds are not recorded."], 1, 0.55, 0.4, true)
	elseif detail.state == "level" then
		tip:AddLine(L["Unavailable below the required character level."], 1, 0.55, 0.4, true)
	else
		local active, talentColor = AddWorkingOvertimeHeader(tip, detail)
		tip:AddLine(" ")
		tip:AddDoubleLine(L["Calculation"], L["Chance"], 1, 0.82, 0, 1, 0.82, 0)
		tip:AddDoubleLine(L["Base chance"], EstimatePercent(detail.base), 1, 1, 1, 1, 1, 1)
		local gain = EstimatePoints(detail.current - detail.base)
		local gainColor = gain ~= "0" and talentColor or { 0.72, 0.72, 0.72 }
		tip:AddDoubleLine(L["Talent gain"], "+" .. gain .. "%", 1, 1, 1, gainColor[1], gainColor[2], gainColor[3])
		local currentColor = active and detail.current > detail.base and talentColor or { 1, 1, 1 }
		tip:AddDoubleLine(L["Your current chance"], EstimatePercent(detail.current), 1, 1, 1, currentColor[1], currentColor[2], currentColor[3])
	end
	FinishEstimateTooltip()
end

local function ShowDisenchantTooltip(owner, detail)
	if not detail then return end
	local tip = GetEstimateTooltip()
	F.RestoreEstimateTooltipFonts()
	tip:SetOwner(owner, "ANCHOR_RIGHT")
	if not estimateTooltipOriginalWidth then estimateTooltipOriginalWidth = tip:GetWidth() end
	if not estimateTooltipOriginalHeight then estimateTooltipOriginalHeight = tip:GetHeight() end
	tip:SetText(L["Disenchant value breakdown"], 1, 0.82, 0)
	if not detail.itemID then
		tip:AddLine(detail.label or L["No disenchantable output"], 1, 0.6, 0.4, true)
		FinishEstimateTooltip()
		return
	end
	if detail.state == "excluded" or detail.state == "ineligible" or detail.state == "unsupported" then
		tip:AddLine(detail.state ~= "unsupported" and L["This output cannot be disenchanted."] or L["No supported disenchant profile for this output."], 1, 0.6, 0.4, true)
		FinishEstimateTooltip()
		return
	elseif detail.state == "itemdata" then
		tip:AddLine(L["Waiting for item data; hover again after it loads."], 1, 0.75, 0.4, true)
		FinishEstimateTooltip()
		return
	elseif detail.state == "profile" then
		tip:AddLine(L["No supported yield profile for this output."], 1, 0.6, 0.4, true)
		FinishEstimateTooltip()
		return
	end
	local incomplete = detail.state == "auction"
	tip:AddLine((incomplete and L["Known subtotal per item: "] or L["Expected value per item: "]) ..
		CostColumnGoldIcons(detail.value or 0), 1, 1, 1)
	if detail.quantity > 1 then
		tip:AddLine(ns.Format("Output × %d; %s: %s", detail.quantity,
			incomplete and L["craft subtotal"] or L["expected craft value"], CostColumnGoldIcons(detail.total or 0)), 1, 1, 1)
	end
	local ages = {}
	for _, material in ipairs(detail.materials or {}) do
		if material.age then ages[#ages + 1] = material.age end
	end
	AddAuctionAgeSummary(ages, true)
	tip:AddLine("|c00000000.|r")
	AddCostTooltipGridRow(L["Material"], L["Unit price"], L["Expected"], { 1, 0.82, 0 })
	for _, material in ipairs(detail.materials or {}) do
		local range = material.minimum == material.maximum and tostring(material.minimum) or (material.minimum .. "–" .. material.maximum)
		local price = material.price and CostColumnGoldIcons(material.price) or L["Unavailable"]
		local expected = material.expectedValue and CostColumnGoldIcons(material.expectedValue) or "—"
		AddCostTooltipGridRow(TooltipItemIcon(material.itemID) .. TooltipItemName(material.itemID),
			price, expected, { 0.92, 0.92, 0.92 })
		local average = (material.minimum + material.maximum) / 2
		local expectedQuantity = ("%.3f"):format(material.chance * average):gsub("0+$", ""):gsub("%.$", "")
		AddCostTooltipDetail(ns.Format("%s chance · %s yield · %s expected per item",
			EstimatePercent(material.chance), range, expectedQuantity), { 0.72, 0.72, 0.72 })
	end
	if incomplete then
		tip:AddLine(L["Missing material prices; shown values are subtotals."], 1, 0.75, 0.4, true)
	end
	FinishTableEstimateTooltip()
end

function F.ProfitIcons(value)
	return (value > 0 and "+" or value < 0 and "-" or "") .. CostColumnGoldIcons(math.abs(value))
end

local function FormatExpectedQuantity(value)
	local text = ("%.2f"):format(value or 0):gsub("0+$", ""):gsub("%.$", "")
	return text
end

function F.AddCampingMasterChefNotice(tip)
	tip:AddLine(" ")
	tip:AddLine(L["Master Chef bonus unconfirmed"], 1, 0.82, 0)
	tip:AddLine(L["Camping estimates use the recipe's base output."], 1, 1, 1, true)
	tip:AddLine(" ")
	tip:AddLine(L["If Master Chef gives you an extra item, please report the recipe and talent rank."], 0.7, 0.7, 0.7, true)
end

local function ShowProfitTooltip(owner, detail)
	if not detail or not detail.metric then return end
	local tip = GetEstimateTooltip()
	F.RestoreEstimateTooltipFonts()
	tip:SetOwner(owner, "ANCHOR_RIGHT")
	if not estimateTooltipOriginalWidth then estimateTooltipOriginalWidth = tip:GetWidth() end
	if not estimateTooltipOriginalHeight then estimateTooltipOriginalHeight = tip:GetHeight() end
	tip:SetText(L["Profit comparison"], 1, 0.82, 0)
	local metric = detail.metric
	tip:AddLine(L["One whole craft: output value minus craft cost."], 1, 1, 1)
	tip:AddLine(L["Bind-on-pickup reagent costs are excluded; materials are still required."], 0.7, 0.7, 0.7, true)
	tip:AddLine(L["Craft cost: "] .. (metric.costComplete and CostColumnGoldIcons(metric.cost) or L["Incomplete"]), 1, 1, 1)
	if metric.masterChefRank and metric.masterChefRank > 0 then
		tip:AddLine(ns.Format("Master Chef · Rank %d/5 (+%d%% chance for +1 item)",
			metric.masterChefRank, math.floor((metric.masterChefBonus or 0) * 100 + 0.5)), 0.35, 1, 0.35)
		tip:AddLine(ns.Format("Expected output: %s per craft (base %s)",
			FormatExpectedQuantity(metric.expectedOutputQuantity or metric.outputQuantity or 1),
			FormatExpectedQuantity(metric.outputQuantity or 1)), 0.72, 0.72, 0.72)
	end
	local reasons = {
		soulbound = L["Soulbound; cannot sell on AH"], unsellable = L["No vendor sell value"],
		excluded = L["Not disenchantable"], ineligible = L["Not disenchantable"],
		itemdata = L["Loading item data"], auction = L["Missing auction prices"], cost = L["Incomplete reagent prices"],
		profile = L["No supported DE profile"], unsupported = L["DE eligibility or yield unavailable"],
	}
	tip:AddLine("|c00000000.|r")
	AddCostTooltipGridRow(L["Return"], L["Output value"], L["Profit"], { 1, 0.82, 0 })
	for _, route in ipairs(detail.routes) do
		local color = route.profit and (route.profit > 0 and { 0.2, 1, 0.2 } or route.profit < 0 and { 1, 0.25, 0.25 }) or { 1, 1, 1 }
		local label = L[route.label]
		if route.profit == nil then
			label = label .. " |cffccb399(" .. (reasons[route.state] or L["Estimate unavailable"]) .. ")|r"
		end
		AddCostTooltipGridRow(label, route.value ~= nil and CostColumnGoldIcons(route.value) or L["Unavailable"],
			route.profit ~= nil and F.ProfitIcons(route.profit) or L["Unavailable"], color)
		if detail.auctionCutEnabled and route.cut ~= nil then
			AddCostTooltipDetail(L["After 5% AH cut (−"] .. CostColumnGoldIcons(route.cut) .. ")", { 0.72, 0.72, 0.72 })
		end
	end
	if detail.incomplete then tip:AddLine(L["Best known return only; unavailable estimates are skipped."], 1, 0.75, 0.4, true) end
	local ages, sources = {}, {}
	local function AddPrice(source, age)
		if source then sources[source] = true end
		if age then ages[#ages + 1] = age end
	end
	AddPrice(metric.outputSource, metric.outputAge)
	for _, material in ipairs(metric.deMaterials or {}) do AddPrice(material.source, material.age) end
	CollectReagentAuctionPrices(owner.costDetail and owner.costDetail.reagents, ages, sources)
	local names = {}
	for source in pairs(sources) do
		names[#names + 1] = source == "AH scan" and L["AH scan"] or source
	end
	table.sort(names)
	if #names > 0 then
		tip:AddLine(L["Auction prices: "] .. table.concat(names, ", "), 0.75, 0.85, 1, true)
		AddAuctionAgeSummary(ages, true)
	end
	if detail.auctionCutEnabled then
		tip:AddLine(L["Includes 5% faction AH cut on AH and DE returns. Listing deposits are refunded on sale; sales are not guaranteed."], 0.7, 0.7, 0.7, true)
	else
		tip:AddLine(L["AH and DE values exclude the 5% AH cut. Listing deposits are refunded on sale; sales are not guaranteed."], 0.7, 0.7, 0.7, true)
	end
	if metric.masterChefRank and metric.masterChefRank > 0 then
		tip:AddLine(L["Output values include expected Master Chef extra items; other crafting procs are not assumed."], 0.7, 0.7, 0.7, true)
	else
		tip:AddLine(L["DE uses expected yields; crafting procs and boosted yields are not assumed."], 0.7, 0.7, 0.7, true)
	end
	if metric.masterChefUnconfirmed then F.AddCampingMasterChefNotice(tip) end
	FinishTableEstimateTooltip()
end

F.ESTIMATE_TOOLTIP = { ShowCraftCostTooltip, ShowSkillChanceTooltip, ShowDisenchantTooltip, ShowProfitTooltip }

function F.SnapDifficultyBar(s)
	local bar = s and s.bar
	local anchor = s and s.barAnchor
	if not (bar and anchor) then return end
	local relPoint = s.barRelPoint or "TOPLEFT"
	local baseOffset = s.barBaseOffset or 0
	local offset = baseOffset
	if PixelUtil and PixelUtil.GetPixelToUIUnitFactor and anchor.GetEffectiveScale then
		local edge = (relPoint == "TOPLEFT")
			and (anchor.GetTop and anchor:GetTop())
			or (anchor.GetBottom and anchor:GetBottom())
		local scale = anchor:GetEffectiveScale()
		if edge and scale and scale > 0 then
			local px = PixelUtil.GetPixelToUIUnitFactor() / scale
			if px and px > 0 then
				local target = edge + baseOffset
				offset = math.floor(target / px + 0.5) * px - edge
			end
		end
	end
	if s.barAppliedAnchor == anchor and s.barAppliedRelPoint == relPoint
		and s.barAppliedOffset and math.abs(offset - s.barAppliedOffset) < 1e-4 then
		return
	end
	s.barAppliedAnchor, s.barAppliedRelPoint, s.barAppliedOffset = anchor, relPoint, offset
	bar:ClearAllPoints()
	bar:SetPoint("TOPLEFT", anchor, relPoint, 0, offset)
	bar:SetPoint("RIGHT", s, "RIGHT", 0, 0)
end

function F.LayoutEstimateRows(s, topInset, bottomPadding)
	local last
	local height = topInset or 0
	local requirement = s.requirementRow
	if requirement:IsShown() then
		requirement:ClearAllPoints()
		requirement:SetPoint("TOPLEFT", s, "TOPLEFT", 0, -height)
		requirement:SetPoint("RIGHT", s, "RIGHT", 0, 0)
		last, height = requirement, height + requirement:GetHeight()
	end
	local reputation = s.reputationRow
	if reputation and reputation:IsShown() then
		reputation:ClearAllPoints()
		reputation:SetPoint("TOPLEFT", last or s, last and "BOTTOMLEFT" or "TOPLEFT", 0, last and 0 or -height)
		reputation:SetPoint("RIGHT", s, "RIGHT", 0, 0)
		last, height = reputation, height + reputation:GetHeight()
	end
	for _, row in ipairs(s.estimateRows) do
		if row:IsShown() then
			row:ClearAllPoints()
			row:SetPoint("TOPLEFT", last or s, last and "BOTTOMLEFT" or "TOPLEFT", 0, last and 0 or -height)
			row:SetPoint("RIGHT", s, "RIGHT", 0, 0)
			height = height + row:GetHeight()
			last = row
		end
	end
	if s.bar then
		s.barAnchor = last or s
		s.barRelPoint = last and "BOTTOMLEFT" or "TOPLEFT"
		s.barBaseOffset = last and -DETAIL_BAR_GAP or -height
		s.barAppliedOffset = nil
		F.SnapDifficultyBar(s)
		if s.bar:IsShown() then height = height + (last and DETAIL_BAR_GAP or 0) + DETAIL_BAR_SPACE end
	end
	s.hasContent = height > 0
	s:SetHeight(s.hasContent and height + (bottomPadding or F.DETAIL_BOTTOM_PADDING) or 0.001)
	return height
end

function F.HidePanelTooltip(frame)
	local function OwnedByFrame(tip)
		local owner = tip and tip.GetOwner and tip:GetOwner()
		while owner do
			if owner == frame then return true end
			owner = owner.GetParent and owner:GetParent()
		end
		return false
	end
	if OwnedByFrame(GameTooltip) then GameTooltip:Hide() end
	local ownTip = F.GetOwnTooltip and F.GetOwnTooltip()
	if ownTip and ownTip ~= GameTooltip and OwnedByFrame(ownTip) then ownTip:Hide() end
	if estimateTip and OwnedByFrame(estimateTip) then F.HideEstimateTooltip() end
end

