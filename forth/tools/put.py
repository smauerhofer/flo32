#!/usr/bin/env python3
"""put.py: files from the PC onto the board's card, fast (make put).

  python tools/put.py --port COM4 [--to music] [--no-check] FILE|DIRECTORY ...

FORTH runs on the board and shows its prompt, with nothing else on the port (no
terminal open). A FILE goes into the directory --to (/ when not given; it is made when it
is not there), a DIRECTORY as a directory of its name in it, with all below it. Write
--to without a / in front: MINGW64 makes /music a path of Windows (C:/msys64/music).

Each file goes with `size GET-FILE path` (source/file.fb; the kernel's SERIAL-GET,
editor.fs, has the protocol) at 2,625,000 baud, some 210 KB a second: pieces of 128 KB,
each with its CRC-32, sent again when one arrives wrong. Then the board reads the file
back from the card (FILE-CRC) and its CRC-32 is compared with the PC's (--no-check: not).
A file that is there already with the same contents is left out, so a transfer that was
stopped goes on when it is started again; one with other contents is replaced.

Names on the card: up to 63 characters. FORTH's words end at a space, so spaces become
_, letters with accents lose them, other characters outside ASCII become _, and a
longer name is cut (its extension stays).

Ctrl-C stops it: the board notices after some seconds, and the file it was at is not
in the directory.
"""
import argparse
import os
import re
import struct
import sys
import time
import unicodedata
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import card                             # noqa: E402  (Board, BoardError, serial)

PIECE = 131072                          # editor.fs: /PIECE


def card_name(name, longest=63):
    name = unicodedata.normalize("NFKD", name)
    name = "".join(c for c in name if not unicodedata.combining(c))
    name = re.sub(r"[^!-.0-~]", "_", name)      # printable ASCII but space and /
    stem, ext = os.path.splitext(name)
    return stem[:longest - len(ext)] + ext


def collect(paths, to):
    """[(file on the PC, directory on the card, name)], [directories, outer first]"""
    files, dirs = [], []

    def add_dir(d):
        if d and d not in dirs:
            add_dir(d.rpartition("/")[0])
            dirs.append(d)

    def walk(path, d):
        if os.path.isdir(path):
            d = d + "/" + card_name(os.path.basename(os.path.abspath(path)))
            for n in sorted(os.listdir(path)):
                walk(os.path.join(path, n), d)
        else:
            add_dir(d)
            files.append((path, d, card_name(os.path.basename(path))))

    top = "".join("/" + card_name(p) for p in to.split("/") if p)
    for p in paths:
        if not os.path.exists(p):
            sys.exit("put: no such file: %s" % p)
        walk(p, top)
    seen = {}
    for path, d, n in files:
        key = (d + "/" + n).lower()
        if key in seen:
            sys.exit("put: %s and %s would have the same name on the card: %s/%s"
                     % (seen[key], path, d, n))
        seen[key] = path
    return files, dirs


def file_crc(board, path, size):
    """The CRC-32 of a file on the card; None: it is not there."""
    try:
        said = board.type_line("FILE-CRC %s U." % path, timeout=20 + size / 300000)
    except card.BoardError:
        return None
    m = re.search(r"\n(\d+) ", said.replace("\r", ""))
    return int(m.group(1)) if m else None


def reply(port):
    """K, N or E; an R more is one the board said before the first byte came."""
    while True:
        c = port.read(1)
        if c in (b"K", b"N", b"E"):
            return c
        if c != b"R":
            raise card.BoardError("the board stopped answering (%r)" % c)


def send(board, path, data, line=None):
    """data as the file path, or to a line that calls SERIAL-GET for it (tools/update.py);
    gives how many pieces had to go again."""
    port, slow, again = board.port, board.port.baudrate, 0
    board.mark()
    port.write(((line or "%d GET-FILE %s" % (len(data), path)) + "\r").encode("latin-1"))
    if data:
        board.wait_for(b" baud\r\n", 20, also=b"\n> ")
        m = re.search(rb"send fast (\d+) baud", board.text)
        if not m:
            raise card.BoardError(board.text.decode("latin-1").strip())
        quiet = port.timeout
        try:
            port.baudrate = int(m.group(1))
            port.timeout = 5
            for _ in range(200):                # what came while the speeds differed
                c = port.read(1)
                if c in (b"R", b""):
                    break
            if c != b"R":
                raise card.BoardError("the board does not answer at %s baud"
                                      % m.group(1).decode())
            port.timeout = 20
            for i in range(0, len(data), PIECE):
                piece = data[i:i + PIECE]
                piece = struct.pack("<I", zlib.crc32(piece)) + piece
                while True:
                    port.write(piece)
                    c = reply(port)
                    if c != b"N":
                        break
                    again += 1
                if c == b"E":
                    break
        finally:
            port.timeout = quiet
            port.baudrate = slow
    board.mark()
    board.check(path, board.wait_prompt(20), None)
    return again


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--port", default="COM4")
    ap.add_argument("--to", default="/", help="the directory on the card")
    ap.add_argument("--no-check", action="store_true", help="do not read the files back")
    ap.add_argument("paths", nargs="+", metavar="FILE|DIRECTORY")
    a = ap.parse_args()
    if ":" in a.to:
        sys.exit("put: --to %s is a path of Windows (MINGW64 makes one of /music): "
                 "write it without the / in front, --to music" % a.to)
    files, dirs = collect(a.paths, a.to)
    total = sum(os.path.getsize(f) for f, _, _ in files)
    print("put: %d files, %.1f MB" % (len(files), total / 1e6), flush=True)
    port = card.serial.Serial(card.boot_serial.port_name(a.port), 115200, timeout=0.05)
    board = card.Board(port, None, echo=False)
    try:
        port.write(b"\r")
        try:
            board.wait_prompt(5)
        except card.BoardError:
            sys.exit("put: no FORTH prompt on %s" % a.port)
        board.type_line("DECIMAL")
        for d in dirs:
            try:
                board.type_line("MKDIR %s" % d)
            except card.BoardError as e:
                if card.THERE not in str(e):
                    raise
        for i, (f, d, n) in enumerate(files):
            data = open(f, "rb").read()
            path = d + "/" + n
            crc = zlib.crc32(data)
            head = "put: %d/%d %s" % (i + 1, len(files), path)
            if file_crc(board, path, len(data)) == crc:
                print("%s is there already" % head, flush=True)
                continue
            t = time.time()
            again = send(board, path, data)
            t = time.time() - t
            if not a.no_check and file_crc(board, path, len(data)) != crc:
                raise card.BoardError("%s: read back from the card it is not the same"
                                      % path)
            print("%s, %d bytes, %.1f s%s%s" % (
                head, len(data), t, ", %d pieces sent again" % again if again else "",
                "" if a.no_check else ", right"), flush=True)
    except card.BoardError as e:
        sys.exit("put: %s" % e)
    except KeyboardInterrupt:
        sys.exit("put: stopped")
    finally:
        port.close()


if __name__ == "__main__":
    main()
