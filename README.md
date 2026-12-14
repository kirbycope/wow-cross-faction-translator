# Cross-Faction Translator

A World of Warcraft: Forever addon that guesses what the other faction said. When a Horde
character hears Common, or an Alliance character hears Orcish, Cross-Faction Translator adds its best English
reading to the end of the line:

```
[Orcish] Grunt says: Kek |cffa0a0a0(Lol)|r
```

It is a guess, not a translation. The server never sends the other faction's words, only the
language words it swapped in, and about a hundred English words land on each language word. On
the test sentences about half the words come back right, which is usually enough to follow the
drift of a line. `/cft last` lists each word's other likely meanings.

## How the server scrambles chat

The rules come from TrinityCore's `LanguageMgr.cpp`, which copies the client's own function:

1. Punctuation turns into spaces. Apostrophes and digits stay part of a word.
2. Each word is hashed with Blizzard's Storm `SStrHash`, ignoring case.
3. The language's words of the same length (capped at 18) form a group, kept in the order of
   the client's `LanguageWords` table. The word at `hash % groupSize` replaces the original.
4. Each letter of the replacement takes the case of the letter it replaces.

So the same word always comes out the same: "lol" is "kek" in Orcish and "bur" in Common, while
"lul", "hey", "heh", "huh", "are" and "how" are all "kaz" in Orcish.

Step 3 has two versions. TrinityCore used `hash % groupSize` until 2024, and both long-known pairs
above agree with it. For retail 11.x it changed to `(language * hash) % groupSize`. The two give
the same result for Orcish (language 1) and different results for Common (language 7). Cross-Faction Translator
starts on the first, called `classic`, in this client and on `retail` in an 11.x client. After
hearing five Common messages it checks which formula reads as likelier English and switches if
needed. In the tests the right formula wins by a clear margin after five messages.

## How it guesses

Cross-Faction Translator keeps a list of about 8,200 English words. For each one it works out which language
word the server would turn it into, and so knows every English word that could be behind a
language word. It then picks the most likely sentence, scoring each choice by how common the word
is and how often it follows the word before it (a bigram model, decoded with the Viterbi
algorithm).

The word and pair counts come from Tatoeba's English sentences. Chat words that Tatoeba rarely has
(lol, gg, wtb, zone and class names) are in `CrossFactionTranslator/Slang.lua`. A chat spelling of a normal word
(dont, u, pls) borrows the pair counts of the normal spelling, so "i dont know" decodes as well as
"i don't know" would.

The addon also learns names it may hear: yours, your group's and target's, and the zone and subzone
you are in. They are saved between sessions (up to 1,000).

Some words cannot be told apart. A lone "bur" in Common is either "you" or "lol", and a lone "ag"
in Orcish is either "it" or "gg". Context settles some of these and not others.

## Commands

| Command | What it does |
| --- | --- |
| `/cft on` / `off` | Decode chat, or stop |
| `/cft last [n]` | The last message heard (or the nth from last), with each word's likeliest meanings |
| `/cft decode <language> <words>` | Decode words you type in. `<language>` is `orcish` or `common` |
| `/cft preview <language> <text>` | What the other faction sees when you say it in `orcish` or `common` |
| `/cft alts 0-3` | Runners-up shown after each word in chat, as `you/lol` |
| `/cft formula <name>` | Which formula the server uses: `auto`, `classic` or `retail`. `auto` restarts the detection |
| `/cft learn <words>` | Add words or names |
| `/cft status` | Formula and how it was decided, words known, words learned |

`/kek` works too, after what "lol" turns into in Orcish. Only /say and /yell carry the other faction's speech, so those are the only
channels Cross-Faction Translator reads, and only when your character does not know the language.

## Minimap button

The minimap button is off until you turn it on: Options, AddOns, Cross-Faction Translator, **Show minimap
button**. Left-click turns decoding on or off (the icon goes grey while it is off), right-click
opens that options page, and dragging moves it round the edge of the map. Its tooltip says whether
Cross-Faction Translator is decoding and shows the last line it heard. The setting and the button's position are
saved in `CrossFactionTranslatorDB`.

The icon is two speech bubbles, the front one Alliance blue and the back one Horde red, drawn from
Skoll's "Talk" icon on game-icons.net. The same picture is the addon's icon in the AddOns list and,
as `media/icon.png`, the CurseForge project avatar.

## Checking it in game

Two characters on one realm, one Horde and one Alliance, settle whether the server matches:

1. The Alliance character types `/cft preview common lol`. It should print `bur`.
2. The Alliance character says `lol` in /say. The Horde character should see `Bur`.
3. The Horde character says a few sentences in /say, and the Alliance character's chat shows the
   guesses. `/cft status` on the Alliance side shows the formula.

If step 2 shows something other than what step 1 printed, the server picks words differently from
what this addon knows. Please open an issue with both lines.

## Install

From a clone, link or copy the `Cross-Faction Translator` folder into
`/Applications/World of Warcraft/_forever_/Interface/AddOns/` (on Windows,
`World of Warcraft\_forever_\Interface\AddOns\`):

```sh
tools/install.sh          # symlink, so edits here are live on the next /reload
tools/install.sh --copy   # or copy the files
```

Restart the client the first time, because it only finds new addon folders when it starts. Set
`WOW_ADDONS` to install somewhere else. The TOC targets interface 16001, the WoW Forever client.

## Layout

| Path | What |
| --- | --- |
| `CrossFactionTranslator/Languages.lua` | Orcish and Common words by length, from the client's `LanguageWords` table (generated) |
| `CrossFactionTranslator/Words.lua` | The 8,000 most frequent words in Tatoeba's English sentences, with counts (generated) |
| `CrossFactionTranslator/Pairs.lua` | How often each word follows another, pairs seen at least 40 times (generated) |
| `CrossFactionTranslator/Slang.lua` | Chat words, WoW terms and Classic place names, written by hand |
| `CrossFactionTranslator/Decoder.lua` | Hash, scrambling and decoding. No WoW API, so it runs in plain Lua 5.1 |
| `CrossFactionTranslator/Core.lua` | Chat filter, formula detection, learned names, SavedVariables (`CrossFactionTranslatorDB`), slash command |
| `CrossFactionTranslator/Minimap.lua` | The minimap button and its checkbox in Options, AddOns (the client's Settings API). Flight Deck, WoDoom and IWIN carry the same code |
| `CrossFactionTranslator/Media/` | `icon.tga` for the AddOns list and `minimap.tga` for the button (generated) |
| `media/icon.png` | 512x512 CurseForge project avatar (generated, not packaged) |
| `tools/build_data.py` | Writes the generated files and the held-out test sentences |
| `tools/make_icons.py` | Draws the icons |
| `tests/` | The Lua suite with a stub of the WoW API, the Python tests for the generator, and fixtures |

## Rebuilding the data

```sh
python3 tools/build_data.py --build 1.60.1.71346
```

It downloads the `LanguageWords` table for that client build from wago.tools and Tatoeba's English
sentences, and caches both in `tools/.cache/`. Words usually capitalised in the middle of a
sentence are dropped as names, since Tatoeba is full of Tom and Mary. Every 50th sentence is kept
out of the counts, and 300 of those go to `tests/fixtures/heldout.txt`.

## Redrawing the icons

```sh
../.venv/bin/python3 tools/make_icons.py
```

It needs Pillow (the GitHub-root venv has it) and `rsvg-convert` from Homebrew's `librsvg`. The
script holds the icon's SVG path, colours the two bubbles, renders at 4x and downsamples to the
64x64 TGAs and the 512x512 PNG.

## Tests

```sh
luajit tests/run_tests.lua
python3 -m unittest discover -s tests
```

The Lua suite checks the hash against the Python copy, the scrambling against the known pairs
(lol is kek in Orcish and bur in Common), case, punctuation, apostrophes and links. It checks that
at least half the words of the held-out sentences decode correctly with both formulas and in both
languages, and at least 45% of `tests/fixtures/chat.txt`. Then it loads every file in the TOC into
a WoW API stub and drives chat through the filter, as a Horde and as an Alliance character: what
is decoded and what is left alone, the formula detection from either starting guess, learned names,
and every slash command. It checks the icons are 64x64 32-bit TGAs, that the options page has the
minimap checkbox and that it starts off, and the button itself: shown and hidden by the checkbox,
restored at login, left- and right-click, dragging, a square map and the tooltip. The Python tests cover the generator's hash, word splitting, grouping and
name filter.

The stub checks the addon's own logic and wiring, not Blizzard's chat frames, so a change to what
appears in chat still needs a look in game.

## Releasing

`.github/workflows/release.yml` cuts a release whenever a pull request is merged into `main`, or by
hand from the Actions tab (Release, Run workflow, with a patch, minor or major bump). It tags the
next version and runs [BigWigs' packager](https://github.com/BigWigsMods/packager), which writes the
version into the toc, zips the addon without `tests/`, `tools/` and `media/` (see `.pkgmeta`),
publishes a GitHub release and uploads the same zip to
[CurseForge](https://www.curseforge.com/projects/1873803) as project 1873803, the
`## X-Curse-Project-ID` line in the toc. The upload needs a CurseForge API token in the repository
secret `CF_API_KEY`; without it the release still goes to GitHub and the CurseForge step is skipped.

Credits for the data are in [CREDITS.md](CREDITS.md).
