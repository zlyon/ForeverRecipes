-- ForeverRecipes | Pricing/Disenchanting.lua
-- Disenchanting eligibility and expected yield calculations.

local _, ns = ...

-- Local calculation over Forever client ItemDisenchantLoot rules and Forever disenchant yield estimates.
-- See Data/Disenchant.lua and README.md.
local Disenchanting = {}
ns.Disenchanting = Disenchanting

-- Callers supply actual item level, never required character level. Generated
-- rules are ordered by specificity and include unsupported bands explicitly.
function Disenchanting.FindProfile(classID, subclassID, quality, itemLevel)
	for _, rule in ipairs(ns.DisenchantRules or {}) do
		if rule[1] == classID and (rule[2] == -1 or rule[2] == subclassID) and rule[3] == quality and
			itemLevel >= rule[4] and itemLevel <= rule[5] then return rule[6], "profile" end
	end
	return nil, "profile"
end

-- Return fresh material rows so pricing never mutates the bundled yield table.
-- Expected quantity is an average over repeated DEs, not a guaranteed outcome.
-- Do not normalize probabilities: a baseline can include a no-drop outcome.
function Disenchanting.Materials(profileID)
	local profile = ns.DisenchantProfiles and ns.DisenchantProfiles[profileID]
	if profile == nil or profile == false then
		return nil, profile == false and "unsupported" or "profile"
	end
	local materials = {}
	for _, row in ipairs(profile) do
		local chance, minimum, maximum = row[2], row[3], row[4]
		local average = (minimum + maximum) / 2
		materials[#materials + 1] = {
			itemID = row[1], chance = chance, minimum = minimum, maximum = maximum,
			average = average, expectedQuantity = chance * average,
		}
	end
	return materials
end
