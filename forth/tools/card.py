#!/usr/bin/env python3
"""card.py: a new board and a new SD card in one go (make card).

  python tools/card.py --port COM4 --bitstream ../computer/build/top.fs \\
         --kernel build/forth.img [--volume flo32] [--no-burn] ITEM ...

  ITEM is FILE:BLOCK, a file to go onto the card at that block: a .fb or .scm file
  is made into source blocks first (tools/blocks.py --first BLOCK), any other file
  (the fonts, a slideshow's font or pictures) goes as it is.

What it does, the PC typing the FORTH words over the serial port (nothing to type on
the board):

  1. the bitstream into the flash at $000000 (openFPGALoader -f), and a kernel in
     the flash at $400000 made void (its header 4 KB of $FF), so the card's kernel
     is the one booted (--no-burn: the flash left as it is)
  2. the bitstream into the FPGA (it starts at once); the boot loader finds no
     kernel in the flash nor on the card and asks for one over the serial port:
     the kernel goes, FORTH starts. A board whose card boots an older kernel: that
     one is used once, to INSTALL the new one, and the board is started again, so
     the rest is done by the new kernel (its NEW-VOLUME, its ranges)
  3. S" flo32" NEW-VOLUME     block 0: the volume and its ranges
  4. INSTALL                  the kernel into the range BOOT
  5. u RECEIVE                each ITEM, in the order given
  6. the bitstream into the FPGA again: the board boots FORTH from the card, which
     is checked (sd card: loading ..., the prompt)
  7. --dir NAME=BLOCK,BLOCK...   a directory of the card's file system, with an entry
     for the app of each of these blocks (an ITEM): MKDIR, ADD-FILE. The entry's name
     is the title of the app's first block (spaces and / as -), or what is given
     after the block: 1900:PWM. It counts all blocks of the ITEM

--dirs-only does step 7 alone, on a card that is in use (make dirs): nothing is
sent, nothing is overwritten; what is there already stays as it is.

The kernel goes onto the card only, never into the flash: a kernel at $400000 would
be booted before the card's (docs/boot-images.md).

A card with a startup block (an app or a GUI started at every reset, which takes
the keys): card.py sends ESC until the app ends and the prompt comes, then types
0 STARTUP: the startup block is removed for good (NEW-VOLUME leaves none either). An
app that ESC over the serial port does not end (Invaders, Barrel Climb: they look at
the keyboard's keys): press ESC on the board's keyboard, or run it again and hold S2
until the prompt "> " is there: the loader passes over the card and asks for the
kernel over the serial port, and COLD skips the startup block (it looks at S2 only
when FORTH starts, after the kernel has come).

Any error the board answers stops it, with what the board said. Needs pyserial and
openFPGALoader on the PATH (the OSS CAD Suite: source ~/oss-cad-suite/environment).
"""
import argparse
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "..", "computer"))
import boot_serial                      # noqa: E402  (as_image, port_name, show, serial)

serial = boot_serial.serial
ASK = boot_serial.ASK                   # "send the image"
BANNERS = (b"flo32 FORTH", b"mp32 FORTH")    # a kernel from before the rename too
STARTUP = b"startup block "            # COLD loads one: an app starts (not S2's message)
THERE = "that name is there already"     # the board's text for -268
PROMPT = re.compile(rb"(^|\n)> $")


class BoardError(Exception):
    pass


class Board:
    def __init__(self, port, loader, echo=True):
        self.port = port
        self.loader = loader
        self.echo = echo
        self.text = b""                 # what the board said since the last mark

    def read(self, n=4096):
        data = self.port.read(n)
        if data:
            self.text += data
            if self.echo:
                boot_serial.show(data)
        return data

    def mark(self):
        self.text = b""

    def wait_for(self, what, timeout, also=None):
        """Read until the board has said one of `what` (bytes, or a tuple of them) or
        `also`: gives the one seen. A timeout raises BoardError."""
        whats = (what if isinstance(what, tuple) else (what,)) + \
            ((also if isinstance(also, tuple) else (also,)) if also else ())
        end = time.time() + timeout
        while True:
            for w in whats:
                if w in self.text:
                    return w
            if time.time() > end:
                raise BoardError("no %s from the board within %g s"
                                 % (" or ".join(repr(w.decode()) for w in whats), timeout))
            self.read()

    def wait_prompt(self, timeout):
        """Read until the board shows the prompt "> " at the start of a line and then
        says nothing for a moment: gives what it said (CR LF as LF)."""
        end = time.time() + timeout
        quiet = None
        while True:
            if self.read():
                quiet = None
            text = self.text.replace(b"\r\n", b"\n").replace(b"\r", b"\n")
            if PROMPT.search(text):
                quiet = quiet or time.time()
                if time.time() - quiet > 0.3:
                    return text.decode("latin-1")
            if time.time() > end:
                raise BoardError("no prompt from the board within %g s" % timeout)

    def type_line(self, line, timeout=20, need=None):
        """A line typed on the board, as if on its keyboard; its answer must end with
        " ok" (and hold `need`), else BoardError."""
        self.mark()
        self.port.write(line.encode("latin-1") + b"\r")
        self.port.flush()
        return self.check(line, self.wait_prompt(timeout), need)

    def send_image(self, line, image, need):
        """A line whose word asks for an image (INSTALL, u RECEIVE): the image goes
        when the board says "send the image"; then the answer, as type_line."""
        self.mark()
        self.port.write(line.encode("latin-1") + b"\r")
        self.port.flush()
        try:
            self.wait_for(ASK, 20, also=b"\n> ")
        except BoardError:
            raise BoardError("%s: the board did not ask for the image" % line)
        if ASK not in self.text:
            self.wait_prompt(2)
            self.check(line, self.text.decode("latin-1"), ASK.decode())
        time.sleep(0.05)
        self.read()
        self.port.write(image)
        self.port.flush()
        # 115200 baud: about 11.5 KB a second, then the card's writes
        return self.check(line, self.wait_prompt(30 + len(image) / 4000), need)

    @staticmethod
    def check(line, answer, need):
        lines = [l for l in answer.split("\n")[:-1] if l.strip()]
        ok = bool(lines) and lines[-1].rstrip().endswith(" ok")
        if not ok or (need and need not in answer):
            said = "\n".join(lines[-4:]) or "(nothing)"
            raise BoardError("%s: the board answered\n%s" % (line, said))
        return answer

    def start_prompt(self):
        """The prompt after FORTH's banner. When the card starts an app (a startup
        block), ESC ends it, and the startup block is removed (0 STARTUP)."""
        end = time.time() + 120
        said = False
        while True:
            try:
                self.wait_prompt(3)
                if STARTUP not in self.text:
                    return
            except BoardError:
                pass
            # an app that ended leaves the prompt behind its last words, not at the
            # start of a line: "... ENTRIS shows it again> "
            if STARTUP in self.text and self.text.endswith(b"> ") and self.answers():
                break
            if time.time() > end:
                raise BoardError(
                    "FORTH started but shows no prompt. Does the card start an app (a "
                    "startup block) that ESC does not end? Press ESC on the board's "
                    "keyboard, or run it again and hold S2 until the prompt \"> \" "
                    "is there")
            if STARTUP in self.text:
                if not said:
                    print("\ncard: the card starts an app: ESC to end it")
                    said = True
                self.port.write(b"\x1b")
                self.port.flush()
        self.type_line("0 STARTUP")
        print("\ncard: the startup block is removed")

    def answers(self):
        """An empty line typed gives a prompt at the start of a line: FORTH listens. An
        ESC still waiting there may swallow the first one, so it is tried 3 times."""
        before = self.text
        for _ in range(3):
            time.sleep(1)
            self.read()
            self.mark()
            self.port.write(b"\r")
            self.port.flush()
            try:
                self.wait_prompt(3)
                return True
            except BoardError:
                pass
        self.text = before + self.text          # still the app: STARTUP stays known
        return False

    def void_flash_kernel(self, erase_bin):
        """A kernel image in the flash at $400000 made void: its first 4 KB $FF."""
        self.hush()
        open(erase_bin, "wb").write(b"\xff" * 4096)
        cmd = [self.loader, "-b", "tangnano20k", "--external-flash", "-o", "0x400000",
               "--file-type", "bin", erase_bin]
        print("card: %s" % " ".join(cmd))
        r = subprocess.run(cmd)
        if r.returncode != 0:
            raise BoardError("openFPGALoader failed (%d) on the flash at $400000"
                             % r.returncode)

    def hush(self):
        if not boot_serial.hush(self.port):
            raise BoardError(boot_serial.HUSH_FAILED)

    def fpga(self, bitstream, burn=False):
        self.hush()
        cmd = [self.loader, "-b", "tangnano20k"] + (["-f"] if burn else []) + [bitstream]
        print("card: %s" % " ".join(cmd))
        r = subprocess.run(cmd)
        if r.returncode != 0:
            raise BoardError("openFPGALoader failed (%d): is the board plugged in, "
                             "and only this one?" % r.returncode)


def make_dirs(specs, items):
    """--dir NAME=BLOCK[:ENTRY],... as (NAME, [(entry's path, ADD-FILE's line)])."""
    images = {block: (name, blk) for name, block, _, blk in items if blk}
    out = []
    for spec in specs:
        d, _, blocks = spec.partition("=")
        entries = []
        for one in filter(None, blocks.split(",")):
            block, _, entry = one.partition(":")
            if not block.isdigit() or int(block) not in images:
                sys.exit("card: --dir %s: no .fb or .scm ITEM at block %s" % (d, block))
            name, blk = images[int(block)]
            title = blk[4:36].decode("latin-1").rstrip(" \0")
            entry = entry or re.sub("[ /]", "-", title)
            path = "%s/%s" % (d, entry)
            entries.append((path, "%s %d %d 2 %d ADD-FILE %s" % (
                block, len(blk) // 4096, len(blk), name.endswith(".scm"), path)))
        out.append((d, entries))
    return out


def add_dirs(b, dirs):
    """The directories and their entries on the card; those there already stay."""
    for d, entries in dirs:
        for path, line in [(d, "MKDIR " + d)] + entries:
            try:
                b.type_line(line)
            except BoardError as e:
                if THERE not in str(e):
                    raise
                print("\ncard: %s is there already" % path)


def make_items(items, build, python):
    """ITEMs as (name, block, image bytes, blocks or None): .fb / .scm made into
    blocks first."""
    out = []
    for item in items:
        path, sep, block = item.rpartition(":")
        if not sep or not block.isdigit() or not path:
            sys.exit("card: %s: an ITEM is FILE:BLOCK" % item)
        block = int(block)
        if path.endswith((".fb", ".scm")):
            blk = os.path.join(build, os.path.splitext(os.path.basename(path))[0]
                               + ".blk")
            r = subprocess.run([python, os.path.join(HERE, "blocks.py"),
                                "--first", str(block), "-o", blk, path],
                               stdout=subprocess.DEVNULL)
            if r.returncode != 0:
                sys.exit("card: blocks.py failed on %s" % path)
            data = open(blk, "rb").read()
        else:
            data = open(path, "rb").read()
        out.append((os.path.basename(path), block, boot_serial.as_image(data),
                    data if path.endswith((".fb", ".scm")) else None))
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("items", nargs="*", metavar="FILE:BLOCK")
    ap.add_argument("--port", default="COM4")
    ap.add_argument("--baud", type=int, default=115200)
    ap.add_argument("--bitstream", default="../computer/build/top.fs")
    ap.add_argument("--kernel", default="build/forth.img")
    ap.add_argument("--volume", default="flo32", help="the card's name (8 letters)")
    ap.add_argument("--no-burn", action="store_true",
                    help="leave the flash as it is (the bitstream only into the FPGA)")
    ap.add_argument("--dir", action="append", default=[], metavar="NAME=BLOCK,...",
                    help="a directory with these apps (step 7)")
    ap.add_argument("--dirs-only", action="store_true",
                    help="only the directories, on a card in use")
    ap.add_argument("--build", default="build/card", help="where the .blk files go")
    ap.add_argument("--loader", default="openFPGALoader")
    ap.add_argument("--wait", type=float, default=60.0,
                    help="seconds for the board to start (default 60)")
    a = ap.parse_args()

    if not re.fullmatch(r"[A-Za-z0-9_.-]{1,8}", a.volume):
        sys.exit("card: --volume: 1 to 8 letters, digits, _ . -")
    if a.dirs_only:
        os.makedirs(a.build, exist_ok=True)
        dirs = make_dirs(a.dir, make_items(
            [i for i in a.items if i.rpartition(":")[0].endswith((".fb", ".scm"))],
            a.build, sys.executable))
        port = serial.Serial(boot_serial.port_name(a.port), a.baud, timeout=0.05)
        b = Board(port, a.loader)
        try:
            b.type_line("CD /")
            add_dirs(b, dirs)
        except BoardError as e:
            print("\ncard: stopped: %s" % e)
            return 1
        finally:
            port.close()
        print("\ncard: done")
        return 0
    kernel = open(a.kernel, "rb").read()
    if kernel[:4] != b"mp32":
        sys.exit("card: %s is not an flo32 image" % a.kernel)
    os.makedirs(a.build, exist_ok=True)
    items = make_items(a.items, a.build, sys.executable)
    dirs = make_dirs(a.dir, items)
    total = len(kernel) * 2 + sum(len(i[2]) for i in items)
    print("card: %d files, %d KB over the serial port (about %d minutes)"
          % (len(items) + 1, total // 1024, total // 11500 // 60 + 1))

    port = serial.Serial(boot_serial.port_name(a.port), a.baud, timeout=0.05)
    b = Board(port, a.loader)
    step = "start"
    try:
        if not a.no_burn:
            step = "burn"
            b.fpga(a.bitstream, burn=True)
            b.void_flash_kernel(os.path.join(a.build, "erase.bin"))
            time.sleep(0.5)
        step = "boot"
        port.reset_input_buffer()
        b.mark()
        b.fpga(a.bitstream)
        seen = b.wait_for(ASK, a.wait, also=BANNERS)
        if seen == ASK:
            time.sleep(0.05)
            b.read()
            print("\ncard: sending the kernel %s (%d bytes)" % (a.kernel, len(kernel)))
            port.write(kernel)
            port.flush()
            b.wait_for(BANNERS, 30 + len(kernel) / 4000)
            b.start_prompt()
        else:
            if b"flash: loading" in b.text:
                raise BoardError("the board booted a kernel from the flash at $400000 "
                                 "(--no-burn leaves it there): without --no-burn it "
                                 "is made void")
            print("\ncard: the board booted an older kernel from the card: it "
                  "installs the new one, then the board starts again")
            b.start_prompt()
            step = "install the new kernel"
            b.send_image("INSTALL", kernel, need=None)
            port.reset_input_buffer()
            b.mark()
            b.fpga(a.bitstream)
            b.wait_for(BANNERS, a.wait)
            b.start_prompt()

        step = "volume"
        b.type_line('S" %s" NEW-VOLUME' % a.volume)
        b.type_line("VOLUME", need="startup 0")
        step = "install"
        b.send_image("INSTALL", kernel, need="installed from block")
        for name, block, image, _ in items:
            step = name
            b.send_image("%d RECEIVE" % block, image, need="received")
            print("\ncard: %s at block %d" % (name, block))

        step = "check"
        port.reset_input_buffer()
        b.mark()
        b.fpga(a.bitstream)
        b.wait_for(BANNERS, a.wait)
        b.wait_prompt(30)
        if b"sd card: loading" not in b.text:
            raise BoardError("the board did not boot from the card:\n"
                             + b.text.decode("latin-1"))
        step = "directories"
        add_dirs(b, dirs)
    except BoardError as e:
        print("\ncard: stopped at %s: %s" % (step, e))
        return 1
    except KeyboardInterrupt:
        print("\ncard: stopped")
        return 1
    finally:
        port.close()
    print("\ncard: done. The board boots FORTH from the card; the apps are on it "
          "(1024 LOAD, 5000 LOAD, ...).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
