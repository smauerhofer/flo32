# flo32

The project was renamed from mp32 to flo32. Use the name flo32.

## Where things are

- The project is on the local machine, in `C:\Users\stef\source\flo32`
  (`/c/Users/stef/source/flo32` in MINGW64). Write files there.
- Use `C:\Users\stef\source\6502-gate-by-gate` as the example of how to build files.
- The board is a Tang Nano 20K.
- The FORTH kernel is on the SD card.

## How to work

- After each change, keep the corresponding `.md` files updated.
- Skip simulation unless it is explicitly demanded. In particular, don't run
  `vvp forth_tb.vvp` every time.
- Edit a `Makefile` directly, in place. No `Makefile.txt` with an `mv` command.
- Guard app blocks from loading more than once: see "The first line guards the
  app" in the `forth/source/*.fb` files, and `[DEFINED]` in `forth/README.md`.

## Answers

- At the end of an answer, always add the MINGW64 commands, if applicable.
