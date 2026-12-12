; minmax.s: a test of ABS, MIN2 .. MAXU2 and MIN3 .. MAXU3 (two sequencer steps since
; 2026-12-12: a compare, then a select) through the whole pipeline: signed and unsigned,
; a tie, negative and positive edges, and a chain in which a result goes straight into
; the next one. minmax_tb.v checks the registers. (minmax.hex was assembled by hand from
; this; the toolchain gives the same bytes.)

start:
        MOVI2   r1, 5          ; 8C 81 05
        MOVI2   r2, -3         ; 8C 82 FD
        MOVI2   r3, -128       ; 8C 83 80
        MOVI2   r4, 127        ; 8C 84 7F
        MOVI2   r5, 0          ; 8C 85 00
        MOVI2   r6, -1         ; 8C 86 FF
        MIN3    r7, r1, r2     ; E0 07 01 02
        MAX3    r8, r1, r2     ; E1 08 01 02
        MINU3   r9, r1, r2     ; E2 09 01 02
        MAXU3   r10, r1, r2    ; E3 0A 01 02
        MIN3    r11, r3, r4    ; E0 0B 03 04
        MAX3    r12, r3, r4    ; E1 0C 03 04
        MINU3   r13, r3, r4    ; E2 0D 03 04
        MAXU3   r14, r3, r4    ; E3 0E 03 04
        MIN3    r15, r5, r6    ; E0 0F 05 06
        MAX3    r16, r5, r6    ; E1 10 05 06
        MINU3   r17, r5, r6    ; E2 11 05 06
        MAXU3   r18, r5, r6    ; E3 12 05 06
        MIN3    r19, r1, r1    ; E0 13 01 01
        MAXU3   r20, r2, r6    ; E3 14 02 06
        MINU3   r21, r2, r6    ; E2 15 02 06
        MOV2    r22, r2        ; 8C 16 02
        MIN2    r22, r1        ; A0 16 01
        MOV2    r23, r1        ; 8C 17 01
        MAX2    r23, r2        ; A1 17 02
        MOV2    r24, r6        ; 8C 18 06
        MINU2   r24, r5        ; A2 18 05
        MOV2    r25, r5        ; 8C 19 05
        MAXU2   r25, r6        ; A3 19 06
        ABS     r26, r2        ; 89 1A 02
        ABS     r27, r3        ; 89 1B 03
        ABS     r28, r4        ; 89 1C 04
        ABS     r29, r5        ; 89 1D 05
        MOV2    r30, r2        ; 8C 1E 02
        MIN2    r30, r1        ; A0 1E 01
        MAX2    r30, r5        ; A1 1E 05
        MIN2    r30, r6        ; A0 1E 06
        ABS     r31, r30       ; 89 1F 1E
        MOVI2   r0, -7         ; 8C 80 F9
        ABS     r0, r0         ; 89 00 00
done:   CBR     A, done        ; 81 ED FF
