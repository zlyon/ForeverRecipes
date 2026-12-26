-- ForeverRecipes | Pricing/AuctionScan.lua
-- Manual fallback Auction House scanner (active only while AH is open).

local _, ns = ...
local L, F = ns.L, ns.internal

-- Original, full-scan-only price fallback. Keep no listing/history database:
-- aggregate relevant item IDs directly and publish one completed snapshot.
-- Follow Auctionator's observed legacy-AH behavior: minimum rounded unit buyout
-- and last-seen prices for items absent from a subsequent scan, with honest ages.
local Scan = {}
ns.AuctionScan = Scan
local frame = CreateFrame("Frame")
local button, open, running, targets, ownQuery, hookedQuery, marketMismatch
local buttonText, lastBrowseCount
local uiElapsed, message = 0, L["Keep the Auction House open until the scan finishes."]
local MAX_ROWS, MAX_PENDING = 250, 256
local CreateButton
local debugEnabled, debugEvents = false, {}
local eventRegistrations, setupComplete = {}, false

local function Trace(event, detail)
	if not debugEnabled then return end
	if #debugEvents == 16 then table.remove(debugEvents, 1) end
	debugEvents[#debugEvents + 1] = { event, detail }
end

local function HasPriceAddon()
	local isLoaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
	return Auctionator ~= nil or AuctionMaster ~= nil or TSM_API ~= nil or
		(type(isLoaded) == "function" and isLoaded("TradeSkillMaster"))
end

local function ScanAPI()
	if QueryAuctionItems and CanSendAuctionQuery and GetNumAuctionItems and GetAuctionItemInfo then return "legacy" end
	local api = C_AuctionHouse
	if api and api.SendBrowseQuery and api.GetBrowseResults and api.HasFullBrowseResults and api.RequestMoreBrowseResults then return "browse" end
	if api and api.ReplicateItems and api.GetNumReplicateItems and api.GetReplicateItemInfo then return "replicate" end
end

local function ResultCount()
	if running and running.api == "browse" then return running.count end
	if running and running.api == "replicate" then return C_AuctionHouse.GetNumReplicateItems() end
	return GetNumAuctionItems("list")
end

local function RowInfo(index)
	if running.api == "replicate" then return C_AuctionHouse.GetReplicateItemInfo(index - 1) end
	return GetAuctionItemInfo("list", index)
end

local function RegionalRulesetName()
	local rules = C_GameRules
	local ruleEnum = Enum and Enum.GameRule
	if rules and type(rules.IsGameRuleActive) == "function" and ruleEnum then
		local pvp = ruleEnum.PvPRuleset and rules.IsGameRuleActive(ruleEnum.PvPRuleset)
		local rp = ruleEnum.RPRuleset and rules.IsGameRuleActive(ruleEnum.RPRuleset)
		if pvp and rp then return "RPPvP"
		elseif pvp then return "PvP"
		elseif rp then return "RP"
		elseif ruleEnum.HardcoreRuleset and rules.IsGameRuleActive(ruleEnum.HardcoreRuleset) then return "HC"
		end
	end
	return "PvE"
end

local function MarketKey()
	-- Follow Auctionator's Forever/regional-unique-names logic: when realms are
	-- unified by regional ruleset (or GetRealmName is absent/empty), key by ruleset.
	local realm
	if RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled() then
		realm = RegionalRulesetName()
	else
		realm = GetRealmName and GetRealmName()
		if not realm or realm == "" then
			realm = GetNormalizedRealmName and GetNormalizedRealmName()
		end
		if (not realm or realm == "") and GetAutoCompleteRealms then
			local connections = GetAutoCompleteRealms()
			if type(connections) == "table" and #connections > 0 then
				table.sort(connections)
				realm = connections[1]
			end
		end
		if not realm or realm == "" then
			realm = RegionalRulesetName()
		end
	end
	local faction = (UnitFactionGroup and UnitFactionGroup("player")) or "Unknown"
	local region = (GetCurrentRegion and GetCurrentRegion()) or (GetCVar and GetCVar("portal")) or ""
	return tostring(region) .. ":" .. realm .. ":" .. faction
end

local function MarketType()
	-- Keep the last completed market snapshot, never merge city/neutral prices.
	-- The deposit rate is only a market discriminator, not a pricing input.
	local rate = GetAuctionHouseDepositRate and GetAuctionHouseDepositRate()
	return type(rate) == "number" and tostring(rate) or "default"
end

local function Changed()
	if Scan.OnPricesChanged then Scan.OnPricesChanged()
	elseif ns.Crafting then ns.Crafting.InvalidateMetrics() end
end

function Scan.GetPrice(itemID)
	local key = MarketKey()
	local db = ForeverRecipesDB and ForeverRecipesDB.auctionPrices
	local record = type(db) == "table" and db[key]
	if type(record) ~= "table" or type(record.prices) ~= "table" or type(record.scannedAt) ~= "number" then return end
	if open and record.market ~= MarketType() then return end
	local price = record.prices[itemID]
	if type(price) ~= "number" or price <= 0 then return end
	local seen = type(record.older) == "table" and record.older[itemID] or record.scannedAt
	if type(seen) ~= "number" then return end
	return price, "AH scan", math.max(0, time() - seen) / 86400
end

local function CanStart()
	if not open then return false, L["Open the Auction House first."] end
	if HasPriceAddon() then return false, L["An installed auction addon supplies auction prices."] end
	local api = ScanAPI()
	if not api then
		return false, L["Full scans are unavailable on this client."]
	end
	if not MarketKey() then return false, L["Realm or faction information is not ready."] end
	if api == "legacy" then
		local ready, full = CanSendAuctionQuery()
		if not ready or not full then return false, L["The Auction House is busy or full scanning is on cooldown. Try again later."] end
	elseif api == "replicate" then
		local last = ForeverRecipesDB and ForeverRecipesDB.auctionReplicateAt
		if type(last) == "number" and time() - last < 900 then
			return false, L["Full scanning is on a 15-minute cooldown. Try again later."]
		end
	elseif C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then
		return false, L["The Auction House is busy. Try again shortly."]
	end
	return true
end

local function ScanPercent()
	local scan = running
	local progress = 10
	if scan.phase == "merging" then progress = 99
	elseif scan.phase == "retry" then progress = 95
	elseif scan.count then
		local count = math.max(1, scan.count)
		if scan.api == "browse" and not scan.browseComplete then
			-- The API exposes no final total while pages are arriving. Estimate from
			-- the last completed scan, or allow for another page on the first scan.
			count = math.max(scan.browseEstimate or 0, count + (scan.browsePageSize or 1))
		end
		progress = 10 + 85 * math.min(1, (scan.index - 1) / count)
	end
	scan.progress = math.max(scan.progress or 0, math.min(99, math.floor(progress)))
	return scan.progress
end

local function SetButtonText(text)
	if buttonText == text then return end
	buttonText = text
	button:SetText(text)
end

function Scan.IsButtonHidden()
	return ForeverRecipesDB and ForeverRecipesDB.hideAuctionScanButton == true or false
end

local function IsGamepadUI()
	return InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled() == true
end

local NEXT_STRATA = {
	BACKGROUND = "LOW",
	LOW = "MEDIUM",
	MEDIUM = "HIGH",
	HIGH = "DIALOG",
}

local function SyncButtonPresentation(parent)
	if not (button and parent) then return end
	local onUIParent = _G.UIParent ~= nil and button.GetParent and button:GetParent() == _G.UIParent
	local targetStrata, targetLevel, targetScale
	if onUIParent then
		-- AuctionHouseFrame is toplevel="true", so a UIParent sibling at the same strata
		-- gets drawn behind the AH window; step one strata above while staying below TOOLTIP.
		if parent.GetFrameStrata then
			targetStrata = NEXT_STRATA[parent:GetFrameStrata()] or "DIALOG"
		end
		targetLevel = 20
		if parent.GetScale then
			local scale = parent:GetScale()
			if type(scale) == "number" and scale > 0 then targetScale = scale end
		end
	else
		if parent.GetFrameStrata then targetStrata = parent:GetFrameStrata() end
		if parent.GetFrameLevel then targetLevel = (parent:GetFrameLevel() or 0) + 20 end
		targetScale = 1
	end
	if targetStrata and button.SetFrameStrata
		and (not button.GetFrameStrata or button:GetFrameStrata() ~= targetStrata) then
		button:SetFrameStrata(targetStrata)
	end
	if targetLevel and button.SetFrameLevel
		and (not button.GetFrameLevel or button:GetFrameLevel() ~= targetLevel) then
		button:SetFrameLevel(targetLevel)
	end
	if targetScale and button.SetScale then
		local curScale = button.GetScale and button:GetScale()
		if type(curScale) ~= "number" or math.abs(curScale - targetScale) > 0.0001 then
			button:SetScale(targetScale)
		end
	end
end

local function UpdateButton()
	if not button then return end
	local parent = AuctionHouseFrame or AuctionFrame
	if not open or HasPriceAddon() or Scan.IsButtonHidden()
		or (parent and parent.IsShown and not parent:IsShown()) then
		button:Hide()
		return
	end
	SyncButtonPresentation(parent)
	button:Show()
	if running then
		button:Enable()
		SetButtonText(ns.Format("Cancel (%d%%)", ScanPercent()))
	else
		local ready = CanStart()
		button:SetEnabled(ready)
		-- Keep the idle label stable while the AH's request throttle settles.
		-- The disabled state and hover explanation still reflect readiness.
		SetButtonText(L["Scan prices"])
	end
end

function Scan.SetButtonHidden(hidden)
	ForeverRecipesDB = ForeverRecipesDB or {}
	ForeverRecipesDB.hideAuctionScanButton = hidden and true or nil
	if not hidden and open and not HasPriceAddon() and not button then
		CreateButton()
	end
	UpdateButton()
end

local function Stop(reason, success)
	running = nil -- releases partial prices and pending indices; old SV data stays intact
	message = reason
	UpdateButton()
	if reason then print("|cff33ff99ForeverRecipes|r: " .. reason) end
	if success then Changed() end
end

function Scan.Cancel()
	if running then Stop(L["Scan cancelled. Previous prices retained."]) end
end

local function BuildTargets()
	if targets then return end
	targets = {}
	for _, recipe in pairs(ns.Recipes or {}) do
		for index = 1, #recipe[3], 2 do targets[recipe[3][index]] = true end
		if recipe[4] then targets[recipe[4][1]] = true end
	end
	-- All supported DE materials, including profiles used only by dropped gear.
	for _, profile in pairs(ns.DisenchantProfiles or {}) do
		if type(profile) == "table" then
			for _, row in ipairs(profile) do targets[row[1]] = true end
		end
	end
end

local function Complete()
	local scan = running
	if not scan or scan.key ~= MarketKey() or scan.market ~= MarketType() then
		Stop(L["Auction market changed. Previous prices retained."]); return
	end
	ForeverRecipesDB = ForeverRecipesDB or {}
	if type(ForeverRecipesDB.auctionPrices) ~= "table" then ForeverRecipesDB.auctionPrices = {} end
	ForeverRecipesDB.auctionPrices[scan.key] = { prices = scan.prices, scannedAt = scan.observedAt, market = scan.market,
		older = scan.retained > 0 and scan.older or nil }
	marketMismatch = false
	if scan.api == "browse" then lastBrowseCount = scan.count end
	local summary = ns.Format("Scan complete: updated %d relevant item prices.", scan.updated)
	if scan.retained > 0 then summary = summary .. ns.Format(" %d older prices retained.", scan.retained) end
	Stop(summary, true)
end

local function BeginCommit()
	local db = ForeverRecipesDB and ForeverRecipesDB.auctionPrices
	local previous = type(db) == "table" and db[running.key]
	if type(previous) == "table" and previous.market == running.market and
		type(previous.prices) == "table" and type(previous.scannedAt) == "number" then
		running.previous = previous
	end
	-- Carry-forward is bounded by the same row/time budget as reading listings.
	running.phase = "merging"
end

local function ReadRow(index)
	if running.api == "browse" then
		local row = running.browseResults[index]
		local itemID = row and row.itemKey and row.itemKey.itemID
		-- Browse summaries already contain a minimum unit price, not a stack total.
		if row and targets[itemID] and type(row.totalQuantity) == "number" and row.totalQuantity > 0 and
			type(row.minPrice) == "number" and row.minPrice > 0 then
			local unit = math.ceil(row.minPrice)
			local previous = running.prices[itemID]
			if not previous then running.updated = running.updated + 1 end
			if not previous or unit < previous then running.prices[itemID] = unit end
		end
		return true
	end
	-- Use multiple returns rather than allocating a table for every AH listing.
	local _, _, quantity, _, _, _, _, _, _, buyout, _, _, _, _, _, _, itemID, hasData = RowInfo(index)
	-- Auctionator discards the client's explicit invalid-item sentinel. It is not
	-- an unfinished valid listing and must not abort an otherwise usable scan.
	if itemID == 0 then return true end
	if itemID and not targets[itemID] then return true end
	if type(quantity) == "number" and quantity <= 0 then return true end
	if type(buyout) == "number" and buyout <= 0 then return true end
	if not itemID then
		local link
		if running.api == "replicate" then
			link = C_AuctionHouse.GetReplicateItemLink and C_AuctionHouse.GetReplicateItemLink(index - 1)
		else link = GetAuctionItemLink and GetAuctionItemLink("list", index) end
		itemID = link and tonumber(link:match("item:(%d+)"))
	end
	if not itemID or itemID == 0 then return false end
	if not targets[itemID] then return true end
	if running.api == "replicate" and hasData == false then
		if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
		return false
	end
	if type(quantity) ~= "number" or type(buyout) ~= "number" then return false end
	local unit = math.ceil(buyout / quantity)
	local previous = running.prices[itemID]
	if not previous then running.updated = running.updated + 1 end
	if not previous or unit < previous then running.prices[itemID] = unit end
	return true
end

local function Process()
	local scan = running
	if not scan or scan.phase == "waiting" then return end
	if GetTime() > scan.deadline then Stop(L["Scan timed out. Previous prices retained."]); return end
	local count = ResultCount()
	if count ~= scan.count then Stop(L["Auction results changed. Previous prices retained."]); return end
	if scan.retryAt and GetTime() < scan.retryAt then return end
	local started = debugprofilestop and debugprofilestop()
	for _ = 1, MAX_ROWS do
		if scan.phase == "reading" then
			if scan.index > scan.count then
				if scan.api == "browse" then
					if not C_AuctionHouse.HasFullBrowseResults() then
						scan.phase = "paging"
						return
					end
					scan.browseResults = nil
				end
				if scan.pendingCount == 0 then BeginCommit(); return end
				scan.phase, scan.cursor, scan.attempts, scan.retryAt = "retry", 1, 0, GetTime() + 0.5
				return
			end
			if not ReadRow(scan.index) then
				if scan.pendingCount == MAX_PENDING then Stop(L["Auction item data is incomplete. Previous prices retained."]); return end
				scan.pendingCount = scan.pendingCount + 1
				scan.pending[scan.pendingCount] = scan.index
			end
			scan.index = scan.index + 1
		elseif scan.phase == "retry" then
			if scan.cursor > scan.pendingCount then
				local unresolved = false
				for _, index in ipairs(scan.pending) do if index then unresolved = true; break end end
				if not unresolved then BeginCommit(); return end
				scan.attempts = scan.attempts + 1
				if scan.attempts >= 3 then Stop(L["Auction item data is incomplete. Previous prices retained."]); return end
				scan.cursor, scan.retryAt = 1, GetTime() + 0.5
				return
			end
			local index = scan.pending[scan.cursor]
			if index and ReadRow(index) then scan.pending[scan.cursor] = false end
			scan.cursor = scan.cursor + 1
		else
			local previous = scan.previous
			if not previous then Complete(); return end
			local itemID, price = next(previous.prices, scan.previousKey)
			if not itemID then Complete(); return end
			scan.previousKey = itemID
			if targets[itemID] and not scan.prices[itemID] and type(price) == "number" and price > 0 then
				local seen = type(previous.older) == "table" and previous.older[itemID] or previous.scannedAt
				if type(seen) == "number" then
					scan.prices[itemID], scan.older[itemID] = price, seen
					scan.retained = scan.retained + 1
				end
			end
		end
		if started and debugprofilestop() - started >= 2 then break end
	end
end

local function OnUpdate(_, elapsed)
	if running then
		if running.phase == "waiting" then
			if GetTime() > running.deadline then Stop(L["No full-scan response. Previous prices retained."]) end
		elseif running.phase == "paging" then
			if GetTime() > running.deadline then Stop(L["Scan timed out. Previous prices retained."])
			elseif not C_AuctionHouse.IsThrottledMessageSystemReady or C_AuctionHouse.IsThrottledMessageSystemReady() then
				running.phase = "waiting"
				Trace("Browse scan", "requesting next page")
				local ok = pcall(C_AuctionHouse.RequestMoreBrowseResults)
				if not ok then Stop(L["Next auction page could not load. Previous prices retained."]) end
			end
		else Process() end
	end
	uiElapsed = uiElapsed + elapsed
	if uiElapsed >= (running and 0.2 or 1) then
		uiElapsed = 0
		if open and not button and not HasPriceAddon() then CreateButton() end
		UpdateButton()
	end
end

local function HookQueries()
	local api = ScanAPI()
	if hookedQuery or not hooksecurefunc or not api then return end
	local function OnQuery()
		if running and not ownQuery then Stop(L["Another auction search started. Previous prices retained."]) end
	end
	if api == "browse" then hooksecurefunc(C_AuctionHouse, "SendBrowseQuery", OnQuery)
	elseif api == "replicate" then hooksecurefunc(C_AuctionHouse, "ReplicateItems", OnQuery)
	else hooksecurefunc("QueryAuctionItems", OnQuery) end
	hookedQuery = true
end

function Scan.Start()
	if running then return end
	local ready, reason = CanStart()
	if not ready then message = reason; UpdateButton(); return false, reason end
	BuildTargets()
	HookQueries()
	running = { phase = "waiting", api = ScanAPI(), key = MarketKey(), market = MarketType(), prices = {},
		pending = {}, pendingCount = 0, index = 1, deadline = GetTime() + 30, browseDeadline = GetTime() + 120,
		older = {}, updated = 0, retained = 0, browseEstimate = lastBrowseCount }
	message = L["Waiting for the full Auction House response. Keep the Auction House open."]
	-- getAll is argument 7 on this client's legacy AH API, not the older vanilla signature.
	ownQuery = true
	Trace("Full scan request", running.api)
	local ok
	if running.api == "browse" then
		ok = pcall(C_AuctionHouse.SendBrowseQuery, { searchString = "", sorts = {}, filters = {}, itemClassFilters = {} })
	elseif running.api == "replicate" then
		ok = pcall(C_AuctionHouse.ReplicateItems)
		if ok then
			ForeverRecipesDB = ForeverRecipesDB or {}
			ForeverRecipesDB.auctionReplicateAt = time()
		end
	else ok = pcall(QueryAuctionItems, "", nil, nil, 0, nil, nil, true, false, nil) end
	ownQuery = false
	if not ok then Stop(L["Full scan could not start. Previous prices retained."]); return false end
	UpdateButton()
	return true
end

CreateButton = function()
	local parent = AuctionHouseFrame or AuctionFrame
	Trace("CreateButton", button and "already created" or (parent and "parent found" or "no auction frame"))
	if not parent then return end
	-- In Gamepad UI, parent to UIParent so CreateFrame never triggers Blizzard's
	-- SmartNavigation:UpdateParent(AuctionHouseFrame) / RefreshButtonGroups.
	-- In Mouse & Keyboard UI, SmartNavigation is inactive so parent natively to
	-- AuctionHouseFrame for exact toplevel z-order alongside other windows.
	local buttonParent = (IsGamepadUI() and _G.UIParent) or parent
	if button then
		if button.GetParent and button.SetParent and button:GetParent() ~= buttonParent
			and not (InCombatLockdown and InCombatLockdown()) then
			button:SetParent(buttonParent)
		end
		button:ClearAllPoints()
	else
		button = CreateFrame("Button", nil, buttonParent, "UIPanelButtonTemplate")
		if type(SmartNavigation_MarkFrameIgnored) == "function" and not (InCombatLockdown and InCombatLockdown()) then
			pcall(SmartNavigation_MarkFrameIgnored, button)
		end
		if button.SetMotionScriptsWhileDisabled then button:SetMotionScriptsWhileDisabled(true) end
		button:SetScript("OnClick", function() if running then Scan.Cancel() else Scan.Start() end end)
		button:SetScript("OnEnter", function(self)
			local tip = F.OwnTooltip and F.OwnTooltip(self, "ANCHOR_BOTTOM") or GameTooltip
			if tip == GameTooltip then tip:SetOwner(self, "ANCHOR_BOTTOM") end
			tip:SetText(L["ForeverRecipes auction prices"], 1, 0.82, 0)
			local ready, reason = CanStart()
			tip:AddLine(running and L["Click to cancel. Previous prices are kept until a scan completes."] or
				(not ready and reason or L["Scan buyouts for craft costs, profits, and disenchant estimates."]), 1, 1, 1, true)
			if not running then tip:AddLine(message, 0.7, 0.7, 0.7, true) end
			if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(tip, 1) end
			tip:Show()
		end)
		button:SetScript("OnLeave", function(self)
			if F.HideOwnTooltip then F.HideOwnTooltip(self) else GameTooltip:Hide() end
		end)
	end
	button:SetSize(150, 22)
	local moneyBorder = parent.MoneyFrameBorder or parent.MoneyFrameInset
	if moneyBorder then
		button:SetPoint("LEFT", moneyBorder, "RIGHT", 6, 0)
	else
		button:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 174, 4)
	end
	SyncButtonPresentation(parent)
	Trace("CreateButton", "setup complete")
end

local function HasMarketMismatch()
	if HasPriceAddon() then return false end
	local db = ForeverRecipesDB and ForeverRecipesDB.auctionPrices
	local record = type(db) == "table" and db[MarketKey()]
	if type(record) ~= "table" or type(record.prices) ~= "table" or type(record.scannedAt) ~= "number" then
		return false
	end
	return record.market ~= MarketType()
end

local function SetAuctionOpen(isOpen)
	open = isOpen
	if isOpen and not HasPriceAddon() then
		CreateButton(); HookQueries()
		frame:SetScript("OnUpdate", OnUpdate)
	else
		if not isOpen then Scan.Cancel() end
		frame:SetScript("OnUpdate", nil)
	end
	UpdateButton()
	-- Only invalidate pricing caches when entering/leaving a mismatched AH market
	-- (e.g. Neutral AH while holding a City AH snapshot), avoiding full cache wipes
	-- and recipe-list rebuilds on every routine AH open/close.
	if isOpen then
		local mismatch = HasMarketMismatch()
		if mismatch ~= (marketMismatch == true) then
			marketMismatch = mismatch
			Changed()
		end
	elseif marketMismatch then
		marketMismatch = false
		Changed()
	end
end

local hookedFrames = {}
local function HookAuctionFrames()
	local function Attach(parent)
		if not parent or hookedFrames[parent] or not parent.HookScript then return end
		hookedFrames[parent] = true
		parent:HookScript("OnShow", function()
			Trace("Auction frame", "OnShow")
			SetAuctionOpen(true)
		end)
		parent:HookScript("OnHide", function()
			Trace("Auction frame", "OnHide")
			SetAuctionOpen(false)
		end)
		Trace("Auction frame", "hooks attached")
		-- Load-on-demand UI may already be visible when its addon finishes loading.
		if parent:IsShown() then SetAuctionOpen(true) end
	end
	Attach(AuctionHouseFrame)
	Attach(AuctionFrame)
end

local function DebugStatus()
	local function Say(text) print("|cff33ff99ForeverRecipes scan|r: " .. text) end
	local function Describe(label, widget)
		if not widget then Say(label .. ": absent"); return end
		local function Read(method)
			if not widget[method] then return "n/a" end
			local ok, value = pcall(widget[method], widget)
			return ok and tostring(value) or "error"
		end
		Say(label .. ": name=" .. Read("GetName") .. ", shown=" .. Read("IsShown") ..
			", visible=" .. Read("IsVisible") .. ", alpha=" .. Read("GetAlpha") ..
			", strata=" .. Read("GetFrameStrata") .. ", level=" .. Read("GetFrameLevel"))
		if widget.GetPoint then
			local point, relative, relativePoint, x, y = widget:GetPoint(1)
			local relativeName = relative and relative.GetName and relative:GetName()
			Say(label .. " anchor: " .. tostring(point) .. " / " .. tostring(relativeName or relative) ..
				" / " .. tostring(relativePoint) .. " / " .. tostring(x) .. ", " .. tostring(y))
		end
	end
	Say("diagnostics v7; setup=" .. tostring(setupComplete) .. "; API=" .. tostring(ScanAPI()) .. "; AH open=" .. tostring(open == true) .. "; price addon=" .. tostring(HasPriceAddon()) ..
		" (Auctionator=" .. type(Auctionator) .. ", AuctionMaster=" .. type(AuctionMaster) .. ", TSM=" .. type(TSM_API) .. "); phase=" .. tostring(running and running.phase or "idle"))
	Describe("AuctionHouseFrame", AuctionHouseFrame)
	Describe("AuctionFrame", AuctionFrame)
	Describe("Scan button", button)
	if button then
		Say("button text=" .. tostring(button.GetText and button:GetText()) ..
			"; enabled=" .. tostring(button.IsEnabled and button:IsEnabled()))
	end
	Say("APIs: Query=" .. type(QueryAuctionItems) .. ", CanQuery=" .. type(CanSendAuctionQuery) ..
		", Count=" .. type(GetNumAuctionItems) .. ", ItemInfo=" .. type(GetAuctionItemInfo))
	local api = C_AuctionHouse or {}
	Say("Replicate APIs: Query=" .. type(api.ReplicateItems) .. ", Count=" .. type(api.GetNumReplicateItems) ..
		", ItemInfo=" .. type(api.GetReplicateItemInfo) .. "; Auctioneer event ID=" ..
		tostring(Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.Auctioneer))
	local ok, ready, reason = pcall(CanStart)
	Say(ok and ("scan ready=" .. tostring(ready) .. "; " .. (reason or "ready")) or ("readiness error: " .. tostring(ready)))
	Say("Window hooks: AuctionHouseFrame=" .. tostring(AuctionHouseFrame and hookedFrames[AuctionHouseFrame] == true or false) ..
		"; AuctionFrame=" .. tostring(AuctionFrame and hookedFrames[AuctionFrame] == true or false))
	for _, entry in ipairs(eventRegistrations) do
		Say(entry[1] .. ": " .. (entry[2] and "registered" or ("unsupported: " .. tostring(entry[3]))))
	end
	for _, entry in ipairs(debugEvents) do Say(entry[1] .. ": " .. tostring(entry[2] or "")) end
end

SLASH_FOREVERRECIPESSCAN1 = "/frscan"
SlashCmdList.FOREVERRECIPESSCAN = function(command)
	command = (command or ""):lower():match("^%s*(.-)%s*$")
	if command == "start" then
		debugEnabled, debugEvents = true, {}
		print("|cff33ff99ForeverRecipes scan|r: Trace enabled. Reopen the Auction House, then use /frscan debug.")
	elseif command == "stop" then
		debugEnabled, debugEvents = false, {}
		print("|cff33ff99ForeverRecipes scan|r: Trace disabled.")
	else DebugStatus() end
end

local function RegisterEvent(event)
	-- Removed events throw on some clients; one must not abort all later setup.
	local ok, reason = pcall(frame.RegisterEvent, frame, event)
	eventRegistrations[#eventRegistrations + 1] = { event, ok, reason }
end
RegisterEvent("ADDON_LOADED")
RegisterEvent("PLAYER_LOGIN")
RegisterEvent("AUCTION_HOUSE_SHOW")
RegisterEvent("AUCTION_HOUSE_CLOSED")
if ScanAPI() == "legacy" then RegisterEvent("AUCTION_ITEM_LIST_UPDATE") end
if Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.Auctioneer then
	RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW")
	RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE")
end
if C_AuctionHouse and C_AuctionHouse.ReplicateItems then RegisterEvent("REPLICATE_ITEM_LIST_UPDATE") end
if C_AuctionHouse and C_AuctionHouse.SendBrowseQuery then
	RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
	RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED")
end
frame:SetScript("OnEvent", function(_, event, name)
	if event ~= "ADDON_LOADED" or name == "Blizzard_AuctionUI" or name == "Blizzard_AuctionHouseUI" or name == "Auctionator" or name == "AuctionMaster" or name == "TradeSkillMaster" then
		Trace(event, name)
	end
	local auctioneer = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.Auctioneer
	if event == "AUCTION_HOUSE_SHOW" or (auctioneer and event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" and name == auctioneer) then
		HookAuctionFrames()
		SetAuctionOpen(true)
	elseif event == "AUCTION_HOUSE_CLOSED" or (auctioneer and event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" and name == auctioneer) then
		SetAuctionOpen(false)
	elseif event == "ADDON_LOADED" and (name == "Auctionator" or name == "AuctionMaster" or name == "TradeSkillMaster") then
		Scan.Cancel(); UpdateButton()
		frame:SetScript("OnUpdate", nil)
	elseif running and running.api == "browse" and
		(event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED") then
		local results = C_AuctionHouse.GetBrowseResults()
		if type(results) ~= "table" then Stop(L["Auction results unavailable. Previous prices retained."]); return end
		if running.count and (event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or #results < running.count) then
			Stop(L["Auction results changed. Previous prices retained."]); return
		end
		running.browseResults, running.count = results, #results
		running.browseComplete = C_AuctionHouse.HasFullBrowseResults()
		if #results > 0 and not running.browsePageSize then running.browsePageSize = #results end
		running.phase, running.deadline = "reading", running.browseDeadline
		running.observedAt = running.observedAt or time()
		message = L["Reading auction prices. Keep the Auction House open."]
		if debugEnabled then Trace("Browse scan", "rows=" .. #results .. "; complete=" .. tostring(C_AuctionHouse.HasFullBrowseResults())) end
	elseif running and running.phase == "waiting" and
		((event == "AUCTION_ITEM_LIST_UPDATE" and running.api == "legacy") or
		(event == "REPLICATE_ITEM_LIST_UPDATE" and running.api == "replicate")) then
		local batch, total
		if running.api == "replicate" then batch = ResultCount(); total = batch
		else batch, total = GetNumAuctionItems("list") end
		if debugEnabled then
			Trace("Full scan response", running.api .. "; rows=" .. tostring(batch) .. "; total=" .. tostring(total))
		end
		-- Auctionator's full scan reads the first, available-list count. Accept
		-- that count when no total is supplied; an absent second return is not a
		-- missing response. Still reject explicitly reported incomplete results.
		if type(batch) == "number" and batch >= 0 and
			(total == nil or (type(total) == "number" and batch >= total)) then
			running.count, running.phase, running.deadline = batch, "reading", GetTime() + 120
			running.observedAt = time()
			message = L["Reading auction prices. Keep the Auction House open."]
			Trace("Full scan response", "accepted")
		else
			Trace("Full scan response", "incomplete or invalid counts")
		end
	end
	if event == "ADDON_LOADED" or event == "PLAYER_LOGIN" then HookAuctionFrames() end
end)
HookAuctionFrames()
setupComplete = true
