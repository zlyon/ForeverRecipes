-- ForeverRecipes | Core/TaintWatch.lua
-- Read-only issecurevariable watcher and passive ADDON_ACTION_BLOCKED / FORBIDDEN
-- recorder (/fr taint). Never writes to Blizzard frames or tables.

local ADDON, ns = ...
local FR, F = ns.FR, ns.internal

FR.TaintWatch = {}
do
	local TW = FR.TaintWatch
	local MAX_LOG = 50
	local POLL_INTERVAL = 0.5

	local running, ticker, watchFrame
	local seen = {}

	local WATCHED_FIELDS = {
		{ "BankPanel.bankType", function()
			return _G.BankPanel or (_G.BankFrame and _G.BankFrame.BankPanel)
		end, "bankType" },
		{ "ContainerFrameSettingsManager.bagSetupDirty", function() return _G.ContainerFrameSettingsManager end, "bagSetupDirty" },
		{ "ContainerFrameSettingsManager.isUsingCombinedBags", function() return _G.ContainerFrameSettingsManager end, "isUsingCombinedBags" },
		{ "ContainerFrameSettingsManager.bagsShown", function() return _G.ContainerFrameSettingsManager end, "bagsShown" },
		{ "C_Container.UseContainerItem", function() return _G.C_Container end, "UseContainerItem" },
		{ "ProfessionsFrame.CraftingPage", function() return _G.ProfessionsFrame end, "CraftingPage" },
		{ "FilterDropdown.OpenMenu", function()
			local page = _G.ProfessionsFrame and _G.ProfessionsFrame.CraftingPage
			return page and page.RecipeList and page.RecipeList.FilterDropdown
		end, "OpenMenu" },
	}

	local WATCHED_GLOBALS = {
		"UseAction",
		"ContainerFrameItemButton_OnClick",
		"ShowUIPanel",
		"HideUIPanel",
	}

	local WATCHED_TABLES = {
		{ "BankPanel", function() return _G.BankPanel or (_G.BankFrame and _G.BankFrame.BankPanel) end },
		{ "ProfessionsFrame", function() return _G.ProfessionsFrame end },
		{ "WorldMapFrame", function() return _G.WorldMapFrame end },
		{ "GameTooltip", function() return _G.GameTooltip end },
		{ "SmartNavigation", function() return _G.SmartNavigation end },
		{ "FrameControlsManager", function() return _G.GamepadMode and _G.GamepadMode.FrameControlsManager end },
		{ "InputBindingManager", function() return _G.GamepadSharedUtility and _G.GamepadSharedUtility.InputBindingManager end },
	}

	local function GetLog()
		ForeverRecipesDB = ForeverRecipesDB or {}
		ForeverRecipesDB.taintLog = ForeverRecipesDB.taintLog or {}
		return ForeverRecipesDB.taintLog
	end

	local function Timestamp()
		local stamp = type(date) == "function" and date("%m-%d %H:%M:%S") or "00-00 00:00:00"
		local combat = (InCombatLockdown and InCombatLockdown()) and " [combat] " or " "
		return stamp .. combat
	end

	local function Record(line, echo)
		local log = GetLog()
		log[#log + 1] = Timestamp() .. line
		while #log > MAX_LOG do table.remove(log, 1) end
		if echo then F.Print("taint:", line) end
	end

	local function CheckField(t, key)
		if type(issecurevariable) ~= "function" then return true, nil end
		local ok, secure, blamed
		if key == nil then
			ok, secure, blamed = pcall(issecurevariable, t)
		else
			ok, secure, blamed = pcall(issecurevariable, t, key)
		end
		if not ok then return true, nil end
		return secure, blamed
	end

	function TW.Snapshot(onlyOurs)
		local found = {}
		for _, entry in ipairs(WATCHED_FIELDS) do
			local tbl = entry[2]()
			if type(tbl) == "table" then
				local secure, blamed = CheckField(tbl, entry[3])
				if not secure and (not onlyOurs or blamed == ADDON) then
					found[#found + 1] = entry[1] .. " (" .. tostring(blamed or "?") .. ")"
				end
			end
		end
		for _, name in ipairs(WATCHED_GLOBALS) do
			local secure, blamed = CheckField(name)
			if not secure and (not onlyOurs or blamed == ADDON) then
				found[#found + 1] = name .. " (" .. tostring(blamed or "?") .. ")"
			end
		end
		return found
	end

	local function Scan(trigger)
		if type(issecurevariable) ~= "function" then return end
		local suffix = trigger and (" after " .. trigger) or ""
		for _, name in ipairs(WATCHED_GLOBALS) do
			local secure, blamed = CheckField(name)
			if not secure and not seen[name] then
				seen[name] = true
				Record(name .. " tainted by " .. tostring(blamed or "?") .. suffix, true)
			end
		end
		for _, entry in ipairs(WATCHED_FIELDS) do
			local tbl = entry[2]()
			if type(tbl) == "table" then
				local secure, blamed = CheckField(tbl, entry[3])
				local id = entry[1]
				if not secure and not seen[id] then
					seen[id] = true
					Record(id .. " tainted by " .. tostring(blamed or "?") .. suffix, true)
				end
			end
		end
		for _, entry in ipairs(WATCHED_TABLES) do
			local tbl = entry[2]()
			if type(tbl) == "table" then
				for key in pairs(tbl) do
					if type(key) == "string" then
						local secure, blamed = CheckField(tbl, key)
						if not secure and blamed == ADDON then
							local id = entry[1] .. "." .. key
							if not seen[id] then
								seen[id] = true
								Record(id .. " tainted by " .. tostring(blamed) .. suffix, true)
							end
						end
					end
				end
			end
		end
	end

	local function Start()
		if running then return end
		running = true
		wipe(seen)
		if not watchFrame then
			watchFrame = CreateFrame("Frame")
			watchFrame:SetScript("OnEvent", function(_, event)
				Scan(event)
			end)
		end
		for _, ev in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "TRADE_SKILL_SHOW" }) do
			pcall(watchFrame.RegisterEvent, watchFrame, ev)
		end
		if C_Timer and C_Timer.NewTicker then
			ticker = C_Timer.NewTicker(POLL_INTERVAL, function() Scan(nil) end)
		end
		Scan("start")
		F.Print("taint watch started. Run /fr taint again to stop, or /fr taint report to view log.")
	end

	local function Stop()
		if not running then return end
		running = false
		if ticker then ticker:Cancel(); ticker = nil end
		if watchFrame then watchFrame:UnregisterAllEvents() end
		F.Print("taint watch stopped. Run /fr taint report to view saved entries.")
	end

	function TW.Command(arg)
		arg = type(arg) == "string" and arg:match("^%s*(.-)%s*$"):lower() or ""
		if arg == "report" then
			local log = GetLog()
			if #log == 0 then
				F.Print("taint log is empty.")
				return
			end
			F.Print("taint log (" .. #log .. " entries):")
			for _, line in ipairs(log) do
				print("  " .. line)
			end
			return
		end
		if arg == "clear" then
			wipe(GetLog())
			F.Print("taint log cleared.")
			return
		end
		if arg == "snapshot" then
			local found = TW.Snapshot(false)
			if #found == 0 then
				F.Print("taint snapshot: all watched fields clean.")
			else
				F.Print("taint snapshot: " .. table.concat(found, ", "))
			end
			return
		end
		if running then Stop() else Start() end
	end

	-- Passive listener: zero cost unless Blizzard actually fires a blocked/forbidden event for us.
	local blockedFrame = CreateFrame("Frame")
	pcall(blockedFrame.RegisterEvent, blockedFrame, "ADDON_ACTION_BLOCKED")
	pcall(blockedFrame.RegisterEvent, blockedFrame, "ADDON_ACTION_FORBIDDEN")
	blockedFrame:SetScript("OnEvent", function(_, event, addonName, funcName)
		if F.IsSecretValue(addonName) or addonName ~= ADDON then return end
		local kind = event == "ADDON_ACTION_FORBIDDEN" and "FORBIDDEN" or "BLOCKED"
		local fn = F.IsSecretValue(funcName) and "<secret>" or tostring(funcName or "?")
		local snap = TW.Snapshot(false)
		local extra = #snap > 0 and (" | tainted: " .. table.concat(snap, ", ")) or ""
		Record(kind .. " " .. fn .. extra, false)
		if running then Scan(event) end
	end)
end
