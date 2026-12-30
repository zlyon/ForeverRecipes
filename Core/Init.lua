-- ForeverRecipes | Core/Init.lua
-- Bootstrap namespace (FR, ns.state, ns.internal), taint boundary helper (FR.CallNative),
-- combat deferral, and shared item/money/text formatting utilities.

local ADDON, ns = ...
local FR = {}
_G.ForeverRecipes = FR
ns.FR = FR

-- Shared mutable runtime state across modules (replaces former Core.lua file-scope locals).
ns.state = {
	currentLine = nil, -- profession line (164 etc.) of the open page
	currentSpell = nil,
	hooked = false,
	panel = nil,
	slider = nil,
	sourcePanel = nil,
	dropHover = nil,
	activeDestinationMenu = nil,
	sortComparatorMode = "categories",
	infoCache = {},
	lineLists = {},
	sortMetrics = {},
	nativeMissingMatches = {},
	appearanceCache = {},
	appearanceDirty = {},
	auctionatorHooked = false,
	pendingSmartNavRefresh = nil,
}

-- Shared internal cross-module functions and constants (private to addon namespace).
ns.internal = {}

local S, F = ns.state, ns.internal

-- Trial31 diagnostic control: row estimates on clean parent30.
F.PROFESSION_ATTACHMENT_DISABLED = true

ns.LineSet = { [164] = true, [165] = true, [171] = true, [182] = true, [185] = true, [186] = true, [197] = true, [202] = true, [333] = true, [356] = true, [393] = true, [129] = true, [40] = true }

 -- profession line (164 etc.) of the open page
F.DEFAULT_GROUP = 2

function F.Print(...)
	print("|cff33ff99ForeverRecipes|r:", ...)
end

-- Enter the original Blizzard Lua method through the client's taint boundary.
-- Keep addon preparation outside this call; never wrap protected gamepad APIs.
function FR.CallNative(func, ...)
	if type(securecallfunction) == "function" then return securecallfunction(func, ...) end
	return func(...)
end

local function GetActiveChatWindow()
	return (ChatFrameUtil and ChatFrameUtil.GetActiveWindow and ChatFrameUtil.GetActiveWindow())
		or (ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow())
end

-- Insert a link into chat; returns true if something took it.
-- In Gamepad UI, never let ChatFrameUtil.InsertLink reach the active chat box: it calls SetFocus,
-- so OnEditFocusGained -> ActivateChat writes ACTIVE_CHAT_EDIT_BOX and LAST_ACTIVE_CHAT_EDIT_BOX
-- from addon code. The next chat focus reads them and spreads the taint to the gamepad binding
-- stack, and closing any panel is then blocked at SetPreferredGamepadInteractTarget().
-- Chat stays active after losing focus while it holds unsent text, so insert without focusing.
function F.InsertChatLink(link)
	if not link then return false end
	if InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()
		and not (MacroFrameText and MacroFrameText:HasFocus()) then
		local box = GetActiveChatWindow()
		if box and box.Insert then
			box:Insert(link)
			return true
		end
	end
	return ChatEdit_InsertLink and ChatEdit_InsertLink(link) or false
end

-- HandleModifiedItemClick, with chat links going through F.InsertChatLink in Gamepad UI.
function F.HandleModifiedLinkClick(link)
	if not link then return false end
	if InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()
		and IsModifiedClick and IsModifiedClick("CHATLINK") and F.InsertChatLink(link) then
		return true
	end
	return HandleModifiedItemClick and HandleModifiedItemClick(link) or false
end

local function IsFrameOrDescendant(frame, ancestor)
	if not (frame and ancestor) then return false end
	local cur = frame
	local depth = 0
	while cur and depth < 16 do
		if cur == ancestor then return true end
		cur = cur.GetParent and cur:GetParent() or nil
		depth = depth + 1
	end
	return false
end

-- True when Shift-clicking a recipe should target an Auction House search rather than chat/macros.
function F.IsAuctionHouseLinkTarget()
	local ah = (_G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown() and _G.AuctionHouseFrame)
		or (_G.AuctionFrame and _G.AuctionFrame:IsShown() and _G.AuctionFrame)
		or nil
	if not ah then return false end
	if GetActiveChatWindow() then return false end
	if MacroFrameText and MacroFrameText:HasFocus() then return false end
	local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
	if focus and not IsFrameOrDescendant(focus, ah)
		and not (_G.AuctionatorShoppingFrame and IsFrameOrDescendant(focus, _G.AuctionatorShoppingFrame)) then
		return false
	end
	return true
end

local function ResolveItemLinkOrName(itemID)
	if type(itemID) ~= "number" or itemID <= 0 then return nil end
	local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	if getInfo then
		local _, link = getInfo(itemID)
		if type(link) == "string" and link ~= "" then return link end
	end
	if F.RequestItemData then F.RequestItemData(itemID, "details") end
	local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
	if not name or name == "" then name = ns.ItemNames and ns.ItemNames[itemID] end
	if type(name) == "string" and name ~= "" then return name end
	return nil
end

-- Resolve an item link/name for Auction House Shift-click searches instead of "[Profession: Name]":
-- unlearned recipes prefer their teaching item (preferring a tradeable item when multiple exist);
-- learned and trainer-only recipes prefer their crafted output item.
function F.ResolveAuctionRecipeLink(recipeID, isLearned)
	if not recipeID then return nil end
	local data = ns.Recipes and ns.Recipes[recipeID]
	if not isLearned and data then
		local teachID = data[5]
		local items = ns.RecipeItems and ns.RecipeItems[recipeID]
		if items and #items > 1 and ns.RecipeItemBinding then
			for _, id in ipairs(items) do
				if ns.RecipeItemBinding[id] == "none" then
					teachID = id
					break
				end
			end
		end
		local teachLink = ResolveItemLinkOrName(teachID)
		if teachLink then return teachLink end
	end
	if C_TradeSkillUI and type(C_TradeSkillUI.GetRecipeItemLink) == "function" then
		local ok, itemLink = pcall(C_TradeSkillUI.GetRecipeItemLink, recipeID)
		if ok and type(itemLink) == "string" and itemLink ~= "" then return itemLink end
	end
	local outID = data and data[4] and data[4][1]
	local outLink = ResolveItemLinkOrName(outID)
	if outLink then return outLink end
	if isLearned and data and data[5] then
		local teachLink = ResolveItemLinkOrName(data[5])
		if teachLink then return teachLink end
	end
	return nil
end

function F.IsSecretValue(value)
	if type(value) == "nil" then return false end
	if type(issecretvalue) == "function" and issecretvalue(value) then return true end
	if type(canaccessvalue) == "function" and not canaccessvalue(value) then return true end
	return false
end

function F.IsProfessionsSmartNavActive()
	if not (InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()) then
		return false
	end
	if InCombatLockdown and InCombatLockdown() then return false end
	local frame = _G.ProfessionsFrame
	local sn = _G.SmartNavigation
	if not (frame and frame.IsVisible and frame:IsVisible() and sn) then return false end
	if type(sn.GetActiveFrame) == "function" and sn:GetActiveFrame() ~= frame then
		return false
	end
	return true
end

function F.RefreshProfessionsSmartNav(deferIfInactive)
	if not (InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()) then
		return false
	end
	if InCombatLockdown and InCombatLockdown() then
		if deferIfInactive ~= false and _G.ProfessionsFrame and _G.ProfessionsFrame.IsVisible
			and _G.ProfessionsFrame:IsVisible() then
			S.pendingSmartNavRefresh = true
		end
		return false
	end
	local frame = _G.ProfessionsFrame
	local sn = _G.SmartNavigation
	if not (frame and frame.IsVisible and frame:IsVisible() and sn and type(sn.RefreshButtonGroups) == "function") then
		return false
	end
	-- Never call RefreshButtonGroups while another panel (AH, bags, radial, character)
	-- is focused or while ProfessionsFrame is hiding (GetPanelInfo would re-add a closed frame).
	if type(sn.GetActiveFrame) == "function" and sn:GetActiveFrame() ~= frame then
		if deferIfInactive ~= false then S.pendingSmartNavRefresh = true end
		return false
	end
	S.pendingSmartNavRefresh = nil
	pcall(sn.RefreshButtonGroups, sn, frame)
	return true
end

function FR.DeferProfessionInit(page, info, ...)
	if InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()
		and InCombatLockdown and InCombatLockdown() then
		FR.pendingProfessionInit = {page = page, info = info, args = {...}, count = select("#", ...)}
		return true
	end
	-- A native refresh after combat can satisfy the pending work before our event.
	FR.pendingProfessionInit = nil
	return false
end

function FR.FlushProfessionInit()
	if InCombatLockdown and InCombatLockdown() then return end
	local pending = FR.pendingProfessionInit
	FR.pendingProfessionInit = nil
	if pending and pending.page == FR.page and pending.page:IsVisible() then
		pending.page:Init(pending.info, unpack(pending.args, 1, pending.count))
	end
end

function F.SpellKnown(id)
	if C_SpellBook and C_SpellBook.IsSpellKnown then return C_SpellBook.IsSpellKnown(id) end
	return IsSpellKnown and IsSpellKnown(id)
end

function F.IsProfessionAt300(info)
	return info and info.skillLevel == 300
		and (info.maxSkillLevel or info.skillMax or info.skillCap) == 300 or false
end

function F.GuessLine(professionInfo)
	if not professionInfo then return end
	for _, key in ipairs({ "professionID", "parentProfessionID", "skillLineID" }) do
		local v = professionInfo[key]
		if v and ns.LineSet[v] then return v end
	end
end

function F.ResolveProfessionLine(professionInfo)
	local line = F.GuessLine(professionInfo)
	if line then return line end
	if F.IsLinkedView and F.IsLinkedView() then return nil end
	if C_TradeSkillUI and type(C_TradeSkillUI.GetBaseProfessionInfo) == "function" then
		local ok, base = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
		if ok then
			line = F.GuessLine(base)
			if line then return line end
		end
	end
	if Professions and type(Professions.GetProfessionInfo) == "function" then
		local ok, current = pcall(Professions.GetProfessionInfo)
		if ok then
			line = F.GuessLine(current)
			if line then return line end
		end
	end
end

----------------------------------------------------------------------
-- Names
----------------------------------------------------------------------

local requestedItemData, pendingItemData = {}, {}

function F.RequestItemData(id, consumer)
	if type(id) ~= "number" or id <= 0 then return end
	if requestedItemData[id] == "loaded" then return end
	local pending = pendingItemData[id]
	if not pending then pending = {}; pendingItemData[id] = pending end
	pending[consumer] = true
	-- A failed or incomplete response must not trigger another request on
	-- every redraw. A later native notification can still supply the data.
	if requestedItemData[id] or not (C_Item and C_Item.RequestLoadItemDataByID) then return end
	requestedItemData[id] = true
	if not pcall(C_Item.RequestLoadItemDataByID, id) then requestedItemData[id] = "failed" end
end

function F.IsItemDataPending(id)
	return requestedItemData[id] == true
end

function F.MarkItemDataFailed(id)
	if not F.IsItemDataPending(id) then return end
	requestedItemData[id] = "failed"
	return pendingItemData[id]
end

function F.TakePendingItemData(id)
	local pending = pendingItemData[id]
	pendingItemData[id] = nil
	if pending then requestedItemData[id] = "loaded" end
	return pending
end

function F.ItemName(id)
	local name = C_Item.GetItemNameByID(id)
	if not name then
		F.RequestItemData(id, "details")
		return ns.Format("item %d", id)
	end
	return name
end

function F.Money(c)
	return C_CurrencyInfo.GetCoinTextureString(c)
end

function F.VendorPaymentInfo(payment, consumer)
	local name, icon = payment.name
	if not payment.id then return name end
	if payment.kind == "currency" then
		local info = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo and C_CurrencyInfo.GetCurrencyInfo(payment.id)
		if info then name, icon = info.name or name, info.iconFileID end
	elseif C_Item then
		local getIcon = C_Item.GetItemIconByID or GetItemIcon
		icon = getIcon and getIcon(payment.id)
		local localized = C_Item.GetItemNameByID and C_Item.GetItemNameByID(payment.id)
		name = localized or name
		if not icon or icon == 0 or (consumer == "rowIcons" and not localized) then
			F.RequestItemData(payment.id, consumer or "details")
		end
	end
	if icon == 0 then icon = nil end
	return name, icon
end

function F.FormatCurrencyCost(cost, consumer, vendorNpcID, linked)
	if not cost then return end
	local applyDiscount = vendorNpcID and not linked
	if applyDiscount then
		for _, payment in ipairs(cost) do
			if payment.kind ~= "money" then
				applyDiscount = false
				break
			end
		end
	end
	local parts = {}
	for _, payment in ipairs(cost) do
		local amount, name, icon = payment.amount, payment.name
		if payment.kind == "money" then
			if applyDiscount then amount = ns.Crafting.VendorBundlePrice(amount, vendorNpcID) end
			parts[#parts + 1] = F.Money(amount)
		else
			name, icon = F.VendorPaymentInfo(payment, consumer)
			parts[#parts + 1] = icon and ("%d |T%s:0|t"):format(amount, icon)
				or ns.Format("%d %s", amount, name)
		end
	end
	return table.concat(parts, " + ")
end

function F.Colored(text, color)
	return ("|cff%s%s|r"):format(color, text)
end

-- Recycled tooltip lines can inherit a face that lacks the selected locale's script.
-- Restore recycled font strings before the shared tooltip displays other content.
local originalFonts = setmetatable({}, { __mode = "k" })
local hookedLocalizedTooltips = setmetatable({}, { __mode = "k" })
local tooltipLineSides = { "TextLeft", "TextRight" }
local chineseTooltipPattern = "[\227-\233][\128-\191][\128-\191]"
local tooltipFontByLocale = {
	ruRU = { pattern = "[\208\209][\128-\191]", files = { "Fonts\\FRIZQT___CYR.TTF" } },
	koKR = { pattern = "[\234-\237][\128-\191][\128-\191]", files = { "Fonts\\2002.TTF", "Fonts\\2002B.TTF" } },
	zhCN = { pattern = chineseTooltipPattern, files = { "Fonts\\ARKai_T.ttf", "Fonts\\ARHei.ttf" } },
	zhTW = { pattern = chineseTooltipPattern, files = { "Fonts\\blei00d.TTF", "Fonts\\bKAI00M.TTF", "Fonts\\bHEI01B.TTF" } },
}
local availableTooltipFonts = {}
F.USE_LOCALIZED_TOOLTIP_FONT = tooltipFontByLocale[ns.locale] ~= nil

function F.LocalizedTooltipFont(text, locale)
	locale = locale or ns.locale
	local tooltipFont = tooltipFontByLocale[locale]
	if not tooltipFont or type(text) ~= "string" or F.IsSecretValue(text) or not text:find(tooltipFont.pattern) then return end
	local availableTooltipFont = availableTooltipFonts[locale]
	if availableTooltipFont == nil then
		availableTooltipFont = false
		local isKnown = C_UIFileAsset and C_UIFileAsset.IsKnownFile
		for _, file in ipairs(tooltipFont.files) do
			if not isKnown or isKnown(file) then
				availableTooltipFont = file
				break
			end
		end
		availableTooltipFonts[locale] = availableTooltipFont
	end
	return availableTooltipFont or nil
end

function F.LocalizedTooltipText(text)
	-- The bundled Cyrillic face has no middle dot or mathematical minus.
	if ns.locale ~= "ruRU" or type(text) ~= "string" or F.IsSecretValue(text) then return text end
	return (text:gsub(" · ", ", "):gsub("−", "-"))
end

function F.SetTooltipFieldText(field, text, fontObject)
	if F.USE_LOCALIZED_TOOLTIP_FONT then
		local file, size, flags = fontObject:GetFont()
		if file and size then field:SetFont(F.LocalizedTooltipFont(text) or file, size, flags) end
		text = F.LocalizedTooltipText(text)
	end
	field:SetText(text)
end

function F.RestoreTooltipFontString(fontString, file, size, flags, fontObject)
	if not fontString then return end
	if fontObject and fontString.SetFontObject then
		-- In WoW, calling SetFont() does not clear a FontString's FontObject pointer,
		-- so SetFontObject(original) alone is a no-op. Switch through another
		-- FontObject (or nil) first so the engine re-applies the native FontFamily
		-- and clears local SetFont overrides.
		local resetFont = (GameFontNormal and GameFontNormal ~= fontObject and GameFontNormal)
			or (GameFontHighlight and GameFontHighlight ~= fontObject and GameFontHighlight)
			or nil
		fontString:SetFontObject(resetFont)
		fontString:SetFontObject(fontObject)
		if fontString.GetFont then
			local restoredFile, restoredSize, restoredFlags = fontString:GetFont()
			local sameFile = type(restoredFile) == "string" and type(file) == "string"
				and restoredFile:lower():gsub("/", "\\") == file:lower():gsub("/", "\\")
			local sameSize = type(restoredSize) == "number" and type(size) == "number"
				and math.abs(restoredSize - size) < 0.05
			if sameFile and sameSize and (restoredFlags or "") == (flags or "") then
				return
			end
		else
			return
		end
	end
	if file and size and fontString.SetFont then
		fontString:SetFont(file, size, flags)
	end
end

local function RestoreLocalizedTooltipFonts(tooltip)
	local fonts = originalFonts[tooltip]
	if not fonts then return end
	originalFonts[tooltip] = nil
	for line, original in pairs(fonts) do
		F.RestoreTooltipFontString(line, original.file, original.size, original.flags, original.fontObject)
	end
end

function F.ApplyLocalizedTooltipFonts(tooltip, firstLine)
	local name = tooltip:GetName()
	if not name then return end
	local fonts = originalFonts[tooltip] or {}
	for index = firstLine, tooltip:NumLines() do
		for _, side in ipairs(tooltipLineSides) do
			local line = _G[name .. side .. index]
			local text = line and line:IsShown() and line:GetText()
			local font = F.LocalizedTooltipFont(text)
			if font and not fonts[line] then
				local file, size, flags = line:GetFont()
				local fontObject = line.GetFontObject and line:GetFontObject()
				local sameFont = type(file) == "string"
					and file:lower():gsub("/", "\\") == font:lower():gsub("/", "\\")
				if file and size and not sameFont and line:SetFont(font, size, flags) ~= false then
					fonts[line] = { file = file, size = size, flags = flags, fontObject = fontObject }
				end
				local display = F.LocalizedTooltipText(text)
				if display ~= text then line:SetText(display) end
			end
		end
	end
	if not next(fonts) then return end
	originalFonts[tooltip] = fonts
	if not hookedLocalizedTooltips[tooltip] then
		hookedLocalizedTooltips[tooltip] = true
		tooltip:HookScript("OnTooltipCleared", RestoreLocalizedTooltipFonts)
		tooltip:HookScript("OnHide", RestoreLocalizedTooltipFonts)
	end
end

-- Addon-owned tooltip frame so addon hovers never mutate Blizzard's shared GameTooltip
-- (native bag item buttons read shared GameTooltip state on right-click).
local ownTooltip, ownTooltipGameHooked

local function ClearOwnTooltip(tip)
	if tip.ClearLines then tip:ClearLines() end
	if tip.ClearHandlerInfo then tip:ClearHandlerInfo() end
	if tip.ClearPadding then tip:ClearPadding() end
end

function F.ConfigureOwnTooltip(tip)
	if not tip or not tip.SetScript then return end
	-- Override GameTooltipTemplate's default OnHide/OnUpdate so addon tooltips
	-- never call Blizzard's global GameTooltip_OnHide / GameTooltip_OnUpdate.
	tip:SetScript("OnHide", ClearOwnTooltip)
	tip:SetScript("OnUpdate", nil)
end

function F.GetOwnTooltip()
	if not ownTooltip and type(CreateFrame) == "function" then
		-- Use the community "NotGameTooltip*" naming protocol so item-tooltip addons
		-- (Auctionator, etc.) append their lines while staying isolated from GameTooltip.
		local ok, tip = pcall(CreateFrame, "GameTooltip", "NotGameTooltipForeverRecipes", UIParent, "GameTooltipTemplate")
		if ok and tip and tip.SetOwner and tip.AddLine and tip.Show then
			if tip.SetFrameStrata then tip:SetFrameStrata("TOOLTIP") end
			if SharedTooltip_SetBackdropStyle and GAME_TOOLTIP_BACKDROP_STYLE_DEFAULT then
				pcall(SharedTooltip_SetBackdropStyle, tip, GAME_TOOLTIP_BACKDROP_STYLE_DEFAULT)
			end
			F.ConfigureOwnTooltip(tip)
			ownTooltip = tip
			if not ownTooltipGameHooked and GameTooltip and GameTooltip.HookScript then
				ownTooltipGameHooked = true
				GameTooltip:HookScript("OnShow", function()
					if ownTooltip and ownTooltip:IsShown() then ownTooltip:Hide() end
				end)
			end
		end
	end
	return ownTooltip or GameTooltip
end

function F.OwnTooltip(owner, anchor)
	local tip = F.GetOwnTooltip()
	if not tip then return nil end
	if GameTooltip and GameTooltip.IsOwned and owner and GameTooltip:IsOwned(owner) then
		GameTooltip:Hide()
	end
	if tip == ownTooltip and tip.ClearHandlerInfo then tip:ClearHandlerInfo() end
	tip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
	return tip
end

-- Use Blizzard's GameTooltip for genuine item and spell hovers so third-party
-- item-tooltip addons (TSM, AuctionMaster, Auctionator, ATT, Syndicator, Pawn,
-- WaylaidCost, etc.) and Shift-compare work identically on unlearned recipes,
-- while all custom addon text/table hovers stay isolated on F.OwnTooltip().
function F.ItemTooltip(owner, anchor)
	if not (owner and GameTooltip and GameTooltip.SetOwner) then
		return F.OwnTooltip(owner, anchor)
	end
	if ownTooltip and ownTooltip ~= GameTooltip and ownTooltip.IsShown and ownTooltip:IsShown() then
		ownTooltip:Hide()
	end
	GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
	return GameTooltip
end

function F.HideOwnTooltip(owner)
	local tip = ownTooltip or GameTooltip
	if not tip then return end
	if owner == nil or (tip.IsOwned and tip:IsOwned(owner)) then
		tip:Hide()
	end
end

-- Item name in its quality colour (white until the item data is cached).
function F.QualityColored(id, fallbackName, consumer)
	local quality = C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(id)
	if not C_Item.GetItemNameByID(id) and fallbackName then
		F.RequestItemData(id, consumer or "details")
		return F.Colored(fallbackName, "9d9d9d")
	end
	local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
	return F.Colored(F.ItemName(id), color and color.hex and color.hex:sub(5) or "ffffff")
end

----------------------------------------------------------------------
-- Live recipe schematics (reagents & outputs from the active client DB)
----------------------------------------------------------------------

local liveSchematicsSynced = false
local liveSyncGeneration, liveSyncActive = 0, false
local liveSchematicDrift = {}
local liveSchematicStats = { checked = 0, resolved = 0, changed = 0 }

local function SameReagentList(a, b)
	if a == b then return true end
	if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then return false end
	for i = 1, #a do
		if a[i] ~= b[i] then return false end
	end
	return true
end

local function SameOutput(a, b)
	if a == b then return true end
	if type(a) ~= "table" or type(b) ~= "table" then return false end
	return a[1] == b[1] and a[2] == b[2]
end

local function ExtractLiveSchematic(recipeID)
	if not (C_TradeSkillUI and type(C_TradeSkillUI.GetRecipeSchematic) == "function") then return nil end
	local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
	if not ok or type(schematic) ~= "table" then return nil end
	local reagents
	local slots = schematic.reagentSlotSchematics
	if type(slots) == "table" and #slots > 0 then
		local basicType = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
		local list = {}
		for _, slot in ipairs(slots) do
			if type(slot) == "table" then
				local isRequired = slot.required ~= false
				local isBasic = not basicType or slot.reagentType == nil or slot.reagentType == basicType
				local qty = slot.quantityRequired
				local first = type(slot.reagents) == "table" and slot.reagents[1]
				local itemID = first and first.itemID
				if isRequired and isBasic and type(itemID) == "number" and itemID > 0 and type(qty) == "number" and qty > 0 then
					list[#list + 1] = itemID
					list[#list + 1] = qty
				end
			end
		end
		if #list > 0 then reagents = list end
	end
	local output
	local outID = schematic.outputItemID
	if type(outID) == "number" and outID > 0 then
		local qMin = type(schematic.quantityMin) == "number" and schematic.quantityMin > 0 and schematic.quantityMin or 1
		local qMax = type(schematic.quantityMax) == "number" and schematic.quantityMax > qMin and schematic.quantityMax or qMin
		local outQty = qMax > qMin and ((qMin + qMax) / 2) or qMin
		output = { outID, outQty }
	end
	return reagents, output
end

function F.SyncRecipeSchematic(recipeID, data)
	data = data or (ns.Recipes and ns.Recipes[recipeID])
	if type(data) ~= "table" then return false, false end
	local liveReagents, liveOutput = ExtractLiveSchematic(recipeID)
	if not liveReagents and not liveOutput then return false, false end
	local changed = false
	local staticReagents, staticOutput = data[3], data[4]
	if liveReagents and not SameReagentList(staticReagents, liveReagents) then
		data[3] = liveReagents
		changed = true
	end
	if liveOutput and not SameOutput(staticOutput, liveOutput) then
		data[4] = liveOutput
		changed = true
	end
	if changed then
		local existing = liveSchematicDrift[recipeID]
		if existing then
			existing.liveReagents = data[3]
			existing.liveOutput = data[4]
		else
			liveSchematicDrift[recipeID] = {
				staticReagents = staticReagents,
				liveReagents = data[3],
				staticOutput = staticOutput,
				liveOutput = data[4],
			}
		end
	end
	return true, changed
end

function F.SyncLiveSchematics(force)
	if liveSchematicsSynced and not force then return 0 end
	if not (ns.Recipes and C_TradeSkillUI and type(C_TradeSkillUI.GetRecipeSchematic) == "function") then return 0 end
	liveSyncGeneration = liveSyncGeneration + 1
	liveSyncActive = false
	local checked, resolved, changed = 0, 0, 0
	for recipeID, data in pairs(ns.Recipes) do
		checked = checked + 1
		local ok, didChange = F.SyncRecipeSchematic(recipeID, data)
		if ok then resolved = resolved + 1 end
		if didChange then changed = changed + 1 end
	end
	liveSchematicStats.checked = checked
	liveSchematicStats.resolved = resolved
	liveSchematicStats.changed = 0
	for _ in pairs(liveSchematicDrift) do liveSchematicStats.changed = liveSchematicStats.changed + 1 end
	if resolved > 0 then liveSchematicsSynced = true end
	if changed > 0 and ns.Crafting then
		if ns.Crafting.InvalidateOutputRecipes then ns.Crafting.InvalidateOutputRecipes() end
		if ns.Crafting.InvalidateMetrics then ns.Crafting.InvalidateMetrics() end
	end
	return changed
end

-- Frame-budgeted startup/first-open sync: probes up to 3 recipes first so unavailable
-- client data returns immediately instead of making 2,200+ wasted API calls on login/open.
function F.QueueLiveSchematicsSync()
	if liveSchematicsSynced or liveSyncActive then return end
	if not (ns.Recipes and C_TradeSkillUI and type(C_TradeSkillUI.GetRecipeSchematic) == "function") then return end
	local ready = false
	local probed = 0
	local firstProbe = S.currentSpell
	if firstProbe and ns.Recipes[firstProbe] then
		probed = probed + 1
		local r, o = ExtractLiveSchematic(firstProbe)
		if r or o then ready = true end
	end
	if not ready then
		for recipeID in pairs(ns.Recipes) do
			if recipeID ~= firstProbe then
				probed = probed + 1
				local r, o = ExtractLiveSchematic(recipeID)
				if r or o then ready = true; break end
				if probed >= 3 then break end
			end
		end
	end
	if not ready then return end
	if not (C_Timer and C_Timer.After) then
		F.SyncLiveSchematics()
		return
	end
	liveSyncGeneration = liveSyncGeneration + 1
	local gen = liveSyncGeneration
	liveSyncActive = true
	local queue = {}
	local currentLine = S.currentLine
	if currentLine then
		for recipeID, data in pairs(ns.Recipes) do
			if data[1] == currentLine then queue[#queue + 1] = recipeID end
		end
	end
	for recipeID, data in pairs(ns.Recipes) do
		if not currentLine or data[1] ~= currentLine then queue[#queue + 1] = recipeID end
	end
	local idx, total, resolved, changed = 1, #queue, 0, 0
	local function Step()
		if gen ~= liveSyncGeneration then return end
		local started = debugprofilestop and debugprofilestop()
		local processed = 0
		while idx <= total and processed < 120 do
			local recipeID = queue[idx]
			idx = idx + 1
			processed = processed + 1
			local ok, didChange = F.SyncRecipeSchematic(recipeID, ns.Recipes[recipeID])
			if ok then resolved = resolved + 1 end
			if didChange then changed = changed + 1 end
			if started and (processed % 16 == 0) and (debugprofilestop() - started) >= 2 then break end
		end
		if idx <= total then
			C_Timer.After(0, Step)
			return
		end
		liveSyncActive = false
		liveSchematicStats.checked = total
		liveSchematicStats.resolved = resolved
		liveSchematicStats.changed = 0
		for _ in pairs(liveSchematicDrift) do liveSchematicStats.changed = liveSchematicStats.changed + 1 end
		if resolved > 0 then liveSchematicsSynced = true end
		if changed > 0 then
			if ns.Crafting then
				if ns.Crafting.InvalidateOutputRecipes then ns.Crafting.InvalidateOutputRecipes() end
				if ns.Crafting.InvalidateMetrics then ns.Crafting.InvalidateMetrics() end
			end
			if F.QueueAuctionPriceRefresh then F.QueueAuctionPriceRefresh() end
		end
	end
	C_Timer.After(0, Step)
end

function F.LiveSchematicDrift()
	return liveSchematicDrift, liveSchematicStats
end
