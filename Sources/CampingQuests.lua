-- ForeverRecipes | Sources/CampingQuests.lua
-- Equivalent Camping 101 reward routes and their standalone starter locations.

local ADDON, ns = ...
local F = ns.internal
local L = ns.L

local campingRecipes = {
	[1229432] = true, [1229504] = true, [1229517] = true, [1229705] = true,
	[1229745] = true, [1230117] = true, [1230161] = true, [1230171] = true,
	[1230564] = true, [1230643] = true, [1230656] = true, [1263425] = true,
}

-- QuestieDB Forever 1.1.7 verified the faction variants and map conversions.
-- The Blacksmithing quest reward records directly teach Sharpening Wheel.
local blacksmithingQuests = {96044, 97900, 97916, 97928, 97939, 97952, 97964}
local introQuests = {95998, 96101, 96604, 96605, 96606, 96607, 96608}
local starterByQuest = {}
local function AddStarter(npcID, name, side, zone, mapID, x, y, questIDs)
	local starter = {npcID = npcID, name = name, side = side, location = {zone = zone, uiMapId = mapID, x = x, y = y}}
	for _, id in ipairs(questIDs) do starterByQuest[id] = starter end
end

AddStarter(263399, "Sam Sarsaparilla", "Alliance", "Elwynn Forest", 1429, 44.9, 63.36,
	{95998, 97915, 97916, 97917, 97918, 97919, 97920, 97921, 97922, 97923, 97924, 97925})
AddStarter(263664, "Raan Wildwind", nil, "Zephras Isle", 2521, 41.66, 44.8,
	{96101, 97963, 97964, 97965, 97967, 97968, 97969, 97970, 97971, 97972, 97973, 98284, 98286})
AddStarter(265809, "Brakk", "Horde", "Durotar", 1411, 52.02, 47.3,
	{96102, 96604, 97899, 97900, 97901, 97902, 97903, 97904, 97905, 97906, 97907, 97908})
AddStarter(265810, "Kaga Wildhoof", "Horde", "Mulgore", 1412, 46.13, 67.4,
	{96605, 97927, 97928, 97929, 97930, 97931, 97932, 97933, 97934, 97935, 97936, 97937})
AddStarter(265811, "Lyreena Duskblade", "Alliance", "Teldrassil", 1438, 57.58, 56.64,
	{96606, 97938, 97939, 97940, 97941, 97942, 97943, 97944, 97946, 97948, 97949, 97950})
AddStarter(265812, "Eleanor Shackleton", "Horde", "Tirisfal Glades", 1420, 57.28, 55.49,
	{96607, 97951, 97952, 97953, 97954, 97955, 97956, 97957, 97958, 97959, 97960, 97961})
AddStarter(265813, "Eric Brighthammer", "Alliance", "Dun Morogh", 1426, 46.7, 53.94,
	{96031, 96044, 96046, 96047, 96050, 96055, 96056, 96057, 96058, 96608})
AddStarter(1246, "Vosur Brakthel", "Alliance", "Ironforge", 1455, 66.33, 55.69, {96045})
AddStarter(11065, "Thonys Pillarstone", "Alliance", "Ironforge", 1455, 60.27, 45.37, {96059})
AddStarter(251684, "Strange Hermit", "Horde", "Zephras Isle", 2521, 53.96, 38.9, {98285})

function F.CampingQuestStarter(id)
	return starterByQuest[id]
end

local function AddStep(steps, id, quest, name)
	local entry = {name = F.QuestName(id, quest.name or name), questStep = quest, questId = id}
	steps[#steps + 1] = entry
end

local function AddQuestStarters(starts, seen, quest)
	for _, starter in ipairs(quest.start and {quest.start} or quest.starts or {}) do
		local row = F.QuestStarterEntry(starter)
		if row then
			local loc, key = row.loc, row.name
			if loc then key = ("%s:%s:%s:%s"):format(key, loc.mapID or loc.zone, loc.x or "", loc.y or "") end
			if not seen[key] then
				seen[key] = true
				starts[#starts + 1] = row
			end
		end
	end
end

function F.CampingRecipeQuestRows(spell, data)
	if not campingRecipes[spell] then return end
	local ids = ns.AutomaticQuests and ns.AutomaticQuests[spell]
	if spell == 1230171 then ids = ids or blacksmithingQuests end
	if not ids then return end

	local linked = F.IsLinkedView()
	local starts, stages, rewards, seen = {}, {}, {}, {}
	local options = {allFactions = linked}
	for _, id in ipairs(ids) do
		if F.QuestRaceMatches(id) then
			local quest = F.QuestDetails(id, false, options)
			quest.requiredLevel = quest.requiredLevel or 4
			quest.requiredSkill = quest.requiredSkill or {data[1], 1}
			AddStep(rewards, id, quest, L["Camping 101: Blacksmithing"])
			AddQuestStarters(starts, seen, quest)
		end
	end
	if #rewards == 0 then return {} end

	-- The verified variants share the same introductory stage. Keep each eligible
	-- quest ID for progress checks, including when multiple starters offer a reward.
	local intro = {}
	for _, id in ipairs(introQuests) do
		if F.QuestRaceMatches(id) then
			local quest = F.QuestDetails(id, false, options)
			quest.requiredLevel = quest.requiredLevel or 4
			AddStep(intro, id, quest, L["The Great Outdoors"])
			AddQuestStarters(starts, seen, quest)
		end
	end
	for _, variants in ipairs({intro, rewards}) do
		local first = variants[1]
		if first then
			stages[#stages + 1] = {
				name = first.name, questStep = first.questStep, questId = first.questId,
				stepNumber = #stages + 1, questVariants = variants,
			}
		end
	end
	local reward = rewards[1]
	local rows = {{name = reward.name, questSummary = reward.questStep, questId = reward.questId, steps = stages}}
	for _, starter in ipairs(starts) do rows[#rows + 1] = starter end
	rows[#rows + 1] = {text = #stages > 1 and L["Quest chain"] or L["Quest status"], header = true}
	for _, stage in ipairs(stages) do rows[#rows + 1] = stage end
	return rows
end
