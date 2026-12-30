-- ForeverRecipes | UI/Favorites.lua
-- Unified Favorites support (FR.Favorites) for learned and unlearned recipes,
-- detail-pane favorite button, and Gamepad favorite toggle.

local ADDON, ns = ...
local L = ns.L
local FR, S, F = ns.FR, ns.state, ns.internal

FR.Favorites = {}
function FR.Favorites.Editable()
	return not F.IsLinkedView() and (not Professions or not Professions.InLocalCraftingMode or Professions.InLocalCraftingMode())
end

function FR.Favorites.Store(create)
	local guid = UnitGUID and UnitGUID("player")
	if not guid or F.IsSecretValue(guid) then return end
	if create then
		ForeverRecipesDB = ForeverRecipesDB or {}
		ForeverRecipesDB.recipeFavorites = ForeverRecipesDB.recipeFavorites or {}
		ForeverRecipesDB.recipeFavorites[guid] = ForeverRecipesDB.recipeFavorites[guid] or {}
	end
	return ForeverRecipesDB and ForeverRecipesDB.recipeFavorites and ForeverRecipesDB.recipeFavorites[guid]
end

function FR.Favorites.Native(id)
	if type(C_TradeSkillUI.IsRecipeFavorite) ~= "function" then return false end
	local ok, value = pcall(C_TradeSkillUI.IsRecipeFavorite, id)
	return ok and value == true
end

function FR.Favorites.SetNative(id, value)
	if type(C_TradeSkillUI.SetRecipeFavorite) ~= "function" then return end
	FR.Favorites.settingNative = true
	pcall(C_TradeSkillUI.SetRecipeFavorite, id, value)
	FR.Favorites.settingNative = nil
end

function FR.Favorites.QueueRefresh()
	if FR.Favorites.queued or FR.Favorites.settingNative then return end
	FR.Favorites.queued = true
	C_Timer.After(0, function()
		FR.Favorites.queued = nil
		local scroll = FR.page and FR.page.RecipeList.ScrollBox
		local position = FR.Rebuild and scroll and scroll.GetScrollPercentage and scroll:GetScrollPercentage()
		if FR.Rebuild then FR.Rebuild() end
		FR.Favorites.RefreshDetails()
		if position and scroll.SetScrollPercentage then scroll:SetScrollPercentage(position) end
	end)
end

function FR.Favorites.IsFavorite(info)
	if not info then return false end
	if not FR.Favorites.Editable() then
		if info.isForeverRecipes then return false end
		return info.favorite == true
	end
	local store = FR.Favorites.Store(false)
	local saved = store and store[info.recipeID] == true
	local favorite = FR.Favorites.Native(info.recipeID)
	if saved and info.learned and not favorite and type(C_TradeSkillUI.SetRecipeFavorite) == "function" then
		FR.Favorites.SetNative(info.recipeID, true)
		favorite = FR.Favorites.Native(info.recipeID)
	end
	if favorite and saved then store[info.recipeID] = nil end
	return favorite or saved or false
end

function FR.Favorites.Sync(info)
	local fav = FR.Favorites.IsFavorite(info)
	-- Never mutate Blizzard's native recipeInfo tables (would taint SchematicForm:Init -> reagent slots).
	if info and info.isForeverRecipes then
		info.favorite = fav
	end
	return fav
end

local function UpdateGamepadFavoriteVisual(gpBtn, isFav)
	if not gpBtn or not gpBtn.icon then return end
	local atlas = isFav and "auctionhouse-icon-favorite" or "auctionhouse-icon-favorite-off"
	gpBtn.frAtlas = atlas
	if gpBtn.icon.SetAtlas then
		gpBtn.icon:SetAtlas(atlas, false)
	else
		gpBtn.icon:SetTexture("Interface\\Common\\ReputationStar")
	end
	gpBtn.icon:SetAlpha(1)
	if gpBtn.SyncHighlight then gpBtn:SyncHighlight() end
end

function FR.GetGamepadOutputButton(page)
	local form = page and page.SchematicForm
	local outputIcon = form and form.OutputIcon
	if not outputIcon then return nil end
	local isGamepad = InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()
	if not isGamepad then return nil end
	if FR.GatheringPanel and FR.GatheringPanel.Selected and FR.GatheringPanel.Selected() then
		if FR.gamepadOutputHit then FR.gamepadOutputHit:Hide() end
		return nil
	end
	if S.panel and S.panel:IsShown() then
		if FR.gamepadOutputHit then FR.gamepadOutputHit:Hide() end
		return S.panel.icon and S.panel.icon:IsShown() and S.panel.icon or nil
	end
	local inCombat = InCombatLockdown and InCombatLockdown()
	if not inCombat and type(SmartNavigation_MarkFrameIgnored) == "function" then
		pcall(SmartNavigation_MarkFrameIgnored, outputIcon)
	end
	local gpOut = FR.gamepadOutputHit
	if not gpOut then
		gpOut = CreateFrame("Button", nil, form)
		gpOut:SetAllPoints(outputIcon)
		gpOut:SetFrameLevel((outputIcon:GetFrameLevel() or 1) + 2)
		gpOut:EnableMouse(true)
		gpOut:RegisterForClicks("LeftButtonUp")
		local hl = gpOut:CreateTexture(nil, "HIGHLIGHT")
		hl:SetAllPoints(gpOut)
		hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
		hl:SetBlendMode("ADD")
		hl:SetVertexColor(1, 0.85, 0.2, 0.5)
		gpOut:SetScript("OnEnter", function()
			local enter = outputIcon:GetScript("OnEnter")
			if enter then pcall(enter, outputIcon) end
		end)
		gpOut:SetScript("OnLeave", function()
			local leave = outputIcon:GetScript("OnLeave")
			if leave then pcall(leave, outputIcon)
			elseif GameTooltip_Hide then GameTooltip_Hide()
			elseif GameTooltip then GameTooltip:Hide() end
		end)
		gpOut:SetScript("OnClick", function(_, mouseButton)
			local click = outputIcon:GetScript("OnClick")
			if click then pcall(click, outputIcon, mouseButton) end
		end)
		outputIcon:HookScript("OnShow", function() gpOut:Show() end)
		outputIcon:HookScript("OnHide", function() gpOut:Hide() end)
		gpOut:SetShown(outputIcon:IsShown())
		FR.gamepadOutputHit = gpOut
		if not inCombat then
			if F.RefreshProfessionsSmartNav then
				F.RefreshProfessionsSmartNav()
			elseif _G.SmartNavigation and type(_G.SmartNavigation.RefreshButtonGroups) == "function"
				and _G.ProfessionsFrame and _G.ProfessionsFrame:IsVisible() then
				pcall(_G.SmartNavigation.RefreshButtonGroups, _G.SmartNavigation, _G.ProfessionsFrame)
			end
		end
	else
		gpOut:SetShown(outputIcon:IsShown())
	end
	return gpOut
end

local function GetGamepadFavoriteButton(page, form)
	local gpBtn = FR.Favorites.gamepadButton
	if gpBtn then return gpBtn end
	gpBtn = CreateFrame("Button", nil, page)
	gpBtn:SetSize(20, 18)
	gpBtn:SetFrameLevel((form and form:GetFrameLevel() or 10) + 10)
	gpBtn:EnableMouse(true)
	gpBtn:RegisterForClicks("LeftButtonUp")
	local focusBg = gpBtn:CreateTexture(nil, "BACKGROUND")
	focusBg:SetPoint("TOPLEFT", -3, 3)
	focusBg:SetPoint("BOTTOMRIGHT", 3, -3)
	focusBg:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
	focusBg:SetBlendMode("ADD")
	focusBg:SetVertexColor(1, 0.85, 0.2, 0.75)
	focusBg:Hide()
	gpBtn.focusBg = focusBg
	local hl = gpBtn:CreateTexture(nil, "HIGHLIGHT")
	hl:SetSize(20, 18)
	hl:SetPoint("CENTER", 0, 0)
	if hl.SetAtlas then
		hl:SetAtlas("auctionhouse-icon-favorite", false)
	else
		hl:SetTexture("Interface\\Common\\ReputationStar")
	end
	hl:SetBlendMode("ADD")
	hl:SetAlpha(0.35)
	gpBtn.hl = hl
	local icon = gpBtn:CreateTexture(nil, "ARTWORK")
	icon:SetSize(20, 18)
	icon:SetPoint("CENTER", 0, 0)
	gpBtn.icon = icon
	local function IsGamepadMode()
		return InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()
	end
	local function SyncFavoriteHighlight(self)
		if not self.hl then return end
		if IsGamepadMode() then
			self.hl:ClearAllPoints()
			self.hl:SetPoint("TOPLEFT", -3, 3)
			self.hl:SetPoint("BOTTOMRIGHT", 3, -3)
			self.hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
			self.hl:SetBlendMode("ADD")
			self.hl:SetVertexColor(1, 0.85, 0.2, 0.55)
		else
			self.hl:ClearAllPoints()
			self.hl:SetSize(20, 18)
			self.hl:SetPoint("CENTER", 0, 0)
			if self.hl.SetAtlas then
				self.hl:SetAtlas(self.frAtlas or "auctionhouse-icon-favorite-off", false)
			else
				self.hl:SetTexture("Interface\\Common\\ReputationStar")
			end
			self.hl:SetBlendMode("ADD")
			self.hl:SetVertexColor(1, 1, 1, 0.4)
		end
	end
	gpBtn.SyncHighlight = SyncFavoriteHighlight
	local function ShowFavTooltip(self)
		if self.focusBg then self.focusBg:SetShown(IsGamepadMode()) end
		local info = self.frRecipe
		if not info then return end
		local tip = F.OwnTooltip(self, "ANCHOR_RIGHT")
		if not tip then return end
		local fav = FR.Favorites.Sync(info)
		local text = fav and (BATTLE_PET_UNFAVORITE or L["Unfavorite"]) or (BATTLE_PET_FAVORITE or L["Favorite"])
		tip:SetText(text, 1, 1, 1)
		if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(tip, 1) end
		tip:Show()
	end
	local function ToggleFav(self)
		local info = self.frRecipe
		if not info or not FR.Favorites.Editable() then return end
		FR.Favorites.Toggle(info)
		local fav = FR.Favorites.Sync(info)
		UpdateGamepadFavoriteVisual(self, fav == true)
		if PlaySound and SOUNDKIT and SOUNDKIT.UI_PROFESSION_TRACK_RECIPE_CHECKBOX then
			PlaySound(SOUNDKIT.UI_PROFESSION_TRACK_RECIPE_CHECKBOX)
		end
		local tip = F.GetOwnTooltip()
		if tip and tip.IsOwned and tip:IsOwned(self) then ShowFavTooltip(self) end
	end
	gpBtn:SetScript("OnEnter", ShowFavTooltip)
	gpBtn:SetScript("OnLeave", function(self)
		if self.focusBg then self.focusBg:Hide() end
		F.HideOwnTooltip(self)
	end)
	gpBtn:SetScript("OnClick", ToggleFav)
	gpBtn.OnSmartNavClick = function(self)
		ToggleFav(self)
		return true
	end
	gpBtn:Hide()
	FR.Favorites.gamepadButton = gpBtn
	return gpBtn
end

local function CanTrackGamepadRecipe(recipe)
	if not recipe or not recipe.recipeID or F.IsLinkedView() then return false end
	if not (C_TradeSkillUI and type(C_TradeSkillUI.IsRecipeTracked) == "function" and type(C_TradeSkillUI.SetRecipeTracked) == "function") then
		return false
	end
	if Professions and type(Professions.CanTrackRecipe) == "function" then
		local ok, canTrack = pcall(Professions.CanTrackRecipe, recipe)
		if ok then return canTrack == true end
	end
	return recipe.learned == true
end

local function IsGamepadRecipeTracked(recipeID)
	if not recipeID or not (C_TradeSkillUI and type(C_TradeSkillUI.IsRecipeTracked) == "function") then return false end
	local ok, tracked = pcall(C_TradeSkillUI.IsRecipeTracked, recipeID, false)
	return ok and tracked == true
end

local function GetNativeTrackCheckbox(form)
	return form and (form.TrackRecipeCheckBox or form.TrackRecipeCheckbox)
end

local function GetNativeTrackText(cb)
	if not cb then return nil end
	local src = cb.text or cb.Text or (cb.GetFontString and cb:GetFontString())
	if src then return src end
	if cb.GetRegions then
		for _, reg in ipairs({ cb:GetRegions() }) do
			if reg and reg.IsObjectType and reg:IsObjectType("FontString") then
				return reg
			end
		end
	end
	return nil
end

local function CopyNativeTrackTexture(dst, src, srcParent, dstParent)
	if not (dst and src) then return false end
	local atlas = src.GetAtlas and src:GetAtlas()
	if atlas and atlas ~= "" then
		dst:SetAtlas(atlas, false)
	else
		local tex = src.GetTexture and src:GetTexture()
		if not tex then return false end
		dst:SetTexture(tex)
		if src.GetTexCoord then
			local ulx, uly, llx, lly, urx, ury, lrx, lry = src:GetTexCoord()
			if ulx and lry then dst:SetTexCoord(ulx, uly, llx, lly, urx, ury, lrx, lry) end
		end
	end
	if src.GetBlendMode and dst.SetBlendMode then
		local mode = src:GetBlendMode()
		if mode then dst:SetBlendMode(mode) end
	end
	if src.GetVertexColor and dst.SetVertexColor then
		local r, g, b, a = src:GetVertexColor()
		if r and g and b then dst:SetVertexColor(r, g, b, a or 1) end
	end
	if src.GetAlpha and dst.SetAlpha then
		dst:SetAlpha(src:GetAlpha() or 1)
	end
	if src.GetSize and dst.SetSize then
		local w, h = src:GetSize()
		if w and h and w > 0 and h > 0 then dst:SetSize(w, h) end
	end
	dst:ClearAllPoints()
	local copied = 0
	local n = src.GetNumPoints and src:GetNumPoints() or 0
	for i = 1, n do
		local pt, relTo, relPt, x, y = src:GetPoint(i)
		if pt and (relTo == srcParent or relTo == nil) then
			dst:SetPoint(pt, dstParent, relPt or pt, x or 0, y or 0)
			copied = copied + 1
		end
	end
	if copied == 0 then dst:SetAllPoints(dstParent) end
	return true
end

local function UpdateGamepadTrackVisual(gpTrack, tracked)
	if not gpTrack then return end
	if gpTrack.SetChecked then
		gpTrack:SetChecked(tracked == true)
	elseif gpTrack.chkTex then
		gpTrack.chkTex:SetShown(tracked == true)
	end
end

local function CopyNativeTrackFont(label, form)
	local cb = GetNativeTrackCheckbox(form)
	local src = GetNativeTrackText(cb)
	if src and src.GetFont then
		local fontPath, fontHeight, fontFlags = src:GetFont()
		if fontPath and fontHeight then
			label:SetFont(fontPath, fontHeight, fontFlags)
			return
		end
	end
	if src and src.GetFontObject then
		local obj = src:GetFontObject()
		if obj then label:SetFontObject(obj) end
	end
end

local function RestoreTrackLabelColor(gpTrack)
	if not (gpTrack and gpTrack.label) then return end
	local c = gpTrack.baseColor
	if c then
		gpTrack.label:SetTextColor(c[1], c[2], c[3], c[4] or 1)
	else
		gpTrack.label:SetTextColor(0.85, 0.85, 0.85, 1)
	end
end

local function SyncNativeTrackButton(gpTrack, form, anchorFrame, isGamepad)
	if not gpTrack then return end
	local cb = GetNativeTrackCheckbox(form)
	local src = GetNativeTrackText(cb)
	gpTrack.frIsGamepad = isGamepad == true

	if cb then
		if cb.GetSize then
			local w, h = cb:GetSize()
			if w and h and w > 0 and h > 0 then gpTrack:SetSize(w, h) end
		end
		if not gpTrack.nativeArtSynced then
			local srcNorm = cb.GetNormalTexture and cb:GetNormalTexture()
			if srcNorm and CopyNativeTrackTexture(gpTrack.normTex, srcNorm, cb, gpTrack) then
				gpTrack.nativeArtSynced = true
				local srcPushed = cb.GetPushedTexture and cb:GetPushedTexture()
				if srcPushed and gpTrack.pushedTex then
					CopyNativeTrackTexture(gpTrack.pushedTex, srcPushed, cb, gpTrack)
				elseif gpTrack.pushedTex then
					gpTrack.pushedTex:SetTexture(nil)
				end
				local srcHl = cb.GetHighlightTexture and cb:GetHighlightTexture()
				if srcHl and gpTrack.hlTex and CopyNativeTrackTexture(gpTrack.hlTex, srcHl, cb, gpTrack) then
					gpTrack.nativeHlAlpha = (srcHl.GetAlpha and srcHl:GetAlpha()) or 1
				end
				local srcChk = cb.GetCheckedTexture and cb:GetCheckedTexture()
				if srcChk and gpTrack.chkTex then
					CopyNativeTrackTexture(gpTrack.chkTex, srcChk, cb, gpTrack)
				end
			end
		end
	end

	if gpTrack.hlTex then
		gpTrack.hlTex:SetAlpha(isGamepad and 0 or (gpTrack.nativeHlAlpha or 0.45))
	end
	if not isGamepad and gpTrack.focusBg then
		gpTrack.focusBg:Hide()
	end

	local label = gpTrack.label
	CopyNativeTrackFont(label, form)
	local nativeText = src and src.GetText and src:GetText()
	label:SetText((nativeText and nativeText ~= "") and nativeText or (PROFESSIONS_TRACK_RECIPE or L["Track Recipe"]))
	if src and src.GetTextColor and (not cb or not cb.IsEnabled or cb:IsEnabled()) then
		local r, g, b, a = src:GetTextColor()
		if r and g and b then gpTrack.baseColor = { r, g, b, a or 1 } end
	end
	if src and src.GetShadowOffset and label.SetShadowOffset then
		local sx, sy = src:GetShadowOffset()
		if sx and sy then label:SetShadowOffset(sx, sy) end
	end
	if src and src.GetShadowColor and label.SetShadowColor then
		local sr, sg, sb, sa = src:GetShadowColor()
		if sr and sg and sb then label:SetShadowColor(sr, sg, sb, sa or 1) end
	end
	if not gpTrack.frHovered then RestoreTrackLabelColor(gpTrack) end

	local labelOnRight, labelGap = true, 5
	label:ClearAllPoints()
	local copiedLabelPoint = false
	if src and src.GetPoint and src.GetNumPoints and src:GetNumPoints() > 0 then
		local pt, relTo, relPt, x, y = src:GetPoint(1)
		if pt and (relTo == cb or relTo == nil) then
			label:SetPoint(pt, gpTrack, relPt or pt, x or 0, y or 0)
			if src.GetJustifyH and label.SetJustifyH then
				local jh = src:GetJustifyH()
				if jh then label:SetJustifyH(jh) end
			end
			labelOnRight = (relPt or ""):find("LEFT", 1, true) == nil
			labelGap = x or 0
			copiedLabelPoint = true
		end
	end
	if not copiedLabelPoint then
		label:SetJustifyH("LEFT")
		label:SetPoint("LEFT", gpTrack, "RIGHT", 5, 0)
	end

	local textW = math.ceil((label.GetUnboundedStringWidth and label:GetUnboundedStringWidth()) or label:GetStringWidth() or 70)
	local pad = textW + math.abs(labelGap) + 4
	if labelOnRight then
		if gpTrack.SetHitRectInsets then gpTrack:SetHitRectInsets(0, -pad, 0, 0) end
		if gpTrack.focusBg then
			gpTrack.focusBg:ClearAllPoints()
			gpTrack.focusBg:SetPoint("TOPLEFT", gpTrack, "TOPLEFT", -4, 3)
			gpTrack.focusBg:SetPoint("BOTTOMRIGHT", gpTrack, "BOTTOMRIGHT", pad + 2, -3)
		end
	else
		if gpTrack.SetHitRectInsets then gpTrack:SetHitRectInsets(-pad, 0, 0, 0) end
		if gpTrack.focusBg then
			gpTrack.focusBg:ClearAllPoints()
			gpTrack.focusBg:SetPoint("TOPLEFT", gpTrack, "TOPLEFT", -(pad + 2), 3)
			gpTrack.focusBg:SetPoint("BOTTOMRIGHT", gpTrack, "BOTTOMRIGHT", 4, -3)
		end
	end
	gpTrack.labelOnRight = labelOnRight
	gpTrack.rightEdgeOffset = labelOnRight and (textW + math.abs(labelGap)) or 0

	local target = anchorFrame or form
	if target then
		gpTrack:ClearAllPoints()
		local placed = false
		if cb and cb.GetNumPoints and cb:GetNumPoints() > 0 then
			local pt, relTo, relPt, x, y = cb:GetPoint(1)
			if pt and relTo == form then
				gpTrack:SetPoint(pt, target, relPt or pt, x or 0, y or 0)
				placed = true
			end
		end
		if not placed and cb and form and cb.GetRight and cb.GetBottom and form.GetRight and form.GetBottom then
			local cr, cbBot, fr, fBot = cb:GetRight(), cb:GetBottom(), form:GetRight(), form:GetBottom()
			if cr and cbBot and fr and fBot then
				gpTrack:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", cr - fr, cbBot - fBot)
				placed = true
			end
		end
		if not placed then
			local fallbackX = labelOnRight and -(pad + 18) or -18
			gpTrack:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", fallbackX, 14)
		end
	end
end

local function GetGamepadTrackButton(page, form)
	local gpTrack = FR.Favorites.gamepadTrackButton
	if gpTrack then return gpTrack end
	local ok, created = pcall(CreateFrame, "CheckButton", nil, page)
	gpTrack = (ok and created) or CreateFrame("Button", nil, page)
	gpTrack:SetFrameLevel((form and form:GetFrameLevel() or 10) + 10)
	gpTrack:SetSize(24, 24)
	gpTrack:EnableMouse(true)
	gpTrack:RegisterForClicks("LeftButtonUp")

	local focusBg = gpTrack:CreateTexture(nil, "BACKGROUND")
	focusBg:SetPoint("TOPLEFT", -4, 3)
	focusBg:SetPoint("BOTTOMRIGHT", 4, -3)
	focusBg:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
	focusBg:SetBlendMode("ADD")
	focusBg:SetVertexColor(1, 0.85, 0.2, 0.75)
	focusBg:Hide()
	gpTrack.focusBg = focusBg

	local normTex = gpTrack:CreateTexture(nil, "ARTWORK")
	normTex:SetSize(20, 20)
	normTex:SetPoint("CENTER")
	if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("checkbox-minimal") then
		normTex:SetAtlas("checkbox-minimal", false)
	else
		normTex:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
	end
	if gpTrack.SetNormalTexture then gpTrack:SetNormalTexture(normTex) end
	gpTrack.normTex = normTex

	local pushedTex = gpTrack:CreateTexture(nil, "ARTWORK")
	pushedTex:SetAllPoints(normTex)
	if gpTrack.SetPushedTexture then gpTrack:SetPushedTexture(pushedTex) end
	gpTrack.pushedTex = pushedTex

	local hlTex = gpTrack:CreateTexture(nil, "HIGHLIGHT")
	hlTex:SetAllPoints(normTex)
	hlTex:SetTexture("Interface\\Buttons\\UI-CheckBox-Highlight")
	hlTex:SetBlendMode("ADD")
	gpTrack.nativeHlAlpha = 0.45
	if gpTrack.SetHighlightTexture then gpTrack:SetHighlightTexture(hlTex) end
	gpTrack.hlTex = hlTex

	local chkTex = gpTrack:CreateTexture(nil, "OVERLAY")
	chkTex:SetSize(16, 16)
	chkTex:SetPoint("CENTER", normTex, "CENTER", 0, 0)
	if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("checkmark-minimal") then
		chkTex:SetAtlas("checkmark-minimal", false)
	elseif C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("common-dropdown-tick") then
		chkTex:SetAtlas("common-dropdown-tick", false)
		chkTex:SetVertexColor(1, 0.82, 0, 1)
	else
		chkTex:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
		chkTex:SetVertexColor(1, 0.82, 0, 1)
	end
	if gpTrack.SetCheckedTexture then
		gpTrack:SetCheckedTexture(chkTex)
	else
		chkTex:Hide()
	end
	gpTrack.chkTex = chkTex

	local label = gpTrack:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	label:SetPoint("LEFT", gpTrack, "RIGHT", 5, 0)
	label:SetJustifyH("LEFT")
	label:SetText(PROFESSIONS_TRACK_RECIPE or L["Track Recipe"])
	label:SetTextColor(0.85, 0.85, 0.85, 1)
	gpTrack.label = label

	local function ShowTrackTooltip(self)
		self.frHovered = true
		if not self.frIsGamepad then return end
		if self.focusBg then self.focusBg:Show() end
		if self.label then self.label:SetTextColor(1, 1, 1, 1) end
		local info = self.frRecipe
		if not info then return end
		local tip = F.OwnTooltip(self, "ANCHOR_RIGHT")
		if not tip then return end
		local tracked = IsGamepadRecipeTracked(info.recipeID)
		tip:SetText(L["Track Recipe"], 1, 0.82, 0)
		tip:AddLine(tracked and L["Click to stop tracking this recipe's reagents."] or L["Track this recipe's reagents in your objective tracker."], 1, 1, 1, true)
		if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(tip, 1) end
		tip:Show()
	end
	local function ToggleTrack(self)
		local info = self.frRecipe
		if not info or not CanTrackGamepadRecipe(info) then
			UpdateGamepadTrackVisual(self, info and IsGamepadRecipeTracked(info.recipeID) or false)
			return
		end
		local tracked = IsGamepadRecipeTracked(info.recipeID)
		pcall(C_TradeSkillUI.SetRecipeTracked, info.recipeID, not tracked, false)
		UpdateGamepadTrackVisual(self, IsGamepadRecipeTracked(info.recipeID))
		if PlaySound and SOUNDKIT and SOUNDKIT.UI_PROFESSION_TRACK_RECIPE_CHECKBOX then
			PlaySound(SOUNDKIT.UI_PROFESSION_TRACK_RECIPE_CHECKBOX)
		end
		local tip = F.GetOwnTooltip()
		if tip and tip.IsOwned and tip:IsOwned(self) then ShowTrackTooltip(self) end
	end
	gpTrack:SetScript("OnEnter", ShowTrackTooltip)
	gpTrack:SetScript("OnLeave", function(self)
		self.frHovered = false
		if self.focusBg then self.focusBg:Hide() end
		RestoreTrackLabelColor(self)
		F.HideOwnTooltip(self)
	end)
	gpTrack:SetScript("OnClick", ToggleTrack)
	gpTrack.OnSmartNavClick = function(self)
		ToggleTrack(self)
		return true
	end
	gpTrack:Hide()
	FR.Favorites.gamepadTrackButton = gpTrack
	return gpTrack
end

local pendingChatLink, pendingChatLinkTime, chatActivateHooked

local function FlushPendingChatLink(editBox)
	if not pendingChatLink then return end
	if GetTime and pendingChatLinkTime and (GetTime() - pendingChatLinkTime) > 60 then
		pendingChatLink, pendingChatLinkTime = nil, nil
		return
	end
	local link = pendingChatLink
	pendingChatLink, pendingChatLinkTime = nil, nil
	if C_Timer and C_Timer.After then
		C_Timer.After(0, function()
			local box = editBox
				or (ChatFrameUtil and ChatFrameUtil.GetActiveWindow and ChatFrameUtil.GetActiveWindow())
				or (ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow())
				or _G.ChatFrame1EditBox
			if box and box.HasFocus and box:HasFocus() and box.Insert then
				box:Insert(link)
			end
		end)
	end
end

local function EnsureChatLinkHook()
	if chatActivateHooked then return end
	chatActivateHooked = true
	-- Pure post-hooks: Blizzard's secure OPENCHAT -> ActivateChat -> SetGamepadFocus
	-- finishes completely before we insert the queued recipe link on the next tick.
	if type(hooksecurefunc) == "function" then
		if ChatFrameUtil and type(ChatFrameUtil.ActivateChat) == "function" then
			hooksecurefunc(ChatFrameUtil, "ActivateChat", FlushPendingChatLink)
		end
		if type(ChatEdit_ActivateChat) == "function" then
			hooksecurefunc("ChatEdit_ActivateChat", FlushPendingChatLink)
		end
	end
	local eb = _G.ChatFrame1EditBox
	if eb and eb.HookScript then
		eb:HookScript("OnEditFocusGained", FlushPendingChatLink)
	end
end

local function GetGamepadLinkButton(page, form)
	local gpLink = FR.Favorites.gamepadLinkButton
	if gpLink then return gpLink end
	gpLink = CreateFrame("Button", nil, page)
	gpLink:SetFrameLevel((form and form:GetFrameLevel() or 10) + 10)
	gpLink:EnableMouse(true)
	gpLink:RegisterForClicks("LeftButtonUp")
	local focusBg = gpLink:CreateTexture(nil, "BACKGROUND")
	focusBg:SetPoint("TOPLEFT", -4, 3)
	focusBg:SetPoint("BOTTOMRIGHT", 4, -3)
	focusBg:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
	focusBg:SetBlendMode("ADD")
	focusBg:SetVertexColor(1, 0.85, 0.2, 0.75)
	focusBg:Hide()
	gpLink.focusBg = focusBg
	local hl = gpLink:CreateTexture(nil, "HIGHLIGHT")
	hl:SetPoint("TOPLEFT", -4, 3)
	hl:SetPoint("BOTTOMRIGHT", 4, -3)
	hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
	hl:SetBlendMode("ADD")
	hl:SetVertexColor(1, 0.85, 0.2, 0.55)
	local label = gpLink:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	CopyNativeTrackFont(label, form)
	label:SetPoint("RIGHT", gpLink, "RIGHT", -2, 0)
	label:SetJustifyH("RIGHT")
	label:SetText(LINK_RECIPE or L["Link Recipe"])
	label:SetTextColor(0.85, 0.85, 0.85)
	gpLink.label = label
	local icon = gpLink:CreateTexture(nil, "ARTWORK")
	icon:SetSize(18, 18)
	icon:SetPoint("RIGHT", label, "LEFT", -6, 0)
	if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("chatframe-button-icon-chat") then
		icon:SetAtlas("chatframe-button-icon-chat", false)
	else
		icon:SetTexture("Interface\\GossipFrame\\ChatBubbleGossipIcon")
	end
	gpLink.icon = icon
	local textW = label.GetUnboundedStringWidth and label:GetUnboundedStringWidth() or label:GetStringWidth() or 70
	gpLink:SetSize(math.ceil(textW) + 26, 22)
	local function ShowLinkTooltip(self)
		if self.focusBg then self.focusBg:Show() end
		if self.label then self.label:SetTextColor(1, 1, 1) end
		if not self.frRecipe then return end
		local tip = F.OwnTooltip(self, "ANCHOR_RIGHT")
		if not tip then return end
		tip:SetText(L["Link Recipe"], 1, 0.82, 0)
		tip:AddLine(L["Queue this recipe link and paste it automatically when you open chat."], 1, 1, 1, true)
		if F.USE_LOCALIZED_TOOLTIP_FONT then F.ApplyLocalizedTooltipFonts(tip, 1) end
		tip:Show()
	end
	local function LinkRecipe(self)
		local info = self.frRecipe
		if not info or not info.recipeID then return end
		local link
		if C_TradeSkillUI and type(C_TradeSkillUI.GetRecipeLink) == "function" then
			local ok, recipeLink = pcall(C_TradeSkillUI.GetRecipeLink, info.recipeID)
			if ok and type(recipeLink) == "string" and recipeLink ~= "" then link = recipeLink end
		end
		if not link and C_Spell and type(C_Spell.GetSpellLink) == "function" then
			local ok, spellLink = pcall(C_Spell.GetSpellLink, info.recipeID)
			if ok and type(spellLink) == "string" and spellLink ~= "" then link = spellLink end
		end
		if not link and type(GetSpellLink) == "function" then
			local ok, spellLink = pcall(GetSpellLink, info.recipeID)
			if ok and type(spellLink) == "string" and spellLink ~= "" then link = spellLink end
		end
		if not link then return end
		-- Never call ChatFrame_OpenChat from addon code in Gamepad UI: it calls
		-- SetFocus -> FloatingChatFrame:SetGamepadFocus -> FrameControlsManager taint.
		-- Insert immediately (without focusing) if chat is already open; otherwise queue it for the next
		-- secure ChatEdit_ActivateChat when the player opens chat normally.
		local inserted = F.InsertChatLink and F.InsertChatLink(link)
			or (not F.InsertChatLink and ChatEdit_InsertLink and ChatEdit_InsertLink(link))
		if not inserted then
			EnsureChatLinkHook()
			pendingChatLink = link
			pendingChatLinkTime = GetTime and GetTime() or 0
			if UIErrorsFrame and UIErrorsFrame.AddMessage then
				UIErrorsFrame:AddMessage(L["Recipe link ready. Open chat to auto-paste."], 1, 0.82, 0)
			end
		end
		if PlaySound and SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON then
			PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		end
	end
	gpLink:SetScript("OnEnter", ShowLinkTooltip)
	gpLink:SetScript("OnLeave", function(self)
		if self.focusBg then self.focusBg:Hide() end
		if self.label then self.label:SetTextColor(0.85, 0.85, 0.85) end
		F.HideOwnTooltip(self)
	end)
	gpLink:SetScript("OnClick", LinkRecipe)
	gpLink.OnSmartNavClick = function(self)
		LinkRecipe(self)
		return true
	end
	gpLink:Hide()
	FR.Favorites.gamepadLinkButton = gpLink
	return gpLink
end

local function UpdateGamepadTrackButton(page, form, recipe, isGamepad, fallback)
	local gpTrack = FR.Favorites.gamepadTrackButton
	local gpLink = FR.Favorites.gamepadLinkButton
	local minimized = ProfessionsUtil and ProfessionsUtil.IsCraftingMinimized and ProfessionsUtil.IsCraftingMinimized()
	local showTrack = not minimized and (isGamepad or fallback ~= nil) and recipe and CanTrackGamepadRecipe(recipe)
	local showLink = isGamepad and recipe and recipe.recipeID ~= nil
	local navChanged = false
	local anchorFrame = fallback or form
	if showTrack then
		gpTrack = GetGamepadTrackButton(page, form)
		local wasShown = gpTrack:IsShown()
		gpTrack.frRecipe = recipe
		SyncNativeTrackButton(gpTrack, form, anchorFrame, isGamepad)
		local level = (form and form:GetFrameLevel() or 10) + 10
		if fallback then
			level = math.max((form and form:GetFrameLevel() or 10) + 20, (fallback:GetFrameLevel() or 10) + 4)
		end
		gpTrack:SetFrameLevel(level)
		UpdateGamepadTrackVisual(gpTrack, IsGamepadRecipeTracked(recipe.recipeID))
		gpTrack:Show()
		if not wasShown then navChanged = true end
	elseif gpTrack then
		local wasShown = gpTrack:IsShown()
		gpTrack.frRecipe = nil
		gpTrack:Hide()
		if wasShown then navChanged = true end
	end
	if showLink then
		gpLink = GetGamepadLinkButton(page, form)
		local wasShown = gpLink:IsShown()
		gpLink.frRecipe = recipe
		gpLink:ClearAllPoints()
		if showTrack and gpTrack then
			gpLink:SetPoint("BOTTOMRIGHT", gpTrack, "TOPRIGHT", gpTrack.rightEdgeOffset or 0, 4)
		elseif anchorFrame then
			gpLink:SetPoint("BOTTOMRIGHT", anchorFrame, "BOTTOMRIGHT", -22, 14)
		end
		gpLink:Show()
		if not wasShown then navChanged = true end
	elseif gpLink then
		local wasShown = gpLink:IsShown()
		gpLink.frRecipe = nil
		gpLink:Hide()
		if wasShown then navChanged = true end
	end
	if navChanged and isGamepad and page and page:IsVisible() and not (InCombatLockdown and InCombatLockdown()) then
		if F.RefreshProfessionsSmartNav then
			F.RefreshProfessionsSmartNav()
		elseif _G.SmartNavigation and type(_G.SmartNavigation.RefreshButtonGroups) == "function"
			and _G.ProfessionsFrame and _G.ProfessionsFrame:IsVisible() then
			pcall(_G.SmartNavigation.RefreshButtonGroups, _G.SmartNavigation, _G.ProfessionsFrame)
		end
	end
end

function FR.Favorites.RefreshTrackState()
	local gpTrack = FR.Favorites.gamepadTrackButton
	if gpTrack and gpTrack:IsShown() and gpTrack.frRecipe and gpTrack.frRecipe.recipeID then
		UpdateGamepadTrackVisual(gpTrack, IsGamepadRecipeTracked(gpTrack.frRecipe.recipeID))
	end
end

local favoriteButtonRecipe = setmetatable({}, { __mode = "k" })
local favoriteButtonHooked = setmetatable({}, { __mode = "k" })

-- The list and detail panel may hold different copies of the same recipe.
function FR.Favorites.RefreshDetails(recipeID)
	if FR.DeferDiagnosticRowRefresh and FR.DeferDiagnosticRowRefresh(FR.page) then FR.pendingRecipeDetails = FR.page; return end
	local isGamepad = InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()
	local form = FR.page and FR.page.SchematicForm
	local button = form and form.FavoriteButton
	local info = (not isGamepad) and button and favoriteButtonRecipe[button]
	if info and (not recipeID or info.recipeID == recipeID) then
		local fav = FR.Favorites.Sync(info)
		button:SetChecked(fav == true)
		button:SetIsFavorite(fav == true)
	end
	local gpBtn = FR.Favorites.gamepadButton
	if gpBtn and gpBtn.frRecipe and (not recipeID or gpBtn.frRecipe.recipeID == recipeID) then
		local fav = FR.Favorites.Sync(gpBtn.frRecipe)
		if gpBtn.SyncHighlight then gpBtn:SyncHighlight() end
		UpdateGamepadFavoriteVisual(gpBtn, fav == true)
	end
end

function FR.Favorites.Toggle(info)
	if not info or not FR.Favorites.Editable() then return end
	local value = not FR.Favorites.Sync(info)
	FR.Favorites.SetNative(info.recipeID, value)
	local accepted = FR.Favorites.Native(info.recipeID) == value
	local store = FR.Favorites.Store(not info.learned)
	if store then store[info.recipeID] = not accepted and not info.learned and value or nil end
	FR.Favorites.Sync(info)
	FR.Favorites.RefreshDetails(info.recipeID)
	FR.Favorites.QueueRefresh()
end

-- Extend the actual Blizzard detail button; keep its native textures and size.
function FR.Favorites.UpdateDetails(page, recipe, fallback)
	local form = page and page.SchematicForm
	local button = form and form.FavoriteButton
	local isGamepad = InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()
	if not recipe then
		if FR.Favorites.gamepadButton then
			local wasShown = FR.Favorites.gamepadButton:IsShown()
			FR.Favorites.gamepadButton.frRecipe = nil
			FR.Favorites.gamepadButton:Hide()
			if wasShown and isGamepad and page and page:IsVisible() and not (InCombatLockdown and InCombatLockdown()) then
				if F.RefreshProfessionsSmartNav then
					F.RefreshProfessionsSmartNav()
				elseif _G.SmartNavigation and type(_G.SmartNavigation.RefreshButtonGroups) == "function"
					and _G.ProfessionsFrame and _G.ProfessionsFrame:IsVisible() then
					pcall(_G.SmartNavigation.RefreshButtonGroups, _G.SmartNavigation, _G.ProfessionsFrame)
				end
			end
		end
		UpdateGamepadTrackButton(page, form, nil, isGamepad, nil)
		return
	end
	-- For addon-rendered detail panels (unlearned previews), use our addon-owned star
	-- button without reparenting or mutating Blizzard's native FavoriteButton / OutputText.
	if fallback then
		local fav = FR.Favorites.Sync(recipe)
		if FR.Favorites.Editable() then
			local gpBtn = GetGamepadFavoriteButton(page, form)
			local wasShown = gpBtn:IsShown()
			gpBtn.frRecipe = recipe
			gpBtn:SetFrameLevel(math.max((form and form:GetFrameLevel() or 10) + 20, (fallback:GetFrameLevel() or 10) + 4))
			gpBtn:ClearAllPoints()
			local minimized = ProfessionsUtil and ProfessionsUtil.IsCraftingMinimized and ProfessionsUtil.IsCraftingMinimized()
			if minimized then
				gpBtn:SetPoint("TOPRIGHT", fallback, "TOPRIGHT", -10, -10)
			else
				gpBtn:SetPoint("TOPRIGHT", fallback, "TOPRIGHT", -22, -27)
			end
			if gpBtn.SyncHighlight then gpBtn:SyncHighlight() end
			UpdateGamepadFavoriteVisual(gpBtn, fav == true)
			gpBtn:Show()
			if not wasShown and isGamepad and not (InCombatLockdown and InCombatLockdown()) then
				if F.RefreshProfessionsSmartNav then
					F.RefreshProfessionsSmartNav()
				elseif _G.SmartNavigation and type(_G.SmartNavigation.RefreshButtonGroups) == "function"
					and _G.ProfessionsFrame and _G.ProfessionsFrame:IsVisible() then
					pcall(_G.SmartNavigation.RefreshButtonGroups, _G.SmartNavigation, _G.ProfessionsFrame)
				end
			end
		elseif FR.Favorites.gamepadButton then
			FR.Favorites.gamepadButton.frRecipe = nil
			FR.Favorites.gamepadButton:Hide()
		end
		UpdateGamepadTrackButton(page, form, recipe, isGamepad, fallback)
		if FR.Favorites.gamepadLinkButton then
			FR.Favorites.gamepadLinkButton:SetFrameLevel(math.max((form and form:GetFrameLevel() or 10) + 20, (fallback:GetFrameLevel() or 10) + 4))
		end
		if isGamepad and F.WireGamepadDetailNav then F.WireGamepadDetailNav(page) end
		return
	end
	if not button then return end
	local fav = FR.Favorites.Sync(recipe)
	local minimized = ProfessionsUtil and ProfessionsUtil.IsCraftingMinimized and ProfessionsUtil.IsCraftingMinimized()
	local expanded = FR.WindowExpand and FR.WindowExpand.IsEnabled()
	if isGamepad and FR.Favorites.Editable() then
		-- Blizzard's FavoriteButton is not reachable by SmartNavigation; hide it without
		-- mutating its native OnClick or mixin fields (keeping Y -> More Options taint-free),
		-- and show an addon-owned focusable star button in its exact spot.
		button:Hide()
		local gpBtn = GetGamepadFavoriteButton(page, form)
		local wasShown = gpBtn:IsShown()
		gpBtn.frRecipe = recipe
		gpBtn:ClearAllPoints()
		if minimized then
			gpBtn:SetPoint("TOPRIGHT", form, "TOPRIGHT", -10, -10)
		elseif expanded then
			gpBtn:SetPoint("RIGHT", form, "TOPRIGHT", -22, -36)
		else
			gpBtn:SetPoint("LEFT", form.OutputText, "RIGHT", 4, 1)
		end
		if gpBtn.SyncHighlight then gpBtn:SyncHighlight() end
		UpdateGamepadFavoriteVisual(gpBtn, fav == true)
		gpBtn:Show()
		if not wasShown and not (InCombatLockdown and InCombatLockdown()) then
			if F.RefreshProfessionsSmartNav then
				F.RefreshProfessionsSmartNav()
			elseif _G.SmartNavigation and type(_G.SmartNavigation.RefreshButtonGroups) == "function"
				and _G.ProfessionsFrame and _G.ProfessionsFrame:IsVisible() then
				pcall(_G.SmartNavigation.RefreshButtonGroups, _G.SmartNavigation, _G.ProfessionsFrame)
			end
		end
		UpdateGamepadTrackButton(page, form, recipe, isGamepad, nil)
		if F.WireGamepadDetailNav then F.WireGamepadDetailNav(page) end
		return
	end
	favoriteButtonRecipe[button] = recipe
	if not favoriteButtonHooked[button] then
		favoriteButtonHooked[button] = true
		button:SetScript("OnClick", function(self)
			local info = favoriteButtonRecipe[self]
			if not info then return end
			if not FR.Favorites.Editable() then self:SetChecked(info.favorite == true); return end
			FR.Favorites.Toggle(info)
			self:SetChecked(info.favorite == true)
			self:SetIsFavorite(info.favorite == true)
			PlaySound(SOUNDKIT.UI_PROFESSION_TRACK_RECIPE_CHECKBOX)
			local onEnter = self:GetScript("OnEnter")
			if onEnter then onEnter(self) end
		end)
	end
	button:SetChecked(fav == true)
	button:SetIsFavorite(fav == true)
	button:SetEnabled(FR.Favorites.Editable())
	button:EnableMouse(true)
	-- These are Blizzard's own anchors, including its minimized layout.
	button:ClearAllPoints()
	if minimized then
		button:SetPoint("TOPRIGHT", form, "TOPRIGHT", -10, -10)
	elseif expanded then
		button:SetPoint("RIGHT", form, "TOPRIGHT", -22, -36)
	else
		if fallback then
			-- The hidden native form still supplies the exact native title geometry.
			form.OutputIcon:ClearAllPoints()
			form.OutputIcon:SetPoint("TOPLEFT", form, "TOPLEFT", 28, -28)
			form.OutputText:ClearAllPoints()
			form.OutputText:SetPoint("LEFT", form.OutputIcon, "RIGHT", 14, 17)
			SetTextToFit(form.OutputText, recipe.name or "", form:GetOutputItemMaxWidth(), form:ShouldAllowMultiline())
		end
		button:SetPoint("LEFT", form.OutputText, "RIGHT", 4, 1)
	end
	if FR.Favorites.gamepadButton then
		FR.Favorites.gamepadButton.frRecipe = nil
		FR.Favorites.gamepadButton:Hide()
	end
	button:Show()
	UpdateGamepadTrackButton(page, form, recipe, isGamepad, nil)
	if isGamepad and F.WireGamepadDetailNav then F.WireGamepadDetailNav(page) end
end

local detailNavOverrides = {}
local function ClearDetailNavOverrides()
	local clearDir = _G.SmartNavigation_ClearJumpNavigationOverridesInDirection
	local addFn = _G.SmartNavigation_AddJumpNavigationOverride
	for i = 1, #detailNavOverrides do
		local entry = detailNavOverrides[i]
		if type(clearDir) == "function" then
			pcall(clearDir, entry[1], entry[2])
		elseif type(addFn) == "function" then
			pcall(addFn, entry[1], entry[2], nil)
		end
	end
	for i = #detailNavOverrides, 1, -1 do detailNavOverrides[i] = nil end
end

local function SetDetailJump(from, dir, to)
	if not (from and dir and to and from ~= to) then return end
	pcall(_G.SmartNavigation_AddJumpNavigationOverride, from, dir, to)
	detailNavOverrides[#detailNavOverrides + 1] = { from, dir }
end

-- Deterministic Gamepad D-pad focus graph for the right-hand recipe detail panel:
--   Back:     [< Back] (when shown)
--   Top:      OutputIcon <-> Favorite
--   Reagents: N-column grid (2 cols normal, 3 cols expanded)
--   Metrics:  Required -> Craft cost -> Skill-up -> [DE value] -> Best profit
--   Sources:  Far-left chip <-> ... <-> right chips (Down -> Link -> Track -> Create)
function F.WireGamepadDetailNav(page)
	if not page or not page:IsVisible() then return end
	if not (InputUtil and type(InputUtil.IsGamepadUIEnabled) == "function" and InputUtil.IsGamepadUIEnabled()) then return end
	if InCombatLockdown and InCombatLockdown() then return end
	local DIR = _G.SMART_NAV_INPUT_DIRECTION
	if not (DIR and type(_G.SmartNavigation_AddJumpNavigationOverride) == "function") then return end

	ClearDetailNavOverrides()

	local form = page.SchematicForm
	local linked = F.IsLinkedView()
	local useFallback = not linked and S.panel and S.panel:IsShown()
	local selectedRow = not linked and FR.ScrollList and FR.ScrollList.GetSelectedButton
		and FR.ScrollList.GetSelectedButton() or nil

	local backBtn = FR.navigation and FR.navigation.back
	if not (backBtn and backBtn:IsShown()) then backBtn = nil end

	local outputBtn
	if useFallback and S.panel.icon and S.panel.icon:IsShown() then
		outputBtn = S.panel.icon
	else
		local candidate = linked and FR.gamepadOutputHit
		if not linked then candidate = FR.GetGamepadOutputButton(page) end
		if not (candidate and candidate:IsShown()) then candidate = form and form.OutputIcon end
		if candidate and candidate:IsShown() then outputBtn = candidate end
	end
	local favBtn = FR.Favorites.gamepadButton
	if not (favBtn and favBtn:IsShown()) then favBtn = nil end
	local searchBtn = useFallback and S.panel and S.panel.auctionatorSearch
	if not (searchBtn and searchBtn:IsShown()) then searchBtn = nil end

	local reagents = {}
	if useFallback then
		for _, r in ipairs(S.panel.reagents or {}) do
			if r and r:IsShown() then reagents[#reagents + 1] = r end
		end
	elseif form then
		local basic = Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
		local slots = basic and form.reagentSlots and form.reagentSlots[basic] or {}
		for _, slot in ipairs(slots) do
			local btn = FR.navigation and FR.navigation.GetGamepadReagentButton and FR.navigation:GetGamepadReagentButton(slot.Button)
			if not (btn and btn:IsShown()) then btn = slot.Button end
			if btn and btn:IsShown() then reagents[#reagents + 1] = btn end
		end
	end

	local expand = FR.WindowExpand
	local formW = (useFallback and S.panel and S.panel:GetWidth()) or (form and form:GetWidth()) or 480
	local metrics = expand and expand.GetReagentLayoutMetrics and expand.GetReagentLayoutMetrics(formW)
	local cols = (metrics and metrics.cols) or ((expand and expand.IsEnabled and expand.IsEnabled()) and 3 or 2)
	if cols < 1 then cols = 2 end

	local estimates = {}
	if S.slider and S.slider:IsShown() then
		local requirement = S.slider.requirementRow
		if requirement and requirement:IsShown() then estimates[#estimates + 1] = requirement end
		local reputation = S.slider.reputationRow
		if reputation and reputation:IsShown() then estimates[#estimates + 1] = reputation end
		for _, row in ipairs(S.slider.estimateRows or {}) do
			if row and row:IsShown() then estimates[#estimates + 1] = row end
		end
	end

	local chips = {}
	if S.sourcePanel and S.sourcePanel:IsShown() then
		for _, chip in ipairs(S.sourcePanel.rows or {}) do
			if chip and chip:IsShown() then chips[#chips + 1] = chip end
		end
	end

	local linkBtn = FR.Favorites.gamepadLinkButton
	if not (linkBtn and linkBtn:IsShown()) then linkBtn = nil end
	local trackBtn = FR.Favorites.gamepadTrackButton
	if not (trackBtn and trackBtn:IsShown()) then trackBtn = nil end

	local craftBtns = {}
	for _, btn in ipairs({ page.CreateAllButton, page.CreateButton }) do
		if btn and btn:IsShown() and (not btn.IsEnabled or btn:IsEnabled()) then
			craftBtns[#craftBtns + 1] = btn
		end
	end

	local firstBelowChips = linkBtn or trackBtn or craftBtns[1]
	local firstBelowEstimates = chips[1] or firstBelowChips
	local enchantBtn = not linked and not useFallback and FR.navigation and FR.navigation.GetGamepadEnchantButton
		and FR.navigation:GetGamepadEnchantButton() or nil
	local firstBelowEnchant = estimates[1] or firstBelowEstimates
	local firstBelowReagents = enchantBtn or firstBelowEnchant
	local firstBelowTop = reagents[1] or firstBelowReagents
	local totalRows = #reagents > 0 and math.ceil(#reagents / cols) or 0
	local bottomLeftReagent = totalRows > 0 and reagents[(totalRows - 1) * cols + 1] or nil
	local lastAboveEnchant = bottomLeftReagent or outputBtn
	local lastAboveEstimates = enchantBtn or lastAboveEnchant
	local lastAboveChips = estimates[#estimates] or lastAboveEstimates
	local lastAboveLink = chips[1] or lastAboveChips

	if selectedRow and outputBtn then
		SetDetailJump(selectedRow, DIR.RIGHT, outputBtn)
	end

	-- Optional < Back button above OutputIcon
	if backBtn then
		if selectedRow then SetDetailJump(backBtn, DIR.LEFT, selectedRow) end
		if favBtn then SetDetailJump(backBtn, DIR.RIGHT, favBtn) end
		if outputBtn then SetDetailJump(backBtn, DIR.DOWN, outputBtn) end
	end

	-- Top row: OutputIcon <-> Favorite
	if outputBtn then
		if selectedRow then SetDetailJump(outputBtn, DIR.LEFT, selectedRow) end
		if backBtn then SetDetailJump(outputBtn, DIR.UP, backBtn) end
		if favBtn then SetDetailJump(outputBtn, DIR.RIGHT, favBtn) end
		if firstBelowTop then SetDetailJump(outputBtn, DIR.DOWN, firstBelowTop) end
	end
	if favBtn then
		if outputBtn then SetDetailJump(favBtn, DIR.LEFT, outputBtn) end
		if backBtn then SetDetailJump(favBtn, DIR.UP, backBtn) end
		local topRightReagent = #reagents > 0 and reagents[math.min(cols, #reagents)] or nil
		local favDown = searchBtn or topRightReagent or firstBelowTop
		if favDown then SetDetailJump(favBtn, DIR.DOWN, favDown) end
	end
	if searchBtn then
		if outputBtn then SetDetailJump(searchBtn, DIR.LEFT, outputBtn) end
		if favBtn then SetDetailJump(searchBtn, DIR.UP, favBtn)
		elseif outputBtn then SetDetailJump(searchBtn, DIR.UP, outputBtn) end
		local topRightReagent = #reagents > 0 and reagents[math.min(cols, #reagents)] or nil
		local searchDown = topRightReagent or firstBelowTop
		if searchDown then SetDetailJump(searchBtn, DIR.DOWN, searchDown) end
	end

	-- Reagents N-column grid (2 cols normal, 3 cols expanded)
	for i = 1, #reagents do
		local btn = reagents[i]
		local row = math.floor((i - 1) / cols) + 1
		local col = ((i - 1) % cols) + 1
		if col == 1 then
			if selectedRow then SetDetailJump(btn, DIR.LEFT, selectedRow) end
		else
			SetDetailJump(btn, DIR.LEFT, reagents[i - 1])
		end
		if col < cols and reagents[i + 1] then
			SetDetailJump(btn, DIR.RIGHT, reagents[i + 1])
		end
		if row > 1 then
			SetDetailJump(btn, DIR.UP, reagents[i - cols])
		else
			local topRightCol = math.min(cols, #reagents)
			SetDetailJump(btn, DIR.UP, (col == topRightCol and col > 1 and favBtn) or outputBtn)
		end
		if row < totalRows then
			SetDetailJump(btn, DIR.DOWN, reagents[math.min(i + cols, #reagents)])
		elseif firstBelowReagents then
			SetDetailJump(btn, DIR.DOWN, firstBelowReagents)
		end
	end

	-- Enchant target slot, between the reagents and the estimate rows.
	if enchantBtn then
		if selectedRow then SetDetailJump(enchantBtn, DIR.LEFT, selectedRow) end
		SetDetailJump(enchantBtn, DIR.UP, lastAboveEnchant)
		SetDetailJump(enchantBtn, DIR.DOWN, firstBelowEnchant)
	end

	-- Detail rows
	for i = 1, #estimates do
		local row = estimates[i]
		if selectedRow then SetDetailJump(row, DIR.LEFT, selectedRow) end
		SetDetailJump(row, DIR.UP, i > 1 and estimates[i - 1] or lastAboveEstimates)
		SetDetailJump(row, DIR.DOWN, i < #estimates and estimates[i + 1] or firstBelowEstimates)
	end

	-- Source chips (always enter at far left; Right/Left across chips; Down -> Link -> Track -> Create)
	for i = 1, #chips do
		local chip = chips[i]
		if i > 1 then SetDetailJump(chip, DIR.LEFT, chips[i - 1])
		elseif selectedRow then SetDetailJump(chip, DIR.LEFT, selectedRow) end
		if i < #chips then SetDetailJump(chip, DIR.RIGHT, chips[i + 1]) end
		if lastAboveChips then SetDetailJump(chip, DIR.UP, lastAboveChips) end
		if firstBelowChips then SetDetailJump(chip, DIR.DOWN, firstBelowChips) end
	end

	-- Link Recipe -> Track Recipe -> Create buttons
	if linkBtn then
		if selectedRow then SetDetailJump(linkBtn, DIR.LEFT, selectedRow) end
		if lastAboveLink then SetDetailJump(linkBtn, DIR.UP, lastAboveLink) end
		SetDetailJump(linkBtn, DIR.DOWN, trackBtn or craftBtns[1])
	end
	if trackBtn then
		if selectedRow then SetDetailJump(trackBtn, DIR.LEFT, selectedRow) end
		SetDetailJump(trackBtn, DIR.UP, linkBtn or lastAboveLink)
		if craftBtns[1] then SetDetailJump(trackBtn, DIR.DOWN, craftBtns[1]) end
	end

	local aboveCraft = trackBtn or linkBtn or lastAboveLink
	if craftBtns[1] then
		if selectedRow then SetDetailJump(craftBtns[1], DIR.LEFT, selectedRow) end
		if aboveCraft then SetDetailJump(craftBtns[1], DIR.UP, aboveCraft) end
		if craftBtns[2] then
			SetDetailJump(craftBtns[1], DIR.RIGHT, craftBtns[2])
			SetDetailJump(craftBtns[2], DIR.LEFT, craftBtns[1])
			if aboveCraft then SetDetailJump(craftBtns[2], DIR.UP, aboveCraft) end
		end
	end
end

local contextMenu, contextDismiss, contextRecipe, contextProfHooked

function FR.Favorites.HideContextMenu()
	contextRecipe = nil
	if contextMenu then contextMenu:Hide() end
	if contextDismiss then contextDismiss:Hide() end
end

local function EnsureContextMenu()
	if contextMenu then return contextMenu end
	contextDismiss = CreateFrame("Button", nil, UIParent)
	contextDismiss:SetAllPoints(UIParent)
	contextDismiss:SetFrameStrata("FULLSCREEN_DIALOG")
	contextDismiss:SetFrameLevel(209)
	contextDismiss:EnableMouse(true)
	contextDismiss:RegisterForClicks("AnyUp", "AnyDown")
	contextDismiss:SetScript("OnClick", FR.Favorites.HideContextMenu)
	contextDismiss:Hide()

	local menu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
	menu:SetFrameStrata("FULLSCREEN_DIALOG")
	menu:SetFrameLevel(210)
	menu:SetClampedToScreen(true)
	menu:EnableMouse(true)
	menu:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 12,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	menu:SetBackdropColor(0.03, 0.03, 0.03, 0.96)
	menu:SetBackdropBorderColor(0.62, 0.54, 0.36, 0.95)

	local item = CreateFrame("Button", nil, menu)
	item:SetPoint("TOPLEFT", menu, "TOPLEFT", 6, -6)
	item:SetPoint("BOTTOMRIGHT", menu, "BOTTOMRIGHT", -6, 6)
	local hl = item:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints(item)
	hl:SetColorTexture(1, 0.85, 0.4, 0.16)
	local label = item:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	label:SetPoint("LEFT", item, "LEFT", 8, 0)
	label:SetJustifyH("LEFT")
	item.label = label
	item:SetScript("OnClick", function()
		local target = contextRecipe
		FR.Favorites.HideContextMenu()
		if target then FR.Favorites.Toggle(target) end
	end)
	menu.item = item
	menu:Hide()
	contextMenu = menu
	if not contextProfHooked and _G.ProfessionsFrame and _G.ProfessionsFrame.HookScript then
		contextProfHooked = true
		_G.ProfessionsFrame:HookScript("OnHide", FR.Favorites.HideContextMenu)
	end
	return menu
end

function FR.Favorites.ShowContextMenu(owner, recipe)
	if not recipe or not FR.Favorites.Editable() then return end
	FR.Favorites.Sync(recipe)
	local menu = EnsureContextMenu()
	contextRecipe = recipe
	local text = recipe.favorite and (BATTLE_PET_UNFAVORITE or "Remove Favorite") or (BATTLE_PET_FAVORITE or "Set Favorite")
	menu.item.label:SetText(text)
	local textW = menu.item.label.GetStringWidth and menu.item.label:GetStringWidth() or 90
	menu:SetSize(math.max(126, math.ceil(textW) + 32), 34)
	local scale = UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale() or 1
	local cx, cy = GetCursorPosition()
	menu:ClearAllPoints()
	menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (cx / scale) + 2, (cy / scale) - 2)
	contextDismiss:Show()
	menu:Show()
end

function FR.Favorites.Decorate(row, recipe)
	-- The native initializer installs a fresh click script each time a row is reused.
	if recipe and recipe.isForeverRecipes then
		local nativeClick = row:GetScript("OnClick")
		row:SetScript("OnClick", function(self, button, ...)
			if button == "RightButton" then
				FR.Favorites.ShowContextMenu(self, recipe)
			elseif nativeClick then return nativeClick(self, button, ...) end
		end)
	end
end

function FR.Favorites.RebuildSection(page, provider, suspend, searching)
	if searching then return end
	local recipes, seen = {}, {}
	for _, node in provider:EnumerateEntireRange() do
		local data = node:GetData()
		local info = data and data.recipeInfo
		if info and not info.favoritesInstance and info.favorite and not seen[info.recipeID] then
			seen[info.recipeID] = true
			local copy = {}
			for key, value in pairs(info) do copy[key] = value end
			copy.favoritesInstance = true
			recipes[#recipes + 1] = copy
		end
	end
	if #recipes == 0 then return end
	local category = provider:GetRootNode():Insert({categoryInfo = {
		categoryID = -1, name = PROFESSIONS_CATEGORY_FAVORITE or L["Favorites"], uiOrder = 0, group = 0,
	}, group = 0})
	suspend(category)
	category:Insert({topPadding = true, order = -1})
	for _, info in ipairs(recipes) do category:Insert({recipeInfo = info, order = 0}) end
	category:Insert({bottomPadding = true, order = 1})
	local collapses = page.GetCollapses and page:GetCollapses()
	if collapses and collapses[-1] and category.SetCollapsed then category:SetCollapsed(true) end
end

