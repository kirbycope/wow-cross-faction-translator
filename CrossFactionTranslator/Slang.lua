-- Words that chat uses and Tatoeba's sentences rarely do, written for this addon.
--
-- "word=standard" spells a word the standard way Words.lua counts it (dont=don't, u=you). The
-- decoder then scores the word in a sentence with the standard word's pairs, so "i dont know"
-- reads as well as "i don't know" would. The word's own count is the standard word's.
--
-- A word with no standard spelling has a tier that sets how common it is taken to be: 1 as
-- common as the 8th word in Words.lua, 2 the 150th, 3 the 1000th. It has no pairs, so it is
-- scored on that count alone.
--
-- Decoder.Load adds these after Words.lua. A word Words.lua already counted keeps its own count.

local _, ns = ...

local tiers = {
	[1] = [[
		lol gg
		ok=okay k=okay kk=okay im=i'm dont=don't u=you ur=your ty=thanks thx=thanks ya=yeah
		yea=yeah pls=please plz=please sry=sorry thats=that's whats=what's cant=can't
		wont=won't didnt=didn't doesnt=doesn't isnt=isn't ive=i've youre=you're lets=let's
		wasnt=wasn't hes=he's shes=she's theyre=they're thnx=thanks r=are y=why ppl=people
		cuz=because bc=because tho=though gonna=going wanna=want gotta=have dunno=know
	]],
	[2] = [[
		np omg wtf idk brb afk haha hehe heh lmao lul kek bur rofl lmfao xd noob nub n00b ez
		gz grats gratz wb gl hf ffs nvm msg wts wtb wtt lfg lfm lf1m lf2m pst inv grp ninja
		rez res ress buff debuff heals healer tank dps mana aggro wipe wiped oom mob mobs
		elite quest quests questing grind grinding farming gank ganked ganking ganker
		camping corpse pvp pve bg wsg ab av horde alliance ally hordie hordies orc orcs
		dwarf dwarves gnome gnomes elf elves nelf troll trolls tauren undead forsaken
		paladin pally hunter hunters rogue rogues priest priests shaman shammy mage mages
		warlock lock druid druids epic ah vendor hearth hs fp zug
	]],
	[3] = [[
		stormwind ironforge darnassus orgrimmar undercity thunder bluff elwynn westfall
		redridge duskwood stranglethorn stv barrens ashenvale durotar mulgore tirisfal
		silverpine hillsbrad arathi badlands tanaris feralas desolace azshara winterspring
		felwood silithus ungoro searing gorge burning steppes blackrock scholomance strat
		stratholme deadmines wailing caverns gnomeregan uldaman maraudon sunken temple
		molten core onyxia naxx naxxramas zulgurub zg aq southshore tarren mill booty bay
		ratchet gadgetzan crossroads xroads goldshire lakeshire darkshire menethil auberdine
		astranaar alterac warsong gulch basin dun morogh loch modan wetlands teldrassil
		darkshore stonetalon dustwallow swamp sorrows blasted lands hinterlands plaguelands
		thrall jaina varian anduin sylvanas cairne vol'jin magni tyrande
	]],
}

ns.Slang = {}
for tier, words in pairs(tiers) do
	for entry in words:gmatch("%S+") do
		local word, standard = entry:match("^([^=]+)=(.+)$")
		ns.Slang[#ns.Slang + 1] = { word or entry, tier, standard }
	end
end
table.sort(ns.Slang, function(a, b) return a[1] < b[1] end)
