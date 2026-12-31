#!/usr/bin/env python3
"""update.py: changed .fb and .scm files onto the board's card, nothing to type there.

  python tools/update.py --port COM4 [--list] [--force] FILE:BLOCK ...

FORTH runs on the board and shows its prompt, with nothing else on the port (no
terminal open). FILE:BLOCK is a .fb or .scm file (tools/blocks.py) and the block it goes
to; other files in the list (fonts, pictures) are left out. It is the other way of
tools/fetch.py and compares as that does: the headers of the card's blocks, with the
CRC of each text, tell which blocks are not as in the file. Only those are sent, at
2,625,000 baud (the kernel's SERIAL-GET, as tools/put.py), then read back from the card
and compared again.

A file is not sent, with a message,

    when blocks of it were edited on the board and are not in the file: make fetch
        puts them into it (--force: they are overwritten)
    when a block it would need for the first time holds other data than source text
        (--force: overwritten)
    when it reaches into the blocks of the next FILE

What FORTH has LOADed stays as it was: COLD (or S1) and LOAD take the new text.

--list only says what differs, and sends nothing.
"""
import argparse
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import blocks                           # noqa: E402
import fetch                            # noqa: E402
import put                              # noqa: E402
from fetch import Refused               # noqa: E402

RECORD = 4 + 4096                       # a block's number, the block
BATCH = put.PIECE // RECORD             # so many in one piece of SERIAL-GET
WORDS = (
    ": FB-P ( a n -- ) OVER + SWAP DO I CELL+ I @ BUFFER 4096 MOVE UPDATE 4100 +LOOP "
    "FLUSH ;",
    # 100 ms: the PC goes back to 115,200 baud before the prompt comes
    ": FB-R ( n -- ) ['] FB-P SERIAL-GET 100 MS THROW ;",
    ": FB-Z ( u n -- ) OVER + SWAP DO I BLOCK DUP SOURCE-BLOCK? 0= IF 0 4096 0 DO "
    "OVER I + @ OR 4 +LOOP IF CR .\" @\" I . THEN THEN DROP LOOP CR ;",
)


def in_use(cards, first, n):
    """The blocks of first .. that hold something, but no source text."""
    said = cards.board.type_line("%d %d FB-Z" % (first, n), timeout=20 + n / 10)
    return [int(x[1:]) for x in said.split("\n") if x.startswith("@")]


def send(cards, data, first, numbers):
    for i in range(0, len(numbers), BATCH):
        part = b"".join(struct.pack("<I", u) + data[(u - first) * 4096:][:4096]
                        for u in numbers[i:i + BATCH])
        put.send(cards.board, "the blocks", part, "%d FB-R" % len(part))


def one_file(cards, path, first, limit, only_list, force):
    """Gives how many blocks were sent."""
    parsed, data = blocks.build(path, first)
    n = len(data) // 4096
    if first + n > limit:
        raise Refused("it needs the blocks %d .. %d, but %d begins the next file"
                      % (first, first + n - 1, limit))
    want = fetch.wanted(path, first)
    have = cards.headers(first, n)
    diff = fetch.compare(want, have, path, first)
    if not diff:
        return 0
    print("%s:%d" % (path, first), flush=True)
    numbers, edited = [], []
    for k, j, state, what in diff:
        u = first + 2 * k + j
        numbers += [u] if u in have or j else [u, u + 1]
        if state == "edited":
            edited.append(u)
    for k, j, state, what in diff if len(diff) <= 12 or edited else []:
        print("    %-6d %s%s (%s)%s" % (
            first + 2 * k + j, want[k][0].title, ", shadow" if j else "",
            ", ".join(what), ": edited on the board" if state == "edited" else ""))
    missing = [u for u in numbers if u not in have]
    used = set(in_use(cards, first, n)) & set(numbers) if missing else set()
    if used:
        print("    %s: other data, no source text" % ", ".join(map(str, sorted(used))))
    if only_list:
        print("  %d of %d blocks differ" % (len(numbers), n))
        return 0
    if not force:
        if edited:
            raise Refused("edited on the board: make fetch first, or --force "
                          "overwrites these blocks")
        if used:
            raise Refused("the card has other data there; --force overwrites it")
    send(cards, data, first, numbers)
    wrong = fetch.compare(want, cards.headers(first, n), path, first)
    if wrong:
        raise fetch.card.BoardError("%s: block %d is not right on the card after it was "
                                    "sent" % (path, first + 2 * wrong[0][0] + wrong[0][1]))
    print("  %d of %d blocks sent, right" % (len(numbers), n), flush=True)
    return len(numbers)


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--port", default="COM4")
    ap.add_argument("--list", action="store_true", help="only say what differs")
    ap.add_argument("--force", action="store_true",
                    help="also over blocks edited on the board, or other data")
    ap.add_argument("items", nargs="+", metavar="FILE:BLOCK")
    a = ap.parse_args()
    items = fetch.file_items(a.items, "update")
    for path, _, _ in items:
        if not os.path.exists(path):
            sys.exit("update: no such file: %s" % path)
    sent = refused = 0
    with fetch.session(a.port, "update", WORDS) as cards:
        for path, first, limit in items:
            try:
                sent += one_file(cards, path, first, limit, a.list, a.force)
            except (Refused, blocks.Error) as e:
                print("  not sent: %s" % e)
                refused += 1
    print("update: %d files looked at, %d blocks sent%s" % (
        len(items), sent, ", %d files not sent" % refused if refused else ""))
    if sent:
        print("        what is loaded stays as it was: COLD, then LOAD, for the new text")
    return 1 if refused else 0


if __name__ == "__main__":
    sys.exit(main())
