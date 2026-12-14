-- Chat, settings, the formula detection and the slash command.

local ADDON, ns = ...
local Decoder = ns.Decoder

local Core = {}
ns.Core = Core

local DEFAULTS = {
	enabled = true,
	formula = "auto",      -- auto, classic or retail
	alternatives = 0,      -- runners-up shown inline after each guessed word
	color = "ffa0a0a0",
	learned = {},          -- word -> true, names and places picked up in game
	detect = { classic = 0, retail = 0, messages = 0 },
	minimap = { show = false, angle = 200 }, -- the minimap button, off until turned on in Options
}

-- Detection decides once this many Common messages have been scored and the better formula
-- leads by at least this much per word on average (log-probability). In the tests the right
-- formula leads by several points per word, so this margin is far from noise.
Core.DETECT_MESSAGES = 5
Core.DETECT_MARGIN = 0.5
Core.MAX_LEARNED = 1000
Core.HISTORY = 20

local db
local history = {}   -- recent decodes, newest last
local byLine = {}    -- lineID -> rewritten message, so several chat frames share one decode
local byLineCount = 0

local function print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99Cross-Faction Translator|r: " .. msg)
end
Core.print = print

local function copyDefaults(dst, src)
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then dst[k] = {} end
			copyDefaults(dst[k], v)
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
end

-- The formula the server is taken to use. Before detection settles, retail clients (11.x on)
-- are taken to use the retail one and everything older the classic one.
function Core.Formula()
	if db.formula ~= "auto" then return db.formula end
	local d = db.detect
	if d.messages >= Core.DETECT_MESSAGES then
		local lead = (d.classic - d.retail) / d.messages
		if lead >= Core.DETECT_MARGIN then return "classic" end
		if -lead >= Core.DETECT_MARGIN then return "retail" end
	end
	local interface = select(4, GetBuildInfo())
	return (interface and interface >= 110000) and "retail" or "classic"
end

function Core.DetectionSettled()
	local d = db.detect
	return d.messages >= Core.DETECT_MESSAGES and math.abs(d.classic - d.retail) / d.messages >= Core.DETECT_MARGIN
end

local LANGUAGE_BY_NAME = { Orcish = Decoder.ORCISH, Common = Decoder.COMMON }

-- Orcish or Common when the player cannot understand it, otherwise nil.
function Core.LanguageToDecode(languageName, languageID)
	local lang = (languageID == Decoder.ORCISH or languageID == Decoder.COMMON) and languageID
		or LANGUAGE_BY_NAME[languageName]
	if not lang then return nil end
	for i = 1, GetNumLanguages() do
		local name, id = GetLanguageByIndex(i)
		if id == lang or name == languageName then return nil end
	end
	return lang
end

function Core.Learn(word)
	if Decoder.AddWord(word, Decoder.TierCount(3)) then
		local n = 0
		for _ in pairs(db.learned) do n = n + 1 end
		if n < Core.MAX_LEARNED then db.learned[word:lower()] = true end
		return true
	end
	return false
end

local function learnText(text)
	if not text then return end
	for word in text:gmatch("[%a']+") do Core.Learn(word) end
end

-- Names the other faction may say: yours, your group's, your target's, and where you are.
function Core.LearnSurroundings()
	learnText(UnitName("player"))
	learnText(UnitName("target"))
	for i = 1, 4 do learnText(UnitName("party" .. i)) end
	for i = 1, 40 do learnText(UnitName("raid" .. i)) end
	learnText(GetRealZoneText())
	learnText(GetSubZoneText())
end

local function render(result)
	local n = db.alternatives
	if n <= 0 then return result.text end
	local parts = {}
	for i, w in ipairs(result.words) do
		if w.guess and #w.alternatives > 1 then
			local alts = {}
			for k = 2, math.min(#w.alternatives, n + 1) do alts[#alts + 1] = w.alternatives[k] end
			parts[i] = w.guess .. "/" .. table.concat(alts, "/")
		else
			parts[i] = w.guess or w.seen
		end
	end
	return table.concat(parts, " ")
end

-- Decodes a message heard in lang, records it for /cft last and, for Common, scores both
-- formulas for the detection. Returns the decode.
function Core.Hear(msg, lang, author)
	local formula = Core.Formula()
	local result = Decoder.Decode(msg, lang, formula)
	if lang == Decoder.COMMON and db.formula == "auto" and not Core.DetectionSettled() and result.known >= 2 then
		local other = formula == "classic" and "retail" or "classic"
		local otherResult = Decoder.Decode(msg, lang, other)
		local d = db.detect
		d[formula] = d[formula] + result.score
		d[other] = d[other] + (otherResult.score or -30)
		d.messages = d.messages + 1
		if Core.DetectionSettled() then
			print("the server uses the " .. Core.Formula() .. " formula (found from " .. d.messages .. " messages).")
			if Core.Formula() ~= formula then result = Decoder.Decode(msg, lang, Core.Formula()) end
		end
	end
	result.author, result.lang, result.seen = author, lang, msg
	history[#history + 1] = result
	if #history > Core.HISTORY then table.remove(history, 1) end
	return result
end

function Core.ChatFilter(_, _, msg, author, languageName, ...)
	if not db or not db.enabled then return false end
	local languageID, lineID = select(7, ...)
	local lang = Core.LanguageToDecode(languageName, languageID)
	if not lang or not msg or msg == "" then return false end
	if author and Ambiguate and Ambiguate(author, "short") == UnitName("player") then return false end
	local rewritten = lineID and byLine[lineID]
	if not rewritten then
		local result = Core.Hear(msg, lang, author)
		if result.known == 0 then return false end
		rewritten = msg .. " |c" .. db.color .. "(" .. render(result) .. ")|r"
		if lineID then
			byLineCount = byLineCount + 1
			if byLineCount > 200 then byLine, byLineCount = {}, 1 end
			byLine[lineID] = rewritten
		end
	end
	return false, rewritten, author, languageName, ...
end

local function parseLanguage(word)
	word = word and word:lower()
	if word == "orcish" or word == "orc" or word == "o" then return Decoder.ORCISH end
	if word == "common" or word == "c" or word == "human" then return Decoder.COMMON end
end

local function describe(result, header)
	print(header)
	for _, w in ipairs(result.words) do
		if w.guess then
			DEFAULT_CHAT_FRAME:AddMessage("  " .. w.seen .. ": " .. table.concat(w.alternatives, ", "))
		else
			DEFAULT_CHAT_FRAME:AddMessage("  " .. w.seen .. ": (not a language word)")
		end
	end
end

local HELP = {
	"/cft on | off - decode Orcish and Common in chat",
	"/cft last [n] - the last message heard (or the nth from last), with each word's likeliest meanings",
	"/cft decode orcish|common <words> - decode words you type in",
	"/cft preview orcish|common <text> - what the other faction sees when you say it",
	"/cft alts 0-3 - runners-up shown after each word in chat",
	"/cft formula auto|classic|retail - how the server picks words",
	"/cft learn <word> - add a word or name",
	"/cft status",
}

function Core.Slash(input)
	local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
	cmd = cmd:lower()
	if cmd == "on" or cmd == "off" then
		db.enabled = cmd == "on"
		print(db.enabled and "decoding chat." or "not decoding chat.")
		ns.MinimapButton.Update()
	elseif cmd == "last" then
		local n = tonumber(rest) or 1
		local result = history[#history - n + 1]
		if not result then
			print("nothing heard yet.")
		else
			describe(result, (result.author or "?") .. " in " .. Decoder.LANGUAGE_NAMES[result.lang] .. ": " .. result.text)
		end
	elseif cmd == "decode" then
		local langWord, text = rest:match("^(%S+)%s+(.+)$")
		local lang = parseLanguage(langWord)
		if not lang then return print("usage: /cft decode orcish|common <words>") end
		local result = Decoder.Decode(text, lang, Core.Formula())
		describe(result, result.text)
	elseif cmd == "preview" then
		local langWord, text = rest:match("^(%S+)%s+(.+)$")
		local lang = parseLanguage(langWord)
		if not lang then return print("usage: /cft preview orcish|common <text>") end
		print("in " .. Decoder.LANGUAGE_NAMES[lang] .. " they see: " .. Decoder.Garble(text, lang, Core.Formula()))
	elseif cmd == "alts" then
		local n = tonumber(rest)
		if not n or n < 0 or n > 3 then return print("usage: /cft alts 0-3") end
		db.alternatives = math.floor(n)
		print(n == 0 and "showing the best guess only." or ("showing " .. db.alternatives .. " runner-up(s) after each word."))
	elseif cmd == "formula" then
		local f = rest:lower()
		if f ~= "auto" and not Decoder.FORMULAS[f] then return print("usage: /cft formula auto|classic|retail") end
		db.formula = f
		if f == "auto" then db.detect = { classic = 0, retail = 0, messages = 0 } end
		print("formula: " .. f .. (f == "auto" and " (detection restarted, using " .. Core.Formula() .. " until it settles)" or ""))
	elseif cmd == "learn" then
		if rest == "" then return print("usage: /cft learn <word>") end
		local added = 0
		for word in rest:gmatch("[%a']+") do
			if Core.Learn(word) then added = added + 1 end
		end
		print(added > 0 and ("learned " .. added .. " word(s).") or "already known.")
	elseif cmd == "status" then
		local d = db.detect
		local state
		if db.formula ~= "auto" then
			state = "set by hand"
		elseif Core.DetectionSettled() then
			state = string.format("detected from %d messages, %.2f per word apart", d.messages, math.abs(d.classic - d.retail) / d.messages)
		else
			state = string.format("not settled yet, %d of %d Common messages scored", d.messages, Core.DETECT_MESSAGES)
		end
		print(string.format("%s. Formula %s (%s). %d words known, %d learned in game.",
			db.enabled and "On" or "Off", Core.Formula(), state, Decoder.VocabularySize(), (function()
				local n = 0
				for _ in pairs(db.learned) do n = n + 1 end
				return n
			end)()))
	else
		for _, line in ipairs(HELP) do DEFAULT_CHAT_FRAME:AddMessage(line) end
	end
end

function Core.History()
	return history
end

local frame = CreateFrame("Frame")
Core.frame = frame
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" and arg1 == ADDON then
		CrossFactionTranslatorDB = CrossFactionTranslatorDB or {}
		db = CrossFactionTranslatorDB
		copyDefaults(db, DEFAULTS)
		Core.db = db
		for word in pairs(db.learned) do Decoder.AddWord(word, Decoder.TierCount(3)) end
		local addFilter = ChatFrame_AddMessageEventFilter
			or (ChatFrameUtil and function(e, fn) ChatFrameUtil.AddMessageEventFilter(e, fn) end)
		addFilter("CHAT_MSG_SAY", Core.ChatFilter)
		addFilter("CHAT_MSG_YELL", Core.ChatFilter)
		frame:RegisterEvent("PLAYER_ENTERING_WORLD")
		frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
		frame:RegisterEvent("ZONE_CHANGED")
		frame:RegisterEvent("GROUP_ROSTER_UPDATE")
		frame:RegisterEvent("PLAYER_TARGET_CHANGED")
		ns.MinimapButton.Setup({
			title = "Cross-Faction Translator",
			variable = "CROSSFACTIONTRANSLATOR_MINIMAP_BUTTON",
			frame = "CrossFactionTranslatorMinimapButton",
			icon = "Interface\\AddOns\\" .. ADDON .. "\\Media\\minimap",
			saved = function() return db.minimap end,
			onClick = function() Core.Slash(db.enabled and "off" or "on") end,
			leftClick = "turn decoding on or off",
			dimmed = function() return not db.enabled end,
			tooltip = function(tip)
				tip:AddLine(db.enabled and "Decoding Orcish and Common in chat" or "Not decoding chat", 1, 1, 1)
				local last = history[#history]
				if last then tip:AddLine("Last heard: " .. last.text, 0.8, 0.8, 0.8, true) end
			end,
		})
	elseif event ~= "ADDON_LOADED" then
		Core.LearnSurroundings()
	end
end)

SLASH_CROSSFACTIONTRANSLATOR1 = "/cft"
SLASH_CROSSFACTIONTRANSLATOR2 = "/kek"
SlashCmdList.CROSSFACTIONTRANSLATOR = Core.Slash
