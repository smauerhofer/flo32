#!/usr/bin/env python3
"""get.py: files from the board's card onto the PC, fast (make get).

  python tools/get.py --port COM4 --to DIRECTORY [--force] PATH ...
  python tools/get.py --port COM4 --list [PATH ...]

FORTH runs on the board and shows its prompt, with nothing else on the port (no
terminal open). A PATH begins at the root of the card, small and capital letters are the
same; leave out the / in front of it (MINGW64 would make a path of Windows of it). A
file goes into the directory --to (made when it is not there), a directory as one of its
name in it, with all below it; . is all of the card. --list only shows what is there.

The files go at 807,692 baud, about 73 KB a second: the board's USB bridge passes no more
than 84 to the PC and loses the rest (towards the board, make put, it is faster). They go
in pieces of 128 KB, each with its CRC-32; one that arrives wrong is asked for again. A
file that is on the PC already with the same contents is left out, so a transfer that was
stopped goes on when it is started again; one with other contents stays as it is, with a
message (--force: it is replaced). A file has its name when it is complete, before that
NAME.part. It gets the time it has on the card.

A program (kind app) that lies in source blocks comes as these blocks, 4 KB each: make
fetch makes a .fb or .scm of them. A character that Windows does not allow in a name
becomes _.

The protocol: the board says "send fast 807692 baud", then both take that speed. The PC
sends G, the board the first piece: its CRC-32 (4 bytes), its bytes. K: the next one, N:
the same again. After the last K, or when 3 s nothing comes: 115,200 baud again.
"""
import argparse
import datetime
import os
import re
import struct
import sys
import time
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import card                             # noqa: E402
import fetch                            # noqa: E402  (session)

PIECE = 131072                          # 32 blocks
# typed on the board, each line with SYSTEM and FILE in the search order; forgotten at
# the end. A file is its row in FILE's table: XFER reads its blocks
WORDS = tuple("ALSO SYSTEM ALSO FILE %s PREVIOUS PREVIOUS" % w for w in (
    ": FB-L ( -- ) HERE-DIR DROP FS-ROWS @ 1 ?DO I LIVE? IF I E DUP E-KIND C@ 255 <> IF "
    'CR ." @" I . DUP E-UP @ . DUP E-KIND C@ . DUP E-LEN @ U. DUP E-TIME @ U. '
    'DUP E-NAME ." |" TYPE ." |" THEN DROP THEN LOOP CR ;',
    "VARIABLE FB-B VARIABLE FB-R",
    # ( fb len -- n ) the file's bytes from block fb on into the buffer, behind a cell
    ": FB-RD OVER 12 LSHIFT - /PIECE MIN FB-B @ CELL+ ROT 2 PICK NBLK FB-R @ FALSE XFER ;",
    # ( row -- ) its CRC-32
    ": FB-C DUP FB-R ! E E-LEN @ /PIECE 4 + ALLOCATE THROW FB-B ! 0 OVER 0 ?DO "
    "FB-B @ CELL+ I 12 RSHIFT 3 PICK FB-RD CRC32+ /PIECE +LOOP NIP FB-B @ FREE THROW U. ;",
    ": FB-K ( -- c ) PAD 1 126000000 UART-READ IF -285 THROW THEN PAD C@ ;",
    # ( n -- ) the piece in the buffer, until the PC has it right
    ": FB-S FB-B @ CELL+ OVER CRC32 FB-B @ ! 4 + 5 0 DO FB-B @ OVER OVER + SWAP DO "
    "I C@ SG-SAY LOOP FB-K [CHAR] K = IF DROP UNLOOP EXIT THEN LOOP -285 THROW ;",
    # ( len -- ) all of them
    ": FB-A FB-K DROP DUP 0 ?DO I 12 RSHIFT OVER FB-RD FB-S /PIECE +LOOP DROP ;",
    # ( row -- ) a file to the PC: as SERIAL-GET, the other way
    ': FB-G DUP FB-R ! E E-LEN @ /PIECE 4 + ALLOCATE THROW FB-B ! CR ." send fast " '
    'CPU-HZ 52 / . ." baud" CR BEGIN UART-IO 12 + @ 2 AND WHILE PAUSE REPEAT '
    "0 UART-IO 12 + ! FB-H ;",
))
# FB-H, before FB-G: the port at the fast speed and back. 100 ms: the PC is back too
FAST = ("ALSO SYSTEM ALSO FILE : FB-H ( len -- ) SG-SENT UART-IO 8 + @ 52 UART-IO 8 + ! SWAP "
        "['] FB-A CATCH DUP IF NIP THEN SG-SENT SWAP UART-IO 8 + ! 24 UART-IO 4 + ! "
        "1 UART-IO 12 + ! FB-B @ FREE DROP 100 MS THROW ; PREVIOUS PREVIOUS")
ENTRY = re.compile(r"^@(\d+) (\d+) (\d+) (\d+) (\d+) \|(.*)\|$", re.M)
DIRECTORY = 3


class Entry:
    def __init__(self, row, up, kind, length, when, name):
        self.row, self.up, self.kind = row, up, kind
        self.length, self.time, self.name = length, when, name


def upper(name):
    """Only a .. z are the same as A .. Z, as in FILE."""
    return re.sub("[a-z]", lambda m: m.group().upper(), name)


class Files:
    def __init__(self, board):
        said = board.type_line("FB-L", timeout=60)
        self.below = {}
        for m in ENTRY.finditer(said):
            e = Entry(*[int(x) for x in m.groups()[:5]], m.group(6))
            self.below.setdefault(e.up, []).append(e)
        for es in self.below.values():
            es.sort(key=lambda e: (e.kind != DIRECTORY, upper(e.name)))

    def find(self, path):
        at = Entry(0, 0, DIRECTORY, 0, 0, "")
        for name in path.split("/"):
            if name in ("", "."):
                continue
            for e in self.below.get(at.row, []) if at.kind == DIRECTORY else []:
                if upper(e.name) == upper(name):
                    at = e
                    break
            else:
                raise fetch.Refused("%s: not on the card" % path)
        return at


def pc_name(name):
    name = re.sub(r'[\x00-\x1f\x7f-\x9f<>:"/\\|?*]', "_", name) or "_"
    if name[-1] in ". ":
        name = name[:-1] + "_"
    if re.fullmatch(r"(?i)(con|prn|aux|nul|com\d|lpt\d) *(\..*)?", name):
        name = "_" + name
    return name


def collect(files, paths, to):
    """[(entry, its path on the PC)]; directories are made by the way."""
    out = []

    def walk(e, d, taken, depth):
        name = stem = pc_name(e.name)
        n = 2
        while name.lower() in taken:
            name, n = "%s~%d" % (stem, n), n + 1
        taken.add(name.lower())
        path = os.path.join(d, name)
        if e.kind != DIRECTORY:
            out.append((e, path))
        elif depth < 100:
            below(e, path, depth + 1)

    def below(e, d, depth):
        os.makedirs(d, exist_ok=True)
        taken = set()
        for x in files.below.get(e.row, []):
            walk(x, d, taken, depth)

    top = set()
    os.makedirs(to, exist_ok=True)
    for p in paths:
        e = files.find(p)
        if e.row == 0:
            below(e, to, 0)
        else:
            walk(e, to, top, 0)
    return out


def show(files, e, path):
    def line(x):
        when = "" if x.time == 0 else str(stamp(x))[:16]
        size = "" if x.kind == DIRECTORY else x.length
        print("%-40s %12s  %s" % (x.name + "/" * (x.kind == DIRECTORY), size, when))

    if e.kind != DIRECTORY:
        line(e)
        return
    print("/" + path)
    for x in files.below.get(e.row, []):
        line(x)
    for x in files.below.get(e.row, []):
        if x.kind == DIRECTORY:
            print()
            show(files, x, (path + "/" if path else "") + x.name)


def stamp(e):
    return datetime.datetime(2020, 1, 1) + datetime.timedelta(seconds=e.time)


def quiet(port):
    """What still comes, away, until 50 ms without a byte."""
    port.timeout = 0.05
    while port.read(65536):
        pass


def receive(board, e, write):
    """The file e, a piece at a time, to write; gives how many came again."""
    port, slow, again = board.port, board.port.baudrate, 0
    board.mark()
    port.write(b"%d FB-G\r" % e.row)
    board.wait_for(b" baud\r\n", 20, also=b"\n> ")
    m = re.search(rb"send fast (\d+) baud", board.text)
    if not m:
        raise card.BoardError(board.text.decode("latin-1").strip())
    usual = port.timeout
    try:
        time.sleep(0.03)                        # the board is fast when its line is out
        port.baudrate = int(m.group(1))
        port.reset_input_buffer()
        port.write(b"G")
        for at in range(0, e.length, PIECE):
            n = min(PIECE, e.length - at)
            for _ in range(5):
                port.timeout = 1 + n / 60000
                data = port.read(4 + n)
                if len(data) == 4 + n and \
                        zlib.crc32(data[4:]) == struct.unpack("<I", data[:4])[0]:
                    break
                again += 1
                quiet(port)
                port.write(b"N")
            else:
                raise card.BoardError("%s: a piece arrived wrong five times" % e.name)
            write(data[4:])
            port.write(b"K")
        port.flush()
        time.sleep(0.01)
    finally:
        port.timeout = usual
        port.baudrate = slow
    board.mark()
    board.check(e.name, board.wait_prompt(20), None)
    return again


def file_crc(path):
    crc = 0
    with open(path, "rb") as f:
        while data := f.read(1 << 20):
            crc = zlib.crc32(data, crc)
    return crc


def get_one(board, e, path, head, force):
    """Gives True when the file was copied, False when it was there already."""
    if os.path.isdir(path):
        raise fetch.Refused("%s: there is a directory of this name" % path)
    if os.path.exists(path):
        if os.path.getsize(path) == e.length:
            said = board.type_line("%d FB-C" % e.row, timeout=20 + e.length / 300000)
            m = re.search(r"(\d+)  ?ok", said)
            if m and int(m.group(1)) == file_crc(path):
                print("%s is there already" % head, flush=True)
                return False
        if not force:
            raise fetch.Refused("%s: is there with other contents (--force replaces it)"
                                % path)
    part, t = path + ".part", time.time()
    try:
        with open(part, "wb") as f:
            again = receive(board, e, f.write)
        if e.time:
            when = stamp(e).timestamp()
            os.utime(part, (when, when))
        os.replace(part, path)
    finally:
        if os.path.exists(part):
            os.remove(part)
    print("%s, %d bytes, %.1f s%s" % (head, e.length, time.time() - t,
          ", %d pieces sent again" % again if again else ""), flush=True)
    return True


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--port", default="COM4")
    ap.add_argument("--to", help="the directory on the PC")
    ap.add_argument("--list", action="store_true", help="only show what is on the card")
    ap.add_argument("--force", action="store_true",
                    help="replace files that are there with other contents")
    ap.add_argument("paths", nargs="*", metavar="PATH")
    a = ap.parse_args()
    for p in a.paths:
        if ":" in p[:2]:
            sys.exit("get: %s is a path of Windows (MINGW64 makes one of /music): write "
                     "it without the / in front, music" % p)
    if not a.list and not (a.to and a.paths):
        sys.exit("get: which files (all: .), and --to which directory?")
    copied = failed = 0
    words = WORDS[:-1] + (FAST, WORDS[-1])
    with fetch.session(a.port, "get", words) as cards:
        board = cards.board
        files = Files(board)
        try:
            if a.list:
                for p in a.paths or [""]:
                    show(files, files.find(p), p.strip("/."))
                return 0
            todo = collect(files, a.paths, a.to)
        except fetch.Refused as e:
            print("get: %s" % e)
            return 1
        board.port.set_buffer_size(rx_size=4 * PIECE)
        print("get: %d files, %.1f MB, to %s" % (
            len(todo), sum(e.length for e, _ in todo) / 1e6, os.path.abspath(a.to)),
            flush=True)
        for i, (e, path) in enumerate(todo):
            head = "get: %d/%d %s" % (i + 1, len(todo), os.path.relpath(path, a.to))
            try:
                copied += get_one(board, e, path, head, a.force)
            except (fetch.Refused, OSError) as x:
                if isinstance(x, card.serial.SerialException):
                    raise card.BoardError(str(x))
                print("%s: NOT copied: %s" % (head, x), flush=True)
                failed += 1
    print("get: %d copied%s" % (copied, ", %d NOT" % failed if failed else ""))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
