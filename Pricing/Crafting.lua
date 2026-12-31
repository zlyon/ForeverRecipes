-- ForeverRecipes | Pricing/Crafting.lua
-- Skill-up estimates, reagent cost math, vendor discounts, and price providers.

local _, ns = ...
local L = ns.L
local F = ns.internal

local Crafting = {}
ns.Crafting = Crafting

local TALENTS = {
	[1225459] = { [1] = 0.05, [2] = 0.10 },
	[1225451] = { [1] = 0.04, [2] = 0.08, [3] = 0.12, [4] = 0.16, [5] = 0.20 },
	[1225457] = { [1] = 0.10, [2] = 0.20, [3] = 0.30, [4] = 0.40, [5] = 0.50 },
}
local COOKING_LINE = 185
local COOKING_CAMPING_CATEGORY = 2714
local PROFESSION_SPELLS = {
	[164] = 2018, [165] = 2108, [171] = 2259, [185] = 2550,
	[182] = 2366, [186] = 2575, [197] = 3908, [202] = 4036,
	[333] = 7411, [356] = 7620, [393] = 8613, [129] = 3273, [40] = 2842,
}
local committedTalentSnapshot
local metricsCache, vendorPriceCache, auctionPriceCache, itemDECache, itemCraftCache = {}, {}, {}, {}, {}
local deProfileCache = {}
local reagentCostCache, playerProfessionsCache, recipeCooldownCache = {}, nil, {}
local outputRecipes
local talentCache
local reputationDiscountCache, reputationSignatureValue = {}, nil
local AUCTION_CUT_RATE = 0.05

function Crafting.AuctionCutEnabled()
	return ForeverRecipesDB and ForeverRecipesDB.deductAuctionCut == true or false
end

local function ApplyAuctionCut(gross)
	if not gross then return nil, 0 end
	local cut = math.floor(gross * AUCTION_CUT_RATE)
	return gross - cut, cut
end

function Crafting.HasTSM()
	if TSM_API ~= nil then return true end
	local isLoaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
	return type(isLoaded) == "function" and isLoaded("TradeSkillMaster") or false
end

function Crafting.InvalidateMetrics()
	metricsCache, vendorPriceCache, auctionPriceCache, itemDECache, itemCraftCache = {}, {}, {}, {}, {}
	deProfileCache = {}
	reagentCostCache, playerProfessionsCache, recipeCooldownCache = {}, nil, {}
	reputationDiscountCache, reputationSignatureValue = {}, nil
end

function Crafting.InvalidateOutputRecipes()
	outputRecipes = nil
end

local function HasChangedMaterial(materials, items)
	for _, material in ipairs(materials or {}) do
		if items[material.itemID] then return true end
	end
	return false
end

function Crafting.InvalidateItemMetrics(items)
	-- A returned item can affect other crafts through recursive reagent pricing.
	if ForeverRecipesDB and ForeverRecipesDB.useSubcraftCost == true then
		Crafting.InvalidateMetrics()
		return nil -- full refresh
	end
	for id in pairs(items) do
		vendorPriceCache[id], auctionPriceCache[id] = nil, nil
	end
	for profile, detail in pairs(deProfileCache) do
		if HasChangedMaterial(detail.materials, items) then deProfileCache[profile] = nil end
	end
	itemDECache, itemCraftCache = {}, {}
	local affected = {}
	for recipeID, cached in pairs(metricsCache) do
		local data = cached.data
		local output = data[4]
		local changed = output and items[output[1]] or HasChangedMaterial(cached.value.deMaterials, items)
		if not changed then
			local reagents = data[3]
			for i = 1, #reagents, 2 do
				if items[reagents[i]] then changed = true; break end
			end
		end
		if changed then
			affected[recipeID] = true
			metricsCache[recipeID] = nil
		end
	end
	return affected
end

function Crafting.InvalidateTalentBonuses()
	talentCache = nil
end

local function CommittedTalentRanks()
	local treeID = Constants and Constants.LegacyConsts and Constants.LegacyConsts.LEGACY_TREE_PROFESSIONS_ID or 1187
	local configID = C_Traits and C_Traits.GetConfigIDByTreeID and C_Traits.GetConfigIDByTreeID(treeID)
	if not configID or not C_Traits.GetTreeNodes then return nil end
	if C_Traits.ConfigHasStagedChanges and C_Traits.ConfigHasStagedChanges(configID) then
		return committedTalentSnapshot
	end
	local nodes = C_Traits.GetTreeNodes(treeID)
	if type(nodes) ~= "table" then return nil end
	local ranks = { [1225459] = 0, [1225451] = 0, [1225457] = 0 }
	local found = {}
	for _, nodeID in ipairs(nodes) do
		local node = C_Traits.GetNodeInfo(configID, nodeID)
		if node then
			for _, entryID in ipairs(node.entryIDs or {}) do
				local entry = C_Traits.GetEntryInfo(configID, entryID)
				local definition = entry and C_Traits.GetDefinitionInfo(entry.definitionID)
				local spellID = definition and (definition.spellID or definition.overriddenSpellID)
				if TALENTS[spellID] then
					local committed = false
					for _, committedEntryID in ipairs(node.entryIDsWithCommittedRanks or {}) do
						if committedEntryID == entryID then committed = true break end
					end
					-- Purchased ranks belong to the node info, not TraitEntryInfo. Reading the
					-- entry silently returned zero for every allocated legacy profession talent.
					ranks[spellID] = committed and (node.ranksPurchased or 0) or 0
					found[spellID] = true
				end
			end
		end
	end
	-- A valid legacy profession config can exist before the client has loaded its tree definitions.
	if not found[1225459] or not found[1225451] then return nil end
	committedTalentSnapshot = ranks
	return ranks
end

function Crafting.TalentBonuses()
	if talentCache then return talentCache.bartering, talentCache.overtime, talentCache.ranks, talentCache.masterChef end
	local ranks = CommittedTalentRanks()
	if not ranks then talentCache = { unavailable = true }; return nil end
	local bartering = ranks[1225459] or 0
	local overtime = ranks[1225451] or 0
	local masterChef = ranks[1225457] or 0
	talentCache = { bartering = TALENTS[1225459][bartering] or 0,
		overtime = TALENTS[1225451][overtime] or 0,
		masterChef = TALENTS[1225457][masterChef] or 0, ranks = ranks }
	return talentCache.bartering, talentCache.overtime, ranks, talentCache.masterChef
end

local function IsCookingCamping(data)
	return data[1] == COOKING_LINE and data[6] == COOKING_CAMPING_CATEGORY
end

-- Master Chef (1225457) adds a 10%-per-rank chance to produce +1 extra item on Cooking crafts.
-- Camping eligibility is unconfirmed, so estimates use only the base output there.
local function ExpectedOutputQuantity(data, linked)
	local product = data and data[4]
	local base = math.max(1, (product and product[2]) or 1)
	if linked or not data or data[1] ~= COOKING_LINE or IsCookingCamping(data) then
		return base, base, 0, 0
	end
	local _, _, ranks, bonus = Crafting.TalentBonuses()
	local rank = ranks and ranks[1225457] or 0
	if not bonus or bonus <= 0 or rank <= 0 then
		return base, base, 0, 0
	end
	return base + bonus, base, bonus, rank
end

local function RecipeChance(data, skill, bonus)
	local yellow, grey = data[2][2], data[2][4]
	local base = grey <= yellow and (skill < grey and 1 or 0) or
		math.max(0, math.min(1, (grey - skill) / (grey - yellow)))
	return base, math.min(1, base * (1 + bonus))
end

function Crafting.SkillUp(data, skill, required, cap, linked)
	if linked then return nil, "linked" end
	local meta = data.meta
	if meta and (not meta.thresholdsKnown or not meta.requirementKnown) then return nil, "requirement" end
	if meta and (meta.levelRequired or meta.minCharacterLevel) then
		local level = UnitLevel and UnitLevel("player")
		if not level or level < (meta.levelRequired or meta.minCharacterLevel) then return nil, "level" end
	end
	local bonus = select(2, Crafting.TalentBonuses())
	if bonus == nil then return nil, "talents" end
	if required and skill < required then return nil, "required", bonus end
	local chance, recipeChance = RecipeChance(data, skill, bonus)
	-- Preserve the effective zero chance at cap for leveling calculations,
	-- but expose the recipe estimate separately for display.
	if cap and skill >= cap then return 0, "cap", bonus, chance, recipeChance end
	return recipeChance, "estimate", bonus, chance, recipeChance
end

function Crafting.SkillUpComparison(data, skill, required, cap, linked)
	if linked then return nil, "linked" end
	local meta = data.meta
	if meta and (not meta.thresholdsKnown or not meta.requirementKnown) then return nil, "requirement" end
	if meta and (meta.levelRequired or meta.minCharacterLevel) then
		local level = UnitLevel and UnitLevel("player")
		if not level or level < (meta.levelRequired or meta.minCharacterLevel) then return nil, "level" end
	end
	local _, bonus, ranks = Crafting.TalentBonuses()
	if bonus == nil then return nil, "talents" end
	local yellow, grey = data[2][2], data[2][4]
	if required and skill < required then return nil, "required", ranks end
	local base = grey <= yellow and (skill < grey and 1 or 0) or
		math.max(0, math.min(1, (grey - skill) / (grey - yellow)))
	local currentRank = ranks[1225451] or 0
	local function chanceAt(rank)
		local increase = TALENTS[1225451][rank] or 0
		return math.min(1, base * (1 + increase))
	end
	return { base = base, current = chanceAt(currentRank), maximum = chanceAt(5),
		currentRank = currentRank, currentBonus = bonus, maxBonus = 0.20,
		yellow = yellow, grey = grey, skill = skill, cap = cap, capped = cap and skill >= cap or false,
		noBenefit = base >= 1 or base <= 0 or (cap and skill >= cap) or chanceAt(currentRank) == chanceAt(5) }, "estimate"
end

local function GoldText(copper)
	copper = math.floor(copper + 0.5)
	local gold = math.floor(copper / 10000)
	local silver = math.floor((copper % 10000) / 100)
	local coin = copper % 100
	if gold > 0 then return ("%dg %ds %dc"):format(gold, silver, coin) end
	if silver > 0 then return ("%ds %dc"):format(silver, coin) end
	return ("%dc"):format(coin)
end

local function ReputationDiscount(factionID)
	if factionID == 0 then return 0 end
	if reputationDiscountCache[factionID] then
		local cached = reputationDiscountCache[factionID]
		return cached.discount, cached.reaction, cached.name
	end
	if not factionID or factionID <= 0 or not C_Reputation or not C_Reputation.GetFactionDataByID then return nil, nil end
	local ok, faction = pcall(C_Reputation.GetFactionDataByID, factionID)
	if not (ok and faction and faction.reaction) then return nil, nil end
	local reaction = ok and faction and faction.reaction
	-- Forever grants the same Honored discount at higher standings; Friendly and PvP rank add none.
	local discounts = { [6] = 0.10, [7] = 0.10, [8] = 0.10 }
	reputationDiscountCache[factionID] = { discount = discounts[reaction] or 0, reaction = reaction, name = faction.name }
	return reputationDiscountCache[factionID].discount, reaction, faction.name
end

local function NpcReputationDiscount(npcID, factionID)
	factionID = factionID or (ns.NpcReputation and ns.NpcReputation[npcID])
	local discount, reaction, name = ReputationDiscount(factionID)
	return discount, reaction, name, factionID
end

local function DiscountedCopper(copper, discount)
	return math.floor(copper * (1 - (discount or 0)) + 0.5)
end

function Crafting.TrainerFee(copper, npcID, linked)
	-- WoW Forever's October 16 fix removed Bartering from training fees.
	if linked then return copper end
	return DiscountedCopper(copper, NpcReputationDiscount(npcID))
end

local function DiscountVendorBundle(copper, repDiscount, bartering)
	local reputationBundle = DiscountedCopper(copper, repDiscount)
	return DiscountedCopper(reputationBundle, bartering), reputationBundle
end

function Crafting.VendorBundlePrice(copper, npcID, linked, repFactionID)
	if linked then return copper end
	local reputation = NpcReputationDiscount(npcID, repFactionID)
	local bartering = Crafting.TalentBonuses()
	return (DiscountVendorBundle(copper, reputation, bartering))
end

local function ReputationSignature()
	if reputationSignatureValue then return reputationSignatureValue end
	local api = C_Reputation
	if not (api and api.GetNumFactions and api.GetFactionDataByIndex) then reputationSignatureValue = "unknown"; return reputationSignatureValue end
	local values = {}
	for i = 1, api.GetNumFactions() do
		local data = api.GetFactionDataByIndex(i)
		if data and data.factionID then values[#values + 1] = data.factionID .. ":" .. (data.reaction or 0) end
	end
	table.sort(values)
	reputationSignatureValue = table.concat(values, ",")
	return reputationSignatureValue
end

local function IsSecretValue(value)
	if value == nil then return false end
	if type(issecretvalue) == "function" and issecretvalue(value) then return true end
	if type(canaccessvalue) == "function" and not canaccessvalue(value) then return true end
	return false
end

local function PlayerVendorObservations()
	local character = UnitGUID and UnitGUID("player")
	if not (ForeverRecipesDB and character) or IsSecretValue(character) then return end
	local chars = ForeverRecipesDB.liveVendorPrices
	return chars and chars[character]
end

local function VendorObservationKey(ranks)
	if ranks then return ReputationSignature() .. ":" .. tostring(ranks[1225459] or 0) end
end

local function CurrentVendorObservation(record, key)
	return record and record.unlimited == true and key and record.key == key and record
end

local function HasOnlyLimitedVendorOffers(itemID)
	local sellers = ns.VendorSellers and ns.VendorSellers[itemID]
	if not sellers or #sellers == 0 then return false end
	for _, seller in ipairs(sellers) do
		if not seller.limitedStock then return false end
	end
	return true
end

function Crafting.ReagentVendorOffer(itemID, seller, linked)
	local stack = math.max(1, seller.stack or 1)
	if seller.limitedStock or HasOnlyLimitedVendorOffers(itemID) then return nil, stack end
	if linked then return seller.price, stack end
	local observed = PlayerVendorObservations()
	local items = observed and (observed[seller.npc] or observed[tostring(seller.npc)])
	local record = items and CurrentVendorObservation(items[itemID], VendorObservationKey(select(3, Crafting.TalentBonuses())))
	if record then return record.price, record.stack end
	if seller.reported then return seller.price, stack end
	return Crafting.VendorBundlePrice(seller.price, seller.npc, false, seller.repFactionID), stack
end

function Crafting.IsVendorSellerEligible(seller, side)
	local npc = seller.npc or seller[1]
	if ns.FR and ns.FR.WorldEvents and not ns.FR.WorldEvents.IsNpcAvailable(npc) then return false end
	local npcData = ns.Npcs and ns.Npcs[npc]
	if (seller.faction and seller.faction ~= side) or (npcData and npcData[2] and npcData[2] ~= side) then return false end
	local playerGroup = side == "H" and 4 or 2
	local factionGroup, enemyGroup = seller.factionGroup or seller[5], seller.enemyGroup or seller[6]
	if (factionGroup == 2 or factionGroup == 4) and factionGroup ~= playerGroup then return false end
	return not (enemyGroup and enemyGroup > 0 and bit and bit.band(enemyGroup, playerGroup) ~= 0)
end

local PRICE_PROVIDERS = { "auctionator", "auctionmaster", "tsm" }
local PRICE_PROVIDER_LABELS = {
	auctionator = "Auctionator",
	auctionmaster = "AuctionMaster",
	tsm = "TSM",
}

function Crafting.IsPriceProviderLoaded(provider)
	if provider == "auctionator" then
		local api = Auctionator and Auctionator.API and Auctionator.API.v1
		return api ~= nil and type(api.GetAuctionPriceByItemID) == "function"
	elseif provider == "auctionmaster" then
		local master = AuctionMaster and AuctionMaster.API
		return master ~= nil and type(master.GetLowestPrice) == "function"
	elseif provider == "tsm" then
		return Crafting.HasTSM()
	elseif provider == "scan" then
		return true
	end
	return false
end

function Crafting.InstalledPriceProviders()
	local installed = {}
	for _, provider in ipairs(PRICE_PROVIDERS) do
		if Crafting.IsPriceProviderLoaded(provider) then
			installed[#installed + 1] = provider
		end
	end
	return installed
end

function Crafting.GetPriceSourcePreference()
	local pref = ForeverRecipesDB and ForeverRecipesDB.priceSource
	if PRICE_PROVIDER_LABELS[pref] then return pref end
	return "auto"
end

function Crafting.SetPriceSourcePreference(mode)
	ForeverRecipesDB = ForeverRecipesDB or {}
	if PRICE_PROVIDER_LABELS[mode] then
		ForeverRecipesDB.priceSource = mode
	else
		ForeverRecipesDB.priceSource = nil
	end
	Crafting.InvalidateMetrics()
end

function Crafting.ActivePriceProvider()
	local pref = Crafting.GetPriceSourcePreference()
	if pref ~= "auto" and Crafting.IsPriceProviderLoaded(pref) then
		return pref
	end
	for _, provider in ipairs(PRICE_PROVIDERS) do
		if Crafting.IsPriceProviderLoaded(provider) then
			return provider
		end
	end
	return "scan"
end

function Crafting.PriceProviderLabel(provider)
	if provider == "auto" then return L["Automatic"] end
	return PRICE_PROVIDER_LABELS[provider] or L["AH scan"]
end

function Crafting.CyclePriceSource(delta)
	local choices = { "auto" }
	for _, provider in ipairs(Crafting.InstalledPriceProviders()) do
		choices[#choices + 1] = provider
	end
	local current = Crafting.GetPriceSourcePreference()
	local idx = 1
	for i = 1, #choices do
		if choices[i] == current then idx = i; break end
	end
	local step = (delta and delta < 0) and -1 or 1
	local nextChoice = choices[((idx - 1 + step) % #choices) + 1]
	Crafting.SetPriceSourcePreference(nextChoice)
	return nextChoice
end

local function ReadAuctionatorPrice(itemID)
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if not (api and type(api.GetAuctionPriceByItemID) == "function") then return end
	local ok, price = pcall(api.GetAuctionPriceByItemID, "ForeverRecipes", itemID)
	if ok and type(price) == "number" and price > 0 then
		local ageOK, age = pcall(api.GetAuctionAgeByItemID, "ForeverRecipes", itemID)
		return price, "Auctionator", ageOK and age or nil
	end
end

local function ReadAuctionMasterPrice(itemID)
	local master = AuctionMaster and AuctionMaster.API
	if not (master and type(master.GetLowestPrice) == "function") then return end
	-- Gear prices are keyed by item level. Resolve the ordinary recipe item
	-- link through the client; never substitute a different variant's price.
	local query = itemID
	local ok, price = pcall(master.GetLowestPrice, query)
	if ok and price == nil then
		local getInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
		local link
		if getInfo then local _; _, link = getInfo(itemID) end
		if link then query = link; ok, price = pcall(master.GetLowestPrice, query) end
	end
	local age
	if ok and type(price) == "number" and price > 0 and price < math.huge then
		if type(master.GetDataAge) == "function" then
			local ageOK, seconds = pcall(master.GetDataAge, query)
			if ageOK and type(seconds) == "number" and seconds >= 0 and seconds < math.huge then age = seconds / 86400 end
		end
		return price, "AuctionMaster", age
	end
end

local function ReadTSMPrice(itemID)
	local getPrice = type(TSM_API) == "table" and TSM_API.GetCustomPriceValue
	if type(getPrice) ~= "function" then return end
	-- Read unit prices only; TSM's crafting UI and private databases are
	-- independent of the native profession window used by this addon.
	for _, key in ipairs({ "dbminbuyout", "dbmarket" }) do
		local ok, price = pcall(getPrice, key, "i:" .. itemID)
		if ok and type(price) == "number" and price > 0 and price < math.huge then
			return price, "TSM"
		end
	end
end

local function AuctionPrice(itemID)
	local cached = auctionPriceCache[itemID]
	if cached then return cached.price, cached.source, cached.age end
	-- Strictly consult only the active provider; never mix AH databases per item.
	local provider = Crafting.ActivePriceProvider()
	local price, source, age
	if provider == "auctionator" then
		price, source, age = ReadAuctionatorPrice(itemID)
	elseif provider == "auctionmaster" then
		price, source, age = ReadAuctionMasterPrice(itemID)
	elseif provider == "tsm" then
		price, source, age = ReadTSMPrice(itemID)
	elseif ns.AuctionScan then
		price, source, age = ns.AuctionScan.GetPrice(itemID)
	end
	if price then
		auctionPriceCache[itemID] = { price = price, source = source, age = age }
		return price, source, age
	end
	auctionPriceCache[itemID] = { unavailable = true }
end

local function VendorPrice(itemID)
	if HasOnlyLimitedVendorOffers(itemID) then return end
	local cached = vendorPriceCache[itemID]
	if cached then return cached.vendorPrice, cached.vendorSource end
	-- Generated base prices are for known unlimited-stock sellers. Reputation/talent discounts
	-- are applied here once, using the best known eligible seller record when available.
	local candidates = ns.VendorSellers and ns.VendorSellers[itemID]
	local best, bestSource
	local observed = PlayerVendorObservations()
	local bartering, _, ranks = Crafting.TalentBonuses()
	local observedKey = observed and VendorObservationKey(ranks)
	local observedNpcs = {}
	local side = UnitFactionGroup("player") == "Horde" and "H" or "A"
	for npcText, items in pairs(observed or {}) do
		local record = CurrentVendorObservation(items[itemID], observedKey)
		if record then
			local npc = tonumber(npcText)
			local npcData = ns.Npcs and ns.Npcs[npc]
			local faction = npcData and npcData[2]
			local eventAvailable = npc and not (ns.FR and ns.FR.WorldEvents and not ns.FR.WorldEvents.IsNpcAvailable(npc))
			if eventAvailable and (not faction or faction == side) then
				observedNpcs[npc] = true
				if not best or record.unit < best then
					best = record.unit
					bestSource = { kind = "vendor", name = npcData and (F.LocalizedNpcName and F.LocalizedNpcName(npc, npcData[1]) or npcData[1]) or (L["Vendor "] .. npcText),
						base = record.price, stack = record.stack, observed = true }
				end
			end
		end
	end
	for _, seller in ipairs(candidates or {}) do
		local npc, bundle, stack = seller.npc or seller[1], seller.price or seller[2], seller.stack or seller[3] or 1
		local npcData = ns.Npcs and ns.Npcs[npc]
		local allowed = not observedNpcs[npc] and Crafting.IsVendorSellerEligible(seller, side)
		if allowed and bundle and bundle > 0 and seller.reported then
			local unit = bundle / math.max(1, stack)
			if not best or unit < best then
				local sellerName = seller.name or (npcData and npcData[1])
				if sellerName and npc and F.LocalizedNpcName then sellerName = F.LocalizedNpcName(npc, sellerName) end
				best, bestSource = unit, { kind = "vendor", name = sellerName or (L["Vendor "] .. tostring(npc)),
					base = bundle, stack = stack, reported = true, repUnknown = true, observedAt = seller.observedAt }
			end
		elseif allowed and bundle and bundle > 0 then
			if bartering == nil then return nil, "talents" end
			local repDiscount, reaction, repName, repFactionID = NpcReputationDiscount(npc, seller.repFactionID or seller[4])
			local adjustedBundle, reputationBundle = DiscountVendorBundle(bundle, repDiscount, bartering)
			local adjusted = math.floor(adjustedBundle / math.max(1, stack) + 0.5)
			if not best or adjusted < best then
				local sellerName = seller.name or (npcData and npcData[1])
				if sellerName and npc and F.LocalizedNpcName then sellerName = F.LocalizedNpcName(npc, sellerName) end
				best, bestSource = adjusted, { kind = "vendor", name = sellerName or (L["Vendor "] .. tostring(npc)),
					base = bundle, stack = stack, repDiscount = repDiscount or 0, repFactionID = repFactionID,
					reputationBundle = reputationBundle, repReaction = reaction, repName = repName,
					repUnknown = repDiscount == nil }
			end
		end
	end
	-- Legacy per-unit prices lack a seller, so only Bartering can be applied.
	if not best and (not candidates or #candidates == 0) and ns.VendorBuy and ns.VendorBuy[itemID] then
		local bartering = select(1, Crafting.TalentBonuses())
		if bartering ~= nil then
			best = math.floor(ns.VendorBuy[itemID] * (1 - bartering) + 0.5)
			bestSource = { kind = "vendor", name = L["Known unlimited-stock vendor"], base = ns.VendorBuy[itemID],
				repDiscount = 0, repUnknown = true }
		end
	end
	vendorPriceCache[itemID] = { vendorPrice = best, vendorSource = bestSource }
	return best, bestSource
end

function Crafting.AuctionPrice(itemID)
	return AuctionPrice(itemID)
end

function Crafting.CaptureMerchant()
	local guid = UnitGUID and UnitGUID("npc")
	if not guid or IsSecretValue(guid) then return 0 end
	local parts = { strsplit("-", guid) }
	-- Unit GUIDs carry the NPC entry after the map/instance fields (same slot used by trainer capture).
	local npc = tonumber(parts[6])
	if not npc then return 0 end
	-- Keep live final prices for this character; never import acquisition sources.
	ForeverRecipesDB = ForeverRecipesDB or {}
	local unitDiscount, _, ranks = Crafting.TalentBonuses()
	if unitDiscount == nil then return 0 end
	ForeverRecipesDB.liveVendorPrices = ForeverRecipesDB.liveVendorPrices or {}
	local character = UnitGUID and UnitGUID("player")
	if not character or IsSecretValue(character) then return 0 end
	local byCharacter = ForeverRecipesDB.liveVendorPrices
	byCharacter[character] = byCharacter[character] or {}
	byCharacter[character][npc] = byCharacter[character][npc] or {}
	local key = VendorObservationKey(ranks)
	local changed = 0
	local reagents = {}
	for _, recipe in pairs(ns.Recipes) do
		for i = 1, #recipe[3], 2 do reagents[recipe[3][i]] = true end
	end
	for index = 1, (GetMerchantNumItems and GetMerchantNumItems() or 0) do
		local info = C_MerchantFrame and C_MerchantFrame.GetItemInfo and C_MerchantFrame.GetItemInfo(index)
		local itemID = GetMerchantItemID and GetMerchantItemID(index)
		if info and itemID and reagents[itemID] and not HasOnlyLimitedVendorOffers(itemID)
			and info.price and info.price > 0 and not info.hasExtendedCost
			and type(info.numAvailable) == "number" and info.numAvailable < 0 then
			local stack = math.max(1, info.stackCount or 1)
			local existing = byCharacter[character][npc][itemID]
			if not (existing and existing.price == info.price and existing.stack == stack and existing.key == key and existing.unlimited == true) then
				byCharacter[character][npc][itemID] = { price = info.price, stack = stack,
					unit = info.price / stack, key = key, capturedAt = time(), unlimited = true }
				changed = changed + 1
			end
		elseif info and itemID and reagents[itemID] and byCharacter[character][npc][itemID] then
			-- A limited, unknown-stock or special-cost offer invalidates an old quote.
			byCharacter[character][npc][itemID] = nil
			changed = changed + 1
		end
	end
	return changed
end

local function PlayerProfessions()
	if playerProfessionsCache then return playerProfessionsCache end
	local known = {}
	if GetProfessions and GetProfessionInfo then
		for _, index in pairs({ GetProfessions() }) do
			local _, _, _, _, _, _, line = GetProfessionInfo(index)
			if line then known[line] = true end
		end
	end
	local isKnown = (C_SpellBook and C_SpellBook.IsSpellKnown) or IsSpellKnown
	if isKnown then
		for line, spellID in pairs(PROFESSION_SPELLS) do
			if not known[line] then
				local ok, learned = pcall(isKnown, spellID)
				if ok and learned then known[line] = true end
			end
		end
	end
	playerProfessionsCache = known
	return known
end

-- Fallback cooldowns (seconds) for recipes whose cooldown is category-based
-- and may return 0 from GetSpellBaseCooldown (Alchemy Transmutes, Mooncloth).
local FALLBACK_COOLDOWN_RECIPES = {
	[11479] = 86400,   -- Transmute: Iron to Gold
	[11480] = 86400,   -- Transmute: Mithril to Truesilver
	[17187] = 172800,  -- Transmute: Arcanite
	[17559] = 86400,   -- Transmute: Air to Fire
	[17560] = 86400,   -- Transmute: Fire to Earth
	[17561] = 86400,   -- Transmute: Earth to Water
	[17562] = 86400,   -- Transmute: Water to Air
	[17563] = 86400,   -- Transmute: Undeath to Water
	[17564] = 86400,   -- Transmute: Water to Undeath
	[17565] = 86400,   -- Transmute: Life to Earth
	[17566] = 86400,   -- Transmute: Earth to Life
	[18560] = 345600,  -- Mooncloth
	[25146] = 600,     -- Transmute: Elemental Fire
	[1317279] = 86400, -- Transmute: Legionite
}

local function RecipeCooldownSeconds(recipeID)
	local cached = recipeCooldownCache[recipeID]
	if cached ~= nil then return cached > 0 and cached or nil end
	local fn = (C_Spell and C_Spell.GetSpellBaseCooldown) or GetSpellBaseCooldown
	local seconds = 0
	if type(fn) == "function" then
		local ok, cooldownMS = pcall(fn, recipeID)
		if ok and type(cooldownMS) == "number" and cooldownMS >= 60000 then
			seconds = math.floor(cooldownMS / 1000 + 0.5)
		end
	end
	if seconds == 0 then
		seconds = FALLBACK_COOLDOWN_RECIPES[recipeID] or 0
	end
	recipeCooldownCache[recipeID] = seconds
	return seconds > 0 and seconds or nil
end

local function CooldownText(seconds)
	if not seconds or seconds <= 0 then return nil end
	if seconds >= 86400 * 3 and seconds % 86400 == 0 then return ns.Format("%dd CD", seconds / 86400) end
	if seconds >= 3600 then return ns.Format("%dh CD", math.floor(seconds / 3600 + 0.5)) end
	return ns.Format("%dm CD", math.floor(seconds / 60 + 0.5))
end

function Crafting.CooldownText(seconds)
	return CooldownText(seconds)
end

local function SubcraftSettings()
	local db = ForeverRecipesDB
	if not (db and db.useSubcraftCost == true) then return false, false, true end
	return true, db.subcraftOwnProfessionsOnly == true, db.subcraftIncludeCooldowns ~= true
end

local CostInternal

local function ResolveReagentCost(itemID, useSubcraft, ownProfOnly, excludeCooldowns, visiting)
	local directUnit, directSource = VendorPrice(itemID)
	local price, kind, age = AuctionPrice(itemID)
	-- Compare unit buyouts against the eligible vendor price after discounts.
	if price and (not directUnit or price < directUnit) then
		directUnit, directSource = price, { kind = kind, age = age }
	end
	if not useSubcraft then return directUnit, directSource, nil, false end
	if visiting and visiting[itemID] then return directUnit, directSource, nil, true end
	local cacheKey = itemID .. ":" .. (ownProfOnly and "1" or "0") .. ":" .. (excludeCooldowns and "1" or "0")
	local cached = reagentCostCache[cacheKey]
	if cached then return cached.unit, cached.source, cached.subcraft, false end

	local candidates = Crafting.OutputRecipes(itemID)
	if #candidates == 0 then
		reagentCostCache[cacheKey] = { unit = directUnit, source = directSource }
		return directUnit, directSource, nil, false
	end

	local knownProfs = ownProfOnly and PlayerProfessions() or nil
	local activeVisiting = visiting or {}
	activeVisiting[itemID] = true
	local bestUnit, bestRecipeID, bestData, bestOutputQty, bestCraftTotal, bestSubBreakdown, bestCooldown
	local hitCycle = false
	for _, recipe in ipairs(candidates) do
		local data, recipeID = recipe.data, recipe.id
		local output = data[4]
		local allowed = output and output[1] == itemID and (output[2] or 1) > 0
		if allowed and knownProfs and not knownProfs[data[1]] then allowed = false end
		local cooldownSeconds = allowed and RecipeCooldownSeconds(recipeID) or nil
		if allowed and excludeCooldowns and cooldownSeconds then allowed = false end
		if allowed then
			local subTotal, _, subMissing, subBreakdown, subHasBoP, subHitCycle = CostInternal(data, activeVisiting)
			if subHitCycle then hitCycle = true end
			-- Skip sub-crafts with missing prices or BoP sub-reagents (BoP mats are excluded
			-- from gold cost and would otherwise appear artificially free vs AH).
			if #subMissing == 0 and not subHasBoP then
				local outputQty = ExpectedOutputQuantity(data, false)
				local perUnit = subTotal / outputQty
				if not bestUnit or perUnit < bestUnit or (perUnit == bestUnit and recipeID < bestRecipeID) then
					bestUnit, bestRecipeID, bestData = perUnit, recipeID, data
					bestOutputQty, bestCraftTotal, bestSubBreakdown = outputQty, subTotal, subBreakdown
					bestCooldown = cooldownSeconds
				end
			end
		end
	end
	activeVisiting[itemID] = nil

	local resultUnit, resultSource, resultSubcraft = directUnit, directSource, nil
	if bestUnit and (not directUnit or bestUnit < directUnit) then
		local recipeName = (ns.RecipeNames and ns.RecipeNames[bestRecipeID]) or (L["Recipe "] .. bestRecipeID)
		resultUnit = bestUnit
		resultSource = { kind = "craft", recipeID = bestRecipeID, name = recipeName }
		resultSubcraft = {
			recipeID = bestRecipeID,
			recipeName = recipeName,
			professionLine = bestData[1],
			outputQty = bestOutputQty,
			craftTotal = bestCraftTotal,
			unit = bestUnit,
			reagents = bestSubBreakdown,
			directUnit = directUnit,
			directSource = directSource,
			cooldownSeconds = bestCooldown,
		}
	end
	if not hitCycle then
		reagentCostCache[cacheKey] = { unit = resultUnit, source = resultSource, subcraft = resultSubcraft }
	end
	return resultUnit, resultSource, resultSubcraft, hitCycle
end

CostInternal = function(data, visiting)
	local bartering = select(1, Crafting.TalentBonuses())
	local useSubcraft, ownProfOnly, excludeCooldowns = SubcraftSettings()
	local lines, total, missing, breakdown = {}, 0, {}, {}
	local hasBoP, anyHitCycle = false, false
	local reagents = data[3]
	for i = 1, #reagents, 2 do
		local itemID, qty = reagents[i], reagents[i + 1]
		local getInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
		local itemName, bindType
		if getInfo then
			local info = { getInfo(itemID) }
			itemName, bindType = info[1], info[14]
		end
		local name = itemName or C_Item.GetItemNameByID(itemID) or (L["Item "] .. itemID)
		-- Exclude only confirmed bind-on-pickup reagents from the gold estimate.
		-- They remain required materials; BoE and unknown binding still need prices.
		if itemName and bindType == 1 then
			hasBoP = true
			lines[#lines + 1] = ns.Format("%s × %d: Bind on pickup; excluded from cost", name, qty)
			breakdown[#breakdown + 1] = { itemID = itemID, name = name, quantity = qty,
				unit = 0, subtotal = 0, excluded = "bop" }
		else
			if getInfo and (not itemName or bindType == nil) then F.RequestItemData(itemID, "metrics") end
			local unit, source, subcraft, hitCycle = ResolveReagentCost(itemID, useSubcraft, ownProfOnly, excludeCooldowns, visiting)
			if hitCycle then anyHitCycle = true end
			if unit then
				local subtotal = math.floor(unit * qty + 0.5)
				total = total + subtotal
				local description
				if source.kind == "craft" and subcraft then
					local tags = {}
					if subcraft.outputQty > 1 then tags[#tags + 1] = "÷" .. subcraft.outputQty end
					local cdText = CooldownText(subcraft.cooldownSeconds)
					if cdText then tags[#tags + 1] = cdText end
					description = L["Craft via "] .. subcraft.recipeName .. (#tags > 0 and (" (" .. table.concat(tags, ", ") .. ")") or "")
				elseif source.kind ~= "vendor" then
					description = ("%s%s"):format(source.kind, source.age and (" (" .. source.age .. L[" days old)"]) or "")
				elseif source.observed then
					description = ns.Format("%s; observed final merchant price (discounts already included)", source.name)
				else
					description = ns.Format("%s; base %s%s", source.name, GoldText(source.base),
						(source.repUnknown and L["; reputation unknown"] or (L["; reputation "] .. math.floor(source.repDiscount * 100) .. "%")) ..
							(L[" + Bartering "] .. math.floor((bartering or 0) * 100) .. "%"))
				end
				if source.reported then
					description = source.name .. L["; Reported vendor price; discount basis unknown"]
					if source.observedAt then description = description .. L["; Observed "] .. source.observedAt end
				end
				lines[#lines + 1] = ns.Format("%s × %d: %s each, %s (%s)", name, qty, GoldText(unit), GoldText(subtotal), description)
				local item = { itemID = itemID, name = name, quantity = qty, unit = unit,
					subtotal = subtotal, source = source, subcraft = subcraft }
				if source.kind == "craft" then
					item.sourceText = L["Crafted"]
				elseif source.kind ~= "vendor" then
					item.sourceText = L["AH price"]
				elseif source.observed then
					item.sourceText = source.name or L["Vendor"]
				else
					item.sourceText = source.name or L["Vendor"]
				end
				if source.kind == "vendor" then
					local stack = math.max(1, source.stack or 1)
					local baseBundle = source.base or unit
					local beforeRepBundle = math.floor(baseBundle + 0.5)
					local afterRepBundle = source.reputationBundle or math.floor(beforeRepBundle * (1 - (source.repDiscount or 0)) + 0.5)
					local afterTalentBundle = math.floor(afterRepBundle * (1 - (bartering or 0)) + 0.5)
					local beforeRep = math.floor(beforeRepBundle / stack + 0.5) * qty
					local afterRep = math.floor(afterRepBundle / stack + 0.5) * qty
					local final = math.floor(afterTalentBundle / stack + 0.5) * qty
					item.discount = { known = not source.observed and not source.repUnknown,
						before = beforeRep, reputation = beforeRep - afterRep,
						bartering = afterRep - final, final = final,
						observed = source.observed, repUnknown = source.repUnknown,
						repName = source.repName, repReaction = source.repReaction,
						repDiscount = source.repDiscount, barteringPercent = bartering }
					if source.reported then item.discount = { reported = true, known = false, final = subtotal } end
				end
				breakdown[#breakdown + 1] = item
			else
				missing[#missing + 1] = name .. " (" .. itemID .. ")"
				breakdown[#breakdown + 1] = { itemID = itemID, name = name, quantity = qty, missing = true }
			end
		end
	end
	return total, lines, missing, breakdown, hasBoP, anyHitCycle
end

function Crafting.Cost(data)
	local total, lines, missing, breakdown = CostInternal(data, nil)
	return total, lines, missing, breakdown
end

local function ResolveDEProfile(itemID, itemLink)
	if ns.DisenchantExcluded and ns.DisenchantExcluded[itemID] then return nil, "excluded" end
	local bundled = ns.DisenchantItems and ns.DisenchantItems[itemID]
	-- Numeric recipe queries keep their bundled baseline. Hovered links and new
	-- item IDs use the client's current metadata, including actual item level.
	if bundled and not itemLink then
		if not bundled[1] then return nil, "unsupported" end
		return bundled[1], "profile"
	end
	local getInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
	local name, _, quality, level, requiredLevel, itemType, itemSubType, maxStack, equipLoc, icon, sellPrice, classID, subclassID
	if getInfo then
		name, _, quality, level, requiredLevel, itemType, itemSubType, maxStack, equipLoc, icon, sellPrice, classID, subclassID = getInfo(itemLink or itemID)
	end
	-- Consumables and ordinary-quality items have no DE recovery. Determine
	-- this before checking item level: non-gear can legitimately have level 0.
	if name and classID and quality and ((classID ~= 2 and classID ~= 4) or quality < 2 or
		equipLoc == "INVTYPE_BODY" or equipLoc == "INVTYPE_TABARD" or equipLoc == "") then
		return nil, "ineligible"
	end
	if not name or not classID or not quality or not level or level <= 0 then
		if bundled and not itemLink then return bundled[1], "profile" end
		F.RequestItemData(itemID, "metrics")
		return nil, "itemdata"
	end
	if quality > 4 then return nil, "unsupported" end
	-- Generic bands do not establish item eligibility. The generated base-item
	-- eligibility record permits an estimate; live links still supply variant levels.
	if not (ns.DisenchantEligible and ns.DisenchantEligible[itemID]) then return nil, "unsupported" end
	local getLevel = C_Item and C_Item.GetDetailedItemLevelInfo or GetDetailedItemLevelInfo
	if itemLink and getLevel then
		local ok, actualLevel = pcall(getLevel, itemLink)
		if ok and type(actualLevel) == "number" and actualLevel > 0 then level = actualLevel end
	end
	return ns.Disenchanting.FindProfile(classID, subclassID, quality, level)
end

local function ItemDEValue(itemID, itemLink)
	local cacheKey = itemLink or itemID
	local cached = itemDECache[cacheKey]
	if cached then return cached.value, cached.state, cached.materials, cached.missing end
	local profileID, profileState = ResolveDEProfile(itemID, itemLink)
	if profileState == "itemdata" then return nil, profileState end
	if not profileID then
		itemDECache[cacheKey] = { state = profileState }
		return nil, profileState
	end
	local profileValue = deProfileCache[profileID]
	if profileValue then
		itemDECache[cacheKey] = profileValue
		return profileValue.value, profileValue.state, profileValue.materials, profileValue.missing
	end
	local materials, profileError = ns.Disenchanting.Materials(profileID)
	if not materials then
		itemDECache[cacheKey] = { state = profileError }
		return nil, profileError
	end
	local expected, missing = 0, {}
	for _, material in ipairs(materials) do
		local price, source, age = AuctionPrice(material.itemID)
		material.price, material.source, material.age = price, source, age
		if price then
			material.expectedValue = material.expectedQuantity * price
			expected = expected + material.expectedValue
		else missing[#missing + 1] = material.itemID end
	end
	local state = #missing > 0 and "auction" or nil
	profileValue = { value = expected, state = state,
		materials = materials, missing = missing }
	deProfileCache[profileID], itemDECache[cacheKey] = profileValue, profileValue
	return expected, state, materials, missing
end

function Crafting.ItemDEValue(itemID, itemLink)
	return ItemDEValue(itemID, itemLink)
end

-- Shared, session-long output index. Consumers must treat entries as read-only.
function Crafting.OutputRecipes(itemID)
	if not outputRecipes then
		outputRecipes = {}
		for recipeID, data in pairs(ns.Recipes or {}) do
			local output = data[4]
			if output and output[1] then
				local recipes = outputRecipes[output[1]] or {}
				recipes[#recipes + 1] = { id = recipeID, data = data }
				outputRecipes[output[1]] = recipes
			end
		end
	end
	return outputRecipes[itemID] or {}
end

function Crafting.ItemCraftCost(itemID)
	local cached = itemCraftCache[itemID]
	if cached then return cached.cost, cached.state, cached.recipeID end
	local cheapest, cheapestRecipe, incomplete = nil, nil, false
	for _, recipe in ipairs(Crafting.OutputRecipes(itemID)) do
		local data, recipeID = recipe.data, recipe.id
		local output = data[4]
		if output then
			local cost, _, missing = CostInternal(data, { [itemID] = true })
			if #missing == 0 then
				local expectedQty = ExpectedOutputQuantity(data, false)
				local perItem = cost / expectedQty
				if not cheapest or perItem < cheapest or (perItem == cheapest and recipeID < cheapestRecipe) then
					cheapest, cheapestRecipe = perItem, recipeID
				end
			else
				incomplete = true
			end
		end
	end
	local state
	if not cheapest then state = incomplete and "incomplete" or "norecipe" end
	itemCraftCache[itemID] = { cost = cheapest, state = state, recipeID = cheapestRecipe }
	return cheapest, state, cheapestRecipe
end

-- Metrics are deliberately computed outside comparators: Auctionator and item data can
-- be slow or unavailable, while tree sorting may call its comparator many times.
local function AddProfitMetric(result, data, linked)
	local product = data[4]
	if not product or not product[1] then result.profitState = "nooutput"; return end
	local itemID = product[1]
	local expectedQty, quantity, masterChefBonus, masterChefRank = ExpectedOutputQuantity(data, linked)
	local getItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
	local itemName, _, _, _, _, _, _, _, _, _, _, _, _, bindType
	if getItemInfo then itemName, _, _, _, _, _, _, _, _, _, _, _, _, bindType = getItemInfo(itemID) end
	if not itemName or bindType == nil then F.RequestItemData(itemID, "metrics") end
	if not itemName then result.profitState = "itemdata"; return end
	if bindType == 1 or bindType == 4 then result.profitState = "soulbound"; return end
	local price, source, age = AuctionPrice(itemID)
	if price then
		local gross = math.floor(price * expectedQty + 0.5)
		result.outputGrossValue = gross
		if Crafting.AuctionCutEnabled() then
			result.outputValue, result.outputAuctionCut = ApplyAuctionCut(gross)
		else
			result.outputValue, result.outputAuctionCut = gross, nil
		end
		result.outputUnitPrice, result.outputQuantity, result.outputAge = price, quantity, age
		result.expectedOutputQuantity = expectedQty
		if masterChefRank > 0 then
			result.masterChefRank, result.masterChefBonus = masterChefRank, masterChefBonus
		end
		result.outputSource = source
		if result.costComplete then
			result.profit, result.profitState = result.outputValue - result.cost, nil
			if result.cost > 0 then result.profitPercent = result.profit / result.cost * 100 end
		else result.profitState = "cost" end
	else result.profitState = "auction" end
end

local function AddDEProfitMetric(result, data)
	local product = data[4]
	if not product or not product[1] then result.deProfitState = "nooutput"; return end
	local itemID, quantity = product[1], product[2] or 1
	local expected, state, materials, missing = ItemDEValue(itemID)
	if expected == nil then result.deProfitState = state; return end
	result.deMaterials = materials
	result.deItemID, result.deOutputQuantity = itemID, quantity
	result.deKnownValue = math.floor(expected * quantity + 0.5)
	if state == "auction" then
		result.deProfitState = result.costComplete and "auction" or "cost"
		result.deMissing = missing
		return
	end
	result.deGrossValue = result.deKnownValue
	if Crafting.AuctionCutEnabled() then
		result.deValue, result.deAuctionCut = ApplyAuctionCut(result.deKnownValue)
	else
		result.deValue, result.deAuctionCut = result.deKnownValue, nil
	end
	if not result.costComplete then result.deProfitState = "cost"; return end
	result.deProfit = result.deValue - result.cost
	result.deProfitState = nil
end

local function AddVendorMetric(result, data, linked)
	local product = data[4]
	if not product or not product[1] then result.vendorState = "nooutput"; return end
	local expectedQty, quantity, masterChefBonus, masterChefRank = ExpectedOutputQuantity(data, linked)
	local getInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
	local name, _, _, _, _, _, _, _, _, _, sellPrice
	if getInfo then name, _, _, _, _, _, _, _, _, _, sellPrice = getInfo(product[1]) end
	if not name or type(sellPrice) ~= "number" then
		result.vendorState = "itemdata"
		F.RequestItemData(product[1], "metrics")
		return
	end
	if sellPrice <= 0 then result.vendorState = "unsellable"; return end
	result.vendorValue = math.floor(sellPrice * expectedQty + 0.5)
	result.outputQuantity = result.outputQuantity or quantity
	result.expectedOutputQuantity = result.expectedOutputQuantity or expectedQty
	if masterChefRank > 0 then
		result.masterChefRank, result.masterChefBonus = masterChefRank, masterChefBonus
	end
	if not result.costComplete then result.vendorState = "cost" end
end

local RECOVERY_MODES = { "vendorCost", "auctionCost", "deCost", "bestCost" }
local function UpdateRecoveryCosts(result)
	if not result.costComplete then return end
	result.vendorCost = result.vendorValue and (result.cost - result.vendorValue)
	result.vendorProfit = result.vendorCost and -result.vendorCost
	result.auctionCost = result.profit and -result.profit
	result.deCost = result.deProfit and -result.deProfit
	result.bestCost, result.bestSource = result.vendorCost, result.vendorCost and "Vendor"
	if result.auctionCost ~= nil and (result.bestCost == nil or result.auctionCost < result.bestCost) then
		result.bestCost, result.bestSource = result.auctionCost, "AH"
	end
	if result.deCost ~= nil and (result.bestCost == nil or result.deCost < result.bestCost) then
		result.bestCost, result.bestSource = result.deCost, "DE"
	end
	result.bestProfit = result.bestCost ~= nil and -result.bestCost or nil
	for _, mode in ipairs(RECOVERY_MODES) do
		local value = result[mode]
		result[mode .. "PerSkill"] = value ~= nil and result.chance and result.chance > 0 and value / result.chance or nil
	end
end

function Crafting.Metrics(recipeID, data, skill, required, cap, linked, includeProfit, includeDEProfit, includeVendor)
	local cacheKey = table.concat({ skill or 0, required or 0, cap or 0, linked and 1 or 0 }, ":")
	local cached = metricsCache[recipeID]
	local result
	local recoveryChanged = false
	if cached and cached.key == cacheKey then
		result = cached.value
	else
		local cost, lines, missing = Crafting.Cost(data)
		local chance, chanceState, bonus, baseChance, recipeChance = Crafting.SkillUp(data, skill, required, cap, linked)
		result = { cost = cost, costComplete = #missing == 0, lines = lines, missing = missing,
			chance = recipeChance or chance, chanceState = chanceState, bonus = bonus, baseChance = baseChance,
			masterChefUnconfirmed = not linked and IsCookingCamping(data) }
		-- Rank known future recipes by their thresholds without turning that
		-- planning estimate into a current chance or expected leveling cost.
		if chanceState == "required" or chanceState == "level" then
			if math.max(skill, required or 0) >= data[2][4] then
				result.sortChance = 0
			else
				local overtime = bonus or select(2, Crafting.TalentBonuses())
				if overtime ~= nil then result.sortChance = select(2, RecipeChance(data, skill, overtime)) end
			end
		end
		-- Keep the underlying probability for expected leveling costs, including cap planning.
		if result.costComplete and cost ~= nil and result.chance and result.chance > 0 then
			result.skillCost = cost / result.chance
		end
		metricsCache[recipeID] = { key = cacheKey, value = result, data = data }
		recoveryChanged = true
	end
	if includeProfit and not result.profitLoaded then
		AddProfitMetric(result, data, linked)
		result.profitLoaded, recoveryChanged = true, true
	end
	if includeDEProfit and not result.deProfitLoaded then
		AddDEProfitMetric(result, data)
		result.deProfitLoaded, recoveryChanged = true, true
	end
	if includeVendor and not result.vendorLoaded then
		AddVendorMetric(result, data, linked)
		result.vendorLoaded, recoveryChanged = true, true
	end
	-- Precompute expected net costs outside sort comparators, without changing
	-- per-craft recovery/profit values used elsewhere in the UI.
	if recoveryChanged then UpdateRecoveryCosts(result) end
	return result
end

-- Compare the same full-craft estimates used by sorting, independently of sort mode.
-- An unresolved route remains visible/unavailable rather than becoming ineligible.
function Crafting.ProfitComparison(recipeID, data, skill, required, cap, linked)
	local result = { visible = false, incomplete = false, routes = {} }
	if not data[4] or not data[4][1] then return result end
	local metric = Crafting.Metrics(recipeID, data, skill, required, cap, linked, true, true, true)
	result.metric = metric
	result.auctionCutEnabled = Crafting.AuctionCutEnabled()
	result.routes = {
		{ label = "AH", value = metric.outputValue, gross = metric.outputGrossValue, cut = metric.outputAuctionCut, profit = metric.profit, state = metric.profitState },
		{ label = "DE", value = metric.deValue, gross = metric.deGrossValue, cut = metric.deAuctionCut, profit = metric.deProfit, state = metric.deProfitState },
		{ label = L["Vendor"], value = metric.vendorValue, profit = metric.vendorProfit, state = metric.vendorState },
	}
	for _, route in ipairs(result.routes) do
		local state = route.state
		route.ineligible = state == "soulbound" or state == "unsellable" or state == "excluded" or state == "ineligible" or state == "nooutput"
		if not route.ineligible then
			result.visible = true
			if route.profit == nil then result.incomplete = true end
		end
	end
	-- Preserve the shared best-value tie order (Vendor, AH, DE).
	if metric.bestCost ~= nil then
		result.profit, result.source = -metric.bestCost, metric.bestSource
	end
	return result
end

function Crafting.GoldText(copper)
	return GoldText(copper)
end

local TOOLTIP_COINS = {
	"|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:0:0|t",
	"|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:0:0|t",
	"|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:0:0|t",
}

function Crafting.GoldIcons(copper)
	copper = math.max(0, math.floor(copper + 0.5))
	local amounts = { math.floor(copper / 10000), math.floor((copper % 10000) / 100), copper % 100 }
	local parts = {}
	for i, amount in ipairs(amounts) do
		if amount > 0 then
			-- Match Auctionator's 12px icons, spaces and padded secondary amount.
			local number = #parts == 0 and tostring(amount) or ("%02d"):format(amount)
			parts[#parts + 1] = number .. " " .. TOOLTIP_COINS[i]
			if #parts == 2 then break end
		end
	end
	if #parts == 0 then return "0 " .. TOOLTIP_COINS[3] end
	return table.concat(parts, " ")
end

function Crafting.ReputationDiscount(factionID)
	return ReputationDiscount(factionID)
end
