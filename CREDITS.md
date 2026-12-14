# Credits

- **English word and pair counts** (`CrossFactionTranslator/Words.lua`, `CrossFactionTranslator/Pairs.lua`) and the held-out
  test sentences (`tests/fixtures/heldout.txt`): derived by `tools/build_data.py` from Tatoeba's
  English sentences (<https://tatoeba.org>, export
  <https://downloads.tatoeba.org/exports/per_language/eng/eng_sentences.tsv.bz2>), written by
  Tatoeba's contributors. Licensed CC BY 2.0 FR
  (<https://creativecommons.org/licenses/by/2.0/fr/>). These three files are under that licence,
  not MIT.
- **Orcish and Common word lists** (`CrossFactionTranslator/Languages.lua`): Blizzard Entertainment's, from World
  of Warcraft's `LanguageWords` table, read for client build 1.60.1.71346 through wago.tools
  (<https://wago.tools/db2/LanguageWords>). Copied so the addon can work out what the server sends.
- **The scrambling algorithm**: as implemented in TrinityCore's `src/server/game/Chat/LanguageMgr.cpp`
  (<https://github.com/TrinityCore/TrinityCore>, GPL-2.0). Cross-Faction Translator contains no TrinityCore code.
  `CrossFactionTranslator/Decoder.lua` and `tools/build_data.py` reimplement the hash and the word choice from
  that description, including the hash's published 16-entry table.
- **Talk icon** (`CrossFactionTranslator/Media/icon.tga`, `CrossFactionTranslator/Media/minimap.tga`, `media/icon.png`):
  "Talk" by Skoll, from game-icons.net (<https://game-icons.net/1x1/skoll/talk.html>), licensed
  CC BY 3.0 (<https://creativecommons.org/licenses/by/3.0/>). `tools/make_icons.py` splits its path
  into the two bubbles, colours them red and blue and adds the dark background. The shapes are
  Skoll's.
- **Minimap button border, background and highlight**: World of Warcraft's own
  `Interface\Minimap\MiniMap-TrackingBorder`, `UI-Minimap-Background` and
  `UI-Minimap-ZoomButton-Highlight`, referenced by path from the game client. Nothing from the
  client is copied into this repository.

Everything else (`CrossFactionTranslator/Decoder.lua`, `CrossFactionTranslator/Core.lua`, `CrossFactionTranslator/Minimap.lua`, `CrossFactionTranslator/Slang.lua`, the tools,
the tests and `tests/fixtures/chat.txt`) was written for this addon and is MIT, like the
repository.
