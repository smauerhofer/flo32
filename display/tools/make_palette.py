"""Writes palette.hex: the 256 colors the video unit starts with, one word a line,
AABBGGRR (red in bits 7..0, alpha in bits 31..24), as the processor writes them.

The first 192 colors: the number says what it looks like, in two hex digits:

    high 4 bits   the brightness, 0 (black) to 11
    low 4 bits    the hue: 0 gray, 1 .. 15 round the color wheel (HUES)

    hue 0         a gray, 255 * brightness / 11: $00 black, $50 a middle gray,
                  $B0 white
    brightness    1 .. 7: from dark to the pure color ($71 is pure red), 8 .. 11:
                  the pure color with more and more white (pastel colors)
    $00 - $0F     brightness 0 is black for every hue, so these 16 are used for the
                  alpha: $00 is transparent, $0F solid black, those between are
                  shadows, darker and darker (alpha 17 * the low 4 bits)

The last 64, $C0 - $FF, are the LCARS GUI's (../gui/lcars): 8 colors (LCARS) in 8
shades each, 192 + 8 * color + shade, shade 0 .. 7 from dark to the full color
($C7 orange, $CF lavender, $D7 pink, $DF mint, $E7 peach, $EF blue, $F7 red,
$FF yellow).

Alpha is 255 (solid) for all the others. It counts for the graphics only, where they
are in front of text (LAYER 2 and 3, see video.v).

The processor can change any entry; this is only where it starts. The same colors are
in ../computer/boot.s (palette0) and in FORTH (START-COLOUR, ../forth/editor.fs):
"python3 tools/make_palette.py palette.hex ../computer/boot.s" writes palette0 too.
Usage: python3 tools/make_palette.py palette.hex [boot.s]
"""
import re
import sys

#        gray           red            vermilion     orange         yellow
HUES = [(255, 255, 255), (255, 0, 0), (255, 85, 0), (255, 170, 0), (255, 255, 0),
        # lime         PET green     green          spring         cyan
        (170, 255, 0), (85, 255, 0), (0, 255, 0), (0, 255, 128), (0, 255, 255),
        # sky          azure         blue           violet         magenta
        (0, 170, 255), (0, 85, 255), (0, 0, 255), (128, 0, 255), (255, 0, 255),
        # rose
        (255, 0, 128)]
#         orange           lavender         pink             mint
LCARS = [(255, 156, 64), (170, 153, 238), (238, 136, 170), (136, 221, 187),
         # peach         blue             red              yellow
         (255, 204, 153), (102, 136, 238), (221, 68, 68), (255, 221, 102)]


def color(n):
    """Color n as (r, g, b, a). All whole numbers, as FORTH's START-COLOUR."""
    v, h = n >> 4, n & 15
    if v == 0:
        return (0, 0, 0, 17 * h)
    if v >= 12:
        return tuple(c * ((n & 7) + 1) // 8 for c in LCARS[n - 192 >> 3]) + (255,)
    if h == 0:
        return (255 * v // 11,) * 3 + (255,)
    if v <= 7:
        return tuple(c * v // 7 for c in HUES[h]) + (255,)
    return tuple(c + (255 - c) * (v - 7) * 5 // 28 for c in HUES[h]) + (255,)


def word(n):
    r, g, b, a = color(n)
    return a << 24 | b << 16 | g << 8 | r


if __name__ == "__main__":
    with open(sys.argv[1], "w", newline="\n") as f:
        f.writelines(f"{word(n):08X}\n" for n in range(256))
    print(f"{sys.argv[1]}: 256 colors")
    if len(sys.argv) > 2:                       # palette0 in boot.s
        with open(sys.argv[2], newline="") as f:
            text = f.read()
        eol = "\r\n" if "\r\n" in text else "\n"
        rows = "".join("        .word   " + ", ".join(f"${word(n):08X}" for n in range(i, i + 8))
                       + eol for i in range(0, 256, 8))
        text, k = re.subn(r"(?<=palette0:)(\r?\n)(?:        \.word   .*\r?\n)+",
                          lambda m: eol + rows, text)
        assert k == 1, "palette0: not found"
        with open(sys.argv[2], "w", newline="") as f:
            f.write(text)
        print(f"{sys.argv[2]}: palette0")
