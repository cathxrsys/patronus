#!/usr/bin/env python3
"""Prepare the bundled Twemoji COLRv0 font from the upstream TTF (requires fontTools)."""

import argparse
from pathlib import Path

from fontTools.ttLib import TTFont


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("upstream_font", type=Path)
    parser.add_argument("output_font", type=Path)
    args = parser.parse_args()
    font = TTFont(args.upstream_font, recalcTimestamp=False)
    if font["head"].unitsPerEm != 512 or font["name"].getBestFamilyName() != "Twemoji Mozilla":
        parser.error("Expected the original Twemoji Mozilla font with a 512-unit em")

    # A 512-unit smile renders at 1.28 times the surrounding text size.
    # Side bearings of 32 units add 1.12 px on each side at a 14 px text size.
    font["head"].unitsPerEm = 400
    # Center the artwork on surrounding text, allowing room for descenders.
    # Shift the line metrics with the outlines to preserve total line height.
    drop = 48
    font["hhea"].ascent -= drop
    font["hhea"].descent -= drop
    os2 = font["OS/2"]
    os2.sTypoAscender -= drop
    os2.sTypoDescender -= drop
    os2.usWinAscent -= drop
    os2.usWinDescent += drop
    outlines = font["glyf"]
    metrics = font["hmtx"]
    for name in font.getGlyphOrder():
        glyph = outlines[name]
        if glyph.isComposite():
            parser.error("Expected simple Twemoji outlines and COLR layers")
        if glyph.numberOfContours == 0:
            continue
        glyph.coordinates.translate((32, -drop))
        advance, bearing = metrics[name]
        metrics[name] = (advance + 64, bearing + 32)

    # Keep the private face distinct from an installed copy of upstream Twemoji.
    names = {1: "Patronus Twemoji", 3: "Patronus Twemoji " + font["name"].getDebugName(5),
             4: "Patronus Twemoji", 6: "PatronusTwemoji"}
    for record in font["name"].names:
        if record.nameID in names:
            record.string = names[record.nameID].encode(record.getEncoding())
    font.save(args.output_font)


if __name__ == "__main__":
    main()
