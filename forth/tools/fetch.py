#!/usr/bin/env python3
"""fetch.py: source blocks edited on the board back into their .fb and .scm files.

  python tools/fetch.py --port COM4 [--list] [--force] FILE:BLOCK ...

FORTH runs on the board and shows its prompt, with nothing else on the port (no
terminal open). FILE:BLOCK is a .fb or .scm file (tools/blocks.py) and the block it is
at on the card; other files in the list, and words.fb (it is generated), are left out.

The board sends the header of each block. A block that came from the PC has version 1,
and each write on the board adds 1: so a block that is not as in the file was

    edited    on the board (version 2 or more): its text is fetched and put into the file
    older     on the board (version 1, or the block as one of the file's last 30 commits
              has it): the file was changed on the PC and not sent since

Only the edited blocks' sections are changed in the file: text, title, type, language,
next. A block the last one CHAINs to (u + 2, and so on) is added at the end. The text is
checked with the block's CRC, and the new file against the card's blocks, before it is
written.

A file is left as it is, with a message, when it has changes that are not committed
(git), or when blocks of it are older on the board: the board has another version of it
then. --force writes all the same: the edited blocks are taken, all others stay as
they are in the file. A block edited on both sides is the board's then.

A FILE that does not exist is made: the program at BLOCK, up to the first block that is no
source block or the next application. The name's extension should be .scm for Scheme.

--list only says what differs, and writes nothing.
"""
import argparse
import contextlib
import os
import re
import struct
import subprocess
import sys
import tempfile
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import blocks                           # noqa: E402
import card                             # noqa: E402

ROWS, COLS = blocks.ROWS, blocks.COLS
TYPE_NAMES = {0: "block", 1: "part", 2: "app", 4: "doc"}
LANG_NAMES = {0: "forth", 1: "scheme"}
GENERATED = ("words.fb",)

# typed on the board, forgotten at the end: a header a line; a block's text
WORDS = (
    "HERE CONSTANT FB-0",
    ': FB-L ( u n -- ) OVER + SWAP DO I BLOCK DUP SOURCE-BLOCK? IF CR ." @" I U. '
    'DAMAGED? NEGATE . 36 OVER + @ U. 40 OVER + @ U. 44 OVER + @ U. 48 OVER + @ U. '
    '56 OVER + C@ . 57 OVER + C@ . ." |" 4 + 32 TYPE ." |" ELSE DROP THEN LOOP ;',
    ': FB-T ( u -- ) BLOCK 64 + 56 0 DO CR ." |" DUP 72 -TRAILING TYPE 72 + '
    'LOOP DROP CR ;',
)
FORGET = "FB-0 ALSO SYSTEM (FORGET) PREVIOUS"
HEADER = re.compile(r"^@(\d+) (\d) (\d+) (\d+) (\d+) (\d+) (\d+) (\d+) \|(.{32})\|",
                    re.M | re.S)


class Refused(Exception):
    pass


class Block:
    """A block's header, and its text (56 lines) when it is needed."""
    def __init__(self, u, damaged, nxt, shadow, version, crc, typ, lang, title):
        self.u, self.damaged, self.next, self.shadow = u, damaged, nxt, shadow
        self.version, self.crc, self.type, self.lang = version, crc, typ, lang
        self.title, self.lines = title.rstrip(" \0"), None


class Card:
    def __init__(self, board):
        self.board = board

    def headers(self, first, n):
        said = self.board.type_line("%d %d FB-L" % (first, n), timeout=20 + n / 20)
        out = {}
        for m in HEADER.finditer(said):
            b = Block(*[int(x) for x in m.groups()[:8]], m.group(9))
            out[b.u] = b
        return out

    def text(self, b):
        """Fetches b's text, once; checked with its CRC."""
        if b.lines is not None:
            return b.lines
        if b.damaged:
            raise Refused("block %d is damaged (its CRC)" % b.u)
        for _ in range(3):
            said = self.board.type_line("%d FB-T" % b.u)
            lines = [x[1:] for x in said.split("\n") if x.startswith("|")]
            if len(lines) == ROWS and max(map(len, lines)) <= COLS:
                raw = "".join(x.ljust(COLS) for x in lines).encode("latin-1")
                if zlib.crc32(raw) == b.crc:
                    b.lines = [x.rstrip() for x in lines]
                    while b.lines and not b.lines[-1]:
                        b.lines.pop()
                    return b.lines
        raise Refused("block %d: its text did not arrive as it is on the card (CRC): a "
                      "character in it that a text file cannot hold?" % b.u)


EMPTY = zlib.crc32(b" " * (ROWS * COLS))


def quoted(title):
    return '"%s"' % title.replace("\\", "\\\\").replace('"', '\\"')


class Source:
    """A file of blocks as sections of raw lines, to change some of them."""
    def __init__(self, path, first, text):
        self.path, self.first = path, first
        self.scm = path.lower().endswith(".scm")
        self.eol = "\r\n" if "\r\n" in text else "\n"
        self.head, self.secs = [], []            # secs: [the @block's, the @shadow's]
        cur = self.head
        for line in text.splitlines():
            word = line.split(None, 1)[0] if line.strip() else ""
            if word in ("@block", "@shadow"):
                cur = [line]
                if word == "@block":
                    self.secs.append([cur, None])
                else:
                    self.secs[-1][1] = cur
            else:
                cur.append(line)

    def text(self):
        lines = list(self.head)
        for b, s in self.secs:
            lines += b + (s or [])
        return "".join(x + self.eol for x in lines)

    @staticmethod
    def body(sec, lines):
        """New text for a section: its unchanged lines as they are in the file (tabs),
        the empty lines at its end kept."""
        old = {x.expandtabs(8).rstrip(): x for x in sec[1:]}
        end = 0
        while end < len(sec) - 1 and not sec[-1 - end].strip():
            end += 1
        for x in lines:
            if x.split(None, 1)[:1] in (["@block"], ["@shadow"]):
                raise Refused("a line of a block begins with @block or @shadow: a "
                              "file of blocks cannot hold it")
        sec[1:] = [old.get(x, x) for x in lines] + [""] * end

    @staticmethod
    def options(line):
        word, _, rest = line.strip().partition(" ")
        return dict(o.split("=", 1) for o in blocks.shlex.split(rest))

    def set_block(self, k, b, lines):
        """Section k becomes the block b (its header; lines None: its text stays)."""
        sec = self.secs[k][0]
        o = self.options(sec[0])
        auto = self.first + 2 * k + 2 if k + 1 < len(self.secs) else 0
        typ = blocks.TYPES[o.get("type", "0").lower()]
        lang = blocks.LANGS[o.get("lang", "1" if self.scm else "0").lower()]
        nxt = o.get("next", "auto").lower()
        nxt = auto if nxt == "auto" else int(nxt, 0)
        if (o.get("title", "").rstrip(), typ, lang, nxt) != \
                (b.title, b.type, b.lang, b.next):
            if b.type not in TYPE_NAMES or b.lang not in LANG_NAMES:
                raise Refused("block %d: type %d, language %d: blocks.py has none"
                              % (b.u, b.type, b.lang))
            line = "@block title=%s type=%s" % (quoted(b.title), TYPE_NAMES[b.type])
            if b.lang != self.scm:
                line += " lang=" + LANG_NAMES[b.lang]
            if b.next != auto:
                line += " next=%d" % b.next
            sec[0] = line
        if lines is not None:
            self.body(sec, lines)

    def set_shadow(self, k, b, s, lines):
        """Section k's shadow becomes the block s."""
        sec = self.secs[k][1]
        if sec is None:
            if not lines:
                return
            src = self.secs[k][0]           # the empty lines before the next @block
            sec = self.secs[k][1] = ["@shadow"]
            while len(src) > 1 and not src[-1].strip():
                sec.append(src.pop())
        if self.options(sec[0]).get("title", b.title).rstrip() != s.title:
            sec[0] = "@shadow" + ("" if s.title == b.title else
                                  " title=" + quoted(s.title))
        if lines is not None:
            self.body(sec, lines)


def wanted(path, first):
    """What the file makes of its blocks: [(source, shadow, has a @shadow)], as
    Blocks without a version."""
    parsed, data = blocks.build(path, first)
    out = []
    for k, p in enumerate(parsed):
        pair = []
        for j in (0, 1):
            d = data[(2 * k + j) * 4096:][:4096]
            _, title, nxt, sh, _, _, _, typ, lang = struct.unpack("<I32sIIIIIBB", d[:58])
            pair.append(Block(first + 2 * k + j, 0, nxt, sh, 0, zlib.crc32(d[64:]),
                              typ, lang, title.decode("latin-1")))
        out.append((pair[0], pair[1], p["shadow"] is not None))
    return out


def differs(want, have):
    """What is not the same in a source block (have: the card's)."""
    return [n for n, a, b in (
        ("text", want.crc, have.crc), ("title", want.title, have.title),
        ("type", want.type, have.type), ("language", want.lang, have.lang),
        ("next", want.next, have.next)) if a != b]


def differs_shadow(want, there, have):
    if have is None:
        return ["missing"] if there and want.crc != EMPTY else []
    if not there and have.crc == EMPTY:
        return []
    return [n for n, a, b in (("text", want.crc, have.crc),
                              ("title", want.title, have.title)) if a != b]


def compare(want, have, path, first):
    """[(k, 0 or 1, state, what differs)]"""
    out, past = [], None
    for k, (w, s, there) in enumerate(want):
        b = have.get(w.u)
        if b is None:
            out.append((k, 0, "older", ["not on the card"]))
            continue
        for j, x, d in ((0, b, differs(w, b)),
                        (1, have.get(s.u), differs_shadow(s, there, have.get(s.u)))):
            if d:
                state = "edited" if x and x.version > 1 else "older"
                if state == "edited":
                    past = earlier(path, first) if past is None else past
                    if (x.crc, x.title, x.type) in past:
                        state = "older"
                out.append((k, j, state, d))
    return out


def chained(have, last, limit):
    """The blocks added on the board: the last one CHAINs to u + 2, and so on."""
    out, b = [], have.get(last)
    while b and b.next == b.u + 2 and b.next < limit and b.next in have:
        b = have[b.next]
        out.append(b)
    return out


def git(path, *args):
    """What git says in the file's directory; None: no git, or not in it."""
    try:
        r = subprocess.run(("git",) + args, capture_output=True,
                           cwd=os.path.dirname(os.path.abspath(path)))
    except OSError:
        return None
    return r.stdout if r.returncode == 0 else None


def not_committed(path):
    return bool(git(path, "status", "--porcelain", "--", os.path.basename(path)))


def earlier(path, first):
    """The blocks of the file's last 30 commits: {(CRC, title, type)}. A block of the
    board that is one of them was not edited there since."""
    name, out = os.path.basename(path), set()
    log = git(path, "log", "-30", "--format=%H", "--", name) or b""
    with tempfile.TemporaryDirectory() as d:
        tmp = os.path.join(d, name)
        for commit in log.decode().split():
            data = git(path, "show", commit + ":./" + name)
            if data is None:
                continue
            with open(tmp, "wb") as f:
                f.write(data)
            try:
                for pair in wanted(tmp, first):
                    out.update((b.crc, b.title, b.type) for b in pair[:2])
            except blocks.Error:            # blocks.py did not take that one
                pass
    return out


def write_checked(cards, src, have):
    """The file written, when blocks.py makes the card's blocks of it (those given in
    have: {block: Block}); else as it was."""
    tmp = src.path + ".new" + os.path.splitext(src.path)[1]
    try:
        with open(tmp, "w", encoding="utf-8", newline="") as f:
            f.write(src.text())
        try:
            want = wanted(tmp, src.first)
        except blocks.Error as e:
            raise Refused("blocks.py would not take the new file: "
                          + str(e).replace(tmp, src.path))
        for w, s, there in want:
            d = []
            if w.u in have:
                d += differs(w, have[w.u])
            if s.u in have:
                d += differs_shadow(s, there, have[s.u])
            if d:
                raise Refused("block %d would not be the same again (%s)"
                              % (w.u, ", ".join(d)))
        os.replace(tmp, src.path)
    finally:
        if os.path.exists(tmp):
            os.remove(tmp)


def add_block(src, cards, b, have):
    src.secs.append([["@block"], None])
    k = len(src.secs) - 1
    src.set_block(k, b, cards.text(b))
    s = have.get(b.u + 1)
    if s and b.shadow == s.u and s.type == 4:
        src.set_shadow(k, b, s, cards.text(s))
        return [b, s]
    return [b]


def new_file(cards, path, first, only_list):
    have, u, found = {}, first, []
    while True:                                 # 16 blocks at a time
        if u not in have:
            have.update(cards.headers(u, 16))
        b = have.get(u)
        if b is None or (found and b.type == 2):
            break
        found.append(b)
        u += 2
    if not found:
        raise Refused("no source block at %d" % first)
    print("  %d source blocks, %d .. %d: a new file" % (len(found), first, u - 1))
    for b in found:
        print("    %-6d %s" % (b.u, b.title))
    if only_list:
        return 0
    src, check = Source(path, first, ""), {}
    for b in found:
        for x in add_block(src, cards, b, have):
            check[x.u] = x
    for k, b in enumerate(found):               # next: now that all are there
        src.secs[k][0][0] = "@block"
        src.set_block(k, b, None)
    write_checked(cards, src, check)
    print("  written")
    return 1


def one_file(cards, path, first, limit, only_list, force):
    """Gives 1 when the file was written."""
    want = wanted(path, first)
    n = 2 * len(want)
    have = cards.headers(first, min(n + 32, limit - first))
    diff = compare(want, have, path, first)
    added = chained(have, first + n - 2, limit)
    if added:                       # the last one's next is this, no change of its own
        diff = [(k, j, st, d) for k, j, st, d in diff
                if (k, j, d) != (len(want) - 1, 0, ["next"])]
    if not diff and not added:
        return 0
    print("%s:%d" % (path, first))
    for k, j, state, what in diff:
        b = have.get(first + 2 * k + j)
        print("    %-6d %-7s %s%s (%s)" % (
            first + 2 * k + j, state, want[k][0].title,
            ", shadow" if j else "", ", ".join(what)))
    for b in added:
        print("    %-6d %-7s %s" % (b.u, "new", b.title))
    edited = [x for x in diff if x[2] == "edited"]
    if only_list or not (edited or added):
        return 0
    if not force:
        if not_committed(path):
            raise Refused("the file has changes that are not committed: commit them, "
                          "or --force")
        if len(edited) < len(diff):
            raise Refused("blocks of it are older on the board, which has another "
                          "version of the file: send it first, or --force takes the "
                          "edited blocks only")
    with open(path, encoding="utf-8", newline="") as f:
        src = Source(path, first, f.read())
    check = {}
    for b in added:
        for x in add_block(src, cards, b, have):
            check[x.u] = x
    for i, b in enumerate(added):
        src.secs[len(want) + i][0][0] = "@block"
        src.set_block(len(want) + i, b, None)
    if added:
        k = len(want) - 1
        src.set_block(k, have[first + 2 * k], None)
    for k, j, _, what in edited:
        b, s = have[first + 2 * k], have.get(first + 2 * k + 1)
        x = s if j else b
        lines = cards.text(x) if "text" in what else None
        if j:
            src.set_shadow(k, b, s, lines)
        else:
            src.set_block(k, b, lines)
        check[x.u] = x
    write_checked(cards, src, check)
    print("  written")
    return 1


def file_items(args, who, leave_out=()):
    """FILE:BLOCK ... as [(path, block, the next item's block)], the .fb and .scm."""
    items = []
    for item in args:
        path, _, block = item.rpartition(":")
        if not path or not block.isdigit():
            sys.exit("%s: %s: an item is FILE:BLOCK" % (who, item))
        items.append((path, int(block)))
    starts, out = sorted(b for _, b in items), []
    for path, first in items:
        if path.endswith((".fb", ".scm")) and os.path.basename(path) not in leave_out:
            if first % 2:
                sys.exit("%s: %s:%d: source blocks are even" % (who, path, first))
            out.append((path, first,
                        min([s for s in starts if s > first] + [first + 100000])))
    return out


@contextlib.contextmanager
def session(port_name, who, words=()):
    """The board at its prompt, with WORDS and words, as a Card; they are forgotten at
    the end. An error of the board ends the program with its message."""
    try:
        port = card.serial.Serial(card.boot_serial.port_name(port_name), 115200,
                                  timeout=0.02)
    except card.serial.SerialException as e:
        sys.exit("%s: %s (is a terminal open on it?)" % (who, e))
    board = card.Board(port, None, echo=False)
    try:
        port.write(b"\r")
        try:
            board.wait_prompt(5)
        except card.BoardError:
            sys.exit("%s: no FORTH prompt on %s" % (who, port_name))
        board.type_line("DECIMAL")
        try:
            for w in WORDS + tuple(words):
                board.type_line(w)
            yield Card(board)
        finally:
            board.type_line(FORGET)
    except card.BoardError as e:
        sys.exit("%s: %s" % (who, e))
    except KeyboardInterrupt:
        sys.exit("%s: stopped" % who)
    finally:
        port.close()


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--port", default="COM4")
    ap.add_argument("--list", action="store_true", help="only say what differs")
    ap.add_argument("--force", action="store_true",
                    help="also into a file that is not committed or is newer")
    ap.add_argument("items", nargs="+", metavar="FILE:BLOCK")
    a = ap.parse_args()
    items = file_items(a.items, "fetch", GENERATED)
    written = refused = 0
    with session(a.port, "fetch") as cards:
        for path, first, limit in items:
            try:
                if os.path.exists(path):
                    written += one_file(cards, path, first, limit, a.list, a.force)
                else:
                    print("%s:%d" % (path, first))
                    written += new_file(cards, path, first, a.list)
            except (Refused, blocks.Error) as e:
                print("  left as it is: %s" % e)
                refused += 1
    print("fetch: %d files looked at, %d written%s" % (
        len(items), written, ", %d left as they are" % refused if refused else ""))
    if written:
        print("       git diff shows the changes")
    return 1 if refused else 0


if __name__ == "__main__":
    sys.exit(main())
