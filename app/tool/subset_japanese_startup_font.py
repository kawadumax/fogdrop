"""Make the startup Japanese font from the local, reviewed full font."""
import argparse
import hashlib
import json
from pathlib import Path
import re

from fontTools import subset
from fontTools.ttLib import TTFont

parser = argparse.ArgumentParser()
parser.add_argument("full", type=Path)
parser.add_argument("output", type=Path)
parser.add_argument("--lib", type=Path, default=Path("lib"))
parser.add_argument("--ui-characters", type=Path, help="Optional pre-collected Dart/ARB glyphs")
args = parser.parse_args()

ui_chars = re.compile(r"[\u3000-\u9fff\uf900-\ufaff\uff00-\uffef\U00020000-\U0003134f]")
if args.ui_characters:
    text = args.ui_characters.read_text(encoding="utf-8")
else:
    arb = json.loads((args.lib / "l10n/app_ja.arb").read_text(encoding="utf-8"))
    strings = [value for key, value in arb.items() if not key.startswith("@") and isinstance(value, str)]
    for path in sorted(args.lib.rglob("*.dart")):
        relative = path.relative_to(args.lib).as_posix()
        if relative.startswith(("l10n/", "src/rust/")) or path.name.endswith(".g.dart"):
            continue
        strings.append(path.read_text(encoding="utf-8"))
    text = "".join(strings)

points = set(map(ord, ui_chars.findall(text)))
for start, end in ((0x2100, 0x217F), (0x3000, 0x30FF), (0x31F0, 0x31FF), (0xFF00, 0xFFEF)):
    points.update(range(start, end + 1))
# Preserve common glyphs previously used to verify Japanese shapes.
points.update(map(ord, "道辻葛骨直曜塚髙﨑神"))

font = TTFont(args.full, recalcTimestamp=False)
points.intersection_update(font.getBestCmap())
options = subset.Options()
subsetter = subset.Subsetter(options=options)
subsetter.populate(unicodes=points)
subsetter.subset(font)
for record in font["name"].names:
    if record.nameID in {1, 3, 4, 16}:
        record.string = "Fogdrop Japanese UI"
    elif record.nameID == 6:
        record.string = "FogdropJapaneseUI-Regular"
font["CFF "].cff.fontNames = ["FogdropJapaneseUI-Regular"]
for top in font["CFF "].cff.topDictIndex:
    top.FullName = "Fogdrop Japanese UI"
    top.FamilyName = "Fogdrop Japanese UI"
font.save(args.output)
data = args.output.read_bytes()
print(len(points), "codepoints,", len(data), "bytes, SHA256", hashlib.sha256(data).hexdigest())
