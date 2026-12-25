-- ForeverRecipes | Pricing/ItemTooltip.lua
-- Synchronous item tooltip rows for craft cost, disenchant value, and AH prices.

local _, ns = ...
local L, F = ns.L, ns.internal

local hookedTooltips = setmetatable({}, { __mode = "k" })
local appendedItems = setmetatable({}, { __mode = "k" })
local appendedGathering = setmetatable({}, { __mode = "k" })
local auctionatorHooked
local tracing, counts, events = false, {}, {}
local CRAFT_LABEL, DE_LABEL = L["Craft cost (est.)"], L["DE value (est.)"]
local DE_POSSIBILITIES_LABEL = L["Disenchant possibilities (est.)"]
local SCAN_LABEL = L["Auction x1 (scan)"]
local REQUIRED_LABEL = L["Requires"]
local SKILL_UP_LABEL = L["Skill-up chance (est.)"]

local function AgeText(age)
	if age < 1 / 24 then return L["<1h"] end
	if age < 1 then return ns.Format("%dh", math.floor(age * 24)) end
	return ns.Format("%dd", math.floor(age))
end

local function AppendDEPossibilities(tooltip, materials)
	-- Copy only the row references: the shared profile and its rows are read-only.
	local rows, oldest = {}, nil
	for _, material in ipairs(materials) do
		rows[#rows + 1] = material
		if material.price and type(material.age) == "number" then
			oldest = math.max(oldest or 0, material.age)
		end
	end
	table.sort(rows, function(a, b)
		if a.chance ~= b.chance then return a.chance > b.chance end
		return a.itemID < b.itemID
	end)
	tooltip:AddLine(DE_POSSIBILITIES_LABEL, 0.95, 0.82, 0.25)
	local added = 1
	if oldest then
		tooltip:AddLine(ns.Format("Material auction data: %s old (oldest)", AgeText(oldest)), 0.75, 0.85, 1)
		added = added + 1
	end
	for _, material in ipairs(rows) do
		local getInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
		local name, _, quality
		if getInfo then name, _, quality = getInfo(material.itemID) end
		name = name or (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(material.itemID)) or
			(L["Item "] .. material.itemID)
		local icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(material.itemID)
		local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
		local range = material.minimum == material.maximum and tostring(material.minimum) or
			(material.minimum .. "–" .. material.maximum)
		local chance = ("%.6f"):format(material.chance * 100):gsub("0+$", ""):gsub("%.$", "")
		local result = chance .. "% (" .. range
		if material.price then result = result .. " × " .. ns.Crafting.GoldIcons(material.price) end
		tooltip:AddDoubleLine((icon and ("|T%s:18:18|t "):format(icon) or "") .. name,
			result .. ")", color and color.r or 0.92, color and color.g or 0.92,
			color and color.b or 0.92, 1, 1, 1)
		added = added + 1
	end
	return added
end

local function Trace(event, detail)
	if not tracing then return end
	counts[event] = (counts[event] or 0) + 1
	events[#events + 1] = ("%.2f %s %s"):format(GetTime(), event, detail or "")
	if #events > 16 then table.remove(events, 1) end
end

local function ItemID(link)
	return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

local function TooltipItemID(tooltip, data)
	local itemID = data and (tonumber(data.id) or tonumber(data.itemID) or ItemID(data.hyperlink))
	if itemID and itemID > 0 then return itemID end
	if tooltip.GetItem then
		-- Logical expressions discard extra return values; call GetItem directly.
		local _, link = tooltip:GetItem()
		return ItemID(link)
	end
end

local function AnySecretWidgetCount(child, ...)
	if not child then return false end
	if F.IsSecretValue(child.shownWidgetCount) then return true end
	return AnySecretWidgetCount(...)
end

local function SafeToTouch(tooltip)
	if not tooltip or (tooltip.IsForbidden and tooltip:IsForbidden()) then return false end
	if tooltip.GetWidth and F.IsSecretValue(tooltip:GetWidth()) then return false end
	if tooltip.GetChildren and AnySecretWidgetCount(tooltip:GetChildren()) then return false end
	return true
end

local function IsItemTooltip(tooltip)
	if not SafeToTouch(tooltip) then return false end
	local ownTip = F.GetOwnTooltip and F.GetOwnTooltip()
	return tooltip == GameTooltip or tooltip == ItemRefTooltip or tooltip == GameTooltipTooltip
		or (ownTip ~= nil and tooltip == ownTip)
end

local function WatchTooltip(tooltip)
	if hookedTooltips[tooltip] then return end
	hookedTooltips[tooltip] = true
	tooltip:HookScript("OnTooltipCleared", function(self)
		if tracing then Trace("clear", (self:GetName() or "unnamed") .. " item=" .. tostring(appendedItems[self])) end
		appendedItems[self] = nil
		appendedGathering[self] = nil
	end)
	tooltip:HookScript("OnHide", function(self)
		appendedGathering[self] = nil
		if tracing then Trace("hide", self:GetName() or "unnamed") end
	end)
end

local function HasEstimateLines(tooltip)
	if appendedItems[tooltip] then return true end
	local name = tooltip:GetName()
	if not name then return appendedItems[tooltip] ~= nil end
	for i = 1, tooltip:NumLines() do
		local left = _G[name .. "TextLeft" .. i]
		local text = left and left:GetText()
		if not F.IsSecretValue(text) and (text == CRAFT_LABEL or text == DE_LABEL or
			text == DE_POSSIBILITIES_LABEL or text == SCAN_LABEL) then return true end
	end
	return false
end

local function AppendValues(tooltip, itemID, source, itemLink)
	if not IsItemTooltip(tooltip) or not itemID then return end
	local settings = ForeverRecipesDB
	local showCraftCost = not settings or settings.showTooltipCraftCost ~= false
	local showDEValue = not settings or settings.showTooltipDEValue ~= false
	local showDEPossibilities = not settings or settings.showTooltipDEPossibilities ~= false
	local scanPrice, scanAge
	if Auctionator == nil and AuctionMaster == nil and not ns.Crafting.HasTSM() and ns.AuctionScan then
		local price, _, age = ns.AuctionScan.GetPrice(itemID)
		scanPrice, scanAge = price, age
	end
	if not showCraftCost and not showDEValue and not showDEPossibilities and not scanPrice then return end
	WatchTooltip(tooltip)
	if HasEstimateLines(tooltip) then
		if tracing then Trace("duplicate", source .. " item=" .. itemID) end
		return
	end
	local craftCost, craftState, deValue, deState, materials
	if showCraftCost then craftCost, craftState = ns.Crafting.ItemCraftCost(itemID) end
	if showDEValue or showDEPossibilities then
		deValue, deState, materials = ns.Crafting.ItemDEValue(itemID, itemLink)
	end
	local firstLine = F.USE_LOCALIZED_TOOLTIP_FONT and tooltip:NumLines() + 1
	local added = 0
	if scanPrice then
		tooltip:AddDoubleLine(SCAN_LABEL, ns.Crafting.GoldIcons(scanPrice), 0.95, 0.82, 0.25, 1, 1, 1)
		added = added + 1
		if type(scanAge) == "number" then
			tooltip:AddDoubleLine(L["Scan age"], AgeText(scanAge), 0.95, 0.82, 0.25, 1, 1, 1)
			added = added + 1
		end
	end
	if craftCost ~= nil then
		tooltip:AddDoubleLine(CRAFT_LABEL, ns.Crafting.GoldIcons(craftCost), 0.95, 0.82, 0.25, 1, 1, 1)
		added = added + 1
	elseif craftState == "incomplete" then
		tooltip:AddDoubleLine(CRAFT_LABEL, L["Incomplete"], 0.95, 0.82, 0.25, 1, 0.65, 0.35)
		added = added + 1
	end
	if showDEValue and deValue ~= nil and deState == nil then
		tooltip:AddDoubleLine(DE_LABEL, ns.Crafting.GoldIcons(deValue), 0.95, 0.82, 0.25, 1, 1, 1)
		added = added + 1
	elseif showDEValue and (deState == "auction" or deState == "profile") then
		tooltip:AddDoubleLine(DE_LABEL, L["Unavailable"], 0.95, 0.82, 0.25, 1, 0.65, 0.35)
		added = added + 1
	end
	if showDEPossibilities and materials and #materials > 0 and (deState == nil or deState == "auction") then
		added = added + AppendDEPossibilities(tooltip, materials)
	end
	if added > 0 then
		if firstLine then F.ApplyLocalizedTooltipFonts(tooltip, firstLine) end
		appendedItems[tooltip] = itemID
	end
	if tracing then
		Trace(added > 0 and "added" or "unavailable", ("%s item=%d rows=%d craft=%s DE=%s"):format(
			source, itemID, added, craftCost ~= nil and tostring(craftCost) or tostring(craftState),
			deState or tostring(deValue)))
	end
	-- The caller owns layout and showing the tooltip. Never reset or show it here.
end

local function HookAuctionator()
	local api = Auctionator and Auctionator.Tooltip
	if auctionatorHooked or not (api and type(api.ShowTipWithPricingDBKey) == "function") then return end
	hooksecurefunc(api, "ShowTipWithPricingDBKey", function(tooltip, dbKeys, itemLink)
		if not IsItemTooltip(tooltip) then return end
		WatchTooltip(tooltip)
		local itemID = ItemID(itemLink) or TooltipItemID(tooltip)
		if tracing then Trace("auction", (tooltip:GetName() or "unnamed") .. " item=" .. tostring(itemID)) end
		AppendValues(tooltip, itemID, "Auctionator", itemLink)
	end)
	auctionatorHooked = true
end

HookAuctionator()
local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(_, _, addonName)
	if addonName == "Auctionator" then HookAuctionator() end
end)

if TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
		local useAuctionator = auctionatorHooked and Auctionator and Auctionator.Database
		if useAuctionator and not tracing then return end
		if not IsItemTooltip(tooltip) then return end
		WatchTooltip(tooltip)
		local itemID = TooltipItemID(tooltip, data)
		if tracing then
			local info = tooltip.info or tooltip.processingInfo
			Trace("data", ("%s getter=%s item=%s shown=%s"):format(tooltip:GetName() or "unnamed",
				tostring(info and info.getterName), tostring(itemID), tostring(tooltip:IsShown())))
		end
		-- Auctionator supplies the exact item link after adding its prices. Append
		-- there, before its caller lays out the tooltip; no timers or competing Show.
		if not useAuctionator then
			local itemLink = data and data.hyperlink
			if not itemLink and tooltip.GetItem then
				local _, link = tooltip:GetItem()
				itemLink = link
			end
			AppendValues(tooltip, itemID, "Blizzard", itemLink)
		end
	end)
end

local function HasGatheringLabel(tooltip)
	local name = tooltip:GetName()
	if not name then return false end
	for i = 1, tooltip:NumLines() do
		local left = _G[name .. "TextLeft" .. i]
		local text = left and left:GetText()
		if not F.IsSecretValue(text) and (text == REQUIRED_LABEL or text == SKILL_UP_LABEL) then return true end
	end
	return false
end

local function HasGatheringLines(tooltip)
	if appendedGathering[tooltip] then return true end
	return HasGatheringLabel(tooltip)
end

local function AppendGatheringLines(tooltip, info)
	local firstLine = F.USE_LOCALIZED_TOOLTIP_FONT and tooltip:NumLines() + 1
	local added = 0
	if info.requiredText then
		tooltip:AddDoubleLine(REQUIRED_LABEL, info.requiredText, 0.9, 0.9, 0.9, 1, 0.25, 0.25)
		added = added + 1
	end
	if info.chanceText then
		local r, g, b = 1, 0.65, 0.35
		if info.difficulty and F.DifficultyColor then
			r, g, b = F.DifficultyColor(info.difficulty)
		end
		tooltip:AddDoubleLine(SKILL_UP_LABEL, info.chanceText, 0.9, 0.9, 0.9, r, g, b)
		added = added + 1
	end
	if added > 0 and firstLine then
		F.ApplyLocalizedTooltipFonts(tooltip, firstLine)
	end
	return added
end

local function AppendGatheringNode(tooltip, resize)
	if tooltip ~= GameTooltip or not SafeToTouch(tooltip) then return end
	if ForeverRecipesDB and ForeverRecipesDB.showTooltipGathering == false then return end
	if not (ns.Gathering and ns.Gathering.TooltipInfo) then return end
	if tooltip.GetItem and select(2, tooltip:GetItem()) then return end
	if tooltip.GetUnit and select(2, tooltip:GetUnit()) then return end
	if tooltip.GetSpell and select(2, tooltip:GetSpell()) then return end
	WatchTooltip(tooltip)
	if HasGatheringLines(tooltip) then return end
	local name = tooltip:GetName()
	if not name or tooltip:NumLines() < 2 then return end
	local left1, left2 = _G[name .. "TextLeft1"], _G[name .. "TextLeft2"]
	local nodeName = left1 and left1:GetText()
	local lineText = left2 and left2:GetText()
	if F.IsSecretValue(nodeName) or F.IsSecretValue(lineText) then return end
	local info = ns.Gathering.TooltipInfo(nodeName, lineText)
	if not info then return end
	local added = AppendGatheringLines(tooltip, info)
	if added > 0 then
		appendedGathering[tooltip] = true
		if resize then tooltip:Show() end
	end
end

if TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Object then
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Object, function(tooltip)
		AppendGatheringNode(tooltip, false)
	end)
end

if GameTooltip and GameTooltip.HookScript then
	GameTooltip:HookScript("OnShow", function(self)
		AppendGatheringNode(self, true)
	end)
end

SLASH_FOREVERRECIPESTOOLTIP1 = "/frtooltip"
SlashCmdList.FOREVERRECIPESTOOLTIP = function(message)
	local command = (message or ""):lower():match("^%s*(%S+)")
	if command == "start" then
		tracing, counts, events = true, {}, {}
		print("ForeverRecipes tooltip trace v2 started. Hover one item for 5 seconds, then /frtooltip stop.")
		return
	end
	tracing = false
	print(("ForeverRecipes tooltip v2: Auctionator hook=%s; data=%d auction=%d added=%d clear=%d hide=%d duplicate=%d unavailable=%d"):format(
		tostring(auctionatorHooked == true), counts.data or 0, counts.auction or 0, counts.added or 0,
		counts.clear or 0, counts.hide or 0, counts.duplicate or 0, counts.unavailable or 0))
	for _, event in ipairs(events) do print("FR tooltip: " .. event) end
end
