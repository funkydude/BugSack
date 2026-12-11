local addonName, addon = ...
if not addon.healthCheck then
	return
end
local L = addon.L
local isRetail = addon.isRetail
local isForever = addon.isForever
local isModern = isRetail and true or isForever and true or false
local FoldCase = C_Intl and C_Intl.FoldCase

-- The sack
local window = nil

-- What state is the sack in?
local state = "BugSackTabAll"
local searchText = ""
local searchCache = {}

-- Frame state variables
local currentErrorIndex = nil -- Index of the error in the currentSackContents currently shown
local currentSackContents = nil -- List of all the errors currently navigated in the sack
local currentSackSession = nil -- Current session ID available in the sack
local currentErrorObject = nil

local tabs = nil

local countLabel, sessionLabel, textArea = nil, nil, nil
local scrollArea, optionsFrame, wipeButton = nil, nil, nil
local nextButton, prevButton, sendButton, highlightButton = nil, nil, nil, nil
local searchBox = nil

local sessionFormat = "%s - |cffff4411%s|r - |cff44ff44%d|r" -- <date> - <sent by> - <session id>
local countFormat = "%d/%d" -- 1/10
local sourceFormat = L["Sent by %s (%s)"]
local localFormat = L["Local (%s)"]
local errorCodeBlockFormat = "```lua\n%s\n```"

-- Updates the total bug count and so forth.
local lastState = nil
local function updateSackDisplay(forceRefresh)
	if state ~= lastState then
		forceRefresh = true
	end
	lastState = state

	for i, t in next, tabs do
		if state == t:GetName() then
			PanelTemplates_SelectTab(t)
		else
			PanelTemplates_DeselectTab(t)
		end
	end

	local isOptions = state == "BugSackTabOptions"
	optionsFrame:SetShown(isOptions)
	scrollArea:SetShown(not isOptions)
	nextButton:SetShown(not isOptions)
	prevButton:SetShown(not isOptions)
	highlightButton:SetShown(not isOptions)
	if searchBox then
		searchBox:SetShown(not isOptions)
	end
	if sendButton then
		sendButton:SetShown(not isOptions)
	end
	wipeButton:SetShown(isOptions)
	if isOptions then
		if searchText ~= "" then
			searchText = ""
			searchBox:ClearFocus()
			searchBox:SetText("")
		end
		wipeButton:SetEnabled(#addon:GetErrors() > 0)
		sessionLabel:SetText(addonName .. " " .. OPTIONS)
		countLabel:ClearText()
		return
	end

	if forceRefresh then
		currentErrorObject = nil
		currentErrorIndex = nil
	else
		currentErrorObject = currentSackContents and currentSackContents[currentErrorIndex]
	end

	local errors
	if state == "BugSackTabAll" then
		errors = addon:GetErrors()
		currentSackSession = BugGrabber:GetSessionId()
	elseif state == "BugSackTabSession" then
		local s = BugGrabber:GetSessionId()
		errors = addon:GetErrors(s)
		currentSackSession = s
	elseif state == "BugSackTabLast" then
		local s = BugGrabber:GetSessionId() - 1
		errors = addon:GetErrors(s)
		currentSackSession = s
	end

	if FoldCase and searchText ~= "" then
		local foldedSearch = FoldCase(searchText) or searchText:lower()
		local terms = {}
		for word in foldedSearch:gmatch("%S+") do
			terms[#terms + 1] = word
		end
		local numTerms = #terms
		if numTerms > 0 then
			local filtered = {}
			for i = 1, #errors do
				local err = errors[i]
				local foldedError = searchCache[err]
				if not foldedError then
					local errorText = (err.message or "") .. "\n" .. (err.stack or "") .. "\n"
						.. (err.locals or "") .. "\n" .. (err.source or "")
					foldedError = FoldCase(errorText) or errorText:lower()
					searchCache[err] = foldedError
				end
				local matched = true
				for j = 1, numTerms do
					if not foldedError:find(terms[j], 1, true) then
						matched = false
						break
					end
				end
				if matched then
					filtered[#filtered + 1] = err
				end
			end
			currentSackContents = filtered
		else
			currentSackContents = errors
		end
	else
		currentSackContents = errors
	end

	local size = #currentSackContents
	local eo = nil

	if forceRefresh then
		-- We need to reset the currently shown error to the highest index
		eo = currentSackContents[size]
		currentErrorIndex = size
	else
		-- we need to adapt the currentErrorIndex index to the new error list
		for i, v in next, currentSackContents do
			if v == currentErrorObject then
				currentErrorIndex = i
				eo = v
				break
			end
		end
	end
	if not eo then
		eo = currentSackContents[currentErrorIndex]
	end
	if not eo then
		eo = currentSackContents[size]
		currentErrorIndex = size
	end

	if size > 0 then
		local source = nil
		if eo.source then
			source = sourceFormat:format(eo.source, "error")
		else
			source = localFormat:format("error")
		end
		if eo.session == BugGrabber:GetSessionId() and type(eo.time) == "number" and date("%d") == date("%d", eo.time) then
			sessionLabel:SetText(sessionFormat:format(type(eo.time) == "number" and date("%H:%M:%S %p", eo.time) or tostring(eo.time), source, eo.session))
		else
			sessionLabel:SetText(sessionFormat:format(type(eo.time) == "number" and date("%Y/%m/%d %H:%M:%S", eo.time) or tostring(eo.time), source, eo.session))
		end
		countLabel:SetText(countFormat:format(currentErrorIndex, size))
		local formatted = addon:FormatError(eo):gsub("\n+$", "")
		local text = errorCodeBlockFormat:format(formatted)
		textArea:SetText(text)

		if currentErrorIndex >= size then
			nextButton:Disable()
		else
			nextButton:Enable()
		end
		if currentErrorIndex <= 1 then
			prevButton:Disable()
		else
			prevButton:Enable()
		end
		highlightButton:Enable()
		if sendButton then
			sendButton:Enable()
		end
	else
		countLabel:ClearText()
		if currentSackSession == BugGrabber:GetSessionId() then
			sessionLabel:SetText(("%s (%d)"):format(L["Today"], BugGrabber:GetSessionId()))
		else
			sessionLabel:SetText(("%d"):format(currentSackSession))
		end
		textArea:SetText(searchText ~= "" and SETTINGS_SEARCH_NOTHING_FOUND or L["You have no bugs, yay!"])
		nextButton:Disable()
		prevButton:Disable()
		highlightButton:Disable()
		if sendButton then
			sendButton:Disable()
		end
	end
end
hooksecurefunc(addon, "UpdateDisplay", function()
	if not window or not window:IsShown() then
		return
	end
	if next(searchCache) then
		searchCache = {}
	end
	-- can't just hook it right in because it would pass |self| as forceRefresh
	local forceRefresh = currentErrorIndex and currentSackContents and currentErrorIndex == #currentSackContents
	updateSackDisplay(forceRefresh)
end)

-- Only invoked when actually clicking a tab
local function setActiveMethod(tab)
	if searchBox then
		searchText = ""
		searchBox:ClearFocus()
		searchBox:SetText("")
	end
	state = type(tab) == "table" and tab:GetName() or tab
	updateSackDisplay(true)
end

local showSendPopup
do
	local sendPopup, sendText, sendEditBox, sendConfirmButton, sendSession, sendErrors
	function showSendPopup(session, errors)
		if not sendPopup then
			sendPopup = isModern and CreateFrame("Frame", nil, UIParent, "PortraitFrameTexturedBaseTemplate") or CreateFrame("Frame", nil, UIParent)
			sendPopup:Hide()
			sendPopup:SetFrameStrata("DIALOG")
			sendPopup:SetFixedFrameStrata(true)
			sendPopup:SetFrameLevel(1005)
			sendPopup:SetFixedFrameLevel(true)
			sendPopup:SetSize(400, isModern and 164 or 140)
			sendPopup:SetPoint("CENTER")
			sendPopup:EnableMouse(true)

			sendText = sendPopup:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
			sendText:SetSize(360, 0)
			sendText:SetJustifyH("CENTER")
			sendText:SetJustifyV("TOP")
			sendText:SetNonSpaceWrap(true)

			if isModern then
				sendPopup:SetFrameLevelsFromBaseLevel(1005)
				sendPopup:SetTitle(addonName)
				sendPopup:SetTitleOffsets(0, 0)
				sendPopup:SetBorder("HeldBagLayout")
				sendPopup:SetPortraitTextureSizeAndOffset(38, -5, 0)
				sendPopup:SetPortraitTextureRaw(133642)

				sendText:SetPoint("TOP", 0, -40)
			else
				local border = CreateFrame("Frame", nil, sendPopup, "DialogBorderOpaqueTemplate")
				border:SetAllPoints(sendPopup)

				sendText:SetPoint("TOP", 0, -16)
			end

			sendEditBox = CreateFrame("EditBox", nil, sendPopup, "InputBoxTemplate")
			sendEditBox:SetAutoFocus(false)
			sendEditBox:SetSize(220, 20)
			sendEditBox:SetPoint("TOP", sendText, "BOTTOM", 2, -12)
			sendEditBox:SetTextInsets(0, 6, 0, 0)

			local buttonTemplate = isModern and "SharedButtonTemplate" or "UIPanelButtonTemplate"
			sendConfirmButton = CreateFrame("Button", nil, sendPopup, buttonTemplate)
			sendConfirmButton:SetSize(128, 32)
			sendConfirmButton:SetPoint("BOTTOMRIGHT", sendPopup, "BOTTOM", -6, 16)
			sendConfirmButton:SetText(L["Send"])
			sendConfirmButton:SetScript("OnClick", function()
				local recipient = sendEditBox:GetText()
				local sessionOrErrors = sendErrors or sendSession
				sendPopup:Hide()
				addon:SendBugsToUser(recipient, sessionOrErrors)
			end)

			local closeButton = CreateFrame("Button", nil, sendPopup, buttonTemplate)
			closeButton:SetSize(128, 32)
			closeButton:SetPoint("LEFT", sendConfirmButton, "RIGHT", 12, 0)
			closeButton:SetText(CLOSE)
			closeButton:SetScript("OnClick", function()
				sendPopup:Hide()
			end)

			sendEditBox:SetScript("OnTextChanged", function(self)
				local t = self:GetText():trim()
				if strlenutf8(t) >= 2 and (isForever or not t:find("%s")) then
					sendConfirmButton:Enable()
				else
					sendConfirmButton:Disable()
				end
			end)
			sendEditBox:SetScript("OnEnterPressed", function()
				if sendConfirmButton:IsEnabled() then
					sendConfirmButton:Click()
				end
			end)
			sendEditBox:SetScript("OnEscapePressed", function()
				sendPopup:Hide()
			end)

			sendPopup:SetScript("OnHide", function()
				sendEditBox:ClearFocus()
				sendEditBox:SetText("")
				sendSession = nil
				sendErrors = nil
			end)
		end

		sendSession = session
		sendErrors = errors
		local msg
		if errors then
			msg = L.sendFiltered:format(#errors)
		else
			msg = L["Send all bugs from the currently viewed session (%d) in the sack to the player specified below."]:format(session)
		end
		sendText:SetText(msg)
		sendEditBox:SetText("")
		sendConfirmButton:Disable()
		sendPopup:Show()
		local height = (isModern and 134 or 110) + sendText:GetStringHeight()
		sendPopup:SetHeight(height)
		sendEditBox:SetFocus()
	end
end

local function createBugSack()
	window = CreateFrame("Frame", "BugSackFrame", UIParent, isModern and "PortraitFrameTemplate" or nil)
	window:Hide()

	local defaultLevel = 1000
	window:SetFrameStrata("DIALOG")
	window:SetFrameLevel(defaultLevel)
	window:SetWidth(800)
	window:SetHeight(310)
	window:SetPoint("CENTER")
	window:SetMovable(true)
	window:EnableMouse(true)
	window:RegisterForDrag("LeftButton")
	window:SetClampedToScreen(true)
	if isModern then
		window:SetTitleOffsets(0, 0)
		window:SetBorder("HeldBagLayout")
		window:SetPortraitTextureSizeAndOffset(38, -5, 0)
		window:SetPortraitTextureRaw(133642)
		window.CloseButton:UnregisterAllEvents() -- Remove events registered by the template
		window.CloseButton:SetScript("OnClick", addon.CloseSack)
	end
	window:SetScript("OnDragStart", window.StartMoving)
	window:SetScript("OnDragStop", window.StopMovingOrSizing)
	window:SetScript("OnShow", function()
		PlaySound(844) -- SOUNDKIT.IG_QUEST_LOG_OPEN
	end)
	window:SetScript("OnHide", function(self)
		self:StopMovingOrSizing()
		if searchBox then
			searchText = ""
			if next(searchCache) then
				searchCache = {}
			end
			searchBox:ClearFocus()
			searchBox:SetText("")
		end
		currentErrorObject = nil
		currentSackSession = nil
		currentSackContents = nil
		PlaySound(845) -- SOUNDKIT.IG_QUEST_LOG_CLOSE
	end)

	local titlebg, closeButton
	if not isModern then
		titlebg = window:CreateTexture(nil, "BORDER")
		titlebg:SetTexture(251966) --"Interface\\PaperDollInfoFrame\\UI-GearManager-Title-Background"
		titlebg:SetPoint("TOPLEFT", 9, -6)
		titlebg:SetPoint("BOTTOMRIGHT", window, "TOPRIGHT", addon.Serialize and -48 or -28, -24)

		local dialogbg = window:CreateTexture(nil, "BACKGROUND")
		dialogbg:SetTexture(136548) --"Interface\\PaperDollInfoFrame\\UI-Character-CharacterTab-L1"
		dialogbg:SetPoint("TOPLEFT", 8, -12)
		dialogbg:SetPoint("BOTTOMRIGHT", -6, 8)
		dialogbg:SetTexCoord(0.255, 1, 0.29, 1)

		local topleft = window:CreateTexture(nil, "BORDER")
		topleft:SetTexture(251963) --"Interface\\PaperDollInfoFrame\\UI-GearManager-Border"
		topleft:SetWidth(64)
		topleft:SetHeight(64)
		topleft:SetPoint("TOPLEFT")
		topleft:SetTexCoord(0.501953125, 0.625, 0, 1)

		local topright = window:CreateTexture(nil, "BORDER")
		topright:SetTexture(251963) --"Interface\\PaperDollInfoFrame\\UI-GearManager-Border"
		topright:SetWidth(64)
		topright:SetHeight(64)
		topright:SetPoint("TOPRIGHT")
		topright:SetTexCoord(0.625, 0.75, 0, 1)

		local top = window:CreateTexture(nil, "BORDER")
		top:SetTexture(251963) --"Interface\\PaperDollInfoFrame\\UI-GearManager-Border"
		top:SetHeight(64)
		top:SetPoint("TOPLEFT", topleft, "TOPRIGHT")
		top:SetPoint("TOPRIGHT", topright, "TOPLEFT")
		top:SetTexCoord(0.25, 0.369140625, 0, 1)

		local bottomleft = window:CreateTexture(nil, "BORDER")
		bottomleft:SetTexture(251963) --"Interface\\PaperDollInfoFrame\\UI-GearManager-Border"
		bottomleft:SetWidth(64)
		bottomleft:SetHeight(64)
		bottomleft:SetPoint("BOTTOMLEFT")
		bottomleft:SetTexCoord(0.751953125, 0.875, 0, 1)

		local bottomright = window:CreateTexture(nil, "BORDER")
		bottomright:SetTexture(251963) --"Interface\\PaperDollInfoFrame\\UI-GearManager-Border"
		bottomright:SetWidth(64)
		bottomright:SetHeight(64)
		bottomright:SetPoint("BOTTOMRIGHT")
		bottomright:SetTexCoord(0.875, 1, 0, 1)

		local bottom = window:CreateTexture(nil, "BORDER")
		bottom:SetTexture(251963) --"Interface\\PaperDollInfoFrame\\UI-GearManager-Border"
		bottom:SetHeight(64)
		bottom:SetPoint("BOTTOMLEFT", bottomleft, "BOTTOMRIGHT")
		bottom:SetPoint("BOTTOMRIGHT", bottomright, "BOTTOMLEFT")
		bottom:SetTexCoord(0.376953125, 0.498046875, 0, 1)

		local left = window:CreateTexture(nil, "BORDER")
		left:SetTexture(251963) --"Interface\\PaperDollInfoFrame\\UI-GearManager-Border"
		left:SetWidth(64)
		left:SetPoint("TOPLEFT", topleft, "BOTTOMLEFT")
		left:SetPoint("BOTTOMLEFT", bottomleft, "TOPLEFT")
		left:SetTexCoord(0.001953125, 0.125, 0, 1)

		local right = window:CreateTexture(nil, "BORDER")
		right:SetTexture(251963) --"Interface\\PaperDollInfoFrame\\UI-GearManager-Border"
		right:SetWidth(64)
		right:SetPoint("TOPRIGHT", topright, "BOTTOMRIGHT")
		right:SetPoint("BOTTOMRIGHT", bottomright, "TOPRIGHT")
		right:SetTexCoord(0.1171875, 0.2421875, 0, 1)

		closeButton = CreateFrame("Button", nil, window, "UIPanelCloseButton")
		closeButton:SetFrameLevel(defaultLevel+1)
		closeButton:SetPoint("TOPRIGHT", 2, 1)
		closeButton:SetScript("OnClick", addon.CloseSack)
	end

	if addon.Serialize then
		sendButton = CreateFrame("Button", "BugSackSendButton", window)
		if isModern then
			local closeLevel = window.CloseButton:GetFrameLevel()
			sendButton:SetFrameLevel(closeLevel)
			local w, h = window.CloseButton:GetSize()
			sendButton:SetSize(w, h)
			sendButton:SetPoint("RIGHT", window.CloseButton, "LEFT", -1, 0)
			sendButton:SetNormalAtlas("RedButton-Expand")
			sendButton:SetPushedAtlas("RedButton-Expand-Pressed")
			sendButton:SetDisabledAtlas("RedButton-Expand-Disabled")
			sendButton:SetHighlightAtlas("RedButton-Highlight", "ADD")
		else
			sendButton:SetFrameLevel(defaultLevel + 1)
			sendButton:SetSize(32, 32)
			sendButton:SetPoint("RIGHT", closeButton, "LEFT", 12, 0)
			sendButton:SetHitRectInsets(5, 5, 5, 5)
			sendButton:SetNormalTexture("Interface\\Buttons\\UI-Panel-BiggerButton-Up")
			sendButton:SetPushedTexture("Interface\\Buttons\\UI-Panel-BiggerButton-Down")
			sendButton:SetDisabledTexture("Interface\\Buttons\\UI-Panel-BiggerButton-Disabled")
			sendButton:SetHighlightTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Highlight", "ADD")
		end
		sendButton:SetScript("OnClick", function()
			if searchText ~= "" then
				if currentSackContents and #currentSackContents > 0 then
					showSendPopup(nil, currentSackContents)
					window:Hide()
				end
			else
				local eo = currentSackContents and currentSackContents[currentErrorIndex]
				if eo and eo.session then
					showSendPopup(eo.session)
					window:Hide()
				end
			end
		end)
		sendButton:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(L["Send bugs"])
			GameTooltip:Show()
		end)
		sendButton:SetScript("OnLeave", function(self)
			if GameTooltip:IsOwned(self) then
				GameTooltip:Hide()
			end
		end)
	end

	if isModern then
		if FoldCase then
			searchBox = CreateFrame("EditBox", nil, window.TitleContainer, "SearchBoxTemplate")
			searchBox:SetSize(200, 16)
			searchBox.Left:SetHeight(16)
			searchBox.Right:SetHeight(16)
			searchBox.Middle:SetHeight(16)
			searchBox.searchIcon:SetPoint("LEFT", 1, 0)
			searchBox:SetPoint("RIGHT", sendButton or window.CloseButton, "LEFT", -6, 0)
		end

		countLabel = window.TitleContainer:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		if searchBox then
			countLabel:SetPoint("RIGHT", searchBox, "LEFT", -11, 0)
		else
			countLabel:SetPoint("RIGHT", sendButton or window.CloseButton, "LEFT", -5, 0)
		end

		sessionLabel = window.TitleContainer:CreateFontString(nil, "OVERLAY", "GameFontNormalLeft")
		sessionLabel:SetPoint("LEFT", window.TitleContainer, "LEFT", 40, isRetail and -1 or 0)
		sessionLabel:SetPoint("RIGHT", countLabel, "LEFT", -8, 0)
	else
		if FoldCase then
			searchBox = CreateFrame("EditBox", nil, window, "SearchBoxTemplate")
			searchBox:SetFrameLevel(defaultLevel + 1)
			searchBox:SetSize(180, 20)
			searchBox:SetPoint("RIGHT", titlebg, "RIGHT", -4, 0)
		end

		countLabel = window:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		if searchBox then
			countLabel:SetPoint("RIGHT", searchBox, "LEFT", -11, 0)
		else
			countLabel:SetPoint("RIGHT", titlebg, "RIGHT", -6, 0)
		end

		sessionLabel = window:CreateFontString(nil, "ARTWORK", "GameFontNormalLeft")
		sessionLabel:SetPoint("LEFT", titlebg, "LEFT", 6, 0)
		sessionLabel:SetPoint("RIGHT", countLabel, "LEFT", -8, 0)
	end
	countLabel:SetJustifyH("RIGHT")
	countLabel:SetTextColor(1, 1, 1, 1)
	sessionLabel:SetWordWrap(false)

	if searchBox then
		searchBox:SetMaxLetters(50)
		searchBox:HookScript("OnTextChanged", function(self)
			local text = self:GetText():trim()
			if text == searchText then
				return
			end
			searchText = text
			if window:IsShown() then
				updateSackDisplay(true)
			end
		end)
	end

	if isModern then
		nextButton = CreateFrame("Button", "BugSackNextButton", window, "SharedButtonTemplate")
		nextButton:SetPoint("BOTTOMRIGHT", window, isRetail and -5 or -8, isRetail and 5 or 8)
	else
		nextButton = CreateFrame("Button", "BugSackNextButton", window, "UIPanelButtonTemplate")
		nextButton:SetPoint("BOTTOMRIGHT", window, -11, 16)
	end
	nextButton:SetHeight(40)
	nextButton:SetWidth(200)
	nextButton:SetText(L["Next >"])
	nextButton:SetScript("OnClick", function()
		if IsShiftKeyDown() then
			currentErrorIndex = #currentSackContents
		else
			currentErrorIndex = currentErrorIndex + 1
		end
		updateSackDisplay()
	end)

	if isModern then
		prevButton = CreateFrame("Button", "BugSackPrevButton", window, "SharedButtonTemplate")
		prevButton:SetPoint("BOTTOMLEFT", window, isRetail and 5 or 8, isRetail and 5 or 8)
	else
		prevButton = CreateFrame("Button", "BugSackPrevButton", window, "UIPanelButtonTemplate")
		prevButton:SetPoint("BOTTOMLEFT", window, 14, 16)
	end
	prevButton:SetHeight(40)
	prevButton:SetWidth(200)
	prevButton:SetText(L["< Previous"])
	prevButton:SetScript("OnClick", function()
		if IsShiftKeyDown() then
			currentErrorIndex = 1
		else
			currentErrorIndex = currentErrorIndex - 1
		end
		updateSackDisplay()
	end)

	highlightButton = CreateFrame("Button", "BugSackHighlightButton", window, isModern and "SharedButtonTemplate" or "UIPanelButtonTemplate")
	highlightButton:SetPoint("LEFT", prevButton, "RIGHT")
	highlightButton:SetPoint("RIGHT", nextButton, "LEFT")
	highlightButton:SetHeight(40)
	highlightButton:SetText(L.highlight)
	highlightButton:SetScript("OnClick", function()
		textArea:SetFocus()
		textArea:HighlightText()
	end)

	wipeButton = CreateFrame("Button", "BugSackWipeButton", window, isModern and "SharedButtonTemplate" or "UIPanelButtonTemplate")
	wipeButton:SetPoint("LEFT", prevButton, "RIGHT")
	wipeButton:SetPoint("RIGHT", nextButton, "LEFT")
	wipeButton:SetHeight(40)
	wipeButton:SetText(L["Wipe saved bugs"])
	wipeButton:SetScript("OnClick", function()
		addon:Reset()
	end)
	wipeButton:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(L["Wipe saved bugs"])
		GameTooltip:AddLine(L.wipeDesc, 1, 1, 1, 1)
		GameTooltip:Show()
	end)
	wipeButton:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)

	if isModern then
		scrollArea = CreateFrame("ScrollFrame", nil, window, "ScrollFrameTemplate")
		scrollArea:SetPoint("TOPLEFT", window, "TOPLEFT", 8, -42)
		scrollArea:SetPoint("BOTTOMRIGHT", nextButton, "TOPRIGHT", isRetail and -22 or -20, 2)

		textArea = CreateFrame("EditBox", "BugSackScrollText", scrollArea)
		scrollArea:SetScrollChild(textArea)
		textArea:SetTextColor(1, 1, 1, 1)
	else
		scrollArea = CreateFrame("ScrollFrame", nil, window, "UIPanelScrollFrameTemplate")
		scrollArea:SetPoint("TOPLEFT", window, "TOPLEFT", 16, -36)
		scrollArea:SetPoint("BOTTOMRIGHT", nextButton, "TOPRIGHT", -24, 8)

		textArea = CreateFrame("EditBox", "BugSackScrollText", scrollArea)
		scrollArea:SetScrollChild(textArea)
		textArea:SetTextColor(0.5, 0.5, 0.5, 1)
	end
	textArea:SetAutoFocus(false)
	textArea:SetMultiLine(true)
	textArea:SetFontObject(_G[addon.db.fontSize] or GameFontHighlightSmall)
	textArea:SetMaxLetters(99999)
	textArea:EnableMouse(true)
	textArea:SetScript("OnEscapePressed", textArea.ClearFocus)
	textArea:SetWidth(750)

	optionsFrame = CreateFrame("Frame", nil, window)
	optionsFrame:SetAllPoints(scrollArea)
	addon:CreateOptionsTab(optionsFrame)

	if isModern then
		local allBugsTab = CreateFrame("Button", "BugSackTabAll", window, "PanelTabButtonTemplate")
		allBugsTab:SetPoint("BOTTOMLEFT", 10, -30)
		allBugsTab:SetClampedToScreen(true)
		allBugsTab.Text:SetText(L["All bugs"])
		allBugsTab:SetScript("OnClick", setActiveMethod)
		allBugsTab.bugs = "all"

		local currentSessionTab = CreateFrame("Button", "BugSackTabSession", window, "PanelTabButtonTemplate")
		currentSessionTab:SetPoint("LEFT", allBugsTab, "RIGHT", 4, 0)
		currentSessionTab:SetClampedToScreen(true)
		currentSessionTab.Text:SetText(L["Current session"])
		currentSessionTab:SetScript("OnClick", setActiveMethod)
		currentSessionTab.bugs = "currentSession"

		local previousSessionTab = CreateFrame("Button", "BugSackTabLast", window, "PanelTabButtonTemplate")
		previousSessionTab:SetPoint("LEFT", currentSessionTab, "RIGHT", 4, 0)
		previousSessionTab:SetClampedToScreen(true)
		previousSessionTab.Text:SetText(L["Previous session"])
		previousSessionTab:SetScript("OnClick", setActiveMethod)
		previousSessionTab.bugs = "previousSession"

		local optionsTab = CreateFrame("Button", "BugSackTabOptions", window, "PanelTabButtonTemplate")
		optionsTab:SetPoint("LEFT", previousSessionTab, "RIGHT", 4, 0)
		optionsTab:SetClampedToScreen(true)
		optionsTab.Text:SetText(OPTIONS)
		optionsTab:SetScript("OnClick", setActiveMethod)

		tabs = { allBugsTab, currentSessionTab, previousSessionTab, optionsTab }
		for i = 1, #tabs do
			local tab = tabs[i]
			if i == 1 then
				PanelTemplates_SelectTab(tab)
			else
				PanelTemplates_DeselectTab(tab)
			end
		end
	else
		local all = CreateFrame("Button", "BugSackTabAll", window, "CharacterFrameTabButtonTemplate")
		all:SetPoint("TOPLEFT", window, "BOTTOMLEFT", isRetail and 10 or 0, isRetail and 6 or 8)
		all:SetText(L["All bugs"])
		all:SetScript("OnLoad", nil)
		all:SetScript("OnShow", nil)
		all:SetScript("OnClick", setActiveMethod)
		all.bugs = "all"

		local session = CreateFrame("Button", "BugSackTabSession", window, "CharacterFrameTabButtonTemplate")
		session:SetPoint("LEFT", all, "RIGHT")
		session:SetText(L["Current session"])
		session:SetScript("OnLoad", nil)
		session:SetScript("OnShow", nil)
		session:SetScript("OnClick", setActiveMethod)
		session.bugs = "currentSession"

		local last = CreateFrame("Button", "BugSackTabLast", window, "CharacterFrameTabButtonTemplate")
		last:SetPoint("LEFT", session, "RIGHT")
		last:SetText(L["Previous session"])
		last:SetScript("OnLoad", nil)
		last:SetScript("OnShow", nil)
		last:SetScript("OnClick", setActiveMethod)
		last.bugs = "previousSession"

		local options = CreateFrame("Button", "BugSackTabOptions", window, "CharacterFrameTabButtonTemplate")
		options:SetPoint("LEFT", last, "RIGHT")
		options:SetText(OPTIONS)
		options:SetScript("OnLoad", nil)
		options:SetScript("OnShow", nil)
		options:SetScript("OnClick", setActiveMethod)

		tabs = { all, session, last, options }
		local size = 500 / 3
		for i, t in next, tabs do
			PanelTemplates_TabResize(t, nil, size, size)
			if i == 1 then
				PanelTemplates_SelectTab(t)
			else
				PanelTemplates_DeselectTab(t)
			end
		end
	end
end

-- Called when the sack is supposed to be opened or refreshed,
-- and can only be called by :OpenSack or something that is available
-- from the sack window, so we know that currentSackContents is set.
local function show()
	if createBugSack then
		createBugSack()
		createBugSack = nil
	end
	updateSackDisplay(true)
	window:Show()
end

function addon:CloseSack()
	if window and window:IsShown() then
		window:Hide()
	end
end

function addon:OpenSack()
	if window and window:IsShown() then
		-- Window is already open, we just need to update various texts.
		return
	end
	if state == "BugSackTabOptions" then
		state = "BugSackTabAll"
	end

	-- XXX we should show the most recent error (from this session) that has not previously been shown in the sack
	-- XXX so, 5 errors are caught, the user clicks the icon, we start it at the first of those 5 errors.
	--[[if not currentSackContents then
		currentSackContents = BugGrabber:GetDB(currentSackSession)
	end]]
	show()
end

function addon:OpenConfig()
	state = "BugSackTabOptions"
	show()
end
