-- ForeverRecipes | UI/WorldMapButton.lua
-- Mouse shortcut for the World Map and Minimap vendor pin settings.
-- Joins Krowi_WorldMapButtons-1.4 when loaded by another addon (stacking below
-- Blizzard's Map Pin button on the top-left); falls back to the standalone
-- top-right placement when Krowi_WorldMapButtons-1.4 is absent.

local ADDON, ns = ...
local L = ns.L
local FR, F = ns.FR, ns.internal
local worldPins = FR.WorldMapPins
local SIZE, RIGHT_INSET, TOP_INSET, UPDATE_INTERVAL = 32, 4, 44, 0.2
local CIRCLE_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local map, watcher, button, tooltip, krowiButtons
local usingKrowi = false
local lastX, lastY, lastAzerothEnabled, lastContinentEnabled, lastZoneEnabled, lastMinimapEnabled

local function IsGamepadUI()
	return InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()
end

local function DisablePixelSnap(region)
	if not region then return end
	if type(region.SetTexelSnappingBias) == "function" then region:SetTexelSnappingBias(0) end
	if type(region.SetSnapToPixelGrid) == "function" then region:SetSnapToPixelGrid(false) end
end

local function GetKrowiButtons()
	local libStub = _G.LibStub
	if not libStub then return nil end
	local ok, lib = pcall(libStub, "Krowi_WorldMapButtons-1.4", true)
	if ok and type(lib) == "table" and type(lib.Add) == "function" then
		return lib
	end
	return nil
end

local function GetViewportPosition()
	local frame = map:GetCanvasContainer()
	local parentScale = UIParent:GetEffectiveScale()
	local parentLeft, parentBottom = UIParent:GetLeft(), UIParent:GetBottom()
	if not frame or type(frame.GetRect) ~= "function" or type(frame.GetEffectiveScale) ~= "function"
		or type(frame.IsVisible) ~= "function" then return end
	local visible = frame:IsVisible()
	if F.IsSecretValue(visible) or not visible then return end
	local left, bottom, width, height = frame:GetRect()
	local scale = frame:GetEffectiveScale()
	if F.IsSecretValue(left) or F.IsSecretValue(bottom) or F.IsSecretValue(width)
		or F.IsSecretValue(height) or F.IsSecretValue(scale) or F.IsSecretValue(parentScale)
		or F.IsSecretValue(parentLeft) or F.IsSecretValue(parentBottom) then return end
	if type(left) ~= "number" or type(bottom) ~= "number" or type(width) ~= "number"
		or type(height) ~= "number" or type(scale) ~= "number" or type(parentScale) ~= "number"
		or type(parentLeft) ~= "number" or type(parentBottom) ~= "number" then return end
	if scale <= 0 or parentScale <= 0 then return end
	scale = scale / parentScale
	if (width - RIGHT_INSET) * scale < SIZE or (height - TOP_INSET) * scale < SIZE then return end
	return (left + width - RIGHT_INSET) * scale - parentLeft, (bottom + height - TOP_INSET) * scale - parentBottom
end

local function TooltipAnchor()
	if usingKrowi and not (krowiButtons and krowiButtons.AnchorPoint == "TOPRIGHT") then
		return "ANCHOR_RIGHT"
	end
	return "ANCHOR_LEFT"
end

local function ShowTooltip()
	if not (button and tooltip) then return end
	tooltip:SetOwner(button, TooltipAnchor())
	tooltip:SetText("ForeverRecipes: " .. L["Recipe vendor pins"], 1, 0.82, 0)
	tooltip:AddLine(" ")
	local zoneAction = worldPins.IsZonePinsEnabled() and L["hide"] or L["show"]
	local continentAction = worldPins.IsContinentPinsEnabled() and L["hide"] or L["show"]
	local azerothAction = worldPins.IsAzerothPinsEnabled() and L["hide"] or L["show"]
	local minimapAction = FR.MinimapPins.IsEnabled() and L["hide"] or L["show"]
	tooltip:AddLine(ns.Format("|cffffd100Left-click|r to |cff66ccff%s|r Zone map pins.", zoneAction), 1, 1, 1)
	tooltip:AddLine(ns.Format("|cffffd100Right-click|r to |cff66ccff%s|r Minimap pins.", minimapAction), 1, 1, 1)
	tooltip:AddLine(ns.Format("|cffffd100Shift + Left-click|r to |cff66ccff%s|r Continent map pins.", continentAction), 1, 1, 1)
	tooltip:AddLine(ns.Format("|cffffd100Shift + Right-click|r to |cff66ccff%s|r Azeroth map pins.", azerothAction), 1, 1, 1)
	if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(tooltip, 1) end
	tooltip:Show()
end

local function UpdateButton()
	if not (button and button.icon) then return end
	local azerothEnabled = worldPins.IsAzerothPinsEnabled()
	local continentEnabled = worldPins.IsContinentPinsEnabled()
	local zoneEnabled = worldPins.IsZonePinsEnabled()
	local minimapEnabled = FR.MinimapPins.IsEnabled()
	if azerothEnabled == lastAzerothEnabled and continentEnabled == lastContinentEnabled
		and zoneEnabled == lastZoneEnabled and minimapEnabled == lastMinimapEnabled then return end
	lastAzerothEnabled, lastContinentEnabled, lastZoneEnabled, lastMinimapEnabled =
		azerothEnabled, continentEnabled, zoneEnabled, minimapEnabled
	button.icon:SetDesaturated(not (zoneEnabled or continentEnabled or azerothEnabled or minimapEnabled))
	if tooltip and tooltip:IsOwned(button) and tooltip:IsShown() then ShowTooltip() end
end

local function ApplyRoundButtonVisuals(btn)
	btn:SetSize(SIZE, SIZE)
	btn:SetFrameStrata("HIGH")
	btn:EnableMouse(true)

	if type(btn.CreateTexture) == "function" then
		local bg = btn:CreateTexture(nil, "BACKGROUND")
		bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
		bg:SetSize(25, 25)
		bg:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -4)
		btn.background = bg

		local icon = btn:CreateTexture(nil, "ARTWORK")
		icon:SetTexture("Interface\\AddOns\\" .. ADDON .. "\\Icon.png")
		icon:SetTexCoord(0.15, 0.85, 0.15, 0.85)
		icon:SetSize(22, 22)
		icon:SetPoint("TOPLEFT", btn, "TOPLEFT", 6, -5)
		DisablePixelSnap(icon)
		if type(btn.CreateMaskTexture) == "function" and type(icon.AddMaskTexture) == "function" then
			local mask = btn:CreateMaskTexture()
			mask:SetTexture(CIRCLE_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
			mask:SetAllPoints(icon)
			DisablePixelSnap(mask)
			icon:AddMaskTexture(mask)
			btn.iconMask = mask
		end
		btn.icon = icon

		local border = btn:CreateTexture(nil, "OVERLAY")
		border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
		border:SetSize(54, 54)
		border:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
		btn.border = border
	else
		btn:SetNormalTexture("Interface\\AddOns\\" .. ADDON .. "\\Icon.png")
		btn.icon = btn:GetNormalTexture()
	end

	btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
end

local Update

local function SyncKrowiPoints()
	if usingKrowi and krowiButtons and type(krowiButtons.SetPoints) == "function" then
		krowiButtons.SetPoints()
	end
end

local function CreateButton()
	local kButtons = GetKrowiButtons()
	if kButtons then
		button = kButtons:Add(nil, "Button")
		krowiButtons = kButtons
		usingKrowi = true
		button.Refresh = function() Update() end
	else
		button = CreateFrame("Button", nil, UIParent)
		usingKrowi = false
	end

	button:Hide()
	ApplyRoundButtonVisuals(button)
	tooltip = CreateFrame("GameTooltip", "ForeverRecipesMapButtonTooltip", UIParent, "GameTooltipTemplate")
	if F.ConfigureOwnTooltip then F.ConfigureOwnTooltip(tooltip) end
	button:SetScript("OnEnter", ShowTooltip)
	button:SetScript("OnLeave", function() tooltip:Hide() end)
	button:SetScript("OnHide", function() tooltip:Hide() end)
	button:SetScript("OnMouseUp", function(self, mouseButton)
		if not self:IsMouseOver() or not map:IsVisible() or IsGamepadUI() then return end
		local shift = IsShiftKeyDown and IsShiftKeyDown() or false
		if mouseButton == "LeftButton" then
			if shift then
				worldPins.SetContinentPinsEnabled(not worldPins.IsContinentPinsEnabled())
			else
				worldPins.SetZonePinsEnabled(not worldPins.IsZonePinsEnabled())
			end
		elseif mouseButton == "RightButton" then
			if shift then
				worldPins.SetAzerothPinsEnabled(not worldPins.IsAzerothPinsEnabled())
			else
				FR.MinimapPins.SetEnabled(not FR.MinimapPins.IsEnabled())
			end
		else
			return
		end
		UpdateButton()
	end)
end

Update = function()
	if not map then return end
	if IsGamepadUI() then
		if button and button:IsShown() then
			button:Hide()
			SyncKrowiPoints()
		end
		return
	end
	if not map:IsVisible() then
		if button and not usingKrowi and button:IsShown() then
			button:Hide()
		end
		return
	end
	if InCombatLockdown and InCombatLockdown() then return end
	if not button then
		if not GetKrowiButtons() then
			local x = GetViewportPosition()
			if not x then return end
		end
		CreateButton()
	end
	if usingKrowi then
		if watcher and watcher:IsShown() then watcher:Hide() end
		UpdateButton()
		if not button:IsShown() then
			button:Show()
			SyncKrowiPoints()
		end
		return
	end
	local x, y = GetViewportPosition()
	if not x then
		if button then button:Hide() end
		return
	end
	if x ~= lastX or y ~= lastY then
		lastX, lastY = x, y
		button:ClearAllPoints()
		button:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", x, y)
	end
	UpdateButton()
	if not button:IsShown() then button:Show() end
end

FR.WorldMapButton = {}
function FR.WorldMapButton.UpdateState()
	UpdateButton()
end

function FR.WorldMapButton.Hook()
	if map then return end
	local worldMap = _G.WorldMapFrame
	if not worldMap or type(worldMap.GetCanvasContainer) ~= "function" then return end
	map = worldMap
	watcher = CreateFrame("Frame")
	watcher:Hide()
	-- A map addon can move the viewport without resizing it (standalone mode).
	local elapsed = 0
	watcher:SetScript("OnUpdate", function(_, delta)
		elapsed = elapsed + delta
		if elapsed < UPDATE_INTERVAL then return end
		elapsed = 0
		Update()
	end)
	local function OnShow()
		Update()
		if not usingKrowi and not IsGamepadUI() then watcher:Show() end
	end
	map:HookScript("OnShow", OnShow)
	map:HookScript("OnHide", function()
		watcher:Hide()
		if button and not usingKrowi then button:Hide() end
		if tooltip then tooltip:Hide() end
	end)
	if map:IsVisible() then OnShow() end
end
