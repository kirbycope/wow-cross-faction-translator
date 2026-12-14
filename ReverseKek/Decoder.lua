-- The decoder. No WoW API, so it runs in plain Lua 5.1 for the tests.
--
-- The server never sends the other faction's words. It replaces each one with a word from the
-- language's list (Languages.lua): the group of words with the same length, and inside it the
-- word at hash(word) % groupSize. The hash is Blizzard's Storm SStrHash, case-insensitive.
-- That loses information, about a hundred English words land on each language word, so the
-- decoder guesses: it keeps every English word it knows (Words.lua, Slang.lua, names learned in
-- game) under the language word it turns into, then picks the most likely sentence with
-- word-pair counts (Pairs.lua) and the Viterbi algorithm.
--
-- Two formulas pick the index. "classic", hash % size, is what TrinityCore used until 2024 and
-- what the long-known pairs lol > kek (Orcish) and lol > bur (Common) agree with. "retail",
-- (language * hash) % size, is what TrinityCore moved to for retail 11.x. For Orcish (language
-- 1) they are the same. For Common the decoder can tell them apart from a few messages: the
-- right one decodes to far more likely English (see Core.lua's detection).

local _, ns = ...
ns = ns or {}

local Decoder = {}
ns.Decoder = Decoder

local floor, log, byte, char, upper, lower = math.floor, math.log, string.byte, string.char, string.upper, string.lower
local bxor = bit.bxor

Decoder.ORCISH = 1
Decoder.COMMON = 7
Decoder.LANGUAGE_NAMES = { [1] = "Orcish", [7] = "Common" }
Decoder.FORMULAS = { classic = true, retail = true }

-- How strongly a word pair counts against how common the word is on its own, and how many of
-- the most common candidates are tried for each language word.
Decoder.PAIR_WEIGHT = 0.7
Decoder.CANDIDATES = 60

local TWO32 = 4294967296
local HASH_TABLE = {
	0x486E26EE, 0xDCAA16B3, 0xE1918EEF, 0x202DAFDB,
	0x341C7DC7, 0x1C365303, 0x40EF2D37, 0x65FD5E49,
	0xD6057177, 0x904ECE93, 0x1C38024F, 0x98FD323B,
	0xE3061AE7, 0xA39B0FA1, 0x9797F25F, 0xE4444563,
}

-- XOR of two unsigned 32-bit numbers, done in 16-bit halves so it does not depend on how a
-- client's bit library treats numbers past 2^31.
local function xor32(a, b)
	local ah, bh = floor(a / 65536), floor(b / 65536)
	return bxor(ah, bh) * 65536 + bxor(a % 65536, b % 65536)
end

-- SStrHash(word, caseInsensitive = true, seed = 0x7FED7FED), as in TrinityCore's LanguageMgr.cpp.
function Decoder.Hash(word)
	local seed, shift = 0x7FED7FED, 0xEEEEEEEE
	for i = 1, #word do
		local c = byte(word, i)
		if c == 47 then
			c = 92 -- '/' hashes as '\'
		elseif c >= 97 and c <= 122 then
			c = c - 32
		end
		local t = (HASH_TABLE[floor(c / 16) % 16 + 1] - HASH_TABLE[c % 16 + 1]) % TWO32
		seed = xor32(t, (shift + seed) % TWO32)
		shift = (c + seed + 33 * shift + 3) % TWO32
	end
	if seed == 0 then return 1 end
	return seed
end

local function groupFor(lang, len)
	local words = ns.LanguageWords and ns.LanguageWords[lang]
	return words and words[len > 18 and 18 or len]
end

local function indexIn(group, lang, hash, formula)
	local n
	if formula == "retail" then
		n = (lang * hash) % TWO32
	else
		n = hash
	end
	return (n % #group) % 256 + 1 -- the server keeps the index in a uint8
end

-- The language word a source word turns into, lower-cased, or nil when the language has no word
-- of that length.
function Decoder.LanguageWordFor(word, lang, formula, hash)
	local group = groupFor(lang, #word)
	if not group then return nil end
	return lower(group[indexIn(group, lang, hash or Decoder.Hash(word), formula)])
end

local function isUpperByte(c)
	return c >= 65 and c <= 90
end

-- The words of a message as the server cuts it up: ASCII punctuation becomes a space,
-- apostrophes and digits stay part of the word.
function Decoder.Tokenize(text)
	local words = {}
	text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	text = text:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", "")
	for word in text:gsub("[%z\1-\38\40-\47\58-\64\91-\96\123-\127]", " "):gmatch("%S+") do
		words[#words + 1] = word
	end
	return words
end

-- What the other faction sees when this is said in the language: each word replaced, keeping
-- the case of each letter, as long as the shorter of the two words.
function Decoder.Garble(text, lang, formula)
	local out = {}
	for _, word in ipairs(Decoder.Tokenize(text)) do
		local group = groupFor(lang, #word)
		if group then
			local rep = group[indexIn(group, lang, Decoder.Hash(word), formula)]
			local n = #word < #rep and #word or #rep
			local chars = {}
			for i = 1, n do
				local c = byte(word, i)
				local r = rep:sub(i, i)
				chars[i] = (c ~= 39 and isUpperByte(c)) and upper(r) or lower(r)
			end
			out[#out + 1] = table.concat(chars)
		end
	end
	return table.concat(out, " ")
end

------------------------------------------------------------------------------------------------
-- Vocabulary

local vocab       -- index -> word
local counts      -- index -> how often it was seen
local indexOf     -- word -> index
local hashes      -- index -> Hash(word)
local total       -- sum of counts
local pairCount   -- number of words that have pair data (Words.lua's, in order)
local reverse     -- [lang .. formula] -> { [languageWord] = { index, ... } sorted by count }
local pairCache   -- [a] -> { ctx = n, [b] = n }
local standardOf  -- index -> index of the standard spelling whose pairs it borrows (Slang.lua)

local function sortCandidates(list)
	table.sort(list, function(x, y)
		if counts[x] ~= counts[y] then return counts[x] > counts[y] end
		return x < y
	end)
end

-- Count given to a word added by hand or learned in game, by tier: 1 is as common as the 30th
-- word in the counts, 2 the 150th, 3 the 1000th.
Decoder.TIER_RANK = { 8, 150, 1000 }
function Decoder.TierCount(tier)
	local wc = ns.WordCounts
	local rank = Decoder.TIER_RANK[tier] or Decoder.TIER_RANK[3]
	return wc[rank > #wc and #wc or rank]
end

local function addToReverse(i)
	for key, map in pairs(reverse) do
		local lang, formula = tonumber(key:match("^%d+")), key:match("%a+$")
		local lw = Decoder.LanguageWordFor(vocab[i], lang, formula, hashes[i])
		if lw then
			local list = map[lw]
			if not list then
				list = {}
				map[lw] = list
			end
			local found = false
			for _, j in ipairs(list) do
				if j == i then found = true break end
			end
			if not found then list[#list + 1] = i end
			sortCandidates(list)
		end
	end
end

-- Adds a word, or raises the count of one added earlier to at least count. A word Words.lua
-- counted keeps its count: it was measured, and raising it would skew it against its pairs.
-- With standard, a word Words.lua counted, the word takes that word's count and pairs.
-- Returns true when the word was new.
function Decoder.AddWord(word, count, standard)
	Decoder.Load()
	word = lower(word)
	if word == "" or #word > 18 or word:find("[^%w']") then return false end
	local s = standard and indexOf[lower(standard)]
	if s and s <= pairCount then
		count = counts[s]
	else
		s = nil
	end
	local i = indexOf[word]
	if i then
		if i > pairCount and counts[i] < count then
			total = total + count - counts[i]
			counts[i] = count
			for _, map in pairs(reverse) do
				for _, list in pairs(map) do sortCandidates(list) end
			end
		end
		return false
	end
	i = #vocab + 1
	vocab[i], counts[i], indexOf[word], hashes[i] = word, count, i, Decoder.Hash(word)
	standardOf[i] = s
	total = total + count
	addToReverse(i)
	return true
end

function Decoder.Load()
	if vocab then return end
	vocab, counts, indexOf, hashes, reverse, pairCache, standardOf = {}, {}, {}, {}, {}, {}, {}
	total = 0
	for i, word in ipairs(ns.Words) do
		vocab[i], counts[i], indexOf[word], hashes[i] = word, ns.WordCounts[i], i, Decoder.Hash(word)
		total = total + ns.WordCounts[i]
	end
	pairCount = #vocab
	for _, entry in ipairs(ns.Slang or {}) do
		Decoder.AddWord(entry[1], Decoder.TierCount(entry[2]), entry[3])
	end
end

-- Forget everything built, so the next call starts from the data files again.
function Decoder.Reset()
	vocab = nil
end

function Decoder.VocabularySize()
	Decoder.Load()
	return #vocab
end

function Decoder.Knows(word)
	Decoder.Load()
	return indexOf[lower(word)] ~= nil
end

local function reverseMap(lang, formula)
	local key = lang .. formula
	local map = reverse[key]
	if map then return map end
	map = {}
	reverse[key] = map
	for i = 1, #vocab do
		local lw = Decoder.LanguageWordFor(vocab[i], lang, formula, hashes[i])
		if lw then
			local list = map[lw]
			if not list then
				list = {}
				map[lw] = list
			end
			list[#list + 1] = i
		end
	end
	for _, list in pairs(map) do sortCandidates(list) end
	return map
end

-- Every English word that turns into this language word, most common first.
function Decoder.Candidates(languageWord, lang, formula)
	Decoder.Load()
	local list = reverseMap(lang, formula)[lower(languageWord)]
	local words = {}
	for k, i in ipairs(list or {}) do words[k] = vocab[i] end
	return words
end

------------------------------------------------------------------------------------------------
-- Scoring and decoding

local function pairsOf(a)
	local p = pairCache[a]
	if p then return p end
	p = {}
	local s = ns.Pairs[a]
	if s then
		local first = true
		local b
		for num in s:gmatch("%d+") do
			if first then
				p.ctx = tonumber(num)
				first = false
			elseif b then
				p[b] = tonumber(num)
				b = nil
			else
				b = tonumber(num)
			end
		end
	end
	pairCache[a] = p
	return p
end

local START, NONE = 0, -1

-- log P(b | a). a is a word index, START for the start of a sentence, or NONE after a word the
-- decoder could not read.
local function logp(a, b)
	local pu = counts[b] / total
	-- Slang written the standard way borrows that word's pairs.
	a = standardOf[a] or a
	local sb = standardOf[b] or b
	-- A word with no pair data (slang, names) competes on its count alone, rather than being
	-- marked down for pairs nobody could have counted.
	if a == NONE or a > pairCount or sb > pairCount then return log(pu) end
	local p = pairsOf(a)
	local pb = 0
	if p.ctx and p[sb] then pb = p[sb] / p.ctx end
	local w = Decoder.PAIR_WEIGHT
	return log(w * pb + (1 - w) * pu)
end

local function matchCase(guess, seen)
	if #seen > 1 and seen == upper(seen) and seen:find("%a") then return upper(guess) end
	local c = byte(seen, 1)
	if c and isUpperByte(c) then return upper(guess:sub(1, 1)) .. guess:sub(2) end
	return guess
end

-- Decodes a run of known language words. Returns the best indices, the score of that path and,
-- for each position, every candidate with the score of the best whole path through it.
local function viterbi(lists, before)
	local n = #lists
	local alpha, back = {}, {}
	local prevIdx, prevScore = { before }, { 0 }
	for t = 1, n do
		local cands = lists[t]
		local a, bk = {}, {}
		for k = 1, #cands do
			local c = cands[k]
			local best, arg = -math.huge, 1
			for j = 1, #prevIdx do
				local s = prevScore[j] + logp(prevIdx[j], c)
				if s > best then best, arg = s, j end
			end
			a[k], bk[k] = best, arg
		end
		alpha[t], back[t] = a, bk
		prevIdx, prevScore = cands, a
	end
	-- backward: best score of the rest of the sentence after each candidate
	local beta = {}
	beta[n] = {}
	for k = 1, #lists[n] do beta[n][k] = 0 end
	for t = n - 1, 1, -1 do
		local b, nextC, nextB = {}, lists[t + 1], beta[t + 1]
		for k = 1, #lists[t] do
			local best = -math.huge
			for j = 1, #nextC do
				local s = logp(lists[t][k], nextC[j]) + nextB[j]
				if s > best then best = s end
			end
			b[k] = best
		end
		beta[t] = b
	end
	local bestK, bestScore = 1, -math.huge
	for k, s in ipairs(alpha[n]) do
		if s > bestScore then bestK, bestScore = k, s end
	end
	local path = {}
	for t = n, 1, -1 do
		path[t] = bestK
		bestK = back[t][bestK]
	end
	return path, bestScore, alpha, beta
end

-- Decodes a message in Orcish or Common. Returns
--   { text = "best guess", words = { { seen =, guess =, alternatives = { ... } }, ... },
--     score = average log-probability per known word (nil when none was known), known = n }
-- Words the decoder cannot read are kept as they were, with guess = nil.
function Decoder.Decode(text, lang, formula, maxAlternatives)
	Decoder.Load()
	local map = reverseMap(lang, formula)
	local out = { words = {}, known = 0 }
	local tokens = {}
	for word in text:gmatch("%S+") do tokens[#tokens + 1] = word end

	local totalScore = 0
	local t = 1
	local before = START
	while t <= #tokens do
		local list = map[lower(tokens[t])]
		if not list then
			out.words[#out.words + 1] = { seen = tokens[t] }
			before = NONE
			t = t + 1
		else
			local first, lists = t, {}
			while t <= #tokens do
				local l = map[lower(tokens[t])]
				if not l then break end
				local cap = {}
				for k = 1, math.min(#l, Decoder.CANDIDATES) do cap[k] = l[k] end
				lists[#lists + 1] = cap
				t = t + 1
			end
			local path, score, alpha, beta = viterbi(lists, before)
			totalScore = totalScore + score
			for p = 1, #lists do
				local order = {}
				for k = 1, #lists[p] do order[k] = k end
				local a, b = alpha[p], beta[p]
				table.sort(order, function(x, y)
					local sx, sy = a[x] + b[x], a[y] + b[y]
					if sx ~= sy then return sx > sy end
					return x < y
				end)
				local alts = {}
				for k = 1, math.min(#order, maxAlternatives or 5) do alts[k] = vocab[lists[p][order[k]]] end
				local seen = tokens[first + p - 1]
				out.words[#out.words + 1] = {
					seen = seen,
					guess = matchCase(vocab[lists[p][path[p]]], seen),
					alternatives = alts,
				}
			end
			out.known = out.known + #lists
			before = lists[#lists][path[#lists]]
		end
	end
	local parts = {}
	for k, w in ipairs(out.words) do parts[k] = w.guess or w.seen end
	out.text = table.concat(parts, " ")
	if out.known > 0 then out.score = totalScore / out.known end
	return out
end

return Decoder
