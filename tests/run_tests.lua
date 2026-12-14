-- Cross-Faction Translator tests. Run from the repository root with LuaJIT (Lua 5.1, the same dialect as WoW):
--     luajit tests/run_tests.lua
-- The decoder tests load the data files and Decoder.lua bare. The client tests load every file
-- the TOC lists into a stub of the WoW API (tests/wow_stub.lua) and drive chat through it.

package.path = "./tests/?.lua;" .. package.path

local passed, failed = 0, 0

local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed = passed + 1
	else
		failed = failed + 1
		print("FAIL  " .. name .. "\n      " .. tostring(err))
	end
end

local function eq(a, b, msg)
	if a ~= b then
		error((msg or "expected equal") .. ": got " .. tostring(a) .. ", expected " .. tostring(b), 2)
	end
end

local function truthy(v, msg)
	if not v then error(msg or "expected true", 2) end
end

local function tocFiles()
	local files = {}
	for line in io.lines("CrossFactionTranslator/CrossFactionTranslator.toc") do
		if line:match("%.lua$") then files[#files + 1] = line end
	end
	return files
end

local function loadDecoder()
	local ns = {}
	for _, f in ipairs(tocFiles()) do
		if f ~= "Core.lua" then assert(loadfile("CrossFactionTranslator/" .. f))("CrossFactionTranslator", ns) end
	end
	return ns.Decoder, ns
end

local function heldout()
	local lines = {}
	for line in io.lines("tests/fixtures/heldout.txt") do
		if not line:find("^#") and line ~= "" then lines[#lines + 1] = line end
	end
	return lines
end

------------------------------------------------------------------------------------------------
-- The server's side: hash and replacement

local D = loadDecoder()

test("SStrHash matches the Python copy in tools/build_data.py", function()
	local expected = {
		lol = 0xf7f5d858, hello = 0x1895e18f, ["don't"] = 0xaefbfca0, A = 0x39ae09cf,
		zz = 0x10ef195d, Stormwind = 0x02a0fedc, ["a/b"] = 0x9a8d8e80, ["123"] = 0x71e697f2,
		supercalifragilistic = 0x9f6e9441,
	}
	for word, h in pairs(expected) do eq(D.Hash(word), h, word) end
end)

test("the hash ignores case", function()
	eq(D.Hash("LoL"), D.Hash("lol"))
	eq(D.Hash("STORMWIND"), D.Hash("stormwind"))
end)

test("lol is kek in Orcish with either formula", function()
	eq(D.Garble("lol", D.ORCISH, "classic"), "kek")
	eq(D.Garble("lol", D.ORCISH, "retail"), "kek")
end)

test("lol is bur in Common with the classic formula, lon with the retail one", function()
	eq(D.Garble("lol", D.COMMON, "classic"), "bur")
	eq(D.Garble("lol", D.COMMON, "retail"), "lon")
end)

test("lul, hey and heh are kaz in Orcish", function()
	for _, w in ipairs({ "lul", "hey", "heh" }) do eq(D.Garble(w, D.ORCISH, "classic"), "kaz", w) end
end)

test("each letter keeps its case", function()
	eq(D.Garble("LOL", D.ORCISH, "classic"), "KEK")
	eq(D.Garble("Lol", D.ORCISH, "classic"), "Kek")
	eq(D.Garble("I can't, really", D.ORCISH, "classic"), "L regas thrakk")
end)

test("punctuation splits words and disappears", function()
	eq(D.Garble("lol!!! gg?", D.ORCISH, "classic"), "kek ag")
	eq(D.Garble("lol!!! gg?", D.COMMON, "classic"), "bur re")
end)

test("an apostrophe is part of the word, a digit is a letter", function()
	eq(D.Garble("don't", D.ORCISH, "classic"), "re'ka")
	eq(#D.Garble("don't", D.COMMON, "classic"), 5)
	eq(D.Garble("123", D.ORCISH, "classic"), "kil")
end)

test("links are read as their visible text", function()
	local link = "|cff1eff00|Hitem:2589::::::::|h[Linen Cloth]|h|r wts"
	eq(D.Garble(link, D.ORCISH, "classic"), D.Garble("Linen Cloth wts", D.ORCISH, "classic"))
end)

test("every language word of two to six letters has candidates", function()
	-- One-letter words are left out: English has too few to cover Orcish's five.
	local _, ns = loadDecoder()
	for _, formula in ipairs({ "classic", "retail" }) do
		for lang, groups in pairs(ns.LanguageWords) do
			for len = 2, 6 do
				for _, w in ipairs(groups[len]) do
					truthy(#D.Candidates(w, lang, formula) > 0, w .. " has no candidates")
				end
			end
		end
	end
end)

------------------------------------------------------------------------------------------------
-- Decoding

test("candidates come most common first", function()
	local c = D.Candidates("bur", D.COMMON, "classic")
	truthy(#c > 20, "bur should have many candidates")
	eq(c[1], "you")
	local found = false
	for _, w in ipairs(c) do if w == "lol" then found = true end end
	truthy(found, "lol should be a candidate for bur")
end)

test("short chat decodes", function()
	eq(D.Decode("kek", D.ORCISH, "classic").text, "lol")
	eq(D.Decode("re", D.COMMON, "classic").text, "gg")
	for _, lang in ipairs({ D.ORCISH, D.COMMON }) do
		for _, s in ipairs({ "i dont know", "im sorry", "how did you do that" }) do
			eq(D.Decode(D.Garble(s, lang, "classic"), lang, "classic").text, s, D.LANGUAGE_NAMES[lang])
		end
	end
	eq(D.Decode(D.Garble("thank you so much", D.COMMON, "classic"), D.COMMON, "classic").text, "thank you so much")
	eq(D.Decode(D.Garble("help me please", D.ORCISH, "classic"), D.ORCISH, "classic").text, "help me please")
end)

test("a lone bur offers both you and lol, a lone ag both it and gg", function()
	local alts = table.concat(D.Decode("bur", D.COMMON, "classic").words[1].alternatives, " ")
	truthy(alts:find("you") and alts:find("lol"), alts)
	alts = table.concat(D.Decode("ag", D.ORCISH, "classic").words[1].alternatives, " ")
	truthy(alts:find("it") and alts:find("gg"), alts)
end)

test("slang borrows the pairs of its standard spelling", function()
	-- "dont" has no pairs of its own; "i dont know" only decodes because it borrows don't's.
	local g = D.Garble("i dont know", D.COMMON, "classic")
	eq(D.Decode(g, D.COMMON, "classic").text, "i dont know")
	eq(D.Garble("i dont know", D.COMMON, "classic"), "o noth noth")
end)

test("half the words of the chat fixture come back right", function()
	local ok, total = 0, 0
	for line in io.lines("tests/fixtures/chat.txt") do
		if not line:find("^#") then
			for _, lang in ipairs({ D.ORCISH, D.COMMON }) do
				local r = D.Decode(D.Garble(line, lang, "classic"), lang, "classic")
				local i = 0
				for w in line:gmatch("%S+") do
					i = i + 1
					total = total + 1
					if r.words[i].guess == w then ok = ok + 1 end
				end
			end
		end
	end
	truthy(ok / total >= 0.45, string.format("%.1f%%", ok / total * 100))
end)

test("a guess takes the case of the word heard", function()
	eq(D.Decode("Kek", D.ORCISH, "classic").text, "Lol")
	eq(D.Decode("KEK", D.ORCISH, "classic").text, "LOL")
end)

test("a word that is not Orcish is kept as it was and counted as unknown", function()
	local r = D.Decode("kek xyzzy kek", D.ORCISH, "classic")
	eq(r.words[2].seen, "xyzzy")
	eq(r.words[2].guess, nil)
	eq(r.known, 2)
	truthy(r.text:find("xyzzy", 1, true))
	eq(D.Decode("xyzzy", D.ORCISH, "classic").score, nil)
end)

local function accuracy(lang, formula)
	local ok, total = 0, 0
	for _, line in ipairs(heldout()) do
		local r = D.Decode(D.Garble(line, lang, formula), lang, formula)
		local i = 0
		for w in line:gmatch("%S+") do
			i = i + 1
			total = total + 1
			if r.words[i] and r.words[i].guess == w then ok = ok + 1 end
		end
	end
	return ok / total
end

test("over half the words of held-out sentences come back right", function()
	for _, formula in ipairs({ "classic", "retail" }) do
		for _, lang in ipairs({ D.ORCISH, D.COMMON }) do
			local a = accuracy(lang, formula)
			truthy(a >= 0.5, string.format("%s %s: %.1f%%", D.LANGUAGE_NAMES[lang], formula, a * 100))
		end
	end
end)

test("the right formula decodes to likelier English", function()
	local lines = heldout()
	for _, truth in ipairs({ "classic", "retail" }) do
		local other = truth == "classic" and "retail" or "classic"
		local lead = 0
		for i = 1, 20 do
			local g = D.Garble(lines[i], D.COMMON, truth)
			lead = lead + D.Decode(g, D.COMMON, truth).score - D.Decode(g, D.COMMON, other).score
		end
		truthy(lead / 20 > 0.5, truth .. " leads by only " .. lead / 20)
	end
end)

test("a word added at run time becomes a candidate", function()
	truthy(not D.Knows("zorgath"))
	truthy(D.AddWord("Zorgath", D.TierCount(3)))
	truthy(D.Knows("zorgath"))
	local lw = D.LanguageWordFor("zorgath", D.ORCISH, "classic")
	local found = false
	for _, w in ipairs(D.Candidates(lw, D.ORCISH, "classic")) do if w == "zorgath" then found = true end end
	truthy(found)
	truthy(not D.AddWord("zorgath", D.TierCount(3)), "adding twice is not new")
	truthy(not D.AddWord("two words", 1), "spaces are refused")
	D.Reset()
	truthy(not D.Knows("zorgath"), "Reset goes back to the data files")
end)

test("a slang word already in the counts is raised, not duplicated", function()
	D.Reset()
	local n = D.VocabularySize()
	local _, ns = loadDecoder()
	local inWords = 0
	local words = {}
	for _, w in ipairs(ns.Words) do words[w] = true end
	local seen = {}
	for _, e in ipairs(ns.Slang) do
		if not words[e[1]] and not seen[e[1]] then inWords = inWords + 1 end
		seen[e[1]] = true
	end
	eq(n, #ns.Words + inWords)
end)

------------------------------------------------------------------------------------------------
-- In the client

local Stub = require("wow_stub")

local function client(opts)
	local env = Stub.install(opts)
	local ns = {}
	for _, f in ipairs(tocFiles()) do assert(loadfile("CrossFactionTranslator/" .. f))("CrossFactionTranslator", ns) end
	env.fire("ADDON_LOADED", "CrossFactionTranslator")
	return env, ns
end

test("loading registers the chat filters and the slash command", function()
	local env = client()
	eq(#env.filters.CHAT_MSG_SAY, 1)
	eq(#env.filters.CHAT_MSG_YELL, 1)
	truthy(SlashCmdList.CROSSFACTIONTRANSLATOR)
	eq(SLASH_CROSSFACTIONTRANSLATOR1, "/cft")
	truthy(CrossFactionTranslatorDB.enabled)
end)

test("a Horde character sees Common decoded after the words", function()
	local env = client()
	local shown = env.say("Bur", "Someone-Realm", "Common", 7)
	eq(shown, "Bur |cffa0a0a0(You)|r")
	shown = env.say("Garde bur me thor", "Someone-Realm", "Common", 7)
	eq(shown, "Garde bur me thor |cffa0a0a0(Thank you so much)|r")
end)

test("a language the character knows is left alone", function()
	local env = client()
	eq(env.say("Help me please", "Friend", "Orcish", 1), "Help me please")
end)

test("an Alliance character sees Orcish decoded", function()
	local env = client({ languages = { { "Common", 7 } } })
	eq(env.say("Kek", "Grunt", "Orcish", 1), "Kek |cffa0a0a0(Lol)|r")
end)

test("the language ID is enough when the name is localised", function()
	local env = client({ languages = { { "Commun", 7 } } })
	eq(env.say("Kek", "Grunt", "Orc", 1), "Kek |cffa0a0a0(Lol)|r")
end)

test("other languages and your own lines are left alone", function()
	local env = client()
	eq(env.say("Bur", "Someone", "Darnassian", 2), "Bur")
	eq(env.say("Bur", "Kirbycope-Realm", "Common", 7), "Bur")
	eq(env.say("xyzzy", "Someone", "Common", 7), "xyzzy", "nothing readable, nothing added")
end)

test("several chat frames showing one line share one decode", function()
	local env, ns = client()
	env.say("Bur", "Someone", "Common", 7, 900)
	env.say("Bur", "Someone", "Common", 7, 900)
	eq(#ns.Core.History(), 1)
end)

test("off stops decoding, on starts it again", function()
	local env = client()
	SlashCmdList.CROSSFACTIONTRANSLATOR("off")
	eq(env.say("Bur", "Someone", "Common", 7), "Bur")
	SlashCmdList.CROSSFACTIONTRANSLATOR("on")
	truthy(env.say("Bur", "Someone", "Common", 7):find("(You)", 1, true))
end)

test("alts shows runners-up after each word", function()
	local env = client()
	SlashCmdList.CROSSFACTIONTRANSLATOR("alts 2")
	local shown = env.say("Bur", "Someone", "Common", 7)
	truthy(shown:find("You/"), shown)
	SlashCmdList.CROSSFACTIONTRANSLATOR("alts 9")
	truthy(env.lastPrinted():find("usage"))
end)

test("last lists each word's likeliest meanings", function()
	local env = client()
	SlashCmdList.CROSSFACTIONTRANSLATOR("last")
	truthy(env.lastPrinted():find("nothing heard"))
	env.say("Bur ras", "Someone", "Common", 7)
	SlashCmdList.CROSSFACTIONTRANSLATOR("last")
	local text = table.concat(env.printed, "\n")
	truthy(text:find("Someone in Common"), text)
	local line = text:match("\n  Bur: ([^\n]+)")
	truthy(line and line:find("you") and line:find("lol"), text)
end)

test("decode and preview work from the command line", function()
	local env = client()
	SlashCmdList.CROSSFACTIONTRANSLATOR("preview common lol")
	truthy(env.lastPrinted():find("they see: bur", 1, true), env.lastPrinted())
	SlashCmdList.CROSSFACTIONTRANSLATOR("preview orcish lol")
	truthy(env.lastPrinted():find("they see: kek", 1, true))
	SlashCmdList.CROSSFACTIONTRANSLATOR("decode orcish kek")
	local text = table.concat(env.printed, "\n")
	truthy(text:find("kek: lol", 1, true), text)
	SlashCmdList.CROSSFACTIONTRANSLATOR("decode klingon kek")
	truthy(env.lastPrinted():find("usage"))
end)

local function hearCommon(env, formula, n)
	local lines = heldout()
	for i = 1, n do
		env.say(D.Garble(lines[i], D.COMMON, formula), "Someone", "Common", 7)
	end
end

test("Forever starts on the classic formula, a retail client on the retail one", function()
	local _, ns = client()
	eq(ns.Core.Formula(), "classic")
	local _, ns2 = client({ interface = 120107 })
	eq(ns2.Core.Formula(), "retail")
end)

test("five Common messages settle which formula the server uses", function()
	for _, truth in ipairs({ "classic", "retail" }) do
		local start = truth == "classic" and 120107 or 16001 -- start on the wrong guess
		local env, ns = client({ interface = start })
		truthy(ns.Core.Formula() ~= truth)
		hearCommon(env, truth, 5)
		eq(ns.Core.Formula(), truth)
		truthy(ns.Core.DetectionSettled())
		local text = table.concat(env.printed, "\n")
		truthy(text:find("uses the " .. truth .. " formula"), text)
	end
end)

test("Orcish messages do not count toward the detection", function()
	local env, ns = client({ languages = { { "Common", 7 } } })
	for _ = 1, 6 do env.say("Gesh ag makogg", "Grunt", "Orcish", 1) end
	eq(ns.Core.db.detect.messages, 0)
end)

test("formula by hand overrides the detection, auto restarts it", function()
	local env, ns = client()
	SlashCmdList.CROSSFACTIONTRANSLATOR("formula retail")
	eq(ns.Core.Formula(), "retail")
	hearCommon(env, "classic", 5)
	eq(ns.Core.db.detect.messages, 0, "no detection while set by hand")
	SlashCmdList.CROSSFACTIONTRANSLATOR("formula auto")
	eq(ns.Core.Formula(), "classic")
	SlashCmdList.CROSSFACTIONTRANSLATOR("formula sideways")
	truthy(env.lastPrinted():find("usage"))
end)

test("names and places around you are learned and saved", function()
	local env, ns = client()
	truthy(not ns.Decoder.Knows("kirbycope"))
	env.fire("PLAYER_ENTERING_WORLD")
	truthy(ns.Decoder.Knows("kirbycope"))
	truthy(ns.Decoder.Knows("crossroads"), "slang already had it")
	truthy(CrossFactionTranslatorDB.learned.kirbycope)
	truthy(not CrossFactionTranslatorDB.learned.crossroads, "only new words are saved")
end)

test("learned words come back on the next login", function()
	local _, ns = client({ saved = { learned = { zorgath = true } } })
	truthy(ns.Decoder.Knows("zorgath"))
end)

test("learn and status answer", function()
	local env = client()
	SlashCmdList.CROSSFACTIONTRANSLATOR("learn Zorgath Bloodfang")
	truthy(env.lastPrinted():find("learned 2"), env.lastPrinted())
	SlashCmdList.CROSSFACTIONTRANSLATOR("learn Zorgath")
	truthy(env.lastPrinted():find("already known"))
	SlashCmdList.CROSSFACTIONTRANSLATOR("status")
	truthy(env.lastPrinted():find("Formula classic"), env.lastPrinted())
	SlashCmdList.CROSSFACTIONTRANSLATOR("")
	truthy(env.lastPrinted():find("/cft status"))
end)

------------------------------------------------------------------------------------------------
-- Icons, the minimap button and the options page

-- Width, height and bits per pixel from a TGA header.
local function tgaSize(path)
	local f = assert(io.open(path, "rb"))
	local h = f:read(18)
	f:close()
	return h:byte(13) + h:byte(14) * 256, h:byte(15) + h:byte(16) * 256, h:byte(17)
end

local function near(a, b, msg)
	if math.abs(a - b) > 0.01 then error((msg or "expected near") .. ": got " .. a .. ", expected " .. b, 2) end
end

local function buttonOffset()
	local p = CrossFactionTranslatorMinimapButton.points[#CrossFactionTranslatorMinimapButton.points]
	return p[4], p[5]
end

local function minimapSetting(env)
	return env.settings.checkboxes[1].setting
end

test("the toc icon and the minimap icon are 64x64 32-bit TGAs in Media", function()
	local icon
	for line in io.lines("CrossFactionTranslator/CrossFactionTranslator.toc") do
		icon = icon or line:match("^## IconTexture: (.+)$")
	end
	eq(icon, "Interface\\AddOns\\CrossFactionTranslator\\Media\\icon")
	for _, name in ipairs({ "icon", "minimap" }) do
		local w, h, bpp = tgaSize("CrossFactionTranslator/Media/" .. name .. ".tga")
		eq(w, 64, name .. " width")
		eq(h, 64, name .. " height")
		eq(bpp, 32, name .. " bits per pixel")
	end
end)

test("the toc carries the CurseForge project ID the packager uploads to", function()
	local id
	for line in io.lines("CrossFactionTranslator/CrossFactionTranslator.toc") do
		id = id or line:match("^## X%-Curse%-Project%-ID: (%d+)$")
	end
	eq(id, "1873803")
end)

test("the options page has a minimap checkbox that starts off, and no button is made", function()
	local env = client()
	eq(#env.settings.categories, 1)
	eq(env.settings.categories[1].name, "Cross-Faction Translator")
	local setting = minimapSetting(env)
	eq(setting.name, "Show minimap button")
	eq(setting.varType, "boolean")
	eq(setting.default, false)
	eq(setting:GetValue(), false)
	eq(CrossFactionTranslatorMinimapButton, nil)
end)

test("ticking the box shows the button on the map's edge and saves it", function()
	local env = client()
	minimapSetting(env):SetValue(true)
	truthy(CrossFactionTranslatorMinimapButton:IsShown())
	truthy(CrossFactionTranslatorDB.minimap.show)
	eq(CrossFactionTranslatorMinimapButton.parent, Minimap)
	local x, y = buttonOffset()
	near(x, math.cos(math.rad(200)) * 75, "x at 200 degrees")
	near(y, math.sin(math.rad(200)) * 75, "y at 200 degrees")
	local icon = CrossFactionTranslatorMinimapButton.icon
	eq(icon.texture, "Interface\\AddOns\\CrossFactionTranslator\\Media\\minimap")
	minimapSetting(env):SetValue(false)
	truthy(not CrossFactionTranslatorMinimapButton:IsShown())
	eq(CrossFactionTranslatorDB.minimap.show, false)
end)

test("a saved button comes back on the next login", function()
	client({ saved = { minimap = { show = true, angle = 90 } } })
	truthy(CrossFactionTranslatorMinimapButton:IsShown())
	local x, y = buttonOffset()
	near(x, 0)
	near(y, 75)
end)

test("left-click turns decoding off and greys the icon, right-click opens the options", function()
	local env = client({ saved = { minimap = { show = true } } })
	local click = CrossFactionTranslatorMinimapButton.scripts.OnClick
	click(CrossFactionTranslatorMinimapButton, "LeftButton")
	eq(CrossFactionTranslatorDB.enabled, false)
	truthy(CrossFactionTranslatorMinimapButton.icon.desaturated)
	eq(env.say("Bur", "Someone", "Common", 7), "Bur")
	SlashCmdList.CROSSFACTIONTRANSLATOR("on")
	truthy(not CrossFactionTranslatorMinimapButton.icon.desaturated, "the slash command updates the button too")
	click(CrossFactionTranslatorMinimapButton, "RightButton")
	eq(env.settings.opened, env.settings.categories[1]:GetID())
	truthy(CrossFactionTranslatorDB.enabled, "right-click does not toggle")
end)

test("dragging moves the button round the map and saves the angle", function()
	local env = client({ saved = { minimap = { show = true } } })
	local b = CrossFactionTranslatorMinimapButton
	b.scripts.OnDragStart(b)
	env.cursor = { 1000, 900 } -- straight above the map's centre
	b.scripts.OnUpdate(b)
	near(CrossFactionTranslatorDB.minimap.angle, 90)
	local x, y = buttonOffset()
	near(x, 0)
	near(y, 75)
	env.cursor = { 900, 700 } -- left of it
	b.scripts.OnUpdate(b)
	near(CrossFactionTranslatorDB.minimap.angle, 180)
	b.scripts.OnDragStop(b)
	eq(b.scripts.OnUpdate, nil)
end)

test("on a square map the button goes into the corner", function()
	local _, ns = client()
	GetMinimapShape = function() return "SQUARE" end
	local x, y = ns.MinimapButton.Offset(45, 140, 140)
	GetMinimapShape = nil
	near(x, 75)
	near(y, 75)
end)

test("the tooltip says whether it is decoding and what was last heard", function()
	local env = client({ saved = { minimap = { show = true } } })
	env.say("Garde bur me thor", "Someone", "Common", 7)
	CrossFactionTranslatorMinimapButton.scripts.OnEnter(CrossFactionTranslatorMinimapButton)
	local text = table.concat(GameTooltip.lines, "\n")
	truthy(text:find("Decoding Orcish and Common"), text)
	truthy(text:find("Last heard: Thank you so much"), text)
	truthy(text:find("Right%-click: options"), text)
end)

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
