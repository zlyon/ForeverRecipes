-- ForeverRecipes | Components/FeatureGuide.lua
-- One-time, input-transparent guidance for explicitly highlighted updates.

local ADDON, ns = ...
local FR, F = ns.FR, ns.internal

local Guide = {}
FR.FeatureGuide = Guide

local page, dropdown, currentFeature, olderFeatures, isDialogOpen
local menuRows, sectionKey, sectionRow, sectionText
local arrow, arrowTexture, baseTexCoords, anchor, queued
local CURSOR_ATLAS = "gamepad-largecursor-white"
local nextStep = { filter = "menu", menu = "section", section = "complete" }

local function Progress(feature)
	local guides = ForeverRecipesDB and ForeverRecipesDB.featureGuides
	local stage = feature and guides and guides[feature.id]
	return stage == "options" and "menu" or stage
end

local function ActiveFeature()
	local stage = Progress(currentFeature)
	if nextStep[stage] then return currentFeature, stage end
	if olderFeatures then
		for _, feature in ipairs(olderFeatures) do
			stage = Progress(feature)
			if nextStep[stage] then return feature, stage end
		end
	end
end

local function CanGuide()
	return page:IsVisible() and dropdown:IsVisible()
		and not (InCombatLockdown and InCombatLockdown())
		and not F.IsLinkedView() and not isDialogOpen()
end

local function CreateArrow()
	arrow = CreateFrame("Frame", nil, UIParent)
	arrow:SetFrameStrata("FULLSCREEN_DIALOG")
	arrow:SetFrameLevel(245)
	arrow:SetClampedToScreen(true)
	arrow:EnableMouse(false)
	arrow:Hide()
	arrowTexture = arrow:CreateTexture(nil, "OVERLAY")
	arrowTexture:SetPoint("CENTER", arrow)
	-- Use the Smart Navigation pointer artwork even when its frame has not loaded.
	local atlas
	if C_Texture and C_Texture.GetAtlasInfo then
		if C_Texture.GetAtlasInfo(CURSOR_ATLAS) then
			atlas = CURSOR_ATLAS
		elseif C_Texture.GetAtlasInfo("gamepad-largecursor") then
			atlas = "gamepad-largecursor"
		end
	end
	if atlas then
		arrowTexture:SetAtlas(atlas, false)
		if atlas == CURSOR_ATLAS then
			local color = GAMEPAD_SMARTNAV_CURSOR_COLOR
			if color and color.GetRGBA then
				arrowTexture:SetVertexColor(color:GetRGBA())
			else
				arrowTexture:SetVertexColor(1, 0.86, 0.12, 1)
			end
		end
	else
		F.SetGamepadArrowArt(arrow, arrowTexture)
	end
	baseTexCoords = nil
	if arrowTexture.GetTexCoord then
		local ulx, uly, llx, lly, urx, ury, lrx, lry = arrowTexture:GetTexCoord()
		if ulx and uly and llx and lly and urx and ury and lrx and lry and (ulx ~= lrx or uly ~= lry) then
			baseTexCoords = { ulx, uly, llx, lly, urx, ury, lrx, lry }
		end
	end
	if not baseTexCoords and atlas and C_Texture and C_Texture.GetAtlasInfo then
		local info = C_Texture.GetAtlasInfo(atlas)
		local l, r = info and info.leftTexCoord, info and info.rightTexCoord
		local t, b = info and info.topTexCoord, info and info.bottomTexCoord
		if l and r and t and b and (l ~= r or t ~= b) then
			baseTexCoords = { l, t, l, b, r, t, r, b }
		end
	end

	local pulse = arrowTexture:CreateAnimationGroup()
	pulse:SetLooping("BOUNCE")
	local fade = pulse:CreateAnimation("Alpha")
	fade:SetFromAlpha(1)
	fade:SetToAlpha(0.35)
	fade:SetDuration(0.75)
	fade:SetSmoothing("IN_OUT")
	arrow:SetScript("OnShow", function() pulse:Play() end)
	arrow:SetScript("OnHide", function() pulse:Stop() end)
end

local function LayoutArrow(pointsDown)
	-- Match the tall proportions of the on-screen Gamepad pointer in either orientation.
	local frameWidth, frameHeight = pointsDown and 64 or 30, pointsDown and 40 or 48
	if baseTexCoords and arrowTexture.SetTexCoord then
		local c = baseTexCoords
		if pointsDown then
			arrowTexture:SetTexCoord(c[3], c[4], c[7], c[8], c[1], c[2], c[5], c[6])
		else
			arrowTexture:SetTexCoord(c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8])
		end
	elseif arrowTexture.SetRotation then
		arrowTexture:SetRotation(pointsDown and -math.pi / 2 or 0)
	end
	arrowTexture:SetSize(frameWidth, frameHeight)
	arrow:SetSize(frameWidth, frameHeight)
end

local function Refresh()
	local feature, stage = ActiveFeature()
	local target
	if feature and CanGuide() then
		if stage == "filter" and not menuRows then
			target = dropdown
		elseif stage == "menu" then
			target = menuRows and menuRows[feature.menu]
		elseif stage == "section" and sectionKey == feature.section then
			target = sectionRow
		end
	end
	if not target or not target:IsVisible() then
		if arrow then arrow:Hide() end
		anchor = nil
		return
	end
	if not arrow then CreateArrow() end
	if target ~= anchor then
		anchor = target
		arrow:ClearAllPoints()
		LayoutArrow(stage == "filter")
		if stage == "filter" then
			arrow:SetPoint("BOTTOM", target, "TOP", 0, 0)
		elseif stage == "section" and sectionText then
			arrow:SetPoint("RIGHT", sectionText, "LEFT", -4, 0)
		else
			local gamepad = InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled()
			arrow:SetPoint("RIGHT", target, "LEFT", gamepad and -26 or -4, 0)
		end
	end
	arrow:Show()
end

function Guide.QueueRefresh()
	if queued or (not ActiveFeature() and not anchor) then return end
	-- Professions visibility and initialization hooks can run inside Blizzard's UI code.
	queued = true
	C_Timer.After(0, function()
		queued = false
		Refresh()
	end)
end

function Guide.Attach(craftingPage, filterDropdown, highlightedFeature, legacyFeatures, dialogOpen)
	if not (filterDropdown and (highlightedFeature or legacyFeatures)) then return end
	page, dropdown, isDialogOpen = craftingPage, filterDropdown, dialogOpen
	currentFeature, olderFeatures = highlightedFeature, legacyFeatures
	page:HookScript("OnShow", Guide.QueueRefresh)
	page:HookScript("OnHide", Guide.QueueRefresh)
	dropdown:HookScript("OnShow", Guide.QueueRefresh)
	dropdown:HookScript("OnHide", Guide.QueueRefresh)
	local events = CreateFrame("Frame")
	events:RegisterEvent("PLAYER_REGEN_DISABLED")
	events:RegisterEvent("PLAYER_REGEN_ENABLED")
	events:SetScript("OnEvent", Guide.QueueRefresh)
	Guide.QueueRefresh()
end

function Guide.Start()
	if not currentFeature or Progress(currentFeature) then return end
	ForeverRecipesDB = ForeverRecipesDB or {}
	ForeverRecipesDB.featureGuides = ForeverRecipesDB.featureGuides or {}
	ForeverRecipesDB.featureGuides[currentFeature.id] = "filter"
	Guide.QueueRefresh()
end

function Guide.Reach(stage, key)
	local feature, progress = ActiveFeature()
	if not feature or progress ~= stage or not CanGuide() then return end
	if stage == "menu" and key ~= feature.menu then return end
	if stage == "section" and key ~= feature.section then return end
	ForeverRecipesDB.featureGuides[feature.id] = (stage == "menu" and not feature.section) and "complete" or nextStep[stage]
	Guide.QueueRefresh()
end

function Guide.IsActiveSection(key)
	local feature = ActiveFeature()
	return feature ~= nil and feature.section == key
end

function Guide.SetMenuTargets(rows, key, section, text)
	menuRows, sectionKey, sectionRow, sectionText = rows, key, section, text
	Guide.QueueRefresh()
end
