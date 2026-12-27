#!/usr/bin/env python3
"""heads.py: check (or fix) the headers of the FORTH kernel's words in forth.s.

  python tools/heads.py forth.s           check: every HEAD (USERV, GLOBV) links to the
                                          word before it in its thread, and its length is
                                          the name's
  python tools/heads.py --fix forth.s     write them in (prev and len may be _ )

Each word's header is one macro line,

    HEAD   xt, prev, "NAME", len, flags, inl
    USERV  xt, prev, "NAME", len, offset
    GLOBV  xt, prev, "NAME", len, offset

A word list has 32 threads; a name's thread is (length + first + last character) mod 32,
as name_thread in forth.s works it out. prev is the xt of the word before it in the
same thread (0 for the first), len the number of bytes of NAME. The assembler cannot
work them out itself (a .res cannot depend on a label difference), so this script does.
It also checks the lines after the last word where the word lists start after COLD,

    ; @last FORTH
            .word   xt, xt, xt, xt, xt, xt, xt, xt
            ...

the newest word of each thread (0: none), 8 on a line.

The words go into more than one word list: a comment line

    ; @chain SYSTEM

makes the words after it a word list of their own (32 threads), until "; @chain FORTH"
goes back. Each has its own @last line.
"""
import re
import sys

MACROS = ("HEAD", "USERV", "GLOBV")
LINE = re.compile(r'^(\s*)(HEAD|USERV|GLOBV)(\s+)(.*)$')
LAST = re.compile(r'^\s*;\s*@last\s+(\S+)')
WORD = re.compile(r'^(\s*\.word\s+)(.*)$')
THREADS = 32                    # NTHREADS in memmap.inc
PER_LINE = 8                    # threads on a .word line of @last
CHAIN = re.compile(r'^\s*;\s*@chain\s+(\S+)')


def split_args(s):
    """The arguments of a macro line, and its comment (from the ; on, or "")."""
    args, cur, q, esc = [], "", False, False
    for k, c in enumerate(s):
        if q:
            cur += c
            if esc:
                esc = False
            elif c == "\\":
                esc = True
            elif c == '"':
                q = False
        elif c == '"':
            q = True
            cur += c
        elif c == ",":
            args.append(cur.strip())
            cur = ""
        elif c == ";":
            args.append(cur.strip())
            return args, s[k:]
        else:
            cur += c
    args.append(cur.strip())
    return args, ""


def name_bytes(lit):
    """The characters of a name as the assembler reads them (\\" \\\\ \\x..)."""
    body = lit[1:-1]
    out, i = [], 0
    while i < len(body):
        if body[i] == "\\":
            if body[i + 1] == "x":
                out.append(int(body[i + 2:i + 4], 16))
                i += 4
            else:
                out.append(ord(body[i + 1]))
                i += 2
        else:
            out.append(ord(body[i]))
            i += 1
    return out


def thread(name):
    return (len(name) + name[0] + name[-1]) % THREADS


def main():
    fix = "--fix" in sys.argv
    files = [a for a in sys.argv[1:] if not a.startswith("--")]
    if not files:
        sys.exit(__doc__)
    path = files[0]
    lines = open(path, encoding="utf-8").read().split("\n")
    prev = {"FORTH": ["0"] * THREADS}   # the newest word of each thread of each list
    chain, errors, words, last_lines = "FORTH", 0, 0, {}
    in_macro = False
    for i, line in enumerate(lines):
        first = line.split(";")[0].split()
        if first and first[0].lower() == ".macro":
            in_macro = True
            continue
        if first and first[0].lower() in (".endmacro", ".endm"):
            in_macro = False
            continue
        if in_macro:
            continue
        c = CHAIN.match(line)
        if c:
            chain = c.group(1).upper()
            prev.setdefault(chain, ["0"] * THREADS)
            continue
        m = LINE.match(line)
        if m:
            args, comment = split_args(m.group(4))
            xt, p, name, ln = args[0], args[1], args[2], args[3]
            chars = name_bytes(name)
            want, t = str(len(chars)), thread(chars)
            before = prev[chain][t]
            if p != before or ln != want:
                if fix:
                    args[1], args[3] = before, want
                    lines[i] = m.group(1) + m.group(2) + m.group(3) + ", ".join(args) + \
                        (("    " + comment) if comment else "")
                else:
                    errors += 1
                    print("%s(%d): %s: prev %s (should be %s), len %s (should be %s)"
                          % (path, i + 1, name, p, before, ln, want))
            prev[chain][t] = xt
            words += 1
            continue
        m = LAST.match(line)
        if m:
            last_lines[m.group(1).upper()] = i + 1
    fixes = []
    for ch in prev:
        k = last_lines.get(ch)
        m = WORD.match(lines[k]) if k is not None and k < len(lines) else None
        if not m:
            print("%s: no line \"; @last %s\" with .word lines after it" % (path, ch))
            errors += 1
            continue
        end = k                         # its .word lines: k .. end - 1
        while end < len(lines) and WORD.match(lines[end]):
            end += 1
        want = [m.group(1) + ", ".join(prev[ch][t:t + PER_LINE])
                for t in range(0, THREADS, PER_LINE)]
        if [x.rstrip() for x in lines[k:end]] != want:
            if fix:
                fixes.append((k, end, want))
            else:
                errors += 1
                print("%s(%d): the threads of %s should start with\n%s"
                      % (path, k + 1, ch, "\n".join(want)))
    for k, end, want in sorted(fixes, reverse=True):    # from the end: the lines before
        lines[k:end] = want                             # keep their numbers
    if fix:
        open(path, "w", encoding="utf-8", newline="\n").write("\n".join(lines))
        print("heads: %d words in %s" % (words, path))
        return 0
    if errors:
        print("heads: %d error(s); python tools/heads.py --fix %s" % (errors, path))
        return 1
    print("heads: %d words in %d word lists (%s) of %d threads, all linked"
          % (words, len(prev), " ".join(prev), THREADS))
    return 0


if __name__ == "__main__":
    sys.exit(main())
