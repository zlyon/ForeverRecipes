-- ForeverRecipes | Filters/RecipeSearch.lua
-- Recipe search matching and shared requests for item names.

local ADDON, ns = ...
local F = ns.internal

local specializationNames = {
	[9787] = "Weaponsmith",
	[9788] = "Armorsmith",
	[10656] = "Dragonscale Leatherworking",
	[10658] = "Elemental Leatherworking",
	[10660] = "Tribal Leatherworking",
	[17039] = "Master Swordsmith",
	[17040] = "Master Hammersmith",
	[17041] = "Master Axesmith",
	[20219] = "Gnomish Engineering",
	[20222] = "Goblin Engineering",
}
local specializationParents = { [17039] = 9787, [17040] = 9787, [17041] = 9787 }

local requestedItems = {}
local preloadGeneration = 0
function F.PreloadLineItems(line)
	preloadGeneration = preloadGeneration + 1
	local generation = preloadGeneration
	local queue, queued = {}, {}
	for _, spell in ipairs(F.GetLineList(line)) do
		local data = ns.Recipes[spell]
		local product = data[4]
		if product and product[1] then queued[product[1]] = true end
		local items = ns.RecipeItems and ns.RecipeItems[spell]
		if items then
			for _, item in ipairs(items) do queued[item] = true end
		elseif data[5] then
			queued[data[5]] = true
		end
		local reagents = data[3]
		for i = 1, #reagents, 2 do
			queued[reagents[i]] = true
		end
	end
	for itemID in pairs(queued) do
		if not requestedItems[itemID] and not C_Item.GetItemNameByID(itemID) then
			queue[#queue + 1] = itemID
		end
	end
	table.sort(queue)

	local nextItem = 1
	local function LoadBatch()
		if generation ~= preloadGeneration then return end
		local lastItem = math.min(nextItem + 19, #queue)
		for i = nextItem, lastItem do
			local itemID = queue[i]
			if not requestedItems[itemID] then
				requestedItems[itemID] = true
				F.RequestItemData(itemID, "search")
			end
		end
		nextItem = lastItem + 1
		if nextItem <= #queue then C_Timer.After(0.1, LoadBatch) end
	end
	if #queue > 0 then C_Timer.After(0, LoadBatch) end
end

function F.IsQuotedTitleSearch(text)
	if type(text) ~= "string" then return false end
	local inner = text:match('^"(.+)"$')
	return inner ~= nil and strtrim(inner) ~= ""
end

function F.UnquoteSearchText(text)
	if type(text) ~= "string" then return "" end
	local inner = text:match('^"(.+)"$')
	if inner ~= nil then return strtrim(inner) end
	return text
end

-- The legacy category-provider path matches recipe names only.
function F.MatchesSearch(info, text)
	text = F.UnquoteSearchText(text):lower()
	if text == "" then return true end
	return info.name:lower():find(text, 1, true) ~= nil
end

function F.RecipeSearchText(page)
	local box = page.RecipeList and page.RecipeList.SearchBox
	local text = box and box:GetText()
	return text and strtrim(text) or ""
end

function F.IsRecipeLevelSearch(text)
	-- Match the forms handled by Blizzard's recipe item-level filter.
	return text:match("^~%d+") ~= nil or text:match("^%d+%s*-*%s*%d*$") ~= nil
end

function F.RecipeNameMatcher(text)
	local query = text:lower()
	local localizedQuery = text:find("[\128-\255]")
	local queryLength = #text:gsub("[\128-\191]", "")
	return function(name)
		if type(name) ~= "string" or F.IsSecretValue(name) then return false end
		if name:lower():find(query, 1, true) then return true end
		if not strcmputf8i or not (localizedQuery or name:find("[\128-\255]")) then return false end
		-- Compare at character boundaries so localized upper- and lowercase text matches.
		local starts = {}
		for index in name:gmatch("()[^\128-\191]") do starts[#starts + 1] = index end
		starts[#starts + 1] = #name + 1
		for i = 1, #starts - queryLength do
			if strcmputf8i(name:sub(starts[i], starts[i + queryLength] - 1), text) == 0 then return true end
		end
		return false
	end
end

function F.RecipeSearchMatcher(text, pendingItems)
	local categories, items, specializations, currencies = {}, {}, {}, {}
	local titleOnly = F.IsQuotedTitleSearch(text)
	local searchText = titleOnly and F.UnquoteSearchText(text) or (text == '""' and "" or text)
	local extraFields = not titleOnly and searchText ~= "" and not F.IsRecipeLevelSearch(searchText)
	local Contains = F.RecipeNameMatcher(searchText)
	local function SpecializationMatches(id)
		if specializations[id] == nil then
			local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
			specializations[id] = Contains(name) or Contains(specializationNames[id])
		end
		return specializations[id]
	end
	local function CategoryMatches(id)
		if not id or id <= 0 then return false end
		if categories[id] == nil then
			categories[id] = false -- also terminates a malformed parent cycle
			local ok, ci = pcall(C_TradeSkillUI.GetCategoryInfo, id)
			if ok and ci then categories[id] = Contains(ci.name) or CategoryMatches(ci.parentCategoryID) end
		end
		return categories[id]
	end
	local function ItemMatches(id)
		if not id or id <= 0 then return false end
		if items[id] == nil then
			local name = C_Item.GetItemNameByID(id)
			if not name then
				pendingItems[id] = true
				if not requestedItems[id] and C_Item.RequestLoadItemDataByID then
					requestedItems[id] = true
					F.RequestItemData(id, "search")
				end
			end
			items[id] = Contains(name)
		end
		return items[id]
	end
	local function PaymentMatches(payment)
		if Contains(payment.name) then return true end
		local id = payment.id
		if not id then return false end
		if payment.kind == "item" then return ItemMatches(id) end
		if currencies[id] == nil then
			local name = F.VendorPaymentInfo(payment)
			currencies[id] = Contains(name)
		end
		return currencies[id]
	end
	return function(info, data)
		if searchText == "" or Contains(info.name) then return true end
		if not extraFields then return false end
		local meta = data and data.meta
		local specialization = meta and meta.requiredSpecialization
		if specialization then
			local parent = specializationParents[specialization]
			if SpecializationMatches(specialization) or Contains(meta.requiredSpecializationName)
				or (parent and SpecializationMatches(parent)) then return true end
		end
		if CategoryMatches(F.RecipeDisplayCategory(info, data)) then return true end
		if data then
			local _, payments = F.RecipeVendorPayments(info.recipeID, data)
			if payments then
				for _, payment in ipairs(payments) do
					if PaymentMatches(payment) then return true end
				end
			end
			local reagents = data[3] or {}
			for i = 1, #reagents, 2 do
				if ItemMatches(reagents[i]) then return true end
			end
		elseif C_TradeSkillUI.GetRecipeSchematic then
			local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, info.recipeID, false)
			for _, slot in ipairs(ok and schematic and schematic.reagentSlotSchematics or {}) do
				for _, reagent in ipairs(slot.reagents or {}) do
					if ItemMatches(reagent.itemID) then return true end
				end
			end
		end
		return false
	end
end
