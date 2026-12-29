# The tasks of the flo32 FORTH machine

Several FORTH tasks, as polyFORTH has them: **cooperative** and **round robin**. A
task runs until it calls `PAUSE` (by itself, or inside `KEY`, `EMIT`, `MS`, `GET`,
...); then the next task that is awake runs. No timer takes the processor away from
a task (only Ctrl-C ends one that never does: `README.md`, The break key), so the tasks need no locks for the dictionary, the heap (CONS) or a
variable: between two `PAUSE`s a task is alone. Only the interrupt handlers come in
between, and they touch only their queues, the globals and, to wake a task, its
`STATUS` (timer 0 also its count for `MS`).

The layout of a task (its user area, its buffers, its stacks) is in `memory.md`, the
offsets in `memmap.inc`.

## The ring

The tasks are a ring through their user areas: `LINK` holds the next task's UP. COLD
makes OPERATOR, linked to itself. `TASK` / `TERMINAL` put a new task into the ring
right after OPERATOR. `STATUS` says whether a task is awake (1) or asleep (0).

    OPERATOR --LINK--> TIMER --LINK--> LOGGER --LINK--> OPERATOR ...

r31 (UP) is the running task. `PAUSE` goes round the ring from it to the next one
that is awake. If it gets round to where it started and no task is awake, it waits
for an interrupt (`WAIT`): an interrupt is the only thing that can wake a task then.
So an idle machine does not spin.

If the task that calls `PAUSE` is awake itself and no other is, `PAUSE` comes straight
back to it: it does not wait.

## MS: asleep until the timer

`n MS` puts the running task to sleep for n milliseconds. It writes n into the task's
`U_MS` (UP + 44), sets `STATUS` to 0 and calls `PAUSE`. Timer 0's handler (vector 19,
every millisecond) goes round the ring, counts every `U_MS` that is not 0 down by one,
and sets `STATUS` to 1 when it reaches 0. With no other task awake `PAUSE` gets to its
`WAIT`, so the processor stands still between the interrupts.

- `MS` sets `STATUS` to 0 first and looks at `U_MS` after that: a wake-up between the
  two is not lost. Woken too early (`WAKE`, a key's interrupt) it goes back to sleep.
- `task SLEEP` ends a wait in `MS` (`U_MS` 0), so the timer does not wake the task;
  after `WAKE` it goes on behind the `MS`. `ACTIVATE`, `HALT` and `BUILD` clear it too.
- n <= 0 is only a `PAUSE`. The first millisecond is a part of one (the timer runs on
  by itself), as before.
- `.TASKS` shows a task in `MS` as asleep.

## What PAUSE saves

The processor keeps more of a task in registers than most do: T, S, R, and the
stack registers. A task between two words (at a call to `PAUSE`) owns:

| what | where it goes |
|---|---|
| T, S | pushed onto its parameter stack (two `DUP`s) |
| R (PAUSE's return address) | pushed onto its return stack (`PUSH`) |
| PSP, RSP, FP | `U_SPSAVE`, `U_RPSAVE`, `U_FPSAVE` |
| PSPL .. RSPH | already in its user area: only loaded, never saved |
| LSP, LSPL, LSPH (the Lisp stack) | `U_LSP`, `U_LSPL`, `U_LSPH`: saved and loaded, because a program sets the registers itself (Scheme's `L-STACK`); a task without a Lisp stack has 0s there (no checks) |
| r0 .. r29 | nothing: they are scratch across a call, by convention |
| ST (the flags) | nothing: no flags live across a call |
| L, HLIM | nothing: the same for all tasks |

In short (`forth.s` has the real thing, with `CLRE` / `SETE`; LSP, LSPL and LSPH go
as FP does):

    PAUSE:  DUP                     ; S into memory, T into S
            DUP                     ; T into memory: T and S are saved
            PUSH                    ; R, where the task goes on, onto the return stack
            MOVR    T, PSP
            STR3    T, r31, U_SPSAVE
            MOVR    T, RSP
            STR3    T, r31, U_RPSAVE
            MOVR    T, FP
            STR3    T, r31, U_FPSAVE
            ; the next task that is awake:
            ;   r31 = LINK; while STATUS = 0: r31 = LINK
            ;   (round once with none awake: WAIT, then on)
            CLRE                    ; no interrupt while the stacks change hands
            LDR3    T, r31, U_PSPL
            MOVR    PSPL, T         ; ... the same for PSPH, RSPL, RSPH
            LDR3    T, r31, U_FPSAVE
            MOVR    FP, T
            LDR3    T, r31, U_RPSAVE
            MOVR    RSP, T
            LDR3    T, r31, U_SPSAVE
            MOVR    PSP, T
            SEI
            POP                     ; R = where this task goes on (T: nothing)
            DROP
            DROP                    ; T, S back
                                    ; a break (Ctrl-C) waits for this task: THROW -28
            RET                     ; into the task

The `CLI` .. `SEI` keeps an interrupt out while the limits already belong to the new
task and a pointer still to the old one: a push of the handler there would trap.

The scan of the ring runs with interrupts off too (`forth.s`): a handler that wakes a
task between the scan and the `WAIT` would not end the `WAIT`, so the wake-up would
wait for the next interrupt. With I = 0 the `WAIT` ends as soon as a device asks, and
nothing is taken; then

            WAIT
            SEI
            B       A, @again       ; @again: CLI, the scan

lets the interrupt in: `SEI` takes effect in execute, when the instructions after it
are already fetched, so `SEI NOP CLI` would close the door before fetch could inject
the `INTR`. A taken branch makes fetch start again at its target, and there it
injects the interrupt before the `CLI` (as in `../cpu/isa.md`, WAIT). The handler
runs on the old task's return stack, which is still whole.

About 35 instructions from one task to the next. At 42 MHz, with the cache, that is
on the order of a microsecond: a task that calls `PAUSE` in every loop costs little.

## A new task

`TASK name` (or `TERMINAL name`) takes a task area from the FORTH heap (`ALLOCATE`,
`memory.md`): the user area, the buffers, a return stack and a parameter stack of 1 KB
each, cleared. `CREATE name` keeps its UP in the dictionary (`name` gives it). It sets
`S0`, `R0` and the task's name (`U_NAME`: the xt of `name`, for `.TASKS`), puts the
task into the ring right after OPERATOR and `BUILD`s it: asleep. With no room in the
heap: `TASK: no room in the FORTH heap`.

| part | `TASK` | `TERMINAL` |
|---|---|---|
| user area | 512 B | 512 B |
| TIB, WORD's buffer | - | 256 B each |
| HOLD (`HLD` grows down), PAD | 128 B each (so `.` works) | 256 B each |
| return stack, parameter stack | 1 KB each | 1 KB each |

`ACTIVATE` makes a task's stacks look as if it had called `PAUSE` itself:

    return stack:      R0      0           (nothing: the empty stack)
                       R0 - 4  (HALTED)    where the code's RET goes: asleep for good
                       R0 - 8  the code    PAUSE's RET goes there
    U_RPSAVE = R0 - 12
    parameter stack:   S0, S0 - 4: 0, 0    PAUSE's two DROPs: T, S
    U_SPSAVE = S0 - 8

The code is what follows `ACTIVATE` in the definition (`R>`), so `ACTIVATE` returns
to the caller of that definition: the rest runs in the task. `ACTIVATE` also clears
the task's `HANDLER` and wakes it; the next round of `PAUSE` starts it. A task whose
code ends sleeps for good in `(HALTED)` (`BEGIN STOP AGAIN`); `HALT` gives a task
that code at once. `ACTIVATE` must not be the last word of its definition: `;` would
make the call to it a jump (a tail call), and the code would be the caller's.

## Errors in a task

A `THROW` that no `CATCH` catches: in OPERATOR the message and `QUIT`, as always; in
any other task its stacks are emptied and it `STOP`s, for good (`forth.s`,
`throw_prog`). `ACTIVATE` starts it again. So does a stack overflow or underflow
(the exceptions 8 .. 11, `THROW` -3 .. -6) and the Lisp stack's (12, 13), and Ctrl-C
(-28) when the task has not come to `PAUSE` for `BREAK-MS`.

## Waking tasks from interrupts

A task waiting for input does not poll. `KEY` with the input queue empty puts its UP
into `IN-WAIT`, sets its `STATUS` to 0 and calls `PAUSE`. The serial port's handler
and the keyboard's handler put the character into the queue and, if `IN-WAIT` is not
0, set that task's `STATUS` to 1. `EMIT` with the output queue full does the same with
`OUT-WAIT` and the TX handler. A handler writes nothing but a `STATUS` (and its
queue): it never switches tasks itself.

## The words (polyFORTH style)

| word | stack | what |
|---|---|---|
| `TASK` | ( "name" -- ) | a background task: user area and stacks in the dictionary, put into the ring, asleep. `name` gives its UP |
| `TERMINAL` | ( "name" -- ) | the same, with TIB, WORD, HOLD and PAD: a task that can run the interpreter |
| `BUILD` | ( task -- ) | (again) its user area: stacks empty, limits, `BASE` 10, the buffers |
| `ACTIVATE` | ( task -- ) | the rest of the definition becomes the task's code; it starts at its next turn |
| `PAUSE` | ( -- ) | the next task that is awake runs |
| `STOP` | ( -- ) | the running task goes to sleep, then `PAUSE` |
| `WAKE` | ( task -- ) | `STATUS` 1 |
| `SLEEP` | ( task -- ) | `STATUS` 0, until `WAKE` (a wait in `MS` is over then) |
| `MS` | ( n -- ) | the running task sleeps n milliseconds (COMPUTER) |
| `HALT` | ( task -- ) | it stops for good: `ACTIVATE` with `STOP` as its code |
| `WARM` | ( -- ) | every task but OPERATOR `HALT`ed, the facilities free, the devices in order (`README.md`, The break key) |
| `KILL` | ( task -- ) | out of the ring, its area and its Lisp stack (`'LSTACK`) `FREE`d: gone (not OPERATOR, not the running task); its waits in `KEY` / `EMIT` and its facilities are let go |
| `GET` | ( facility -- ) | owns the facility: at once when it is free (or its own), else it waits with `PAUSE` |
| `RELEASE` | ( facility -- ) | frees it, if this task owns it |
| `HIS` | ( task user -- addr ) | that task's copy of a user variable: `TIMER BASE HIS @` |
| `.TASKS` | ( -- ) | the ring: each task's name and whether it is awake |
| `USER` | ( "name" -- ) | a new user variable: the next free cell of every user area (from `U_FREE`, up to 83) |

The facilities are `SCREEN`, `SERIAL` and `KEYS` (globals at SYSTEM + `3C`, `40`,
`44`): a background task that prints does `SCREEN GET ... SCREEN RELEASE`, so its
lines do not run into OPERATOR's. `GET` takes the facility at once when it is free
(or the task's already), so there is no `GRAB` (the name is the sprites' word in
COMPUTER). Nothing forces a task to `GET`: OPERATOR, for one, prints without it.

More words for the tasks (editor.fs):

| word | stack | what |
|---|---|---|
| `OPERATOR` | ( -- task ) | the task COLD makes (UP `$0077_1A80`) |
| `UP@` | ( -- task ) | the running task (kernel) |
| `STATUS`, `LINK`, `S0`, `R0` | ( -- a ) | user variables: awake, the next task, the empty stacks |
| `'LSP`, `L0`, `'LSTACK` | ( -- a ) | user variables: the Lisp stack's pointer while the task does not run, its empty end (0: none), its memory from the FORTH heap (Scheme's `LISP-STACK`; 0: none) |
| `.NAME` | ( xt -- ) | a word's name |

An example:

    TASK TIMER
    VARIABLE TICKS
    : TICKER  TIMER ACTIVATE  BEGIN  1000 MS  1 TICKS +!  AGAIN ;
    TICKER                      // a tick every second, while OPERATOR goes on
    TICKS ?                     // 3 (a few seconds later)
    .TASKS                      //   TIMER           asleep
                                // * OPERATOR        awake
    TIMER BASE HIS @ .          // 10: TIMER's BASE
    TIMER HALT

`MS` lets TIMER sleep, so OPERATOR goes on typing meanwhile. A task that prints:

    : DOTS  TIMER ACTIVATE  BEGIN  1000 MS  SCREEN GET  [CHAR] . EMIT
            SCREEN RELEASE  AGAIN ;

A task that is not needed any more:

    TIMER KILL                  // gone: its 2.5 KB back to the FORTH heap
    TASK TIMER                  // a new one (the old name is hidden by the new)

A task's area is in the FORTH heap, but its code and its name are in the dictionary:
`FORGET` or a `MARKER` before them, while the task is in the ring, leaves it running
forgotten code. `KILL` the task first (or `HALT` it, if it should stay). `COLD` starts
with OPERATOR alone again, and an empty heap.

From Scheme, `(spawn thunk)` makes such a task without a name in the dictionary, `(join
t)` waits for its value: `lisp.md`, Tasks from Scheme.

## What is there now

`forth.s` has the ring, `PAUSE` (with the Lisp stack's registers), `STOP`, `WAKE`,
`SLEEP`, `UP@`, and `KEY` / `EMIT` that sleep on the queues as above; an uncaught
error stops a task but OPERATOR. `editor.fs` has `TASK`, `TERMINAL`, `BUILD`,
`ACTIVATE`, `HALT`, `KILL`, `GET`, `RELEASE`, `HIS`, `.TASKS`, `USER` and the user
variables above; the task areas come from the FORTH heap (`ALLOCATE`). A `TERMINAL` has its buffers, but no terminal of its own yet (below), and its
`H` is 0: it does not compile.

## Later

- a second terminal: the serial port and the keyboard as two terminal tasks, each
  with its own `'KEY` and `'EMIT` (the user area has them already). Today both go
  through the one input queue, to whichever task waits in `KEY`.
- Timer 1 (vector 28) is polled by `T1?` today; later the slow things (the cursor's blink, time-outs).
