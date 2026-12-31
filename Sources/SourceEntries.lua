-- ForeverRecipes | Sources/SourceEntries.lua
-- Cross-faction source advisor (ns.CrossFactionSources), trainer/vendor/drop/quest/world
-- source entry builders, source grouping, and drop shortlist presentation.

local ADDON, ns = ...
local FR, S, F = ns.FR, ns.state, ns.internal

local L = ns.L

local sourceLabels = {
	trainer = L["Trainers"],
	vendor = L["Sold by"],
	drop = L["Dropped by"],
	quest = L["Quest"],
	recipeItem = L["Recipe item"],
	automatic = L["Automatic"],
	crafted = L["Crafted"],
	crossFaction = L["Cross-faction"],
	sourceLocked = L["Source locked"],
	interactable = L["Interactable"],
	unknown = L["Unknown"],
}

function F.SourceGroupLabel(sourceType)
	return sourceLabels[sourceType]
end

local function CreatureDropChance(record)
	local chance = record[2]
	if type(chance) ~= "number" then return L["Chance unknown"] end
	if chance > 0 and chance < 0.01 then return "<0.01%" end
	return ("%.2f%%"):format(chance)
end

function F.SourceTrainers(spell)
	local direct = ns.Trainers[spell]
	-- A schematic can teach the same recipe without the trainer's specialization.
	local source = ns.SourceMeta and ns.SourceMeta[spell]
	local spec = source and source.trainerSpecialization
	if spec and ForeverRecipesDB and ForeverRecipesDB.onlyMySpecialization then
		local excluded = F.SpecializationExclusions(ns.Recipes[spell][1])
		if excluded and excluded[spec] then direct = nil end
	end
	if direct and #direct > 0 then return direct, ns.AutomaticRecipes and ns.AutomaticRecipes[spell] end
	return nil, ns.AutomaticRecipes and ns.AutomaticRecipes[spell]
end

function F.VendorQuestCountText(sourceMeta, npcID)
	local count = sourceMeta and sourceMeta.vendorQuestCounts and sourceMeta.vendorQuestCounts[npcID]
	if count then
		return (count == 1 and L["Available after completing %d quest"] or L["Available after completing %d quests"]):format(count)
	end
end

-- Fail-safe replacement vendors that only sell a recipe to a specific class
-- after completing its quest reward, if the player lost the recipe before learning it.
local FAILSAFE_VENDORS = {
	[9513] = { [6779] = { class = "ROGUE", quests = { 2359, 2478 } } },
}
local FAILSAFE_QUESTS = {
	[2359] = true,
	[2478] = true,
}

local function IsQuestCompleted(questID)
	if C_QuestLog and type(C_QuestLog.IsQuestFlaggedCompleted) == "function" then
		return C_QuestLog.IsQuestFlaggedCompleted(questID) == true
	end
	if type(IsQuestFlaggedCompleted) == "function" then
		return IsQuestFlaggedCompleted(questID) == true
	end
end

function F.IsFailSafeQuest(questID)
	return questID ~= nil and FAILSAFE_QUESTS[questID] == true
end

function F.IsVendorVisible(spell, npcID, isLinked)
	-- Temporarily hide Maximillian's Goblin Mining Helmet offer pending live confirmation.
	if spell == 12717 and npcID == 222261 then return false end
	if F.IsNpcInClosedInstance and F.IsNpcInClosedInstance(npcID) then return false end
	local rule = FAILSAFE_VENDORS[spell] and FAILSAFE_VENDORS[spell][npcID]
	if not rule then return true end
	if isLinked == nil then isLinked = F.IsLinked and F.IsLinked() or false end
	if isLinked then return false end
	if rule.class then
		local classFile = UnitClass and select(2, UnitClass("player"))
		if classFile ~= rule.class then return false end
	end
	if F.SpellKnown and F.SpellKnown(spell) then return false end
	for _, questID in ipairs(rule.quests) do
		if IsQuestCompleted(questID) then return true end
	end
	return false
end

F.RequiredSkill = function(spell)
	local data = ns.Recipes[spell]
	if not data then return end
	if data.meta and (data.meta.levelRequired or not data.meta.requirementKnown) then return end
	local source = ns.SourceMeta and ns.SourceMeta[spell]
	if source and source.interaction then return source.interaction.requiredSkill end
	if data[2][1] > 0 then return data[2][1] end
end

ns.CrossFactionSources = function(data)
	local teach = data and data[5]
	local tradeable = teach and ns.RecipeItemBinding and ns.RecipeItemBinding[teach] == "none" and not (data.meta and data.meta.variantFaction) or false
	local sources = {}
	if not tradeable then return sources, false end
	local mine = UnitFactionGroup("player") == "Horde" and "H" or "A"
	local opposite = mine == "H" and "Alliance" or "Horde"
	for _, nid in ipairs(ns.Sellers[teach] or {}) do
		local npc = ns.Npcs and ns.Npcs[nid]
		if npc and npc[2] and npc[2] ~= mine then
			local name = F.LocalizedNpcName and F.LocalizedNpcName(nid, npc[1]) or npc[1]
			sources[#sources + 1] = ns.Format("%s vendor: %s", L[opposite], name)
		end
	end
	for _, id in ipairs(ns.QuestRewards[teach] or {}) do
		local q = F.QuestDetails(id, true)
		if q.side and q.side:lower() == opposite:lower() then
			sources[#sources + 1] = ns.Format("%s-only quest: %s", L[opposite], F.QuestName(id, q.name))
		end
	end
	return sources, true
end

local function RequirementColor(linked, met)
	return (linked or met == nil) and "aaaaaa" or (met and "40ff40" or "ff4040")
end

local function QuestRequirement(id, linked, fallback)
	local met
	if not linked then met = IsQuestCompleted(id) end
	return ns.Format("Requires quest: %s", F.Colored(F.QuestName(id, fallback), RequirementColor(linked, met)))
end

local hyjalSpecialtyIndex
local function GetHyjalSpecialtyIndex()
	if hyjalSpecialtyIndex then return hyjalSpecialtyIndex end
	hyjalSpecialtyIndex = {}
	if not (ns.VendorReputation and ns.Recipes) then return hyjalSpecialtyIndex end
	local itemToLine = {}
	for spell, data in pairs(ns.Recipes) do
		local teach = data[5]
		if teach then itemToLine[teach] = { line = data[1], spell = spell } end
		local items = ns.RecipeItems and ns.RecipeItems[spell]
		if items then
			for _, itemID in ipairs(items) do
				itemToLine[itemID] = { line = data[1], spell = spell }
			end
		end
	end
	for itemID, offers in pairs(ns.VendorReputation) do
		local rule = offers and offers[264797]
		if rule and rule.specialty and not rule.friendlyAdvice then
			local info = itemToLine[itemID]
			if info then
				local byLine = hyjalSpecialtyIndex[info.line]
				if not byLine then
					byLine = { Gloves = {}, Shoulders = {}, Boots = {}, itemLine = {} }
					hyjalSpecialtyIndex[info.line] = byLine
				end
				local list = byLine[rule.specialty]
				if list then list[#list + 1] = info.spell end
				byLine.itemLine[itemID] = info.line
			end
		end
	end
	return hyjalSpecialtyIndex
end

local function HyjalSpecialtyProgress(item, specialty, linked)
	if linked or not F.SpellKnown then return nil, false, 3 end
	local index = GetHyjalSpecialtyIndex()
	local byLine
	for _, entry in pairs(index) do
		if entry.itemLine[item] then byLine = entry; break end
	end
	if not byLine then return 6, false, 3 end
	local unlocked, thisUnlocked = 0, false
	for _, slot in ipairs({ "Gloves", "Shoulders", "Boots" }) do
		local known = false
		for _, spellID in ipairs(byLine[slot] or {}) do
			if F.SpellKnown(spellID) == true then known = true; break end
		end
		if known then
			unlocked = unlocked + 1
			if slot == specialty then thisUnlocked = true end
		end
	end
	local remaining = math.max(1, 3 - unlocked)
	local standing = math.min(8, 6 + unlocked)
	return standing, thisUnlocked, remaining
end

-- A purchase condition belongs only to this offer, including when the item can be traded.
function F.VendorReputationText(item, npc, linked)
	local offers = ns.VendorReputation and ns.VendorReputation[item]
	local rule = offers and offers[npc]
	if not rule then return end
	if npc == 264797 and rule.specialty and not rule.friendlyAdvice then
		local standing, thisUnlocked, remaining = HyjalSpecialtyProgress(item, rule.specialty, linked)
		if linked then
			local rep = F.SourceReputationRequirement({ rule[1], 6 }, true)
			return L["Requires "] .. F.Colored(rep.factionName .. ": " .. rep.requiredLabel .. "+", "aaaaaa")
				.. "\n" .. ns.Format("%s specialization (1 per standing tier)", L[rule.specialty])
		end
		if thisUnlocked then
			local rep = F.SourceReputationRequirement({ rule[1], nil }, false)
			return F.Colored(rep.factionName, "40ff40") .. "\n" .. F.Colored(ns.Format("%s specialization", L[rule.specialty]), "40ff40")
		end
		local rep = F.SourceReputationRequirement({ rule[1], standing }, false)
		local color = rep.met and "40ff40" or "ff4040"
		local choice = remaining > 1 and ns.Format("choose 1 of %d", remaining) or L["final specialization"]
		return L["Requires "] .. F.Colored(rep.factionName .. ": " .. rep.requiredLabel, color)
			.. "\n" .. ns.Format("%s specialization (%s)", L[rule.specialty], choice)
	end
	local rep = F.SourceReputationRequirement(rule, linked)
	local text = rep.factionName
	if rep.requiredLabel then
		local color = linked and "aaaaaa" or (rep.met and "40ff40" or "ff4040")
		local centaur = rep.factionID == F.MAGRAM or rep.factionID == F.GELKIS
		if centaur and not linked and not rep.met and F.ChosenCentaurClan() == rep.factionID then
			-- Friendly identifies the clan, but the purchase may still require a higher rank.
			text = L["Requires "] .. F.Colored(text, "40ff40") .. ": " .. F.Colored(rep.requiredLabel, color)
		else
			text = L["Requires "] .. F.Colored(text .. ": " .. rep.requiredLabel, color)
		end
	end
	if rule.friendlyAdvice then
		text = text .. "\n" .. QuestRequirement(96344, linked, "Friendly Advice")
	end
	if rule.specialty then
		text = text .. "\n" .. ns.Format("Further progress and %s specialization", L[rule.specialty])
	end
	return text
end

function F.HyjalTieredQuestText(qid, linked)
	local rule, tierOffset, remaining = F.HyjalTieredQuestRule and F.HyjalTieredQuestRule(qid, linked)
	if not rule then return end
	local rep = F.SourceReputationRequirement(rule, linked)
	local color = linked and "aaaaaa" or (rep.met and "40ff40" or "ff4040")
	local text = L["Requires "] .. F.Colored(rep.factionName .. ": " .. rep.requiredLabel, color)
	local suffix
	if linked then
		suffix = " (" .. L["1 per standing tier"] .. ")"
	elseif remaining and remaining > 1 then
		suffix = " (" .. ns.Format("choose 1 of %d", remaining) .. ")"
	elseif remaining == 1 then
		suffix = " (" .. L["final choice"] .. ")"
	else
		suffix = ""
	end
	if tierOffset and tierOffset > 0 then
		text = text .. "\n" .. ns.Format("Requires quest: %s", F.Colored(F.QuestName(qid), color)) .. suffix
	else
		text = text .. "\n" .. QuestRequirement(qid, linked) .. suffix
	end
	return text
end

-- Returns requiresRep (true if every recorded acquisition route requires faction reputation),
-- and met (true if the player meets at least one required standing; nil in linked views).
function F.RecipeReputationStatus(spell, data, linked)
	if not data then return false, true end
	local sourceMeta = ns.SourceMeta and ns.SourceMeta[spell]
	if F.SourceTrainers(spell) or (ns.AutomaticRecipes and ns.AutomaticRecipes[spell]) then
		return false, true
	end
	if sourceMeta then
		if sourceMeta.spellDrops and #sourceMeta.spellDrops > 0 then return false, true end
		if sourceMeta.interaction and not sourceMeta.lockedInstance then return false, true end
		if sourceMeta.teachingItemCraft then return false, true end
	end
	local foundRep, anyMet = false, false
	local function CheckRule(rule)
		if not rule then return end
		foundRep = true
		if not linked and not anyMet and F.SourceReputationRequirement then
			local rep = F.SourceReputationRequirement(rule, false)
			if rep and rep.met == true then anyMet = true end
		end
	end
	local autoQuests = ns.AutomaticQuests and ns.AutomaticQuests[spell]
	if autoQuests then
		for i = 1, #autoQuests do
			local qid = autoQuests[i]
			if qid ~= 8869 and (not F.QuestRaceMatches or F.QuestRaceMatches(qid)) then
				local qRep = ns.QuestReputation and ns.QuestReputation[qid]
				if not qRep then return false, true end
				local rule = F.HyjalTieredQuestRule and F.HyjalTieredQuestRule(qid, linked) or qRep
				CheckRule(rule)
			end
		end
	end
	local mine
	if not linked and UnitFactionGroup then
		local side = UnitFactionGroup("player")
		if side == "Horde" then mine = "H" elseif side == "Alliance" then mine = "A" end
	end
	local teach = data[5]
	local items = ns.RecipeItems and ns.RecipeItems[spell]
	local itemCount = items and #items or (teach and 1 or 0)
	for i = 1, itemCount do
		local item = items and items[i] or teach
		local itemRep = item and ns.RecipeReputation and ns.RecipeReputation[item]
		if itemRep then
			CheckRule(itemRep)
		elseif item then
			if (ns.Drops and ns.Drops[item] and #ns.Drops[item] > 0)
				or (ns.OtherDrops and ns.OtherDrops[item] and #ns.OtherDrops[item] > 0) then
				return false, true
			end
			local sellers = ns.Sellers and ns.Sellers[item]
			if sellers then
				local offers = ns.VendorReputation and ns.VendorReputation[item]
				for j = 1, #sellers do
					local npc = sellers[j]
					local npcInfo = ns.Npcs and ns.Npcs[npc]
					local wrongSide = mine and npcInfo and npcInfo[2] and npcInfo[2] ~= mine
					if not wrongSide and F.IsVendorVisible(spell, npc, linked) then
						local rule = offers and offers[npc]
						if not rule then return false, true end
						if npc == 264797 and rule.specialty and not rule.friendlyAdvice then
							foundRep = true
							if not linked and not anyMet then
								local standing, thisUnlocked = HyjalSpecialtyProgress(item, rule.specialty, false)
								if thisUnlocked then
									anyMet = true
								elseif F.SourceReputationRequirement then
									local rep = F.SourceReputationRequirement({ rule[1], standing }, false)
									if rep and rep.met == true then anyMet = true end
								end
							end
						else
							CheckRule(rule)
						end
					end
				end
			end
			local quests = ns.QuestRewards and ns.QuestRewards[item]
			if quests then
				for j = 1, #quests do
					local qid = quests[j]
					if qid ~= 8869 and (not F.QuestRaceMatches or F.QuestRaceMatches(qid)) then
						local qRep = ns.QuestReputation and ns.QuestReputation[qid]
						if not qRep then return false, true end
						local rule = F.HyjalTieredQuestRule and F.HyjalTieredQuestRule(qid, linked) or qRep
						CheckRule(rule)
					end
				end
			end
		end
	end
	if sourceMeta and sourceMeta.trainerReputation then
		CheckRule(sourceMeta.trainerReputation)
	end
	if not foundRep then return false, true end
	if linked then return true, nil end
	return true, anyMet
end

-- Source rows. Header/plain rows only have `text`. NPC rows have name (left), where (right-aligned
-- zone + coordinates) and extra (far right: cost or drop chance). kind "go" rows mark loc on the map
-- when clicked; kind "item" rows show the item tooltip.
function F.SourceEntries(spell, data, proximity, expanded)
	local entries = {}
	local sourceMeta = ns.SourceMeta and ns.SourceMeta[spell]
	local linked = F.IsLinkedView and F.IsLinkedView() or false
	local teach = data[5]
	local items = teach and (ns.RecipeItems and ns.RecipeItems[spell] or {teach})
	local alternatives = items and #items > 1
	local stock = sourceMeta and sourceMeta.limitedStockVendors
	local function reputationText(item)
		local rep = F.RecipeReputationRequirement and F.RecipeReputationRequirement(spell, data, linked, item)
		if not rep then return end
		local color = linked and "aaaaaa" or (rep.met and "40ff40" or "ff4040")
		return L["Requires "] .. F.Colored(rep.factionName .. ": " .. rep.requiredLabel, color)
	end
	local function add(row)
		if row.group then row.spellID = spell end
		entries[#entries + 1] = row
	end
	local function skillDetail(rank)
		local req = F.QuestState(nil, {requiredSkill = {data[1], rank}}, true).requirements[1]
		if req then return L["Requires "] .. F.Colored(req.text, RequirementColor(linked, req.met)) end
	end
	local function interactionDetail(interaction, spec)
		local detail = L[interaction.instruction]
		if spec then detail = spec .. "\n" .. detail end
		local rank = interaction.requiredSkill
		if rank then
			local req = skillDetail(rank)
			if req then detail = req .. "\n" .. detail end
		elseif interaction.npcs then
			detail = L["Learning requirement unknown"] .. "\n" .. detail
		end
		return detail
	end
	local function npcRows(sourceType, records, extra, preview)
		local rows = {}
		local quests = sourceMeta and ((sourceType == "trainer" and sourceMeta.trainerQuests)
			or (sourceType == "vendor" and sourceMeta.vendorQuests))
		local spec
		local trainerSpec = sourceType == "trainer" and sourceMeta and sourceMeta.trainerSpecialization
		local trainerStatus = sourceType == "trainer" and sourceMeta and sourceMeta.trainers
		local trainerRanks = trainerSpec and {}
		local specID = trainerSpec or (data.meta and data.meta.requiredSpecialization)
		if (sourceType == "trainer" or sourceType == "interactable") and specID then
			local met
			if not linked and F.SpellKnown then met = F.SpellKnown(specID) end
			spec = FR.SpecializationRequirement(data, RequirementColor(linked, met), trainerSpec)
		end
		for _, record in ipairs(records) do
			local name, loc = F.NpcInfo(record[1])
			if name then
				-- Keep the zone for planning, but never offer a destination for a closed route.
				if preview and loc then loc = {zone = loc.zone} end
				local npc = ns.Npcs and ns.Npcs[record[1]]
				local faction = (sourceType == "vendor" or sourceType == "trainer" or sourceType == "interactable") and npc and npc[2]
				local item = record.teachItem
				local limitedStockVendors = item and stock and stock[item]
				local detail = item and F.VendorReputationText(item, record[1], linked)
				if preview and sourceType == "trainer" and sourceMeta.trainerReputation then
					local rep = F.SourceReputationRequirement(sourceMeta.trainerReputation, linked)
					local color = rep.met == nil and "aaaaaa" or (rep.met and "40ff40" or "ff4040")
					detail = L["Requires "] .. F.Colored(rep.factionName .. ": " .. rep.requiredLabel, color)
				end
				if not detail and item and alternatives then detail = reputationText(item) end
				if sourceType == "interactable" then
					detail = interactionDetail(sourceMeta.interaction, spec)
				elseif spec then
					detail = detail and (detail .. "\n" .. spec) or spec
				end
				-- The schematic and the specialist trainer can have different skill requirements.
				if trainerRanks and record[3] then
					local rank = record[3]
					trainerRanks[rank] = trainerRanks[rank] or skillDetail(rank)
					local req = trainerRanks[rank]
					if req then detail = detail and (req .. "\n" .. detail) or req end
				end
				if trainerStatus and trainerStatus[record[1]] == "Unconfirmed" then
					local warning = F.Colored(L["  Availability unconfirmed"]:gsub("^%s+", ""), "ffd100")
					detail = detail and (detail .. "\n" .. warning) or warning
				end
				if quests and quests[record[1]] then
					local quest = QuestRequirement(quests[record[1]], linked)
					detail = detail and (detail .. "\n" .. quest) or quest
				end
				rows[#rows + 1] = {name = name, where = F.Colored(F.LocationText(loc), "66ccff"),
					teachItem = item, detail = detail,
					extra = extra and extra(record), kind = loc and loc.mapID and "go" or nil,
					loc = loc, title = name, zone = loc and loc.zone or "", npcID = record[1], faction = faction,
					limitedStock = sourceType == "vendor" and limitedStockVendors and limitedStockVendors[record[1]] or nil,
					vendorRequirement = sourceType == "vendor" and F.VendorQuestCountText(sourceMeta, record[1]) or nil,
					dropChance = sourceType == "drop" and record[2] or nil}
			end
		end
		if #rows == 0 then return end
		table.sort(rows, function(a,b)
			if sourceType == "drop" then
				local ac, bc = type(a.dropChance) == "number" and a.dropChance or -1, type(b.dropChance) == "number" and b.dropChance or -1
				if ac ~= bc then return ac > bc end
				if a.name ~= b.name then return a.name < b.name end
				return a.npcID < b.npcID
			end
			if a.zone ~= b.zone then return a.zone < b.zone end
			return a.name < b.name
		end)
		if proximity and proximity.positionKnown and (sourceType == "trainer" or sourceType == "vendor") then rows = F.Proximity:Order(rows, proximity) end
		local headerReq
		if sourceType == "vendor" and not alternatives then
			headerReq = reputationText(teach)
		end
		add({text = F.Colored(F.SourceGroupLabel(sourceType), "ffd100"), header = true, group = sourceType,
			requirement = headerReq, locked = preview, subtitle = preview and L["Source locked"] or nil,
			section = sourceType == "drop" and "creatures" or nil})
		local showAll = expanded or sourceType == "drop" or (sourceType == "trainer" and data.meta and data.meta.variantFaction)
		local limit = showAll and #rows or math.min(#rows, F.MAX_NPC_ROWS)
		for i = 1, limit do add(rows[i]) end
		if #rows > limit then add({text = ns.Format("+%d more", #rows - limit), indent = true, hiddenCount = #rows - limit}) end
	end
	local itemCraft = sourceMeta and sourceMeta.teachingItemCraft
	local craftedOutput = itemCraft and ns.Recipes[itemCraft] and ns.Recipes[itemCraft][4]
	local acquisitions = false
	local closedSellers
	if teach then
		for _, item in ipairs(items) do
			local fallback = ns.ItemNames and ns.ItemNames[item]
			local craft = craftedOutput and craftedOutput[1] == item and itemCraft or nil
			add({text = F.Colored(L["Recipe: "], "ffd100") .. F.QualityColored(item, fallback),
				kind = "item", id = item, header = true, group = "recipeItem", teachingItemCraft = craft})
			if craft then
				acquisitions = true
				add({text = L["Crafted"], header = true, group = "crafted", teachingItemCraft = craft})
			end
		end
	end
	local trainers, automatic = F.SourceTrainers(spell)
	if trainers then
		local before = #entries
		local metadata = ns.SourceMeta and ns.SourceMeta[spell]
		npcRows("trainer", trainers, function(record)
			local fee = not automatic and type(record[2]) == "number" and ns.Crafting.TrainerFee(record[2], record[1], linked)
			local text = automatic and L["With profession"] or (fee and F.Money(fee) or L["Cost unknown"])
			if metadata and metadata.trainers and metadata.trainers[record[1]] == "Inferred" then text = text .. L[" (inferred)"] end
			return text
		end)
		if #entries > before then acquisitions = true end
	elseif automatic then
		add({text = L["Learned with profession"], header = true, group = "automatic"})
		local autoNote = sourceMeta and sourceMeta.automaticNote
		add({text = autoNote and L[autoNote] or L["Learned automatically with the profession skill."]})
		acquisitions = true
	end
	local function vendorCost(record)
		local costs = ns.RecipeVendorCosts and ns.RecipeVendorCosts[record.teachItem]
		local cost = costs and costs[record[1]]
		return F.FormatCurrencyCost(cost, "details", record[1], linked)
	end
	if teach then
		local sellers = {}
		for _, item in ipairs(items) do
			for _, npc in ipairs(ns.Sellers[item] or {}) do
				if F.IsVendorVisible(spell, npc, linked) then
					sellers[#sellers + 1] = {npc, teachItem = item}
				elseif F.IsNpcInClosedInstance and F.IsNpcInClosedInstance(npc) then
					closedSellers = closedSellers or {}
					closedSellers[#closedSellers + 1] = {npc, teachItem = item}
				end
			end
		end
		local before = #entries
		npcRows("vendor", sellers, vendorCost)
		if #entries > before then acquisitions = true end
		before = #entries
		-- Generation selects the shortlist with sample weights; rows display by recorded chance.
		npcRows("drop", ns.Drops[teach] or {}, CreatureDropChance)
		-- Living Shoulders has no identified creature yet. Retire the note with the first recorded drop.
		if teach == 15734 and ns.Drops[teach] and #ns.Drops[teach] == 0 then
			add({group = "drop", label = L["Drop"], text = L["Drop"], header = true,
				reportNote = L["If this pattern drops for you, please report the creature's name in the CurseForge comments."]})
		end
		if #entries > before then acquisitions = true end
		local others = ns.OtherDrops and ns.OtherDrops[teach]
		if others and #others > 0 then
			add({text = F.Colored(L["Other drops"], "ffd100"), header = true, group = "drop", section = "world"})
			local ordered = {}
			for _, row in ipairs(others) do
				local name = row.name
				local fishZone = type(name) == "string" and name:match("^Fishing: (.+)$")
				if fishZone then
					local localizedZone = F.LocalizedZoneName and F.LocalizedZoneName(fishZone) or fishZone
					name = ns.Format("%s: %s", L["Fishing"], localizedZone)
				end
				ordered[#ordered + 1] = {name = name, dropChance = row.chance,
					extra = type(row.chance) == "number" and ("%s%%"):format(row.chance) or L["Chance unknown"]}
			end
			table.sort(ordered, function(a,b)
				local ac, bc = type(a.dropChance) == "number" and a.dropChance or -1, type(b.dropChance) == "number" and b.dropChance or -1
				if ac ~= bc then return ac > bc end
				return a.name < b.name
			end)
			for _, row in ipairs(ordered) do add(row) end
			acquisitions = true
		end
	end
	local spellDrops = sourceMeta and sourceMeta.spellDrops
	if spellDrops and #spellDrops > 0 then
		local before = #entries
		npcRows("drop", spellDrops, CreatureDropChance)
		if #entries > before then
			if sourceMeta.spellDropSubtitle then
				entries[before + 1].subtitle = L[sourceMeta.spellDropSubtitle]
			end
			acquisitions = true
		end
	end
	local camping = F.CampingRecipeQuestRows and F.CampingRecipeQuestRows(spell, data)
	if camping and #camping > 0 then
		add({text = F.Colored(L["Quest reward"], "ffd100"), header = true, group = "quest"})
		for _, row in ipairs(camping) do add(row) end
		acquisitions = true
	end
	local quests = not camping and ((teach and ns.QuestRewards[teach]) or (ns.AutomaticQuests and ns.AutomaticQuests[spell]))
	if quests then
		local matching = {}
		for _, id in ipairs(quests) do
			-- Questie marks 8869 as an incorrect duplicate of Sweet Serenity (5305).
			if id ~= 8869 and F.QuestRaceMatches(id) then matching[#matching + 1] = id end
		end
		quests = matching
	end
	if quests and #quests > 0 then
		local only = #quests == 1 and ns.QuestMeta and ns.QuestMeta[quests[1]]
		local label = only and only.unconfirmedReward and L["Possible quest"]
		add({text = F.Colored(label or L["Quest reward"], "ffd100"), header = true, group = "quest", label = label})
		for _, id in ipairs(quests) do
			local q = F.QuestDetails(id)
			local name = F.QuestName(id, q and q.name)
			local summary = {name = name, questSummary = q, questId = id}
			add(summary)
			if q.coinsOfAncestry then
				add({text = ns.Format("Turn in %d Coins of Ancestry.", q.coinsOfAncestry)})
			end
			if q.unconfirmedReward then
				add({text = F.Colored(L["Schematic reward unconfirmed."], "ffd100")})
			end
			for _, start in ipairs(q.start and {q.start} or q.starts or {}) do
				local row = F.QuestStarterEntry(start)
				if row then add(row) end
			end
			-- List each quest once, oldest prerequisites first. Preserve branch semantics;
			-- a graph with alternatives must never be presented as a mandatory linear chain.
			local seen, count, steps, branched = { [id] = true }, 0, {}, false
			local function previous(current, depth)
				if depth > 10 or count >= 10 then return end
				local parent = F.QuestDetails(current)
				if parent.previous and #parent.previous > 1 then branched = true end
				for _, pre in ipairs(parent and parent.previous or {}) do
					if count >= 10 then break end
					if pre.questId and not seen[pre.questId] then
						seen[pre.questId] = true; count = count + 1
						previous(pre.questId, depth + 1)
						local detail = F.QuestDetails(pre.questId)
						steps[#steps + 1] = {questId = pre.questId, questStep = detail, introduction = pre.relation == "Introduction",
							name = F.QuestName(pre.questId, detail.name or pre.name)}
					end
				end
			end
			if q and q.previous and #q.previous > 0 then
				previous(id, 1)
			end
			steps[#steps + 1] = {questId = id, questStep = q, name = name}
			summary.steps, summary.branched = steps, branched
			add({text = branched and L["Prerequisite quests"] or (#steps > 1 and L["Quest chain"] or L["Quest status"]), header = true})
			local recorded = ns.QuestMeta and ns.QuestMeta[id]
			for index, step in ipairs(steps) do
				step.stepNumber = not branched and index or nil
				step.showCompletion = not branched and recorded and recorded.previous and #steps > 1
				add(step)
			end
			if count >= 10 then add({text = L["Additional prerequisite links may exist."]}) end
		end
		acquisitions = true
	end
	-- A faction-restricted source is different from a faction-restricted recipe.
	-- Only explicitly unbound teaching items qualify; never suggest trading BoP or unknown bindings.
	local crossSources, tradeable = ns.CrossFactionSources(data)
	entries.tradeableRecipe = tradeable
	if #crossSources > 0 then
		add({text = L["Cross-faction"], header = true, group = "crossFaction"})
		for _, text in ipairs(crossSources) do add({text = text}) end
		add({text = L["The recipe item is tradeable."]})
		add({text = L["Check the neutral Auction House for player listings."]})
		acquisitions = true
	end
	local interaction = sourceMeta and sourceMeta.interaction
	if interaction and not sourceMeta.lockedInstance then
		if interaction.npcs then
			local before = #entries
			npcRows("interactable", interaction.npcs)
			if #entries > before then acquisitions = true end
		else
			acquisitions = true
		end
	end
	local showLocked
	if not acquisitions then
		if (sourceMeta and (sourceMeta.lockedDropSource or sourceMeta.lockedInstance)) or closedSellers then
			showLocked = true
			if sourceMeta and sourceMeta.lockedTrainer then
				npcRows("trainer", {{sourceMeta.lockedTrainer}}, nil, true)
			end
			if sourceMeta and sourceMeta.lockedDrops then
				npcRows("drop", sourceMeta.lockedDrops, CreatureDropChance, true)
			end
			if closedSellers then npcRows("vendor", closedSellers, vendorCost, true) end
		else
			add({text = L["Source not recorded"], group = "unknown"})
			add({text = L["No source is recorded for your faction."]})
		end
	end
	if interaction and not interaction.npcs and (not sourceMeta.lockedInstance or not acquisitions) then
		local locked = sourceMeta.lockedInstance ~= nil
		local zone = sourceMeta.lockedInstance or interaction.zone
		local entrance = not locked and ns.FindInstanceEntrance and ns.FindInstanceEntrance(zone)
		local loc
		if entrance and entrance.isAvailable then
			loc = {zone = zone, mapID = entrance.mapID, x = entrance.x, y = entrance.y, keepZoneName = true}
		end
		add({text = L["Interactable"], group = "interactable", locked = locked})
		local npc = interaction.npcID and ns.Npcs[interaction.npcID]
		local fallbackName = npc and npc[1] or (interaction.npcID == 14401 and "Krixix")
		local name = (interaction.npcID and F.LocalizedNpcName and F.LocalizedNpcName(interaction.npcID, fallbackName))
			or fallbackName
			or (interaction.objectID == 179552 and L["Schematic on the floor"])
			or (spell == 24266 and L["Wall tablet"]) or L["Interactable"]
		local displayZone = F.LocalizedZoneName and F.LocalizedZoneName(zone) or zone
		add({name = name, title = ns.Format("%s entrance", displayZone), loc = loc or {zone = zone},
			kind = loc and "go", detail = interactionDetail(interaction)})
	end
	if showLocked then
		add({text = L["Source locked"], group = "sourceLocked"})
		add({text = L["The recorded raid or world boss sources are currently unavailable."]})
	end
	return entries, F.RecipeFaction(spell, data)
end

function F.SourceLines(spell, data)
	local lines = {}
	for i, e in ipairs(F.SourceEntries(spell, data)) do
		lines[i] = e.text or ("   %s - %s %s"):format(e.name, e.where or "", e.extra or "")
	end
	return table.concat(lines, "\n")
end

-- WaypointUI first, then TomTom, then Blizzard's own map pin. x/y are percent.
function F.GroupEntries(entries)
	local groups, cur, drops = {}, nil, nil
	for _, e in ipairs(entries) do
		if e.group then
			if e.group == "drop" and drops then
				cur = drops
			else
				cur = { sourceType = e.group, label = e.label or F.SourceGroupLabel(e.group), spellID = e.spellID,
					item = e.kind == "item" and e.id or nil, teachingItemCraft = e.teachingItemCraft,
					requirement = e.requirement, locked = e.locked, reportNote = e.reportNote, lines = {}, count = 0 }
				groups[#groups + 1] = cur
			end
			if e.group == "drop" and e.section then
				drops = cur
				if e.subtitle and not cur.subtitle then cur.subtitle = e.subtitle end
				cur.sections = (cur.sections or 0) + 1
				cur.lines[#cur.lines + 1] = { header = true, section = e.section, text = e.section == "world" and L["World and containers"] or L["Creature drop shortlist"] }
			end
		elseif cur then
			cur.lines[#cur.lines + 1] = e
			cur.count = cur.count + (e.hiddenCount or 1)
			if not cur.loc and e.loc and e.kind == "go" then cur.loc, cur.locName = e.loc, e.title end
		end
	end
	if drops and drops.sections == 1 and drops.lines[1].section == "world" then table.remove(drops.lines, 1) end
	return groups
end

-- Build display rows without changing cached source groups or creature order.
function FR.DropPresentation(group)
	local display = {}
	for key, value in pairs(group) do display[key] = value end
	display.lines = {}
	local creatures, section = false, false
	for _, entry in ipairs(group.lines) do
		local row = {}
		for key, value in pairs(entry) do row[key] = value end
		if row.header then
			section = true
			if row.section ~= "world" then row.text = L["Creatures"]; creatures = true end
		elseif row.npcID then creatures = true end
		display.lines[#display.lines + 1] = row
	end
	if not section then
		table.insert(display.lines, 1, {header = true, text = creatures and L["Creatures"] or L["World and containers"]})
	end
	display.subtitle = group.subtitle or (creatures and L["Creature drop shortlist"] or L["Recorded world and container drops"])
	return display
end

