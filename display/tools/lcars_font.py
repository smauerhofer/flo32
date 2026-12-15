"""Font 4 of the start fonts: LCARS, after the type of the Star Trek computer screens.

The screens' type (Helvetica Ultra Compressed, later Swiss 911 Ultra Compressed) is
tall, very narrow and heavy: capitals only, straight upright sides, round ends, no
serifs, set tight. In 8 x 8 cells that becomes:

    - the capitals 5 pixels wide and 7 high (columns 1 .. 5, rows 0 .. 6), row 7 free
      (Q, comma and semicolon reach into it); 3 pixels between two letters
    - the upright strokes 2 pixels wide, the crossbars 1: dark and narrow like the
      original; a bowl is a straight-sided box with its corners cut (O, C, D, G, S)
    - the small letters as small capitals, 5 high (rows 2 .. 6), as LCARS sets
      lower case
    - the digits as tall and narrow as the capitals; 0 the same box as O
      (they are told apart by where they stand, as on the screens)

The code byte is the character, as in font 0:

    $00 - $1F   blank
    $20 - $7E   ASCII: the capitals, the small capitals, the digits, the signs
    $7F         blank
    $80 - $8F   pieces of the frame for text cells (8 x 8):
                $80 a full block, $81 a bar's round left end, $82 its round right
                end, $83 the upper half, $84 the lower half, $85 the left half,
                $86 the right half, $87 a round dot (a pill), $88 .. $8B an elbow's
                outer corner (a quarter disc: top left, top right, bottom left,
                bottom right), $8C .. $8F its inner corner: the same inverted (the
                corner filled, a quarter disc cut out of it)
    $90 - $9F   blank
    $A0 - $FF   $20 - $7F inverted: black letters on the ink's colour, a button's
                label in one cell (the ink the button, the paper black)

LCARS_FONT: 2,048 bytes, 8 a character, the top row first, bit 7 the pixel on the left.
"""

# '#' a pixel; 5 columns each, they go into columns 1 .. 5 of the cell
CAPS = {
    'A': [".###.", "##.##", "##.##", "#####", "##.##", "##.##", "##.##"],
    'B': ["####.", "##.##", "##.##", "####.", "##.##", "##.##", "####."],
    'C': [".####", "##...", "##...", "##...", "##...", "##...", ".####"],
    'D': ["####.", "##.##", "##.##", "##.##", "##.##", "##.##", "####."],
    'E': ["#####", "##...", "##...", "####.", "##...", "##...", "#####"],
    'F': ["#####", "##...", "##...", "####.", "##...", "##...", "##..."],
    'G': [".####", "##...", "##...", "##.##", "##.##", "##.##", ".####"],
    'H': ["##.##", "##.##", "##.##", "#####", "##.##", "##.##", "##.##"],
    'I': [".##..", ".##..", ".##..", ".##..", ".##..", ".##..", ".##.."],
    'J': ["...##", "...##", "...##", "...##", "...##", "##.##", ".###."],
    'K': ["##.##", "##.##", "####.", "###..", "####.", "##.##", "##.##"],
    'L': ["##...", "##...", "##...", "##...", "##...", "##...", "#####"],
    'M': ["#...#", "##.##", "#####", "#.#.#", "#...#", "#...#", "#...#"],
    'N': ["#...#", "##..#", "###.#", "#.###", "#..##", "#...#", "#...#"],
    'O': [".###.", "##.##", "##.##", "##.##", "##.##", "##.##", ".###."],
    'P': ["####.", "##.##", "##.##", "####.", "##...", "##...", "##..."],
    'Q': [".###.", "##.##", "##.##", "##.##", "##.##", "##.##", ".###.", "...##"],
    'R': ["####.", "##.##", "##.##", "####.", "####.", "##.##", "##.##"],
    'S': [".####", "##...", "##...", ".###.", "...##", "...##", "####."],
    'T': ["#####", ".##..", ".##..", ".##..", ".##..", ".##..", ".##.."],
    'U': ["##.##", "##.##", "##.##", "##.##", "##.##", "##.##", ".###."],
    'V': ["##.##", "##.##", "##.##", "##.##", "##.##", ".###.", "..#.."],
    'W': ["#...#", "#...#", "#...#", "#.#.#", "#.#.#", "#####", ".#.#."],
    'X': ["##.##", "##.##", ".###.", "..#..", ".###.", "##.##", "##.##"],
    'Y': ["##.##", "##.##", "##.##", ".###.", ".##..", ".##..", ".##.."],
    'Z': ["#####", "...##", "..##.", ".##..", "##...", "##...", "#####"],
}

# the small capitals: 5 rows (2 .. 6); those not here are the capital's rows 0 2 3 4 6
SMALL = {
    'J': ["...##", "...##", "...##", "##.##", ".###."],
    'M': ["#...#", "##.##", "#.#.#", "#...#", "#...#"],
    'Q': [".###.", "##.##", "##.##", "##.##", ".###.", "...##"],
    'V': ["##.##", "##.##", "##.##", ".###.", "..#.."],
    'W': ["#...#", "#...#", "#.#.#", "#####", ".#.#."],
}

DIGITS = {
    '0': [".###.", "##.##", "##.##", "##.##", "##.##", "##.##", ".###."],
    '1': [".##..", "###..", ".##..", ".##..", ".##..", ".##..", ".##.."],
    '2': [".###.", "##.##", "...##", "..##.", ".##..", "##...", "#####"],
    '3': ["####.", "...##", "...##", ".###.", "...##", "...##", "####."],
    '4': ["##.##", "##.##", "##.##", "#####", "...##", "...##", "...##"],
    '5': ["#####", "##...", "####.", "...##", "...##", "...##", "####."],
    '6': [".###.", "##...", "##...", "####.", "##.##", "##.##", ".###."],
    '7': ["#####", "...##", "...##", "..##.", ".##..", ".##..", ".##.."],
    '8': [".###.", "##.##", "##.##", ".###.", "##.##", "##.##", ".###."],
    '9': [".###.", "##.##", "##.##", ".####", "...##", "...##", ".###."],
}

# the signs: rows from the top (missing rows blank)
_ = "....."
SIGNS = {
    ' ': [],
    '!': [".##..", ".##..", ".##..", ".##..", ".##..", _, ".##.."],
    '"': ["##.##", "##.##"],
    '#': [_, ".#.#.", "#####", ".#.#.", "#####", ".#.#."],
    '$': ["..#..", ".####", "##...", ".###.", "...##", "####.", "..#.."],
    '%': ["##..#", "##..#", "...#.", "..#..", ".#...", "#..##", "#..##"],
    '&': [".##..", "##.#.", "##.#.", ".##..", "##.##", "##.#.", ".##.#"],
    "'": [".##..", ".##.."],
    '(': ["..##.", ".##..", "##...", "##...", "##...", ".##..", "..##."],
    ')': [".##..", "..##.", "...##", "...##", "...##", "..##.", ".##.."],
    '*': [_, "#.#.#", ".###.", "#####", ".###.", "#.#.#"],
    '+': [_, ".##..", ".##..", "#####", ".##..", ".##.."],
    ',': [_, _, _, _, _, ".##..", ".##..", "##..."],
    '-': [_, _, _, ".###."],
    '.': [_, _, _, _, _, ".##..", ".##.."],
    '/': ["....#", "...##", "..##.", ".##..", "##...", "#...."],
    ':': [_, ".##..", ".##..", _, _, ".##..", ".##.."],
    ';': [_, ".##..", ".##..", _, _, ".##..", ".##..", "##..."],
    '<': ["...##", "..##.", ".##..", "##...", ".##..", "..##.", "...##"],
    '=': [_, _, "#####", _, "#####"],
    '>': ["##...", ".##..", "..##.", "...##", "..##.", ".##..", "##..."],
    '?': [".###.", "##.##", "...##", "..##.", ".##..", _, ".##.."],
    '@': [".###.", "#...#", "#.###", "#.#.#", "#.###", "#....", ".####"],
    '[': ["####.", "##...", "##...", "##...", "##...", "##...", "####."],
    '\\': ["#....", "##...", ".##..", "..##.", "...##", "....#"],
    ']': [".####", "...##", "...##", "...##", "...##", "...##", ".####"],
    '^': ["..#..", ".###.", "##.##"],
    '_': [_, _, _, _, _, _, _, "#####"],
    '`': [".##..", "..##."],
    '{': ["..###", ".##..", ".##..", "##...", ".##..", ".##..", "..###"],
    '|': [".##..", ".##..", ".##..", ".##..", ".##..", ".##..", ".##.."],
    '}': ["###..", "..##.", "..##.", "...##", "..##.", "..##.", "###.."],
    '~': [_, _, ".##.#", "#.##."],
}


def glyph(rows, top=0):
    """5-column rows from row top into a character (8 bytes): columns 1 .. 5."""
    ch = [0] * 8
    for i, r in enumerate(rows):
        assert len(r) == 5, r
        ch[top + i] = int(r.replace('#', '1').replace('.', '0'), 2) << 2
    return ch


def small(c):
    if c in SMALL:
        return SMALL[c]
    r = CAPS[c]
    return [r[0], r[2], r[3], r[4], r[6]]


def cells(test):
    return [sum(0x80 >> c for c in range(8) if test(r, c)) for r in range(8)]


def disc(cx, cy, rad):
    """inside a disc around cx, cy (pixel centres at + 0.5)"""
    return lambda r, c: (c + 0.5 - cx) ** 2 + (r + 0.5 - cy) ** 2 <= rad * rad


def make():
    chars = [[0] * 8 for _ in range(256)]
    for c, rows in SIGNS.items():
        chars[ord(c)] = glyph(rows)
    for c, rows in DIGITS.items():
        chars[ord(c)] = glyph(rows)
    for c, rows in CAPS.items():
        chars[ord(c)] = glyph(rows)
        chars[ord(c) + 32] = glyph(small(c), 2)

    # $80 .. $8F: the frame's pieces
    chars[0x80] = cells(lambda r, c: True)
    chars[0x81] = cells(lambda r, c: c >= 4 or disc(4, 4, 4)(r, c))          # left end
    chars[0x82] = cells(lambda r, c: c < 4 or disc(4, 4, 4)(r, c))           # right end
    chars[0x83] = cells(lambda r, c: r < 4)
    chars[0x84] = cells(lambda r, c: r >= 4)
    chars[0x85] = cells(lambda r, c: c < 4)
    chars[0x86] = cells(lambda r, c: c >= 4)
    chars[0x87] = cells(lambda r, c: disc(4, 4, 3.6)(r, c) and 1 <= r <= 6)  # a pill
    corners = [(8, 8), (0, 8), (8, 0), (0, 0)]       # the disc's centre: tl tr bl br
    for i, (cx, cy) in enumerate(corners):
        chars[0x88 + i] = cells(disc(cx, cy, 8))                              # outer
        chars[0x8C + i] = [b ^ 0xFF for b in chars[0x88 + i]]                # inner
    # $A0 .. $FF: $20 .. $7F inverted
    for c in range(0x20, 0x80):
        chars[c + 0x80] = [b ^ 0xFF for b in chars[c]]
    font = [b for ch in chars for b in ch]
    assert len(font) == 2048
    return font


LCARS_FONT = make()


if __name__ == "__main__":                 # the printable part, as pictures
    for c in list(range(0x20, 0x7F)) + list(range(0x80, 0x90)):
        print(f"${c:02X} {chr(c) if c < 0x7F else ''}")
        for b in LCARS_FONT[8 * c: 8 * c + 8]:
            print("   ", f"{b:08b}".replace('0', '.').replace('1', '#'))
