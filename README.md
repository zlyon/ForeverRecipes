# ForeverRecipes

Built for **WoW Forever**. Current version: **2.15.8**.

ForeverRecipes follows your WoW client language by default and falls back to English for unsupported languages. To change the addon language, open **Professions > Filter > Language**, turn off **Use the game language**, choose a language, and select **Reload UI**. The setting is shared across characters.

Full Gamepad UI compatibility in Blizzard's Professions window, including recipe browsing, favorites, reagents, Back navigation, native-styled Filter menus and Changelog scrolling.

Under **Filter > Source**, use **Reputation** (**All**, **No reputation**, **Met standing**, **Reputation only**; preserved across filter resets) alongside **Crafted item** (**All items**, **BoP (Bind on pickup)**, **BoE (Bind on equip)**, **Unbound**), **Recipe item** (**All**, **Tradeable**, **Non-tradeable**), and **Seasonal** to filter learned and missing recipes. Recipes with both tradeable and bind-on-pickup versions appear under either binding filter. Hover **Sold by** or **Quest** to check reputation for that source. You can still learn a tradeable recipe acquired from another player without meeting the vendor’s purchase requirement.

Browse learned and missing recipes inside Blizzard's native Professions window, with source details, reagent navigation, crafting costs, skill-up chances and profit estimates.

The expanded recipe catalog includes recorded specialization requirements. Hover over **Trainers** to check for a higher skill requirement than the schematic or an **Availability unconfirmed** warning. Seasonal recipes awaiting availability confirmation are hidden from the addon catalog.

Hover over **Required** for recipe requirements. Use the specialization chip beside the recipe sources for unlock quests and waypoints to known quest starters.

## Installation

Place the **ForeverRecipes** folder in `_forever_/Interface/AddOns/`, with `ForeverRecipes.toc` directly inside it. Restart the client for a new installation; use `/reload` after updating an installed copy. Open Professions with **K**.

No additional addons are required. Optional integrations are Auctionator, AuctionMaster, TradeSkillMaster (TSM), WaypointUI, TomTom, Questie and QuestieDB. Settings and saved auction prices are shared across characters.

With TSM, disable its crafting window and use Blizzard's native Professions window. Automatic pricing prefers Auctionator, then AuctionMaster, then TSM; when multiple auction addons are loaded, choose a specific **Price source** under **Filter > Options > Auction House**. TSM uses minimum buyout, falling back to market value; its database must contain prices. The built-in scan button sits inside the Auction House footer bar, hides while any of these pricing addons is loaded, and can also be hidden under **Filter > Options > Auction House**.

## Features

- Customize the recipe list columns under **Filter > Sort**. Each profession remembers its choices across characters.
- Enable **Learned categories first** below **Categories** in the Sort menu for separate collapsible Learned and Unlearned sections with matching category names. Favorites stays above both. The option is off by default, remembered across characters, and cleared by the filter-reset X.
- Favorite learned and missing recipes using the star at the top of the selected recipe details or its right-click menu. Matching favorites appear at the top in every sort, even without a sort estimate. Use `+` or `-` on a section header to expand or collapse it. Unlearned favorites follow your character and remain favorited when learned. Stars are disabled in linked views.
- Browse learned and missing recipes with item Level and recipe Skill ranges, source and appearance filters.
- Open **Gathering** in Herbalism, Mining, Fishing, or Skinning to browse materials and skill requirements. Choose **Locations** to place a waypoint at the zone center or instance entrance.
- Skinning locations show the recorded creature level range and up to five of the most frequently skinned creatures per zone.
- Skinning’s **Skill-up chance (est.)** uses the recorded source creature level closest to yours that you can skin. If you’re below the requirement, it shows the lowest recorded source level. Hover it to compare nearby source levels and see your Working Overtime multiplier. The hover shows at most one **0%** row and one **Below requirement** row.
- Hover **Required** in Skinning to see the skill needed for each recorded creature level. Red means your skill is too low, and green means you meet the requirement.
- Includes camping recipes for Herbalism, Skinning and Fishing.
- With QuestieDB, camping quest sources and starting prerequisites follow your character's race.
- Blizzard's Slots, Have Materials and Has skill up filters also apply to missing recipes, including direct enchants, using your client language.
- Enable **Ignore vendor reagents** below **Have Materials** to include recipes missing only confirmed unlimited-stock vendor supplies sold to your faction. Other reagents must be in your bags. Unchecking **Have Materials** turns off both materials checks. The preference is saved across characters, and the filter-reset X clears it.
- Compare crafting costs, skill-up chances and estimated returns. **Net gold** shows gains with a plus sign and losses with a minus sign. Enable **Per skill-up** to compare craft cost or net gold per skill point.
- Skill-up chance, Craft cost and Net gold can show recipes above your current skill with red learning requirements. Future recipes show the amount per craft even with **Per skill-up** enabled.
- Skill-up chance mixes future recipes by their estimated chance from known thresholds, while retaining the red learning requirement. Hover a future recipe for its sorting estimate.
- **Skill-up chance** keeps 0% recipes at the bottom. Enable **Has skill up** to hide them.
- Find trainers, vendors, quests and up to five creature drops plus five other sources per recipe item. Each list favors drop rates backed by more observations and shows the recorded chances from highest to lowest.
- **Filter > Source > Interactable** finds recipes learned through NPC dialogue, objects or special encounters. Hover for instructions or click to mark the NPC or dungeon entrance. Locked encounters remain under **Source locked**.
- **Source locked** marks recipes whose recorded sources are all unavailable. Hover over the adjacent source to see where to go and what you’ll need when it opens. Uncheck **Source locked** under **Filter > Source** to hide these recipes.
- View World Map and Minimap pins for vendors selling unlearned recipes for your learned professions, and see their unlearned recipes when hovering the vendor NPC in the world. Hover a pin for recipes, requirements, and costs. Left-click a pin to set a waypoint or zoom into a cluster. On the ForeverRecipes World Map icon, **Left-click** toggles Zone map pins, **Shift + Left-click** toggles Continent map pins, **Shift + Right-click** toggles Azeroth map pins, and **Right-click** toggles Minimap pins. All map pin settings (**Azeroth map**, **Continent maps**, **Zone maps**, and **Minimap pins**) are available in **Professions > Filter > Options > Maps & vendors**.
- In Desolace, both centaur quartermasters can appear on the maps until you reach Friendly with one clan. **Sold by** keeps both vendors. Your clan’s name turns green, while the required rank stays red until you meet it.
- Follow craftable reagents to their recipes and return with **Back**.
- Scroll source lists and recipe choices with the mouse wheel or Gamepad right stick (R icon); use arrows or the D-pad to choose an entry. Gamepad button hints show Select and Back using your controller icon style. Vendor lists show known seller prices and bundle quantities; drop lists retain creature, world and container sources, including unknown chances and unmapped locations. Recipe-list refreshes wait until combat ends in Gamepad UI mode.
- Show crafting and disenchant estimates on item tooltips. Recipe details cover a whole craft; item tooltips cover one item.

Use **Search** to find learned and missing recipes by recipe, reagent, category, specialization, currency, or trade-in item name. Search `Merchant's Favor` to find recipes sold for that currency. For example, search `Runecloth` to find recipes that use it, or `Hammersmith` to find recipes that require Master Hammersmith.

Use **Filter > My Specialization Only** to hide other branches while keeping general recipes. If you can learn a recipe from a schematic, it stays visible even when the filter hides a trainer from another branch. The checkbox becomes available after you learn a specialization. Hover over it or focus it with a controller to see the profession's specializations. Weaponsmiths can see all master branches until they choose one.

Use **Filter > Craftsman's Writs** in Alchemy, Blacksmithing, Engineering, Leatherworking, and Tailoring to show only recipes required for Craftsman's Writs alongside any sort. Select **Icons** in the **Sort** menu's left-column settings (enabled by default at **300/300**) to display specialization, Craftsman's Writ, and vendor currency or trade-in item icons beside matching recipes.

Use the **Level** and **Skill** ranges below Search to narrow recipes by the crafted item’s required level and the recipe’s learning skill. Type minimum and maximum values at the ends of each bar; click the Level or Skill label to keep its maximum synced to your current level or skill. Tab moves between fields, Enter applies a value, and Escape cancels an edit. Skill ranges are saved per profession; Poisons use **Learn** for learning level. Blizzard’s filter-reset **X** also restores full ranges and turns off following. A gold selector border and gold maximum show when following is enabled.

Open **Filter > Forever Recipes** for other filters, sorting and display options. Level and Skill ranges apply in every sort mode. Under **Source**, choose **Vendor (Gold)** for coin purchases or **Vendor (Currency)** for currencies such as Merchant's Favor and Darkmoon Prize Tickets, plus trade-in items. Select several sources to include any of them. Recipe details show faction badges and suggest checking the neutral Auction House for tradeable recipes with known opposing-faction sources. **Always show learned recipes** can keep learned recipes visible through source filters; Level and Skill ranges still apply. Appearance filters always apply to learned recipes too. Open **Filter > Changelog** for update highlights.

Recipes with an unresolved slot mapping stay visible through slot filters.

Enchanting uses separate recipe groups: **Main Hand** shows staves, **Off Hand** shows off-hand enchants and crafted off-hands, **Shield** shows shield enchants, **Weapon** shows weapon enchants, and **2H Weapon** shows two-handed weapon enchants. Multiple checked slots combine their groups.

Confirmed bind-on-pickup reagents are excluded from gold costs and profit estimates; you still need them to craft. Other missing reagent prices remain unavailable.

Prices and returns are estimates. Trainer fees and coin-only vendor offers include the 10% reputation discount at Honored or higher when the NPC's reputation faction is known. Coin-only vendor offers also include your committed Legacy Bartering bonus. Offers that require Merchant's Favor, other currencies, or items show their listed cost. Reagent cost estimates use unlimited-stock offers. Missing prices remain unavailable, and recorded sources do not guarantee current stock.

In **Sold by** tooltips, yellow **Availability unconfirmed** text below a vendor name marks a historical limited-stock listing that may have changed in WoW Forever. If you find the recipe at an unconfirmed vendor, please leave the recipe and vendor names in a CurseForge comment. I'll update the listing when confirmed.

See [the full guide](CURSEFORGE.md) for controls and troubleshooting, and [CHANGELOG.md](CHANGELOG.md) for recent updates. To report a problem, include your profession, skill/cap, recipe or item, active sort and any Lua error. `/fr debug source` provides source diagnostics for the selected recipe.

## Maintenance

Targets interface **16001** and **Lua 5.1**. Read [AGENTS.md](AGENTS.md) before changing the addon. Never hand-edit the generated `Data/*.lua` tables.

Generators in `tools/` and inputs, checks and handoffs in `.cache/` are local, ignored resources and are not included in a fresh clone. Preserve the existing tooling and validated inputs for rebuilds.

## AI assistance

I use AI assistance when developing ForeverRecipes. I review the code and take responsibility for its quality and maintenance.

## Licence and credits

Copyright (C) 2026 Ismail. **All Rights Reserved**, without warranty. Players may download, install, and use ForeverRecipes for personal gameplay in World of Warcraft; redistribution, modification, or reuse of the addon code or compiled tables requires prior written permission. See [LICENSE.md](LICENSE.md) for the full terms.

Locations may be approximate. Disenchant returns are estimates.

Third-party data and assets retain their respective rights. World of Warcraft is a trademark of Blizzard Entertainment. ForeverRecipes is independent and is not affiliated with or endorsed by Blizzard Entertainment or the optional addon authors. Optional addon files are not included.
