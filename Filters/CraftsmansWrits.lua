-- ForeverRecipes | Filters/CraftsmansWrits.lua
-- Static Craftsman's Writs output item catalog and recipe filter predicates.

local ADDON, ns = ...
local S, F = ns.state, ns.internal

-- Professions with Craftsman's Writ turn-in crafts:
-- Blacksmithing (164), Leatherworking (165), Alchemy (171), Tailoring (197), Engineering (202).
local WRIT_PROFESSIONS = {
	[164] = true,
	[165] = true,
	[171] = true,
	[197] = true,
	[202] = true,
}

-- All 150 crafted items required by Forever Craftsman's Writs (151 matching recipes,
-- including Gordok Ogre Suit [18258] shared by Tailoring and Leatherworking).
local WRIT_ITEMS = {
	[2317] = true, [2865] = true, [3383] = true, [3385] = true, [3387] = true, [3388] = true, [3390] = true, [3391] = true, [3484] = true, [3485] = true,
	[3491] = true, [3823] = true, [3824] = true, [3827] = true, [3837] = true, [3848] = true, [3853] = true, [4245] = true, [4252] = true, [4254] = true,
	[4313] = true, [4317] = true, [4321] = true, [4329] = true, [4373] = true, [4380] = true, [4381] = true, [4383] = true, [4384] = true, [4392] = true,
	[4393] = true, [4395] = true, [4396] = true, [4623] = true, [4852] = true, [5507] = true, [5540] = true, [5541] = true, [5633] = true, [5634] = true,
	[5766] = true, [5958] = true, [5965] = true, [5996] = true, [6041] = true, [6048] = true, [6049] = true, [6050] = true, [6052] = true, [6263] = true,
	[6264] = true, [6712] = true, [7048] = true, [7061] = true, [7063] = true, [7284] = true, [7349] = true, [7358] = true, [7371] = true, [7378] = true,
	[7391] = true, [7506] = true, [7922] = true, [7928] = true, [7929] = true, [7941] = true, [7942] = true, [7943] = true, [7947] = true, [7964] = true,
	[7969] = true, [8069] = true, [8174] = true, [8189] = true, [8192] = true, [8200] = true, [8201] = true, [8210] = true, [8214] = true, [8217] = true,
	[8218] = true, [8949] = true, [8951] = true, [9060] = true, [9061] = true, [9088] = true, [9144] = true, [9224] = true, [9233] = true, [9366] = true,
	[9998] = true, [10004] = true, [10008] = true, [10009] = true, [10023] = true, [10025] = true, [10036] = true, [10042] = true, [10048] = true, [10050] = true,
	[10052] = true, [10498] = true, [10500] = true, [10501] = true, [10504] = true, [10514] = true, [10548] = true, [10560] = true, [10592] = true, [11128] = true,
	[11144] = true, [11590] = true, [12190] = true, [12416] = true, [12417] = true, [12422] = true, [12775] = true, [13457] = true, [13513] = true, [13864] = true,
	[14046] = true, [14108] = true, [14130] = true, [14141] = true, [15053] = true, [15071] = true, [15075] = true, [15080] = true, [15084] = true, [15087] = true,
	[15092] = true, [15094] = true, [15869] = true, [15872] = true, [15996] = true, [16005] = true, [16023] = true, [18232] = true, [18253] = true, [18258] = true,
	[18587] = true, [18631] = true, [18645] = true, [18662] = true, [20549] = true, [21277] = true, [21340] = true, [22246] = true, [22251] = true, [246948] = true,
}

local WRIT_ICON_ITEM_ID = 264081
local WRIT_ICON_FALLBACK = "Interface\\Icons\\INV_Scroll_03"

function F.CraftsmansWritIcon()
	local icon = C_Item and type(C_Item.GetItemIconByID) == "function" and C_Item.GetItemIconByID(WRIT_ICON_ITEM_ID)
		or (type(GetItemIcon) == "function" and GetItemIcon(WRIT_ICON_ITEM_ID))
	return (icon and icon ~= 0) and icon or WRIT_ICON_FALLBACK
end

function F.ProfessionHasCraftsmansWrits(line)
	return line ~= nil and WRIT_PROFESSIONS[line] == true
end

function F.IsCraftsmansWritItem(itemID)
	return itemID ~= nil and WRIT_ITEMS[itemID] == true
end

function F.IsCraftsmansWritRecipe(spell, data)
	local itemID = data and data[4] and data[4][1]
	if not itemID and spell and C_TradeSkillUI and C_TradeSkillUI.GetRecipeItemLink then
		local ok, link = pcall(C_TradeSkillUI.GetRecipeItemLink, spell)
		if ok and type(link) == "string" then itemID = tonumber(link:match("item:(%d+)")) end
	end
	return itemID ~= nil and WRIT_ITEMS[itemID] == true
end

function F.CraftsmansWritsFilterEnabled(line)
	if F.IsLinkedView and F.IsLinkedView() then return false end
	return ForeverRecipesDB ~= nil and ForeverRecipesDB.onlyCraftsmansWrits == true
		and F.ProfessionHasCraftsmansWrits(line or S.currentLine)
end
