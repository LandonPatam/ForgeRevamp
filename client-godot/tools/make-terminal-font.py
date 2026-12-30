"""Draw assets/fonts/terminal.ttf, the console's 5x7 pixel lettering.

    python make-terminal-font.py        (needs fontTools)

One font pixel is 1/11 em, so sizes 22, 33, 44, 55... land on whole pixels.
Letters outside the table fall back to the system font (scripts/app/PixelFont.gd).
"""
import unicodedata
from pathlib import Path
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen

# Five columns per character from the space on, low bit at the top; bit 7 descends.
ASCII = """
0000000000 00005F0000 0007000700 147F147F14 242A7F2A12 2313086462 3649562050 0000070000
001C224100 0041221C00 2A1C7F1C2A 08083E0808 0050300000 0808080808 0060600000 2010080402
3E5149453E 00427F4000 7249494946 2141494D33 1814127F10 2745454539 3C4A494930 0171090503
3649494936 064949291E 0036360000 0056360000 0008142241 1414141414 0041221408 0201510906
324979413E 7E1111117E 7F49494936 3E41414141 7F4141413E 7F49494941 7F09090901 3E4149497A
7F0808087F 00417F4100 204040403F 7F08142241 7F40404040 7F020C027F 7F0408107F 3E4141413E
7F09090906 3E4151215E 7F09192946 4649494931 01017F0101 3F4040403F 1F2040201F 3F4038403F
6314081463 0708700807 6151494543 007F414100 0204081020 0041417F00 0402010204 8080808080
0001020400 2054545478 7F48444438 3844444420 384444487F 3854545418 087E090102 18A4A4A47C
7F08040478 00447D4000 4080847D00 7F10284400 00417F4000 7C04780478 7C08040478 3844444438
FC24242418 18242428FC 7C08040408 4854545420 043F444020 3C4040207C 1C2040201C 3C4030403C
4428102844 1CA0A0A07C 4464544C44 0008364100 00007F0000 0041360800 0201020402
""".split()
OTHERS = {"…": "4000400040", "·": "0000080000", "×": "2214081422", "→": "08082A1C08", "←": "081C2A0808",
    "–": "0808080808", "—": "0808080808", "’": "0000070000", "‘": "0000070000", "“": "0007000700", "”": "0007000700", "•": "001C1C1C00"}
MARKS = {"\u0300": ["01000", "00100"], "\u0301": ["00010", "00100"], "\u0302": ["00100", "01010"], "\u0303": ["01101", "10110"],
    "\u0308": ["01010", "00000"], "\u030a": ["01110", "01110"], "\u030c": ["01010", "00100"], "\u0304": ["01110", "00000"]}
PIXEL, EM = 100, 1100

def cells(columns):
    data = bytes.fromhex(columns)
    return {(x, y) for x in range(5) for y in range(8) if data[x] >> y & 1}

letters = {chr(32 + index): cells(code) for index, code in enumerate(ASCII)}
letters.update({letter: cells(code) for letter, code in OTHERS.items()})
for code in range(0xC0, 0x180):
    parts = unicodedata.normalize("NFD", chr(code))
    if len(parts) != 2 or parts[0] not in letters: continue
    base, mark = parts
    shape = set(letters[base])
    if mark == "\u0327": shape |= {(2, 7), (1, 8)}
    elif mark in MARKS:
        if base == "i": shape = {(x, y) for x, y in shape if y > 1}
        top = 0 if base.islower() and min(y for _, y in shape) >= 2 else -3
        shape |= {(x, y + top) for y, row in enumerate(MARKS[mark]) for x in range(5) if row[x] == "1"}
    else: continue
    letters[chr(code)] = shape

def outline(shape):
    pen = TTGlyphPen(None)
    for y in {y for _, y in shape}:
        x = 0
        while x < 5:
            if (x, y) not in shape: x += 1; continue
            start = x
            while (x, y) in shape: x += 1
            left, right, top = start * PIXEL + 50, x * PIXEL + 50, (7 - y) * PIXEL
            pen.moveTo((left, top - PIXEL)); pen.lineTo((left, top)); pen.lineTo((right, top)); pen.lineTo((right, top - PIXEL)); pen.closePath()
    return pen.glyph()

names = {letter: "u%04X" % ord(letter) for letter in letters}
font = FontBuilder(EM, isTTF=True)
font.setupGlyphOrder([".notdef"] + list(names.values()))
font.setupCharacterMap({ord(letter): name for letter, name in names.items()})
font.setupGlyf({".notdef": outline(set()), **{names[letter]: outline(shape) for letter, shape in letters.items()}})
left = {names[letter]: min((x for x, _ in shape), default=0) * PIXEL + 50 for letter, shape in letters.items()}
font.setupHorizontalMetrics({name: (600, left.get(name, 50)) for name in [".notdef"] + list(names.values())})
font.setupHorizontalHeader(ascent=900, descent=-250)
font.setupNameTable({"familyName": "ForgeUI Terminal", "styleName": "Regular"})
font.setupOS2(sTypoAscender=900, sTypoDescender=-250, usWinAscent=1000, usWinDescent=250)
font.setupPost(isFixedPitch=1)
target = Path(__file__).resolve().parent.parent / "assets/fonts/terminal.ttf"
font.save(target)
print(target, len(letters), "characters")
