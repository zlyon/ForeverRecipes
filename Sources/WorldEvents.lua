-- ForeverRecipes | Sources/WorldEvents.lua
-- Zero-dependency World Event / Seasonal schedule evaluation for Classic Era / WoW Forever.
-- Determines whether Feast of Winter Veil, Lunar Festival, or Darkmoon Faire is currently
-- active using C_DateAndTime.GetCurrentCalendarTime() (with safe fallbacks).

local ADDON, ns = ...
local L = ns.L
local FR, S, F = ns.FR, ns.state, ns.internal

FR.WorldEvents = {}
do
	local M = FR.WorldEvents

	local EVENT_ORDER = { "winterVeil", "lunarFestival", "darkmoonFaire" }

	local EVENT_NAMES = {
		winterVeil = L["Feast of Winter Veil"],
		lunarFestival = L["Lunar Festival"],
		darkmoonFaire = L["Darkmoon Faire"],
	}

	-- Fixed annual event windows (Classic Era / WoW Forever).
	local FIXED_WINDOWS = {
		winterVeil = {
			startMonth = 12, startDay = 15, startHour = 10, startMinute = 0,
			endMonth = 1, endDay = 2, endHour = 10, endMinute = 0,
		},
	}

	-- Year-indexed lunar calendar windows (matching Questie Classic/Forever).
	local LUNAR_FESTIVAL_BY_YEAR = {
		[2026] = { startMonth = 2, startDay = 16, startHour = 6, startMinute = 0, endMonth = 3, endDay = 9, endHour = 6, endMinute = 0 },
		[2027] = { startMonth = 2, startDay = 5, startHour = 6, startMinute = 0, endMonth = 2, endDay = 19, endHour = 6, endMinute = 0 },
		[2028] = { startMonth = 1, startDay = 24, startHour = 6, startMinute = 0, endMonth = 2, endDay = 14, endHour = 6, endMinute = 0 },
	}

	-- Classic Era / Forever Darkmoon Faire starts the first Monday after the first full weekend.
	-- Indexed by weekday of the 1st of the month (1 = Sunday .. 7 = Saturday).
	local DMF_START_DAY_BY_FIRST_WEEKDAY = {
		[1] = 9,  -- 1st is Sunday   -> Monday is 9th
		[2] = 8,  -- 1st is Monday   -> Monday is 8th
		[3] = 7,  -- 1st is Tuesday  -> Monday is 7th
		[4] = 6,  -- 1st is Wednesday -> Monday is 6th
		[5] = 5,  -- 1st is Thursday -> Monday is 5th
		[6] = 4,  -- 1st is Friday   -> Monday is 4th
		[7] = 10, -- 1st is Saturday -> Monday is 10th
	}

	-- Sakamoto's algorithm: returns 1 = Sunday .. 7 = Saturday.
	local MONTH_OFFSETS = { 0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4 }
	local function DayOfWeek(year, month, day)
		local y = month < 3 and (year - 1) or year
		return ((y + math.floor(y / 4) - math.floor(y / 100) + math.floor(y / 400) + MONTH_OFFSETS[month] + day) % 7) + 1
	end

	local nowProvider = nil

	function M._SetNowProvider(fn)
		nowProvider = fn
	end

	function M.GetNow()
		if nowProvider then return nowProvider() end
		if C_DateAndTime and type(C_DateAndTime.GetCurrentCalendarTime) == "function" then
			local ok, t = pcall(C_DateAndTime.GetCurrentCalendarTime)
			if ok and type(t) == "table" and t.year and t.month and t.monthDay then
				return {
					year = t.year,
					month = t.month,
					monthDay = t.monthDay,
					hour = t.hour or 0,
					minute = t.minute or 0,
				}
			end
		end
		if C_DateAndTime and type(C_DateAndTime.GetTodaysDate) == "function" then
			local ok, t = pcall(C_DateAndTime.GetTodaysDate)
			if ok and type(t) == "table" and t.year and t.month and t.day then
				return {
					year = t.year,
					month = t.month,
					monthDay = t.day,
					hour = 0,
					minute = 0,
				}
			end
		end
		if type(date) == "function" then
			local ok, t = pcall(date, "*t")
			if ok and type(t) == "table" and t.year and t.month and t.day then
				return {
					year = t.year,
					month = t.month,
					monthDay = t.day,
					hour = t.hour or 0,
					minute = t.min or 0,
				}
			end
		end
		return nil
	end

	local function WithinWindow(now, w)
		if not (now and w) then return false end
		local current = now.month * 1000000 + now.monthDay * 10000 + (now.hour or 0) * 100 + (now.minute or 0)
		local startVal = w.startMonth * 1000000 + w.startDay * 10000 + (w.startHour or 0) * 100 + (w.startMinute or 0)
		local endVal = w.endMonth * 1000000 + w.endDay * 10000 + (w.endHour or 23) * 100 + (w.endMinute or 59)
		if startVal <= endVal then
			return current >= startVal and current <= endVal
		else
			-- Crosses New Year (e.g. Dec 15 -> Jan 2).
			return current >= startVal or current <= endVal
		end
	end

	local function IsDarkmoonFaireActive(now)
		if not (now and now.year and now.month and now.monthDay) then return false end
		local firstWeekday = DayOfWeek(now.year, now.month, 1)
		local startDay = DMF_START_DAY_BY_FIRST_WEEKDAY[firstWeekday]
		if not startDay then return false end
		local endDay = startDay + 7
		local day = now.monthDay
		local hhmm = (now.hour or 0) * 100 + (now.minute or 0)
		if day == startDay and hhmm < 400 then return false end
		if day == endDay and hhmm >= 400 then return false end
		return day >= startDay and day <= endDay
	end

	function M.EventKeys()
		return EVENT_ORDER
	end

	function M.GetEventName(eventKey)
		return eventKey and EVENT_NAMES[eventKey] or nil
	end

	function M.IsEventActive(eventKey, now)
		if not eventKey then return false end
		local overrides = ForeverRecipesDB and ForeverRecipesDB.eventOverrides
		if overrides and overrides[eventKey] ~= nil then
			return overrides[eventKey] == true
		end
		now = now or M.GetNow()
		if not now then return false end
		if eventKey == "darkmoonFaire" then
			return IsDarkmoonFaireActive(now)
		end
		if eventKey == "lunarFestival" then
			local w = LUNAR_FESTIVAL_BY_YEAR[now.year]
			return w ~= nil and WithinWindow(now, w)
		end
		local w = FIXED_WINDOWS[eventKey]
		return w ~= nil and WithinWindow(now, w)
	end

	function M.GetDarkmoonFaireMapID()
		local now = M.GetNow()
		if not (now and now.month and M.IsEventActive("darkmoonFaire", now)) then return end
		-- Forever's first Faire was in Elwynn in November 2026. The hosts alternate monthly.
		return now.month % 2 == 1 and 1429 or 1412 -- Elwynn Forest or Mulgore
	end

	function M.GetRecipeEvent(spellID)
		return spellID and ns.SeasonalRecipes and ns.SeasonalRecipes[spellID] or nil
	end

	function M.GetNpcEvent(npcID)
		return npcID and ns.SeasonalNpcs and ns.SeasonalNpcs[npcID] or nil
	end

	function M.IsNpcAvailable(npcID)
		local eventKey = M.GetNpcEvent(npcID)
		if not eventKey then return true end
		return M.IsEventActive(eventKey)
	end

	function M.IsRecipeEventActive(spellID)
		local eventKey = M.GetRecipeEvent(spellID)
		if not eventKey then return true end
		return M.IsEventActive(eventKey)
	end

	function M.SetOverride(eventKey, state)
		if not EVENT_NAMES[eventKey] then return false end
		ForeverRecipesDB = ForeverRecipesDB or {}
		if state == nil then
			if ForeverRecipesDB.eventOverrides then
				ForeverRecipesDB.eventOverrides[eventKey] = nil
				if not next(ForeverRecipesDB.eventOverrides) then
					ForeverRecipesDB.eventOverrides = nil
				end
			end
		else
			ForeverRecipesDB.eventOverrides = ForeverRecipesDB.eventOverrides or {}
			ForeverRecipesDB.eventOverrides[eventKey] = state == true
		end
		if ns.Crafting and ns.Crafting.InvalidateMetrics then ns.Crafting.InvalidateMetrics() end
		if FR.navigation and FR.navigation.InvalidateVendors then FR.navigation:InvalidateVendors() end
		if FR.WorldMapPins and FR.WorldMapPins.Invalidate then FR.WorldMapPins.Invalidate() end
		if FR.Rebuild then FR.Rebuild() end
		return true
	end
end
