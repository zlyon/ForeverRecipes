-- ForeverRecipes | UI/MinimapPins.lua
-- Zero-dependency, taint-safe Minimap pins for unlearned vendor recipes.
-- Reuses the vendor index, visuals, tooltips, and waypoint clicks from FR.WorldMapPins
-- and renders addon-owned pins on an overlay frame parented to Minimap.

local ADDON, ns = ...
local FR, S, F = ns.FR, ns.state, ns.internal

FR.MinimapPins = {}
do
	local M = FR.MinimapPins
	local PIN_SIZE = 16
	local MIN_SCALE = 0.5
	local MAX_SCALE = 2.0
	local SCALE_STEPS = { 0.75, 1.0, 1.25, 1.5, 1.75 }
	local MAX_EDGE = 0.96

	local OUTDOOR_RADII = { [0] = 233.33333, [1] = 200, [2] = 166.66667, [3] = 133.33333, [4] = 100, [5] = 66.66667 }
	local INDOOR_RADII = { [0] = 150, [1] = 120, [2] = 90, [3] = 60, [4] = 40, [5] = 25 }

	local hooked = false
	local overlay = nil
	local loopActive = false
	local updateElapsed = 0
	local movingUntil = 0
	local IDLE_INTERVAL = 0.10
	local MOVING_INTERVAL = 0.016
	local MOVING_HOLD = 0.25
	local pinPool = {}
	local activeByNpc = {}
	local activeCount = 0
	local staleList = {}
	local byInstance = {}
	local worldPosCache = {}
	local indexDirty = true
	local refreshQueued = false
	local updateGen = 0
	local lastInst, lastNorth, lastWest, lastFacing, lastRadius, lastW, lastH, lastRotate, lastScale

	function M.IsEnabled()
		return not ForeverRecipesDB or ForeverRecipesDB.showMinimapPins ~= false
	end

	function M.SetEnabled(enabled)
		ForeverRecipesDB = ForeverRecipesDB or {}
		ForeverRecipesDB.showMinimapPins = enabled and true or false
		if enabled then indexDirty = true end
		if FR.WorldMapButton and FR.WorldMapButton.UpdateState then FR.WorldMapButton.UpdateState() end
		M.Refresh(true)
	end

	local function SanitizeScale(value)
		if type(value) ~= "number" or value ~= value or math.abs(value) >= math.huge then
			return 1
		end
		return math.max(MIN_SCALE, math.min(MAX_SCALE, value))
	end

	function M.GetScale()
		return SanitizeScale(ForeverRecipesDB and ForeverRecipesDB.minimapPinScale)
	end

	function M.SetScale(scale)
		ForeverRecipesDB = ForeverRecipesDB or {}
		local clean = SanitizeScale(scale)
		if math.abs(clean - 1) < 0.001 then
			ForeverRecipesDB.minimapPinScale = nil
		else
			ForeverRecipesDB.minimapPinScale = clean
		end
		M.Refresh(true)
	end

	function M.CycleScale(delta)
		local current = M.GetScale()
		local bestIdx, bestDist = 1, math.huge
		for i = 1, #SCALE_STEPS do
			local d = math.abs(SCALE_STEPS[i] - current)
			if d < bestDist then bestDist = d; bestIdx = i end
		end
		local step = (delta and delta < 0) and -1 or 1
		local nextIdx = ((bestIdx - 1 + step) % #SCALE_STEPS) + 1
		M.SetScale(SCALE_STEPS[nextIdx])
		return M.GetScale()
	end

	function M.Invalidate()
		indexDirty = true
		if M.IsEnabled() then
			M.QueueRefresh()
		end
	end

	local function IsFiniteNumber(value)
		return type(value) == "number" and value == value and math.abs(value) < math.huge
	end

	local function VendorWorldPos(loc)
		if not (loc and loc.mapID and IsFiniteNumber(loc.x) and IsFiniteNumber(loc.y)) then return nil end
		local key = loc.mapID .. ":" .. loc.x .. ":" .. loc.y
		local cached = worldPosCache[key]
		if cached ~= nil then
			if cached == false then return nil end
			return cached[1], cached[2], cached[3]
		end
		if not (C_Map and type(C_Map.GetWorldPosFromMapPos) == "function" and CreateVector2D) then
			worldPosCache[key] = false
			return nil
		end
		local ok, instID, worldPos = pcall(C_Map.GetWorldPosFromMapPos, loc.mapID, CreateVector2D(loc.x / 100, loc.y / 100))
		if not ok or not IsFiniteNumber(instID) or not worldPos or type(worldPos.GetXY) ~= "function" then
			worldPosCache[key] = false
			return nil
		end
		local okXY, wx, wy = pcall(worldPos.GetXY, worldPos)
		if okXY and IsFiniteNumber(wx) and IsFiniteNumber(wy) then
			worldPosCache[key] = { instID, wx, wy }
			return instID, wx, wy
		end
		worldPosCache[key] = false
		return nil
	end

	local function PlayerWorldPos()
		if type(UnitPosition) == "function" then
			local pNorth, pWest, _, pInst = UnitPosition("player")
			if IsFiniteNumber(pInst) and IsFiniteNumber(pNorth) and IsFiniteNumber(pWest) then
				return pInst, pNorth, pWest
			end
		end
		if C_Map and type(C_Map.GetBestMapForUnit) == "function"
			and type(C_Map.GetPlayerMapPosition) == "function"
			and type(C_Map.GetWorldPosFromMapPos) == "function" then
			local mapID = C_Map.GetBestMapForUnit("player")
			if mapID then
				local pos = C_Map.GetPlayerMapPosition(mapID, "player")
				if pos then
					local instID, worldPos = C_Map.GetWorldPosFromMapPos(mapID, pos)
					if IsFiniteNumber(instID) and worldPos and type(worldPos.GetXY) == "function" then
						local wx, wy = worldPos:GetXY()
						if IsFiniteNumber(wx) and IsFiniteNumber(wy) then
							return instID, wx, wy
						end
					end
				end
			end
		end
		return nil
	end

	local function MinimapViewRadius(mm)
		if C_Minimap and type(C_Minimap.GetViewRadius) == "function" then
			local radius = C_Minimap.GetViewRadius()
			if IsFiniteNumber(radius) and radius > 0 then
				return radius
			end
		end
		local zoom = mm and type(mm.GetZoom) == "function" and mm:GetZoom() or 0
		local indoors = type(IsIndoors) == "function" and IsIndoors() == true
		local tbl = indoors and INDOOR_RADII or OUTDOOR_RADII
		return tbl[zoom] or tbl[0] or 233.33333
	end

	local function IsRotateMinimap()
		if type(GetCVarBool) == "function" then
			return GetCVarBool("rotateMinimap") == true
		end
		if type(GetCVar) == "function" then
			return GetCVar("rotateMinimap") == "1"
		end
		return false
	end

	local function IsInsideMinimap(nx, ny)
		local shape = type(_G.GetMinimapShape) == "function" and _G.GetMinimapShape() or "ROUND"
		if shape == "SQUARE" then
			return math.abs(nx) <= MAX_EDGE and math.abs(ny) <= MAX_EDGE
		end
		return (nx * nx + ny * ny) <= (MAX_EDGE * MAX_EDGE)
	end

	local function RebuildIndex()
		byInstance = {}
		indexDirty = false
		local getVendors = FR.WorldMapPins and (FR.WorldMapPins.GetPinVendors or FR.WorldMapPins.GetVendors)
		if type(getVendors) ~= "function" then return end
		local vendors = getVendors()
		if not vendors then return end
		for _, vendor in pairs(vendors) do
			if vendor.loc and vendor.recipes and #vendor.recipes > 0 then
				local instID, north, west = VendorWorldPos(vendor.loc)
				if instID ~= nil then
					local list = byInstance[instID]
					if not list then
						list = {}
						byInstance[instID] = list
					end
					list[#list + 1] = {
						vendor = vendor,
						pinData = { isCluster = false, vendor = vendor },
						north = north,
						west = west,
					}
				end
			end
		end
		for _, list in pairs(byInstance) do
			table.sort(list, function(a, b)
				if a.vendor.name ~= b.vendor.name then return a.vendor.name < b.vendor.name end
				return a.vendor.npcID < b.vendor.npcID
			end)
		end
	end

	local function AcquirePin()
		local pin = table.remove(pinPool)
		if not pin then
			pin = CreateFrame("Button", nil, overlay)
			FR.WorldMapPins.CreatePinVisuals(pin, PIN_SIZE, false)
			pin._hideClickHint = true
			pin:SetScript("OnEnter", function(self)
				-- Anchor to the stationary cursor (matching Questie) so the tooltip
				-- does not slide/jitter while the hovered minimap pin moves.
				FR.WorldMapPins.ShowPinTooltip(self, "ANCHOR_CURSOR")
			end)
			pin:SetScript("OnLeave", function(self)
				FR.WorldMapPins.HidePinTooltip(self)
			end)
			pin:SetScript("OnClick", function(self, button)
				FR.WorldMapPins.OnPinClick(self, button)
			end)
		end
		return pin
	end

	local function ReleasePin(npcID, pin)
		if activeByNpc[npcID] then
			activeByNpc[npcID] = nil
			activeCount = activeCount - 1
		end
		if FR.WorldMapPins and FR.WorldMapPins.HidePinTooltip then
			FR.WorldMapPins.HidePinTooltip(pin)
		end
		pin.data = nil
		pin._gen = nil
		pin._lastX = nil
		pin._lastY = nil
		pin._lastScale = nil
		pin:Hide()
		pinPool[#pinPool + 1] = pin
	end

	local function ReleaseAllPins()
		if activeCount == 0 then return end
		local n = 0
		for npcID, pin in pairs(activeByNpc) do
			n = n + 1
			staleList[n] = npcID
		end
		for i = 1, n do
			local npcID = staleList[i]
			staleList[i] = nil
			local pin = activeByNpc[npcID]
			if pin then ReleasePin(npcID, pin) end
		end
	end

	local function ResetLastState()
		lastInst, lastNorth, lastWest, lastFacing, lastRadius, lastW, lastH, lastRotate, lastScale = nil, nil, nil, nil, nil, nil, nil, nil, nil
	end

	-- Adaptive update loop: smooth tracking (up to 60 Hz) while moving/rotating with
	-- visible pins, 10 Hz when idle or away from vendors, and stopped in vendor-free instances.
	local function OnOverlayUpdate(_, elapsed)
		updateElapsed = updateElapsed + (elapsed or 0)
		local now = type(GetTime) == "function" and GetTime() or 0
		local interval = (activeCount > 0 and now < movingUntil) and MOVING_INTERVAL or IDLE_INTERVAL
		if updateElapsed < interval then return end
		updateElapsed = 0
		M.Refresh(false)
	end

	local function SyncUpdateLoop(active)
		if not overlay or loopActive == active then return end
		loopActive = active
		updateElapsed = 0
		if active then
			overlay:Show()
			overlay:SetScript("OnUpdate", OnOverlayUpdate)
		else
			overlay:SetScript("OnUpdate", nil)
			overlay:Hide()
		end
	end

	local function EnsureOverlay()
		local mm = _G.Minimap
		if not mm then return false end
		local targetLevel = (mm.GetFrameLevel and mm:GetFrameLevel() or 1) + 5
		if not overlay then
			overlay = CreateFrame("Frame", "ForeverRecipesMinimapOverlay", mm)
			overlay:SetAllPoints(mm)
			overlay:SetFrameLevel(targetLevel)
			overlay:EnableMouse(false)
			overlay:SetScript("OnHide", function(self)
				if loopActive then
					loopActive = false
					updateElapsed = 0
					self:SetScript("OnUpdate", nil)
				end
			end)
			if type(SmartNavigation_MarkFrameIgnored) == "function" and not (InCombatLockdown and InCombatLockdown()) then
				pcall(SmartNavigation_MarkFrameIgnored, overlay)
			end
		elseif overlay.GetFrameLevel and overlay:GetFrameLevel() < targetLevel then
			overlay:SetFrameLevel(targetLevel)
		end
		if not hooked then
			hooked = true
			if type(mm.HookScript) == "function" then
				mm:HookScript("OnShow", function() M.Refresh(true) end)
				mm:HookScript("OnHide", function()
					ReleaseAllPins()
					ResetLastState()
					SyncUpdateLoop(false)
				end)
			end
			if type(mm.SetZoom) == "function" then
				hooksecurefunc(mm, "SetZoom", function()
					if M.IsEnabled() then M.Refresh(true) end
				end)
			end
		end
		return true
	end

	function M.Hook()
		if EnsureOverlay() and _G.Minimap and _G.Minimap:IsVisible() then
			M.Refresh(true)
		end
	end

	function M.Refresh(force)
		if force or not overlay or not hooked then
			if not EnsureOverlay() then return end
		end
		if force then updateElapsed = 0 end
		local mm = _G.Minimap
		if not (mm and mm:IsVisible() and M.IsEnabled()) then
			ReleaseAllPins()
			ResetLastState()
			SyncUpdateLoop(false)
			return
		end
		if indexDirty then
			RebuildIndex()
			force = true
		end

		local pInst, pNorth, pWest = PlayerWorldPos()
		if pInst == nil then
			ReleaseAllPins()
			ResetLastState()
			if not loopActive then SyncUpdateLoop(true) end
			return
		end

		local candidates = byInstance[pInst]
		if not candidates or #candidates == 0 then
			ReleaseAllPins()
			ResetLastState()
			SyncUpdateLoop(false)
			return
		end

		if not loopActive then SyncUpdateLoop(true) end

		local mapW = mm.GetWidth and mm:GetWidth() or 0
		local mapH = mm.GetHeight and mm:GetHeight() or 0
		if mapW <= 0 or mapH <= 0 then
			ReleaseAllPins()
			ResetLastState()
			return
		end

		local viewRadius = MinimapViewRadius(mm)
		local rotate = IsRotateMinimap()
		local facing = 0
		if rotate and type(GetPlayerFacing) == "function" then
			local f = GetPlayerFacing()
			if IsFiniteNumber(f) then facing = f end
		end

		local pinScale = M.GetScale()
		if not force and pInst == lastInst and pNorth == lastNorth and pWest == lastWest
			and facing == lastFacing and viewRadius == lastRadius
			and mapW == lastW and mapH == lastH and rotate == lastRotate and pinScale == lastScale then
			return
		end
		local moved = lastInst == pInst and (pNorth ~= lastNorth or pWest ~= lastWest or facing ~= lastFacing)
		if moved and type(GetTime) == "function" then
			movingUntil = GetTime() + MOVING_HOLD
		end
		lastInst, lastNorth, lastWest = pInst, pNorth, pWest
		lastFacing, lastRadius, lastW, lastH, lastRotate, lastScale = facing, viewRadius, mapW, mapH, rotate, pinScale

		local halfW, halfH = mapW * 0.5, mapH * 0.5
		local maxBound = viewRadius * 1.4
		local cosF, sinF = 1, 0
		if rotate then
			cosF = math.cos(facing)
			sinF = math.sin(facing)
		end

		updateGen = updateGen + 1
		local gen = updateGen
		local seenCount = 0

		for i = 1, #candidates do
			local entry = candidates[i]
			local dNorth = entry.north - pNorth
			local dEast = pWest - entry.west
			if dNorth >= -maxBound and dNorth <= maxBound and dEast >= -maxBound and dEast <= maxBound then
				local rotX, rotY
				if rotate then
					rotX = dEast * cosF + dNorth * sinF
					rotY = -dEast * sinF + dNorth * cosF
				else
					rotX = dEast
					rotY = dNorth
				end
				local nx = rotX / viewRadius
				local ny = rotY / viewRadius
				if IsInsideMinimap(nx, ny) then
					local vendor = entry.vendor
					local pin = activeByNpc[vendor.npcID]
					local isNew = false
					if not pin then
						pin = AcquirePin()
						activeByNpc[vendor.npcID] = pin
						activeCount = activeCount + 1
						isNew = true
					end
					pin._gen = gen
					seenCount = seenCount + 1
					if isNew or force or pin.data ~= entry.pinData then
						pin.data = entry.pinData
						pin:Show()
					end
					if isNew or pin._lastScale ~= pinScale then
						pin._lastScale = pinScale
						pin:SetScale(pinScale)
					end
					local px, py = (nx * halfW) / pinScale, (ny * halfH) / pinScale
					if isNew or pin._lastX ~= px or pin._lastY ~= py then
						pin._lastX, pin._lastY = px, py
						pin:ClearAllPoints()
						pin:SetPoint("CENTER", overlay, "CENTER", px, py)
					end
				end
			end
		end

		if activeCount > seenCount then
			local n = 0
			for npcID, pin in pairs(activeByNpc) do
				if pin._gen ~= gen then
					n = n + 1
					staleList[n] = npcID
				end
			end
			for i = 1, n do
				local npcID = staleList[i]
				staleList[i] = nil
				local pin = activeByNpc[npcID]
				if pin then ReleasePin(npcID, pin) end
			end
		end
	end

	function M.QueueRefresh()
		if refreshQueued then return end
		refreshQueued = true
		C_Timer.After(0, function()
			refreshQueued = false
			M.Refresh(true)
		end)
	end

	-- Exposed for focused unit tests.
	M._GetActivePins = function()
		local list = {}
		for _, pin in pairs(activeByNpc) do
			list[#list + 1] = pin
		end
		table.sort(list, function(a, b)
			local an = a.data and a.data.vendor and a.data.vendor.npcID or 0
			local bn = b.data and b.data.vendor and b.data.vendor.npcID or 0
			return an < bn
		end)
		return list
	end
end
