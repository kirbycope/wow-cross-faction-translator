"""Draw Cross-Faction Translator's icons from Skoll's "Talk" icon on game-icons.net (CC BY 3.0).

The source is two speech bubbles. The back one is coloured Horde red and the front one Alliance
blue, so the icon reads as the two factions talking. Writes:

    CrossFactionTranslator/Media/icon.tga     64x64, bubbles on a dark square: the AddOns list (IconTexture)
    CrossFactionTranslator/Media/minimap.tga  64x64, bubbles on transparent: the minimap button
    media/icon.png                512x512, the square icon: the CurseForge project avatar

Each SVG is rendered by rsvg-convert (Homebrew librsvg) at 4x, downsampled with Pillow and saved as
an uncompressed 32-bit TGA, which the WoW client reads. Run with the GitHub-root venv's Python:

    ../.venv/bin/python3 tools/make_icons.py
"""

import io
import subprocess
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
MEDIA = ROOT / "CrossFactionTranslator" / "Media"
REPO_MEDIA = ROOT / "media"
SCALE = 4

# https://game-icons.net/1x1/skoll/talk.html, viewBox 0 0 512 512. The site's single path is split
# here into its two bubbles; the three dots are holes in the front one. Coordinates are unchanged.
BACK = "M488 348.78h-70.24l-15.1 87.44-48.78-87.44H169v-50h190v-157h129z"
FRONT = (
    "M343 75.78v207H158.13l-48.79 87.47-15.11-87.47H24v-207z"
    "M136.724 215.324c0-10.139-12.257-15.214-19.425-8.046-7.168 7.168-2.093 19.426 8.046 "
    "19.426 6.285 0 11.38-5.095 11.38-11.38zm60.945 0c-.068-10.12-12.32-15.122-19.452-7.943"
    "-7.131 7.18-2.047 19.399 8.073 19.399 6.314 0 11.422-5.141 11.38-11.456zm60.945 0c0-10.139"
    "-12.257-15.214-19.425-8.046-7.169 7.168-2.093 19.426 8.046 19.426 6.284 0 11.38-5.095 "
    "11.38-11.38z"
)

GRADIENTS = """
<radialGradient id="bg" cx="50%" cy="40%" r="75%">
  <stop offset="0" stop-color="#3b3024"/><stop offset="1" stop-color="#0c0a08"/>
</radialGradient>
<linearGradient id="horde" x1="0" y1="0" x2="0" y2="1">
  <stop offset="0" stop-color="#e2493a"/><stop offset="1" stop-color="#8a1a12"/>
</linearGradient>
<linearGradient id="alliance" x1="0" y1="0" x2="0" y2="1">
  <stop offset="0" stop-color="#5aa2f0"/><stop offset="1" stop-color="#1c4a92"/>
</linearGradient>
"""


def svg(background, inset):
    """The icon as SVG. inset shrinks the bubbles toward the centre, in viewBox units."""
    scale = (512 - 2 * inset) / 512
    bg = '<rect width="512" height="512" fill="url(#bg)"/>' if background else ""
    outline = 'stroke="#000" stroke-opacity="0.55" stroke-width="10" paint-order="stroke"'
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512">'
        f"<defs>{GRADIENTS}</defs>{bg}"
        f'<g transform="translate({inset} {inset}) scale({scale})">'
        f'<path d="{BACK}" fill="url(#horde)" {outline}/>'
        f'<path d="{FRONT}" fill="url(#alliance)" {outline}/>'
        "</g></svg>"
    )


def render(source, size):
    png = subprocess.run(
        ["rsvg-convert", "-w", str(size * SCALE), "-h", str(size * SCALE), "-f", "png"],
        input=source.encode(), capture_output=True, check=True,
    ).stdout
    big = Image.open(io.BytesIO(png)).convert("RGBA")
    return big.resize((size, size), Image.LANCZOS)


def main():
    MEDIA.mkdir(parents=True, exist_ok=True)
    REPO_MEDIA.mkdir(parents=True, exist_ok=True)
    render(svg(True, 40), 64).save(MEDIA / "icon.tga", compression=None)
    render(svg(False, 16), 64).save(MEDIA / "minimap.tga", compression=None)
    render(svg(True, 40), 512).save(REPO_MEDIA / "icon.png", optimize=True)
    for path in (MEDIA / "icon.tga", MEDIA / "minimap.tga", REPO_MEDIA / "icon.png"):
        print(path.relative_to(ROOT), Image.open(path).size)


if __name__ == "__main__":
    main()
