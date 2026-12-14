#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Regenerate the bundled UI and quality fonts from sibling Noto Sans CJK collections."""

import argparse
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="path to NotoSansCJK-Regular.ttc")
    args = parser.parse_args()

    root = Path(__file__).resolve().parents[1]
    codepoints = set(range(0x20, 0x7F))
    for directory in ("scenes", "scripts"):
        for path in sorted((root / directory).iterdir()):
            if path.suffix in {".gd", ".tscn"}:
                codepoints.update(ord(char) for char in path.read_text(encoding="utf-8") if not char.isascii())

    generate(args.source, codepoints, "Frame Sync Lab UI", "Regular",
             root / "asset/frame_sync_lab_ui.otf")
    # Keep the test corpus independent from unrelated UI wording.
    corpus = (root / "scenes/quality.gd").read_text(encoding="utf-8")
    glyphs = set(range(0x20, 0x7F)) | {ord(c) for c in corpus if not c.isascii()}
    for weight in ("Regular", "Light", "Bold"):
        source = args.source.with_name(f"NotoSansCJK-{weight}.ttc")
        generate(source, glyphs, "Frame Sync Lab Test", weight,
                 root / f"asset/test_{weight.lower()}.otf")


def generate(source, codepoints, family, weight, target):
    # The Simplified Chinese face is the third font in the upstream collection.
    with TTFont(source, fontNumber=2, recalcTimestamp=False) as font:
        if not font["name"].getDebugName(1).startswith("Noto Sans CJK SC"):
            raise ValueError("expected Noto Sans CJK SC as the third font in the collection")
        options = subset.Options()
        options.name_IDs.extend([13, 14])
        subsetter = subset.Subsetter(options=options)
        subsetter.populate(unicodes=codepoints)
        subsetter.subset(font)

        # Give the subset its own family and PostScript name.
        names = {
            1: family, 2: weight, 16: family, 17: weight,
            3: f"{family} {weight}",
            4: f"{family} {weight}",
            6: family.replace(" ", "") + "-" + weight,
        }
        for entry in font["name"].names:
            if entry.nameID in names:
                entry.string = names[entry.nameID]
        cff = font["CFF "].cff
        cff.fontNames[0] = names[6]
        cff.topDictIndex[0].FamilyName = names[1]
        cff.topDictIndex[0].FullName = names[4]

        missing = codepoints.difference(font.getBestCmap())
        if missing:
            raise ValueError("font is missing characters: " + "".join(map(chr, sorted(missing))))
        font.save(target)
        print(f"{target.name}: {len(codepoints)} characters, {target.stat().st_size:,} bytes")


if __name__ == "__main__":
    main()
