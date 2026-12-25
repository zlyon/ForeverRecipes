-- ForeverRecipes | Sources/Specializations.lua
-- Forever quest routes for recipe specialization requirements.

local ADDON, ns = ...
local F = ns.internal

-- QuestieDB Forever 1.1.7 supplies the faction routes and quest gates.
-- The Forever quest rewards confirm the three master smith spell associations.
local weaponsmith = {
	Alliance = {{{5284, "The Way of the Weaponsmith", "Ironus Coldsteel"}}},
	Horde = {{{5302, "The Way of the Weaponsmith", "Borgosh Corebender"}}},
}
local goblinPledge = {{3638, "The Pledge of Secrecy", "Nixx Sprocketspring"}}
local goblinWork = {{3639, "Show Your Work", "Nixx Sprocketspring"}}

local unlocks = {
	[9788] = { name = "Armorsmith", level = 40, rank = 200,
		Alliance = {{{5283, "The Art of the Armorsmith", "Grumnus Steelshaper"}}},
		Horde = {{{5301, "The Art of the Armorsmith", "Okothos Ironrager"}}},
	},
	[9787] = { name = "Weaponsmith", level = 40, rank = 200,
		Alliance = weaponsmith.Alliance, Horde = weaponsmith.Horde,
	},
	[17039] = { name = "Master Swordsmith", level = 50, rank = 250, parent = 9787,
		shared = {{{5307, "Corruption", "Seril Scourgebane"}}},
	},
	[17040] = { name = "Master Hammersmith", level = 50, rank = 250, parent = 9787,
		shared = {{{5305, "Sweet Serenity", "Lilith the Lithe"}}},
	},
	[17041] = { name = "Master Axesmith", level = 50, rank = 250, parent = 9787,
		shared = {{{5306, "Snakestone of the Shadow Huntress", "Kilram"}}},
	},
	[20219] = { name = "Gnomish Engineering", level = 30, rank = 200,
		Alliance = {
			{{3630, "Gnome Engineering", "Lilliam Sparkspindle"}, {3632, "Gnome Engineering", "Springspindle Fizzlegear"},
				{3634, "Gnome Engineering", "Tinkerwiz"}},
			{{3640, "The Pledge of Secrecy", "Tinkmaster Overspark"}},
			{{3641, "Show Your Work", "Tinkmaster Overspark"}},
		},
		Horde = {
			{{3635, "Gnome Engineering", "Graham Van Talen"}, {3637, "Gnome Engineering", "Tinkerwiz"}},
			{{3642, "The Pledge of Secrecy", "Oglethorpe Obnoticus"}},
			{{3643, "Show Your Work", "Oglethorpe Obnoticus"}},
		},
	},
	[20222] = { name = "Goblin Engineering", level = 30, rank = 200,
		Alliance = {
			{{3629, "Goblin Engineering", "Springspindle Fizzlegear"}, {4181, "Goblin Engineering", "Lilliam Sparkspindle"},
				{3633, "Goblin Engineering", "Tinkerwiz"}},
			goblinPledge, goblinWork,
		},
		Horde = {
			{{3526, "Goblin Engineering", "Graham Van Talen"}, {3633, "Goblin Engineering", "Tinkerwiz"}},
			goblinPledge, goblinWork,
		},
	},
	[10656] = { name = "Dragonscale Leatherworking", level = 40, rank = 225,
		Alliance = {{{5141, "Dragonscale Leatherworking", "Peter Galen"}}},
		Horde = {{{5145, "Dragonscale Leatherworking", "Thorkaf Dragoneye"}}},
	},
	[10658] = { name = "Elemental Leatherworking", level = 40, rank = 225,
		Alliance = {{{5144, "Elemental Leatherworking", "Sarah Tanner"}}},
		Horde = {{{5146, "Elemental Leatherworking", "Brumn Winterhoof"}}},
	},
	[10660] = { name = "Tribal Leatherworking", level = 40, rank = 225,
		Alliance = {
			{{2853, "Master of the Wild Leather", "Pratt McGrubben"}},
			{{5143, "Tribal Leatherworking", "Caryssia Moonhunter"}},
		},
		Horde = {
			{{2860, "Master of the Wild Leather", "Jangdor Swiftstrider"}},
			{{5148, "Tribal Leatherworking", "Se'Jib"}},
		},
	},
}

function F.SpecializationUnlock(id)
	return unlocks[id]
end

local professionSpecializations = {
	[164] = { 9788, 9787, 17041, 17040, 17039 },
	[165] = { 10656, 10658, 10660 },
	[202] = { 20219, 20222 },
}

function F.ProfessionSpecializationIDs(line)
	return professionSpecializations[line]
end

function F.SpecializationExclusions(line, ignoreLinked)
	local ids = professionSpecializations[line]
	if not ids or (not ignoreLinked and F.IsLinkedView()) then return end
	local known, chosenChildren = {}, {}
	for _, id in ipairs(ids) do
		if F.SpellKnown(id) then
			known[id] = true
			local parent = unlocks[id].parent
			if parent then
				known[parent] = true
				chosenChildren[parent] = true
			end
		end
	end
	if not next(known) then return end
	local excluded = {}
	for _, id in ipairs(ids) do
		local parent = unlocks[id].parent
		-- Keep open master branches visible until the player chooses one.
		if not known[id] and (not parent or not known[parent] or chosenChildren[parent]) then
			excluded[id] = true
		end
	end
	return excluded, known
end

function F.MatchesSpecialization(data, excluded)
	local required = data and data.meta and data.meta.requiredSpecialization
	return not (required and excluded and excluded[required] == true)
end

function F.SpecializationIcon(id)
	local icon
	if C_Spell and type(C_Spell.GetSpellTexture) == "function" then icon = C_Spell.GetSpellTexture(id) end
	if (not icon or icon == 0) and type(GetSpellTexture) == "function" then icon = GetSpellTexture(id) end
	return icon ~= 0 and icon or nil
end

function F.SpecializationChip(data, linked)
	local id = data.meta and data.meta.requiredSpecialization
	local unlock = unlocks[id]
	if not unlock then return end
	return {
		sourceType = "specialization", label = F.SpecializationName(data) or unlock.name,
		icon = F.SpecializationIcon(id), unlock = unlock, skillLine = data[1], linked = linked, count = 0,
	}
end
