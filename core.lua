local addonName, addon = ...

-----------------------------------------------------------------------
-- Make sure we are prepared
--

local function print(...)
	_G.print("|cFF33FF99BugSack:|r", ...)
end
if not LibStub then
	print("BugSack requires LibStub.")
	return
end

local L = addon.L
local BugGrabber = BugGrabber
if not BugGrabber then
	local f = CreateFrame("Frame")
	local Timer = C_Timer.After
	f:SetScript("OnEvent", function(self, event)
		self:UnregisterEvent(event)
		self:SetScript("OnEvent", nil)
		Timer(0, function() -- Timers aren't fully functional until 1 frame after loading is done, this ensures the message stays onscreen for 20 seconds as desired
			print(L.bugGrabberMissing)
			if RaidWarningUtil and RaidWarningUtil.AddMessage then
				RaidWarningUtil.AddMessage(L.bugGrabberMissing, { r = 1, g = 1, b = 1 }, 20)
			else
				RaidNotice_AddMessage(RaidBossEmoteFrame, L.bugGrabberMissing, { r = 1, g = 1, b = 1 }, 20)
			end
		end)
	end)
	f:RegisterEvent("LOADING_SCREEN_DISABLED")
	return
end

-- We seem fine, let the world access us.
_G[addonName] = addon
addon.healthCheck = true

-- Sound
local LibSharedMedia = LibStub("LibSharedMedia-3.0")
LibSharedMedia:Register("sound", "BugSack: Fatality", "Interface\\AddOns\\BugSack\\Media\\error.ogg")

-----------------------------------------------------------------------
-- Utility
--

local onError
do
	local prevError = GetTime()-10
	local errorList = {}
	function onError(_, errorID)
		local t = GetTime()
		if t - prevError > 3 and (not errorList[errorID] or t - errorList[errorID] > 30) then
			errorList[errorID] = t
			prevError = t
			if not addon.db.mute then
				local sound = LibSharedMedia:Fetch("sound", addon.db.soundMedia)
				if addon.db.useMaster then
					PlaySoundFile(sound, "Master")
				else
					PlaySoundFile(sound)
				end
			end
			if addon.db.chatframe then
				print(L["There's a bug in your soup!"])
			end
		end
		-- If the frame is shown, we need to update it.
		if (addon.db.auto and not InCombatLockdown()) or (BugSackFrame and BugSackFrame:IsShown()) then
			addon:OpenSack()
		end
		addon:UpdateDisplay()
	end
end

-----------------------------------------------------------------------
-- API
--

function addon:UpdateDisplay()
	-- noop, hooked by displays
end

function addon:GetErrors(sessionId)
	-- XXX I've never liked this function, maybe a BugGrabber redesign is in order,
	-- XXX where we have one subtable in the DB per session ID.
	if sessionId then
		local errors = {}
		local db = BugGrabber:GetDB()
		for i, e in next, db do
			if sessionId == e.session then
				errors[#errors + 1] = e
			end
		end
		return errors
	else
		return BugGrabber:GetDB()
	end
end

function addon:GetErrorCount(sessionId)
	local db = BugGrabber:GetDB()
	if sessionId then
		local count = 0
		for i = 1, #db do
			if sessionId == db[i].session then
				count = count + 1
			end
		end
		return count
	else
		return #db
	end
end

do
	local function colorStack(ret)
		ret = ret:gsub("Interface/AddOns/", "")
		ret = ret:gsub("^%.%.%.[^/]+/AddOns/", "")
		ret = ret:gsub("^%.%.%.[^/]*dOns/", "")
		ret = ret:gsub("<([^>]+:)(%d+)>", "|cffffea00<%1|cff00ff00%2|r>|r") -- File paths wrapped in <> e.g. <Addon/Module.lua:188>
		ret = ret:gsub("%[([^%]]+)%]:(%d+):", "|cffffea00[%1]:|cff00ff00%2|r:|r") -- File paths wrapped in [] e.g. [Addon/Module.lua]:69:
		ret = ret:gsub("\"[^\"\n]-\"", "|cff8888ff%0|r") -- Quotes ""
		ret = ret:gsub("'[^'\n ]-'", "|cff8888ff%0|r") -- Quotes ''
		ret = ret:gsub("`[^`\n ]-`", "|cff8888ff%0|r") -- Quotes ``
		ret = ret:gsub("'%(for generator%)'", "|cff8888ff%0|r") -- Quote '(for generator)'
		return ret
	end
	addon.ColorStack = colorStack

	local function colorLocals(ret)
		ret = ret:gsub("|(%a)", "||%1"):gsub("|$", "||") -- Pipes
		ret = ret:gsub("> %@(.-):(%d+)", "> @|cffeda55f%1|r:|cff00ff00%2|r") -- Files/Line Numbers of locals
		ret = ret:gsub("(\n +)([^=\"\n]+)=", "%1|cffffff80%2|r=") -- Table keys
		ret = ret:gsub("=(%-?%d%d*%.?%d*)\n", "=|cffff7fff%1|r\n") -- locals: number (5 or -5 or -5.5)
		ret = ret:gsub("=nil\n", "=|cffff7f7fnil|r\n") -- locals: nil
		ret = ret:gsub("=true\n", "=|cffff9100true|r\n") -- locals: true
		ret = ret:gsub("=false\n", "=|cffff9100false|r\n") -- locals: false
		ret = ret:gsub("=<([^>]+)>", "=|cffffea00<%1>|r") -- Things wrapped in <>
		return ret
	end
	addon.ColorLocals = colorLocals

	local errorFormat = "%dx %s"
	local errorFormatLocals = "%dx %s\n\nLocals:\n%s"
	local EscapeDecimalNonPrintables = C_StringUtil and C_StringUtil.EscapeDecimalNonPrintables or function(err) return err end
	function addon:FormatError(err)
		if not err.locals then
			local message = EscapeDecimalNonPrintables(err.message)
			local stack = err.stack and EscapeDecimalNonPrintables(err.stack) or ""

			local s = colorStack(message .. "\n" .. stack)
			return errorFormat:format(err.counter or -1, s)
		else
			local message = EscapeDecimalNonPrintables(err.message)
			local stack = err.stack and EscapeDecimalNonPrintables(err.stack) or ""
			local locals = EscapeDecimalNonPrintables(err.locals)

			local s = colorStack(message .. "\n" .. stack)
			local l = colorLocals(locals)
			return errorFormatLocals:format(err.counter or -1, s, l)
		end
	end
end

function addon:Reset()
	BugGrabber:Reset()
	self:UpdateDisplay()
	print(L["All stored bugs have been exterminated painfully."])
end

local CHAT_MSG_ADDON
do
	local CHUNK_DATA_SIZE = 240
	local SEND_INTERVAL_SECONDS = 0.1
	local THROTTLE_RETRY_SECONDS = 0.5
	local MAX_RECEIVE_CHUNKS = 2000
	local RECEIVE_TIMEOUT_SECONDS = 60

	local SEND_RESULT_SUCCESS = Enum.SendAddonMessageResult.Success
	local SEND_RESULT_ADDON_THROTTLE = Enum.SendAddonMessageResult.AddonMessageThrottle
	local SEND_RESULT_CHANNEL_THROTTLE = Enum.SendAddonMessageResult.ChannelThrottle
	local COMPRESSION_METHOD_DEFLATE = Enum.CompressionMethod.Deflate
	local COMPRESSION_LEVEL_SIZE = Enum.CompressionLevel.OptimizeForSize

	local SendAddonMessage = C_ChatInfo.SendAddonMessage
	local SerializeCBOR = C_EncodingUtil.SerializeCBOR
	local DeserializeCBOR = C_EncodingUtil.DeserializeCBOR
	local CompressString = C_EncodingUtil.CompressString
	local DecompressString = C_EncodingUtil.DecompressString
	local EncodeBase64 = C_EncodingUtil.EncodeBase64
	local DecodeBase64 = C_EncodingUtil.DecodeBase64
	local Ambiguate = Ambiguate
	local After = C_Timer.After

	local sendQueue = {}
	local isSending = false
	local nextTransferId = time() % 9000
	local incomingTransfers = {}
	local pendingBugs = {}
	local nextPendingId = 0

	local function processSendQueue()
		local transfer = sendQueue[1]
		if not transfer then
			isSending = false
			return
		end

		local chunk = transfer.chunks[transfer.index]
		local result = SendAddonMessage("BugSack", chunk, "WHISPER", transfer.target)
		if result == SEND_RESULT_SUCCESS then
			transfer.index = transfer.index + 1
			if transfer.index > #transfer.chunks then
				table.remove(sendQueue, 1)
				local sentMessage = L.bugsSent:format(transfer.count, transfer.target)
				print(sentMessage)
				if not sendQueue[1] then
					isSending = false
					return
				end
			end
			After(SEND_INTERVAL_SECONDS, processSendQueue)
		elseif result == SEND_RESULT_ADDON_THROTTLE or result == SEND_RESULT_CHANNEL_THROTTLE then
			After(THROTTLE_RETRY_SECONDS, processSendQueue)
		else
			table.remove(sendQueue, 1)
			if sendQueue[1] then
				After(SEND_INTERVAL_SECONDS, processSendQueue)
			else
				isSending = false
			end
		end
	end

	function addon:SendBugsToUser(player, session)
		if type(player) ~= "string" then
			error(L["Player needs to be a valid name."])
		end
		player = player:trim()
		if strlenutf8(player) < 2 then
			error(L["Player needs to be a valid name."])
		end

		local errors = type(session) == "table" and session or self:GetErrors(session)
		if not errors or #errors == 0 then
			return
		end

		local payload = {}
		for i = 1, #errors do
			local err = errors[i]
			payload[i] = {
				message = err.message,
				stack = err.stack,
				locals = err.locals,
				counter = err.counter,
				time = err.time,
			}
		end

		local serializeOk, serialized = pcall(SerializeCBOR, payload)
		if not serializeOk or not serialized or serialized == "" then
			return
		end
		local compressed = CompressString(serialized, COMPRESSION_METHOD_DEFLATE, COMPRESSION_LEVEL_SIZE)
		if not compressed or compressed == "" then
			return
		end
		local encoded = EncodeBase64(compressed)
		if not encoded or encoded == "" then
			return
		end

		nextTransferId = (nextTransferId % 9999) + 1
		local totalLength = #encoded
		local totalChunks = math.ceil(totalLength / CHUNK_DATA_SIZE)
		local chunks = {}
		for chunkIndex = 1, totalChunks do
			local startOffset = (chunkIndex - 1) * CHUNK_DATA_SIZE + 1
			local endOffset = chunkIndex * CHUNK_DATA_SIZE
			local chunkData = encoded:sub(startOffset, endOffset)
			chunks[chunkIndex] = ("%d:%d:%d:%s"):format(nextTransferId, chunkIndex, totalChunks, chunkData)
		end

		sendQueue[#sendQueue + 1] = {
			target = player,
			count = #payload,
			chunks = chunks,
			index = 1,
		}
		if not isSending then
			isSending = true
			processSendQueue()
		end
	end

	local function acceptPendingBugs(_, link)
		local idText = link:match("^addon:bugsack:(%d+)$")
		local pendingId = tonumber(idText)
		local pending = pendingId and pendingBugs[pendingId]
		if not pending then
			return
		end

		pendingBugs[pendingId] = nil
		if not next(pendingBugs) then
			EventRegistry:UnregisterCallback("SetItemRef", pendingBugs)
		end

		local sessionId = BugGrabber:GetSessionId()
		local errors = pending.errors
		for i = 1, #errors do
			local err = errors[i]
			err.session = sessionId
			BugGrabber:StoreError(err)
		end

		addon:UpdateDisplay()
		local storedMessage = L.bugsStored:format(#errors, pending.sender)
		print(storedMessage)
	end

	local function receivePayload(sender, encodedPayload)
		local decodeOk, decoded = pcall(DecodeBase64, encodedPayload)
		if not decodeOk or not decoded then
			local failMessage = L["Failure to deserialize incoming data from %s."]:format(sender)
			print(failMessage)
			return
		end
		local decompressOk, decompressed = pcall(DecompressString, decoded, COMPRESSION_METHOD_DEFLATE)
		if not decompressOk or not decompressed then
			local failMessage = L["Failure to deserialize incoming data from %s."]:format(sender)
			print(failMessage)
			return
		end
		local deserializeOk, errors = pcall(DeserializeCBOR, decompressed)
		if not deserializeOk or type(errors) ~= "table" then
			local failMessage = L["Failure to deserialize incoming data from %s."]:format(sender)
			print(failMessage)
			return
		end

		local receivedErrors = {}
		for i = 1, #errors do
			local err = errors[i]
			if type(err) == "table" and type(err.message) == "string" then
				receivedErrors[#receivedErrors + 1] = {
					message = err.message,
					stack = type(err.stack) == "string" and err.stack or nil,
					locals = type(err.locals) == "string" and err.locals or nil,
					counter = type(err.counter) == "number" and err.counter or 1,
					time = (type(err.time) == "number" or type(err.time) == "string") and err.time or time(),
					source = sender,
				}
			end
		end

		if #receivedErrors > 0 then
			if not next(pendingBugs) then
				EventRegistry:RegisterCallback("SetItemRef", acceptPendingBugs, pendingBugs)
			end
			nextPendingId = nextPendingId + 1
			pendingBugs[nextPendingId] = {
				sender = sender,
				errors = receivedErrors,
			}
			local acceptLink = ("|cffeda55f|Haddon:bugsack:%d|h[%s]|h|r"):format(nextPendingId, L.clickHere)
			local pendingMessage = L.acceptBugs:format(acceptLink, #receivedErrors, sender)
			print(pendingMessage)
		else
			local failMessage = L["Failure to deserialize incoming data from %s."]:format(sender)
			print(failMessage)
		end
	end

	function CHAT_MSG_ADDON(_, _, prefix, message, channel, sender)
		if prefix ~= "BugSack" or channel ~= "WHISPER" then
			return
		end

		local transferIdText, chunkIndexText, totalChunksText, chunkData = message:match("^(%d+):(%d+):(%d+):(.+)$")
		local transferId = tonumber(transferIdText)
		local chunkIndex = tonumber(chunkIndexText)
		local totalChunks = tonumber(totalChunksText)
		if not transferId or not chunkIndex or not totalChunks or not chunkData then
			return
		end
		if totalChunks < 1 or totalChunks > MAX_RECEIVE_CHUNKS or chunkIndex < 1 or chunkIndex > totalChunks then
			return
		end

		sender = Ambiguate(sender, "none")
		if totalChunks == 1 then
			incomingTransfers[sender] = nil
			receivePayload(sender, chunkData)
			return
		end

		local now = time()
		local transfer = incomingTransfers[sender]
		if not transfer or transfer.id ~= transferId or transfer.totalChunks ~= totalChunks
			or (now - transfer.lastUpdated) > RECEIVE_TIMEOUT_SECONDS
		then
			transfer = {
				id = transferId,
				totalChunks = totalChunks,
				receivedCount = 0,
				lastUpdated = now,
				chunks = {},
			}
			incomingTransfers[sender] = transfer
		end

		if not transfer.chunks[chunkIndex] then
			transfer.chunks[chunkIndex] = chunkData
			transfer.receivedCount = transfer.receivedCount + 1
		end
		transfer.lastUpdated = now

		if transfer.receivedCount == totalChunks then
			incomingTransfers[sender] = nil
			local fullPayload = table.concat(transfer.chunks)
			receivePayload(sender, fullPayload)
		end
	end
end

-----------------------------------------------------------------------
-- Initialize
--

do
	SlashCmdList.BugSack = function()
		addon:OpenSack()
	end
	SLASH_BugSack1 = "/bugsack"

	if type(BugSackDB) ~= "table" then
		BugSackDB = {}
	end
	local sv = BugSackDB
	if type(sv.mute) ~= "boolean" then
		sv.mute = false
	end
	if type(sv.auto) ~= "boolean" then
		sv.auto = false
	end
	if type(sv.chatframe) ~= "boolean" then
		sv.chatframe = false
	end
	if type(sv.soundMedia) ~= "string" then
		sv.soundMedia = "BugSack: Fatality"
	end
	if not LibSharedMedia:IsValid("sound", sv.soundMedia) then -- Don't immediately reset, wait for all addons to load their media
		local f = CreateFrame("Frame")
		f:SetScript("OnEvent", function(self, event)
			self:UnregisterEvent(event)
			self:SetScript("OnEvent", nil)
			if not LibSharedMedia:IsValid("sound", sv.soundMedia) then
				sv.soundMedia = "BugSack: Fatality"
			end
		end)
		f:RegisterEvent("PLAYER_LOGIN")
	end
	if type(sv.fontSize) ~= "string" or (
		sv.fontSize ~= "GameFontHighlightSmall" and
		sv.fontSize ~= "GameFontHighlight" and
		sv.fontSize ~= "GameFontHighlightMedium" and
		sv.fontSize ~= "GameFontHighlightLarge"
	) then
		sv.fontSize = "GameFontHighlight"
	end
	if type(sv.altwipe) ~= "boolean" then
		sv.altwipe = false
	end
	if type(sv.useMaster) ~= "boolean" then
		sv.useMaster = false
	end
	addon.db = sv

	-- Wait until all BugSack files (sack.lua, config.lua, ldb.lua) have loaded
	local initFrame = CreateFrame("Frame")
	initFrame:SetScript("OnEvent", function(self, event, name)
		if name == addonName then
			self:UnregisterEvent(event)
			self:SetScript("OnEvent", CHAT_MSG_ADDON)
			self:RegisterEvent("CHAT_MSG_ADDON")
			C_ChatInfo.RegisterAddonMessagePrefix("BugSack")

			-- Set up our error event handler
			EventRegistry:RegisterCallback("BugGrabber.BugGrabbed", onError, {})
			EventRegistry:TriggerEvent("BugGrabber.DisplayRegistered")

			-- Make sure we grab any errors fired before BugSack finished loading.
			if addon:GetErrorCount(BugGrabber:GetSessionId()) > 0 then
				if not addon.db.mute then
					local sound = LibSharedMedia:Fetch("sound", addon.db.soundMedia)
					if addon.db.useMaster then
						PlaySoundFile(sound, "Master")
					else
						PlaySoundFile(sound)
					end
				end
				if addon.db.chatframe then
					print(L["There's a bug in your soup!"])
				end
				if addon.db.auto and not InCombatLockdown() then
					addon:OpenSack()
				end
				addon:UpdateDisplay()
			end
		end
	end)
	initFrame:RegisterEvent("ADDON_LOADED")
end
