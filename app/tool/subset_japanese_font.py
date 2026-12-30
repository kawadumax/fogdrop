from pathlib import Path
from argparse import ArgumentParser
import hashlib
from fontTools import subset
from fontTools.ttLib import TTFont

parser = ArgumentParser(description="Regenerate the local Fogdrop Japanese font")
parser.add_argument("collection", type=Path, help="Noto Sans CJK 2.004 Regular OTC/TTC")
parser.add_argument("output", type=Path, help="Output .otf path")
args = parser.parse_args()
source = args.collection
font = TTFont(source, fontNumber=0, recalcTimestamp=False)
cmap = font.getBestCmap()
chars = set()
for enc in ('cp932','shift_jis_2004'):
    for first in range(256):
        for encoded in (bytes((first,)), *(bytes((first, second)) for second in range(256))):
            try:
                text = encoded.decode(enc)
            except UnicodeDecodeError:
                continue
            chars.update(ord(char) for char in text)
# Include kana extensions, CJK symbols & punctuation, halfwidth katakana.
chars.update(set(range(0x3000,0x3100))|set(range(0x31f0,0x3200))|set(range(0xff61,0xffa0)))
# Keep regular Latin and existing monospace from the app's primary fonts.
chars = {codepoint for codepoint in chars if codepoint >= 0x3000 or 0x2100 <= codepoint < 0x3000}
chosen = set(cmap) & chars
assert {ord(c) for c in '道辻葛骨直曜塚髙﨑神'} <= chosen
print('Noto source version:', font['name'].getDebugName(5))
print('Current JP indexed characters:', len(chosen), 'of', len(cmap))
options = subset.Options()
options.name_IDs = ['*']
options.name_legacy = True
options.name_languages = ['*']
sub = subset.Subsetter(options=options)
sub.populate(unicodes=chosen)
sub.subset(font)
# A derivative font, named independently of its upstream.
names = {1:'Fogdrop Japanese', 2:'Regular', 3:'Fogdrop Japanese Regular 1.0',
         4:'Fogdrop Japanese Regular', 6:'FogdropJapanese-Regular', 16:'Fogdrop Japanese', 17:'Regular'}
for record in font['name'].names:
    if record.nameID in names:
        record.string = names[record.nameID]
font['CFF '].cff.fontNames = ['FogdropJapanese-Regular']
for top in font['CFF '].cff.topDictIndex:
    top.FullName = 'Fogdrop Japanese Regular'
    top.FamilyName = 'Fogdrop Japanese'
font.save(args.output)
print(args.output, len(args.output.read_bytes()), hashlib.sha256(args.output.read_bytes()).hexdigest())
