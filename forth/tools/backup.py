#!/usr/bin/env python3
"""backup.py: a backup of the board's card over the serial port, the card stays in the
board (make backup).

  python tools/backup.py --port COM4 [--music] [--upto 32768] [--force] FILE.zip

FORTH runs on the board and shows its prompt, no terminal is open. The card is only read.
The ZIP file is one of flo32card (toolchain/README.md): flo32card ls, get, info and
restore take it. In it are

  - the blocks 0 .. --upto: the volume block, the kernel, the fonts, the system blocks
    and the programs (the range SOURCE has 4 GB, nobody reads all of it this way)
  - the log of the files: every name, directory, size and place
  - what the files have in their blocks, but not that of the music (MP3), which takes
    hours: --music takes it too

What was left out is in card.txt ("missing:"): flo32card does not give it out as zeros,
and restore leaves these blocks of the card alone.

The bytes go at 807,692 baud, about 73 KB a second, in pieces with a CRC-32 each, blocks
that are all 0 not at all. Then the board reads the card once more and its CRC-32 is
compared with that of the backup; only then the file gets its name.
"""
import argparse
import datetime
import os
import re
import struct
import sys
import time
import zipfile
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import card                             # noqa: E402
import fetch                            # noqa: E402  (session)
import get                              # noqa: E402  (FB-S, FB-K: a piece to the PC)

B = 4096
CHUNK = 1024                            # blocks in a file of the ZIP
MOST = 200704                           # the buffer of a piece
UNIT = 1024                             # the log begins that far into DIR
WORDS = tuple("ALSO SYSTEM ALSO FILE %s PREVIOUS PREVIOUS" % w for w in (
    "VARIABLE BK-A VARIABLE BK-Z VARIABLE BK-O VARIABLE BK-V",
    # ( a -- n ) a block's length without the zeros at its end
    ": BK-T 4096 BEGIN DUP WHILE 2DUP + 4 - @ IF NIP EXIT THEN 4 - REPEAT NIP ;",
    ": BK-, ( x -- ) FB-B @ BK-O @ + ! 4 BK-O +! ;",
    ": BK-1 ( a blk -- ) SWAP DUP BK-T ?DUP IF ROT BK-, DUP BK-, 2DUP FB-B @ BK-O @ + "
    "SWAP MOVE BK-O +! DROP ELSE 2DROP THEN ;",
    # ( n -- ) n blocks from BK-A on into the piece; one that cannot be read: -1
    ": BK-G BK-V @ BK-A @ 8 * 2 PICK 8 * SD-READS IF 0 DO BK-V @ BK-A @ I + 8 * 8 SD-READS "
    "IF BK-A @ I + BK-, -1 BK-, ELSE BK-V @ BK-A @ I + BK-1 THEN LOOP "
    "ELSE 0 DO BK-V @ I 12 LSHIFT + BK-A @ I + BK-1 LOOP THEN ;",
    # a piece: its CRC-32, its length, the next block, then each block: number, length, bytes
    ": BK-P 12 BK-O ! BK-A @ 2048 + BK-Z @ MIN BEGIN BK-A @ OVER < BK-O @ 131072 < AND "
    "WHILE DUP BK-A @ - 16 MIN DUP BK-G BK-A +! REPEAT DROP "
    "BK-O @ 8 - FB-B @ 4 + ! BK-A @ FB-B @ 8 + ! ;",
    ": BK-X FB-K DROP BEGIN BK-P BK-O @ 4 - FB-S BK-A @ BK-Z @ < 0= UNTIL ;",
    ": BK-H SG-SENT UART-IO 8 + @ 52 UART-IO 8 + ! ['] BK-X CATCH SG-SENT SWAP "
    "UART-IO 8 + ! 24 UART-IO 4 + ! 1 UART-IO 12 + ! FB-B @ FREE DROP BK-V @ FREE DROP "
    "100 MS THROW ;",
    # ( lo hi -- ) these blocks to the PC
    ": BK-R BK-Z ! BK-A ! %d ALLOCATE THROW FB-B ! 65536 ALLOCATE THROW BK-V ! "
    'CR ." send fast " CPU-HZ 52 / . ." baud" CR '
    "BEGIN UART-IO 12 + @ 2 AND WHILE PAUSE REPEAT 0 UART-IO 12 + ! BK-H ;" % MOST,
    # ( lo hi -- ) their CRC-32; a block that cannot be read counts as zeros
    ": BK-E ( blk a -- ) DUP ROT 8 * 8 SD-READS IF 4096 0 FILL ELSE DROP THEN ;",
    ": BK-C 65536 ALLOCATE THROW BK-V ! BK-Z ! BK-A ! 0 BEGIN BK-A @ BK-Z @ < WHILE "
    "BK-Z @ BK-A @ - 16 MIN BK-V @ BK-A @ 8 * 2 PICK 8 * SD-READS IF "
    "DUP 0 DO BK-A @ I + BK-V @ I 12 LSHIFT + BK-E LOOP THEN "
    "SWAP BK-V @ 2 PICK 12 LSHIFT CRC32+ SWAP BK-A +! REPEAT BK-V @ FREE DROP "
    'CR ." crc " U. CR ;',
    ': BK-I MOUNT CR ." card " BLOCKS . LOG-LO @ . LOG-N @ . LOG-SEQ @ . CR ;',
    # every row that has blocks, the pieces of files too
    ': BK-L FS-ROWS @ 1 ?DO I LIVE? IF I E DUP E-COUNT @ IF CR ." #" I . DUP E-UP @ . '
    'DUP E-KIND C@ . DUP E-KIND 1+ C@ . DUP E-FIRST @ . DUP E-COUNT @ . THEN DROP THEN '
    "LOOP CR ;",
))
PIECE_KIND, SOUND, MP3 = 255, 18, 3


def merge(ranges):
    out = []
    for lo, hi in sorted(r for r in ranges if r[1] > r[0]):
        if out and lo <= out[-1][1]:
            out[-1][1] = max(out[-1][1], hi)
        else:
            out.append([lo, hi])
    return [tuple(r) for r in out]


def without(r, taken):
    """What of the range r is in none of the (merged) ranges taken."""
    lo, hi = r
    out = []
    for a, b in taken:
        if b <= lo or a >= hi:
            continue
        if a > lo:
            out.append((lo, a))
        lo = max(lo, b)
    if lo < hi:
        out.append((lo, hi))
    return out


def unpack(data, lo, hi, have, bad):
    """The blocks of a piece into have; gives the next block."""
    after = struct.unpack_from("<I", data, 0)[0]
    at = 4
    while at < len(data):
        n, size = struct.unpack_from("<Ii", data, at)
        at += 8
        if not lo <= n < hi or not -1 <= size <= B or at + size > len(data):
            raise card.BoardError("a piece of the board makes no sense (block %d)" % n)
        if size < 0:
            bad.append(n)
        else:
            have[n] = data[at:at + size].ljust(B, b"\0")
            at += size
    return after


def read(port, n, seconds):
    """n bytes, or what came until so many seconds without one."""
    data, last = b"", time.time()
    while len(data) < n and time.time() - last < seconds:
        if new := port.read(n - len(data)):
            data, last = data + new, time.time()
    return data


def receive(board, lo, hi, have, bad, tell):
    port, slow, again = board.port, board.port.baudrate, 0
    board.mark()
    port.write(b"%d %d BK-R\r" % (lo, hi))
    board.wait_for(b" baud\r\n", 20, also=b"\n> ")
    m = re.search(rb"send fast (\d+) baud", board.text)
    if not m:
        raise card.BoardError(board.text.decode("latin-1").strip())
    usual = port.timeout
    try:
        time.sleep(0.03)
        port.baudrate = int(m.group(1))
        # set before anything comes: a new timeout sets up the port again, which loses bytes
        port.timeout = 0.1
        port.reset_input_buffer()
        port.write(b"G")
        at = lo
        while at < hi:
            for _ in range(5):
                # (30 s: it may have to look long for what is not 0)
                head = read(port, 8, 30)
                if len(head) < 8:
                    raise card.BoardError("the board sends nothing any more")
                crc, n = struct.unpack("<II", head)
                if n <= MOST:
                    data = read(port, n, 0.5)
                    if len(data) == n and zlib.crc32(head[4:] + data) == crc:
                        break
                again += 1
                get.quiet(port)
                port.timeout = 0.1
                port.write(b"N")
            else:
                raise card.BoardError("a piece arrived wrong five times")
            port.write(b"K")
            at = unpack(data, at, hi, have, bad)
            tell(at)
        port.flush()
        time.sleep(0.01)
    finally:
        port.timeout = usual
        port.baudrate = slow
    board.mark()
    board.check("BK-R", board.wait_prompt(20), None)
    return again


def crc_of(have, lo, hi):
    crc, zero = 0, bytes(B)
    for n in range(lo, hi):
        crc = zlib.crc32(have.get(n, zero), crc)
    return crc


def write_zip(path, have, lines):
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        for c in sorted({n // CHUNK for n in have}):
            z.writestr("blocks/%010d.bin" % (c * CHUNK), b"".join(
                have.get(n, bytes(B)) for n in range(c * CHUNK, (c + 1) * CHUNK)))
        z.writestr("card.txt", "\n".join(lines) + "\n")
    with zipfile.ZipFile(path) as z:
        if z.testzip():
            raise OSError("%s: does not read back" % path)


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--port", default="COM4")
    ap.add_argument("--music", action="store_true", help="the MP3 files too (hours)")
    ap.add_argument("--upto", type=int, default=32768,
                    help="look for programs up to this block (default 32768)")
    ap.add_argument("--force", action="store_true", help="replace a backup that is there")
    ap.add_argument("zip", metavar="FILE.zip")
    a = ap.parse_args()
    path = a.zip if a.zip.lower().endswith(".zip") else a.zip + ".zip"
    if os.path.exists(path) and not a.force:
        sys.exit("backup: %s is there already (--force replaces it)" % path)
    if not os.path.isdir(os.path.dirname(os.path.abspath(path))):
        sys.exit("backup: %s: no such directory" % os.path.dirname(path))
    t0 = time.time()
    with fetch.session(a.port, "backup", get.WORDS[:-1] + WORDS) as cards:
        board = cards.board
        m = re.search(r"card (\d+) (\d+) (\d+) (\d+)", board.type_line("BK-I", timeout=60))
        if not m:
            sys.exit("backup: the board shows no files")
        size, log, log_n, seq = (int(x) for x in m.groups())
        rows = [tuple(int(x) for x in r) for r in re.findall(
            r"^#(\d+) (\d+) (\d+) (\d+) (\d+) (\d+)", board.type_line("BK-L", timeout=60),
            re.M)]
        music = {r[0] for r in rows if r[2] == SOUND and r[3] == MP3}
        left = [(r[4], r[4] + r[5]) for r in rows if not a.music and
                (r[1] if r[2] == PIECE_KIND else r[0]) in music]
        want = [(0, min(a.upto, size)), (log - UNIT, log + min(seq + 1, log_n))]
        want += [(r[4], r[4] + r[5]) for r in rows if (r[4], r[4] + r[5]) not in left]
        want = merge(want)
        board.port.set_buffer_size(rx_size=4 * MOST)
        have, bad, again = {}, [], 0
        total, before = sum(h - l for l, h in want), 0
        shown = [0.0]

        def tell(at):
            if time.time() - shown[0] > 5:
                shown[0] = time.time()
                print("backup: %3d %%, %.1f MB" % (100 * (before + at - lo) / total,
                                                   len(have) * B / 1e6), flush=True)
        for lo, hi in want:
            again += receive(board, lo, hi, have, bad, tell)
            before += hi - lo
        print("backup: read, %d blocks not empty%s; comparing with the card" % (
            len(have), ", %d pieces sent again" % again if again else ""), flush=True)
        for lo, hi in want:
            for at in range(lo, hi, 8192):
                end = min(at + 8192, hi)
                said = board.type_line("%d %d BK-C" % (at, end), timeout=90)
                m = re.search(r"crc (\d+)", said)
                if not m or int(m.group(1)) != crc_of(have, at, end):
                    sys.exit("backup: the blocks %d .. %d are not the same when read "
                             "again; NO backup was made" % (at, end - 1))
    vol = have[0]
    ranges = []
    for i in range(64, B, 16):
        first, count = struct.unpack_from("<II", vol, i + 8)
        if not vol[i]:
            break
        ranges.append((first, first + count, vol[i:i + 8].decode("latin-1").strip()))
    missing = []
    for lo, hi, name in ranges:
        if name != "DIR":
            missing += without((lo, hi), want)
    lines = ["A backup of a flo32 SD card, made by forth/tools/backup.py over the serial port.",
             "Each file in blocks/ is 4 MB of the card, 1024 blocks of 4 KB, from the block in",
             "its name on; what is not there is 0, or was not read: the lines \"missing:\".",
             "name: " + vol[16:48].decode("latin-1").rstrip("\0 "),
             "blocks: %d" % size,
             "made: " + datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")]
    lines += ["saved: %d .. %d" % (l, h - 1) for l, h in want]
    lines += ["missing: %d .. %d" % (l, h - 1) for l, h in merge(missing)]
    lines += ["unreadable: %d" % n for n in bad]
    part = path + ".part"
    try:
        write_zip(part, have, lines)
        os.replace(part, path)
    finally:
        if os.path.exists(part):
            os.remove(part)
    print("backup: %s, %.1f MB, read twice and the same, %d s" % (
        path, os.path.getsize(path) / 1e6, time.time() - t0))
    if left:
        print("        without the contents of %d pieces of music, %d MB" % (
            len(music), sum(h - l for l, h in left) * B >> 20))
    if bad:
        print("        %d blocks could not be read, they are 0 in it (card.txt)" % len(bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
