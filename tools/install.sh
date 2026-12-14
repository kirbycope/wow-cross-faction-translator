#!/bin/sh
# Link Cross-Faction Translator into WoW Forever's AddOns folder, so edits here are live on the next /reload.
# Pass --copy to copy the files instead of linking them.
set -e
REPO="$(cd "$(dirname "$0")/.." && pwd)"
ADDONS="${WOW_ADDONS:-/Applications/World of Warcraft/_forever_/Interface/AddOns}"
DEST="$ADDONS/CrossFactionTranslator"
[ -d "$ADDONS" ] || { echo "No AddOns folder at $ADDONS (set WOW_ADDONS)"; exit 1; }
if [ -L "$DEST" ]; then rm "$DEST"; elif [ -e "$DEST" ]; then rm -r "$DEST"; fi
if [ "$1" = "--copy" ]; then
  cp -R "$REPO/CrossFactionTranslator" "$DEST"
  echo "Copied to $DEST"
else
  ln -s "$REPO/CrossFactionTranslator" "$DEST"
  echo "Linked $DEST -> $REPO/CrossFactionTranslator"
fi
