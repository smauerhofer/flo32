using Flo32.Core;

namespace Flo32.Tests;

public class AssemblerTests
{
    [Fact]
    public void EveryOneByteOpcodeEncodesAsItself()
    {
        foreach (var op in Isa.Instructions.Where(i => i.Form == OperandForm.None))
            Assert.Equal(new[] { op.Opcode }, Asm.Code($"  {op.Mnemonic}\n").Take(1).ToArray());
    }

    [Fact]
    public void MnemonicsAreCaseInsensitive() =>
        Assert.Equal("02 03 04", Asm.Hex(Asm.Code(" dup\n Drop\n SWAP\n")[..3]));

    [Theory]
    [InlineData("LIT 5", "40 05")]
    [InlineData("LIT -128", "40 80")]
    [InlineData("LIT -129", "80 7F FF")]
    [InlineData("LIT $7FFF", "80 FF 7F")]
    [InlineData("LIT $8000", "C0 00 80 00")]
    [InlineData("LIT $FFFFFFFF", "40 FF")]
    [InlineData("LIT -$800000", "C0 00 00 80")]
    [InlineData("LIT8 -1", "40 FF")]
    [InlineData("LIT16 1", "80 01 00")]
    [InlineData("LIT24 $123456", "C0 56 34 12")]
    [InlineData("LIT 'A'", "40 41")]
    [InlineData("LIT %1010", "40 0A")]
    [InlineData("LIT 0b11 << 4 | 1", "40 31")]
    [InlineData("LIT $800000", "C0 00 00 80 45 00")]       // beyond 24 bits: LIT24 + LITH
    [InlineData("LIT $F0000000", "C0 00 00 00 45 F0")]
    [InlineData("LIT $12345678", "C0 78 56 34 45 12")]
    [InlineData("LIT -$800001", "C0 FF FF 7F 45 FF")]
    [InlineData("LITH $AB", "45 AB")]
    [InlineData("LITH 0", "45 00")]
    public void Literals(string line, string bytes)
    {
        var code = Asm.Code($"  {line}\n");
        Assert.Equal(bytes, Asm.Hex(code[..((bytes.Length + 1) / 3)]));
    }

    [Theory]
    [InlineData("LIT8 200")]
    [InlineData("LIT16 $8000")]
    [InlineData("LITH 256")]
    [InlineData("LITH -1")]
    public void LiteralsOutOfRange(string line) => Assert.NotEmpty(Asm.Errors($"  {line}\n"));

    [Fact]
    public void LitOf32BitsIsTwoInstructions()
    {
        // LIT24 and LITH each keep the line rule: at offset 12 the LITH starts the next line
        Assert.Equal("C0 BE BA FE 45 CA", After(12, "LIT $CAFEBABE"));
        // at 11 the LITH does not fit at 15: a SKIP between them
        Assert.Equal("C0 BE BA FE 3C 45 CA", After(11, "LIT $CAFEBABE"));
        // LIT24 $003456 at 13 is cut off; so is a LITH 0 at 15
        Assert.Equal("C0 56 34 45 12", After(13, "LIT $12003456"));
        Assert.Equal("C0 BA FE CA 45", After(11, "LIT $CAFEBA"));
    }

    /// <summary>The code of a line of source after n NOPs.</summary>
    private static string After(int n, string line) =>
        Asm.Hex(Asm.Code($"  .rept {n}\n  NOP\n  .endr\n  {line}\n")[n..]);

    // the line rule: bytes past the end of the line that are all 0 are left out, whatever
    // the instruction; else a SKIP and 0s come first
    [Theory]
    [InlineData(14, "LIT16 5", "80 05")]
    [InlineData(15, "LIT16 5", "3C 80 05 00")]
    [InlineData(15, "LIT16 0", "80")]
    [InlineData(15, "LIT8 0", "40")]
    [InlineData(15, "LIT8 1", "3C 40 01")]
    [InlineData(14, "LIT24 $12", "C0 12")]
    [InlineData(14, "LIT24 $1234", "3C 00 C0 34 12 00")]
    [InlineData(13, "LIT24 $1234", "C0 34 12")]
    [InlineData(14, "CMPI2 r1, 0", "8A 41")]
    [InlineData(14, "MOVI2 r1, 0", "8C 81")]
    [InlineData(13, "ADD3 r1, r2, r0", "D0 01 02")]
    [InlineData(14, "MOV2 r1, r0", "8C 01")]
    [InlineData(13, "LDR3 r1, r2, 0", "C4 81 42")]
    [InlineData(13, "LDR3 r1, r2, 4", "3C 00 00 C4 81 42 04")]
    [InlineData(15, "ENTER 0", "46")]
    [InlineData(15, "MOVR r0, T", "4C")]
    [InlineData(13, "CBRL NE, 5", "C1 15 00")]
    public void AnInstructionIsCutOffWhenItsLastBytesAre0(int at, string line, string bytes) =>
        Assert.Equal(bytes, After(at, line));

    [Fact]
    public void ABranchCutOffCountsFromTheNextLine()
    {
        // at 14: byte 2 of the CBR is 0; its offset is from 16, not from 17
        Assert.Equal("81 E3 00 00 00 01", After(14, "CBR A, x\n  NOP\n  NOP\n  NOP\nx: RET"));
        // a branch back: its last byte is FF, never cut off
        Assert.Equal("00 3C 00 81 EA FF", After(13, "x: NOP\n  CBR A, x"));
    }

    [Fact]
    public void AnAddressTheLinkerFillsInIsNeverCutOff()
    {
        // LIT16 x at 14: its bytes are 0 here, but not known yet
        Assert.Equal("3C 00 80 00 00 01", After(14, "LIT16 x\nx: RET"));
    }

    [Fact]
    public void ForwardEquateSizesLit()
    {
        var code = Asm.Code("  LIT BIG\nBIG = $1234\n");
        Assert.Equal("80 34 12", Asm.Hex(code[..3]));
    }

    [Theory]
    [InlineData("MOVR T, PSP", "4C 70")]
    [InlineData("MOVR PSP, T", "4C 30")]
    [InlineData("MOVR r5, T", "4C 05")]
    [InlineData("MOVR T, r31", "4C 5F")]
    [InlineData("MOVR L, T", "4C 23")]
    [InlineData("MOVR PC, T", "4C 27")]
    [InlineData("MOVR T, TMPH", "4C 69")]
    [InlineData("MOVR T, ST", "4C 6A")]
    [InlineData("MOVR ST, T", "4C 2A")]
    [InlineData("ANDR ST, T", "54 2A")]
    [InlineData("ADDR T, r5", "50 45")]
    [InlineData("ADDR PSP, T", "50 30")]
    [InlineData("ADDR PC, T", "50 27")]
    [InlineData("ADCR T, r5", "51 45")]
    [InlineData("ADCR r5, T", "51 05")]
    [InlineData("SUBR T, r5", "52 45")]
    [InlineData("SUBR FP, T", "52 26")]
    [InlineData("SUBR T, PSP", "52 70")]
    [InlineData("SBCR T, TMPH", "53 69")]
    [InlineData("SBCR r31, T", "53 1F")]
    [InlineData("ANDR T, r5", "54 45")]
    [InlineData("ORR r5, T", "55 05")]
    [InlineData("XORR T, S", "56 61")]
    [InlineData("CMPR T, r5", "57 45")]
    [InlineData("CMPR PSP, T", "57 30")]
    public void RegisterMoves(string line, string bytes) =>
        Assert.Equal(bytes, Asm.Hex(Asm.Code($"  {line}\n")[..2]));

    [Theory]
    [InlineData("MOVR")]
    [InlineData("ADDR")]
    [InlineData("ADCR")]
    [InlineData("SUBR")]
    [InlineData("SBCR")]
    [InlineData("ANDR")]
    [InlineData("ORR")]
    [InlineData("XORR")]
    [InlineData("CMPR")]
    public void RegisterMoveNeedsT(string mnemonic) =>
        Assert.Contains(Asm.Errors($"  {mnemonic} r1, r2\n"), e => e.Contains("must be T"));

    [Theory]
    [InlineData("ADD2 r1, r2", "90 01 02")]
    [InlineData("ADD2 r31, T", "90 1F 20")]
    [InlineData("ADD2 T, S", "90 20 21")]
    [InlineData("ADD2 PSP, r3", "90 30 03")]
    [InlineData("ADD2 r3, TMPH", "90 03 29")]
    [InlineData("ADD2 PC, r4", "90 27 04")]
    [InlineData("ADD2 FP, PC", "90 26 27")]
    [InlineData("ADC2 r1, r2", "91 01 02")]
    [InlineData("SUB2 PSP, r3", "92 30 03")]
    [InlineData("SBC2 r3, TMPH", "93 03 29")]
    [InlineData("AND2 T, S", "94 20 21")]
    [InlineData("OR2 L, r0", "95 23 00")]
    [InlineData("XOR2 r7, r7", "96 07 07")]
    [InlineData("CMP2 r1, FP", "97 01 26")]
    public void TwoRegisterOps(string line, string bytes) =>
        Assert.Equal(bytes, Asm.Hex(Asm.Code($"  {line}\n")[..3]));

    [Theory]
    [InlineData("ADD2 FP, PSP")]
    [InlineData("ADD2 TMPL, TMPH")]
    [InlineData("OR2 ST, PSP")]
    [InlineData("SUB2 PSP, RSP")]
    [InlineData("CMP2 FP, TMPL")]
    public void TwoRegisterOpsTakeOneStage3Register(string line) =>
        Assert.Contains(Asm.Errors($"  {line}\n"), e => e.Contains("at most one"));

    [Theory]
    [InlineData("ADD3 r1, r2, r3", "D0 01 02 03")]
    [InlineData("ADC3 T, S, r0", "D1 20 21 00")]
    [InlineData("SUB3 r5, PSP, r6", "D2 05 30 06")]
    [InlineData("SBC3 r5, r6, TMPH", "D3 05 06 29")]
    [InlineData("AND3 FP, FP, r1", "D4 26 26 01")]
    [InlineData("OR3 PSP, TMPL, r2", "D5 30 28 02")]
    [InlineData("XOR3 PC, r1, PC", "D6 27 01 27")]
    [InlineData("CMP3 r0, r1, r2", "D7 00 01 02")]
    [InlineData("ADD3 FP, PSP, r1", "D0 26 30 01")]
    [InlineData("SUB3 RSP, r1, PSP", "D2 32 01 30")]
    public void ThreeRegisterOps(string line, string bytes) =>
        Assert.Equal(bytes, Asm.Hex(Asm.Code($"  {line}\n")[..4]));

    [Theory]
    [InlineData("ADD3 r1, PSP, FP", "at most one source")]
    [InlineData("SUB3 r1, TMPL, TMPH", "at most one source")]
    [InlineData("ADD3 r1, ST, FP", "at most one source")]
    [InlineData("CMP3 PC, r1, r2", "cannot be PC")]
    public void ThreeRegisterOpsLimits(string line, string error) =>
        Assert.Contains(Asm.Errors($"  {line}\n"), e => e.Contains(error));

    [Theory]
    [InlineData("MOV2 r1, r2", "8C 01 02")]
    [InlineData("MOV2 TMPL, PSP", "8C 28 30")]
    [InlineData("MOV2 FP, FP", "8C 26 26")]
    [InlineData("MOV2 FP, PSP", "8C 26 30")]
    [InlineData("MOV2 PC, r3", "8C 27 03")]
    [InlineData("MOVI2 r1, 5", "8C 81 05")]
    [InlineData("MOVI2 r1, -1", "8C 81 FF")]
    [InlineData("MOVI2 T, -$80", "8C A0 80")]
    [InlineData("MOVI2 ST, $7F", "8C AA 7F")]
    public void Moves(string line, string bytes) =>
        Assert.Equal(bytes, Asm.Hex(Asm.Code($"  {line}\n")[..3]));

    [Theory]
    [InlineData("MOVI2 r1, $80", "out of range")]
    [InlineData("MOVI2 r1, -$81", "out of range")]
    [InlineData("MOVI2 r1, x\nx:", "needs a constant")]
    public void MoveErrors(string line, string error) =>
        Assert.Contains(Asm.Errors($"  {line}\n"), e => e.Contains(error));

    [Theory]
    [InlineData("INCR r1", "44 01")]
    [InlineData("DECR r1", "44 81")]
    [InlineData("INCWR PSP", "44 70")]
    [InlineData("DECWR FP", "44 E6")]
    [InlineData("INCR T", "44 20")]
    [InlineData("DECR ST", "44 AA")]
    public void RegisterSteps(string line, string bytes) =>
        Assert.Equal(bytes, Asm.Hex(Asm.Code($"  {line}\n")[..2]));

    [Theory]
    [InlineData("LDR r1, r2", "84 81 02")]
    [InlineData("LDRH r1, r2", "84 41 02")]
    [InlineData("LDRSH r1, r2", "84 41 82")]
    [InlineData("LDRB T, PSP", "84 20 30")]
    [InlineData("LDRSB T, FP", "84 20 A6")]
    [InlineData("LDR r0, PC", "84 80 27")]
    [InlineData("STR r1, r2", "85 81 02")]
    [InlineData("STRH S, RSP", "85 61 32")]
    [InlineData("STRB r31, T", "85 1F 20")]
    public void LoadsAndStores(string line, string bytes) =>
        Assert.Equal(bytes, Asm.Hex(Asm.Code($"  {line}\n")[..3]));

    [Theory]
    [InlineData("LDR PSP, r1", "data register")]
    [InlineData("STR TMPL, r1", "data register")]
    [InlineData("LDR r1, TMPH", "address register")]
    [InlineData("STRB r1, ST", "address register")]
    public void LoadStoreRegisters(string line, string error) =>
        Assert.Contains(Asm.Errors($"  {line}\n"), e => e.Contains(error));

    [Theory]
    [InlineData("LDR3 r1, r2, r3", "C4 81 02 03")]
    [InlineData("LDR3 r1, r2, 8", "C4 81 42 08")]
    [InlineData("LDRSB3 T, FP, -1", "C4 20 E6 FF")]
    [InlineData("LDRH3 r0, PC, r5", "C4 40 27 05")]
    [InlineData("LDR3 r1, PSP, r2", "C4 81 30 02")]
    [InlineData("STR3 r1, r2, 8", "C5 81 42 08")]
    [InlineData("STRB3 r1, PSP, r3", "C5 01 30 03")]
    [InlineData("STRH3 S, PC, -4", "C5 61 67 FC")]
    [InlineData("STR3 r1, r2, TMPL", "C5 81 02 28")]
    public void LoadsAndStoresWithOffset(string line, string bytes) =>
        Assert.Equal(bytes, Asm.Hex(Asm.Code($"  {line}\n")[..4]));

    [Theory]
    [InlineData("STR3 r1, r2, r3", "two read ports")]
    [InlineData("LDR3 r1, PSP, FP", "at most one of base and offset")]
    [InlineData("LDR3 r1, r2, PC", "cannot be PC")]
    [InlineData("LDR3 PSP, r2, 4", "data register")]
    [InlineData("LDR3 r1, r2, $80", "out of range")]
    public void LoadStoreWithOffsetErrors(string line, string error) =>
        Assert.Contains(Asm.Errors($"  {line}\n"), e => e.Contains(error));

    [Theory]
    [InlineData("ENTER 16", "46 10")]
    [InlineData("ENTER 255", "46 FF")]
    [InlineData("ENTER2 $1234", "86 34 12")]
    [InlineData("ENTER3 $123456", "C6 56 34 12")]
    [InlineData("LEAVE", "30")]
    public void StackFrames(string line, string bytes) =>
        Assert.Equal(bytes, Asm.Hex(Asm.Code($"  {line}\n")[..((bytes.Length + 1) / 3)]));

    [Theory]
    [InlineData("ENTER 256")]
    [InlineData("ENTER -1")]
    [InlineData("ENTER2 $10000")]
    [InlineData("ENTER3 $1000000")]
    public void StackFrameSizeOutOfRange(string line) =>
        Assert.Contains(Asm.Errors($"  {line}\n"), e => e.Contains("out of range"));

    [Fact]
    public void InstructionsDoNotCrossALine()
    {
        // 14 NOPs, then a LIT24: it would cross into the next line, and not only with 0s,
        // so a SKIP and a 0 pad it
        var src = string.Concat(Enumerable.Repeat("  NOP\n", 14)) + "x: LIT24 $0100\n";
        var m = Asm.Ok(src);
        var code = m.Sections[0].Data;
        Assert.Equal(20, code.Length);
        Assert.Equal("C0 00 01 00", Asm.Hex(code[16..20]));
        Assert.All(code[..14], b => Assert.Equal(0, b));
        Assert.Equal("3C 00", Asm.Hex(code[14..16]));
    }

    [Fact]
    public void ALabelPointsPastThePadding()
    {
        var src = string.Concat(Enumerable.Repeat("  NOP\n", 15)) + "x: CJMPL A, x\n";
        var code = Asm.Code(src);
        // the CJMPL moved to offset 16: it jumps to offset 0 of its own line
        Assert.Equal("41 E0", Asm.Hex(code[16..18]));
    }

    [Fact]
    public void ConditionalBranches()
    {
        var code = Asm.Code("""
            loop:   NOP
                    CMP
                    CBR   NE, loop
                    CJMPL A, 3
                    CBRL  TZ, -1000
            """);
        // CBR at 2: offset 0 - 5 = -5 = $FFB: byte 1 = 1B (NE, low nibble B), byte 2 = FF
        Assert.Equal("00 1E 81 1B FF 41 E3", Asm.Hex(code[..7]));
        // CBRL at 7 (fits in its line): -1000 = $FFC18
        Assert.Equal("C1 F8 C1 FF", Asm.Hex(code[7..11]));
    }

    [Fact]
    public void CjmplOutsideTheLineIsAnError()
    {
        var src = "a: NOP\n" + string.Concat(Enumerable.Repeat("  NOP\n", 20)) + "  CJMPL EQ, a\n";
        Assert.Contains(Asm.Errors(src), e => e.Contains("same 16-byte line"));
    }

    [Fact]
    public void CountedLoops()
    {
        var code = Asm.Code("""
            loop:   NOP
                    UNEXT loop
                    NEXT2 r4, loop
                    NEXT3 R, loop
                    UNEXT 5
            """);
        // UNEXT: byte 1 = the offset in the line; NEXT2 at 3: 0 - 6 = $FA in byte 2;
        // NEXT3 at 6 (R = $22): 0 - 10 = $FFF6 in bytes 2, 3
        Assert.Equal("00 48 00 88 04 FA C8 22 F6 FF 48 05", Asm.Hex(code[..12]));
    }

    [Fact]
    public void NextPicksTheShortestForm()
    {
        var near = Asm.Code("x: NOP\n  NEXT r1, x\n");
        Assert.Equal("88 01 FC", Asm.Hex(near[1..4]));      // NEXT2, offset 0 - 4

        var far = Asm.Code("x: NOP\n  .res 200\n  NEXT T, x\n");
        Assert.Equal(0xC8, far[201]);                        // NEXT3
        Assert.Equal(0x20, far[202]);                        // T
    }

    [Theory]
    [InlineData("x: NEXT2 PSP, x")]
    [InlineData("x: NEXT3 PC, x")]
    [InlineData("x: NEXT ST, x")]
    public void NextCounterMustBeInTheRegisterFile(string line) =>
        Assert.Contains(Asm.Errors($"{line}\n"), e => e.Contains("counter"));

    [Fact]
    public void Next2OutOfRangeIsAnError() =>
        Assert.Contains(Asm.Errors("x: NOP\n  .res 200\n  NEXT2 r1, x\n"), e => e.Contains("out of range"));

    [Fact]
    public void UnextOutsideTheLineIsAnError()
    {
        var src = "a: NOP\n" + string.Concat(Enumerable.Repeat("  NOP\n", 20)) + "  UNEXT a\n";
        Assert.Contains(Asm.Errors(src), e => e.Contains("same 16-byte line"));
    }

    [Fact]
    public void UnsignedConditionAliases() =>
        Assert.Equal(Asm.Hex(Asm.Code("x: CBR HS, x\n CBR LO, x\n")), Asm.Hex(Asm.Code("x: CBR CS, x\n CBR CC, x\n")));

    [Fact]
    public void CallPicksTheShortestForm()
    {
        var near = Asm.Code("f: RET\n  CALL f\n");
        Assert.Equal("42 FD", Asm.Hex(near[1..3]));         // JSRS, offset 0 - 3

        var far = Asm.Code("f: RET\n  .res 300\n  CALL f\n");
        Assert.Equal(0x82, far[301]);                        // JSR

        var farther = Asm.Code("f: RET\n  .res 40000\n  CALL f\n");
        Assert.Equal(0xC2, farther[40001]);                   // JSRL
    }

    [Fact]
    public void GotoPicksTheShortestJump()
    {
        var near = Asm.Code("f: RET\n  GOTO f\n");
        Assert.Equal("43 FD", Asm.Hex(near[1..3]));         // JMPS, offset 0 - 3

        var far = Asm.Code("f: RET\n  .res 300\n  GOTO f\n");
        Assert.Equal(0x83, far[301]);                        // JMP

        var farther = Asm.Code("f: RET\n  .res 40000\n  GOTO f\n");
        Assert.Equal(0xC3, farther[40001]);                   // JMPL
    }

    [Theory]
    [InlineData("f: JMPS f", "43 FE")]
    [InlineData("f: JMP f", "83 FD FF")]
    [InlineData("f: JMPL f", "C3 FC FF FF")]
    [InlineData("f: JSRS f", "42 FE")]
    [InlineData("f: JSR f", "82 FD FF")]
    [InlineData("f: JSRL f", "C2 FC FF FF")]
    public void JumpsAndCalls(string src, string hex) => Assert.Equal(hex, Asm.Hex(Asm.Code(src + "\n")));

    [Fact]
    public void AJumpIsTheCallPlusOne()
    {
        // a tail call: the JSRx of CALL f, RET becomes JMPx by setting bit 0, same offset
        var call = Asm.Code("f: RET\n  .res 300\n  CALL f\n");
        var jump = Asm.Code("f: RET\n  .res 300\n  GOTO f\n");
        Assert.Equal(call[301] | 1, jump[301]);
        Assert.Equal(Asm.Hex(call[302..304]), Asm.Hex(jump[302..304]));
    }

    [Fact]
    public void BranchPicksCbrOrCbrl()
    {
        Assert.Equal(0x81, Asm.Code("x: B EQ, x\n")[0]);
        var far = Asm.Code("  B A, x\n  .res 3000\nx: NOP\n");
        Assert.Equal("C1 E8 BB 00", Asm.Hex(far[..4]));     // CBRL A, 3000
    }

    [Fact]
    public void CallToAnotherModuleLeavesARelocation()
    {
        var m = Asm.Ok("  .import f\n  CALL f\n");
        var r = Assert.Single(m.Sections[0].Relocs);
        Assert.Equal(RelocType.Rel24, r.Type);
        Assert.Equal("f", m.Symbols[r.SymbolIndex].Name);
    }

    [Fact]
    public void LeaInTheSameSection()
    {
        var code = Asm.Code("  LEA x\n  NOP\nx: NOP\n");
        // x at 7; the LIT24 holds 7 - 6 = 1, then ADDR T, PC
        Assert.Equal("C0 01 00 00 50 67", Asm.Hex(code[..6]));
    }

    [Fact]
    public void LeaKeepsTheLineRule()
    {
        // at offset 11 the ADDR does not fit at 15: a SKIP before it
        Assert.Equal("C0 00 00 00 3C 50 67 00", After(11, "LEA x\nx: NOP"));
        // at 14 the LIT24 is cut off (its bytes 2, 3 are 0), the ADDR starts the next line
        Assert.Equal("C0 01 50 67 00 00", After(14, "LEA x\n  NOP\nx: NOP"));
    }

    [Fact]
    public void DataDirectives()
    {
        var m = Asm.Ok("""
                    .rodata
            t:      .byte 1, -1, "ab"
                    .half $1234
                    .word $deadbeef, t
                    .asciiz "\n"
            """);
        var ro = m.Sections.Single(s => s.Name == "RODATA");
        Assert.Equal("01 FF 61 62 34 12 EF BE AD DE 00 00 00 00 0A 00", Asm.Hex(ro.Data));
        var r = Assert.Single(ro.Relocs);
        Assert.Equal((RelocType.Abs32, 10, 0L), (r.Type, r.Offset, r.Addend));
    }

    [Fact]
    public void BssHasNoContents()
    {
        var m = Asm.Ok("  .bss\nbuf: .res 100\nend: .res 4\n  .export end\n");
        var bss = m.Sections.Single();
        Assert.True(bss.IsBss);
        Assert.Equal(104, bss.Size);
        Assert.Equal(100, m.Exports.Single().Value);
        Assert.NotEmpty(Asm.Errors("  .bss\n  NOP\n"));
        Assert.NotEmpty(Asm.Errors("  .bss\n  .word 1\n"));
    }

    [Fact]
    public void SkipKeepsWhatFollowsInItsLine()
    {
        // SKIP is 0x3C; the code after it stays where it is (reached by a jump only)
        var code = Asm.Code("  NOP\n  SKIP\nx: CJMPL A, x\n");
        Assert.Equal("00 3C 41 E2", Asm.Hex(code[..4]));
        Assert.Equal(4, code.Length);
    }

    [Fact]
    public void AlignAfterCodeUsesSkip()
    {
        // .align 32 after an instruction: a SKIP at its start and at each line start in it
        var code = Asm.Code("  NOP\n  .align 32\n  RET\n");
        Assert.Equal(0x3C, code[1]);
        Assert.Equal(0x3C, code[16]);
        Assert.Equal(0x01, code[32]);
        Assert.Equal(31 - 2, code[1..32].Count(b => b == 0));
        // .align 4 that does not reach the line's end stays 0 (a SKIP would jump over the RET)
        code = Asm.Code("  NOP\n  .align 4\n  RET\n");
        Assert.Equal("00 00 00 00 01", Asm.Hex(code[..5]));
        // after data, and with a fill byte given, nothing changes
        var m = Asm.Ok("  .rodata\n  .byte 1\n  .align 16\n  .byte 2\n");
        Assert.All(m.Sections.Single().Data[1..16], b => Assert.Equal(0, b));
        code = Asm.Code("  NOP\n  .align 16, 0\n  RET\n");
        Assert.All(code[1..16], b => Assert.Equal(0, b));
    }

    [Fact]
    public void AlignAndPc()
    {
        var code = Asm.Code("  NOP\n  .align 8, $FF\nhere: LIT here - *\n");
        Assert.Equal("00 FF FF FF FF FF FF FF 40 00", Asm.Hex(code[..10]));
    }

    [Fact]
    public void LocalLabelsAreScoped()
    {
        var code = Asm.Code("""
            a:      NOP
            @l:     CJMPL A, @l
            b:      NOP
            @l:     CJMPL A, @l
            """);
        Assert.Equal("00 41 E1 00 41 E4", Asm.Hex(code[..6]));
    }

    [Fact]
    public void Macros()
    {
        var code = Asm.Code("""
            .macro PUSHLIT n
                    DUP
                    LIT n
            .endmacro
            .macro SPIN
            l\@:    CJMPL A, l\@
            .endm
                    PUSHLIT 300
                    SPIN
                    SPIN
            """);
        Assert.Equal("02 80 2C 01 41 E4 41 E6", Asm.Hex(code[..8]));
    }

    [Fact]
    public void Repeat()
    {
        var code = Asm.Code("  .rept 3\n  DIVS\n  .endr\n  .rept 2\n  LIT \\@ + 1\n  .endr\n");
        Assert.Equal("15 15 15 40 01 40 02", Asm.Hex(code[..7]));
    }

    [Fact]
    public void ConditionalAssembly()
    {
        const string src = """
            .ifdef FAST
                    NOP
            .elseif MODE == 2
                    DUP
            .else
                    DROP
            .endif
            """;
        Assert.Equal(0x03, Asm.Code("MODE = 1\n" + src)[0]);
        Assert.Equal(0x02, Asm.Code("MODE = 2\n" + src)[0]);
        Assert.Equal(0x00, Asm.Code("FAST = 1\n" + src)[0]);
        Assert.Contains(Asm.Errors(src), e => e.Contains("undefined symbol 'MODE'"));
    }

    [Fact]
    public void BinaryNumbersAndModulo()
    {
        Assert.Equal("40 05 40 01", Asm.Hex(Asm.Code("  LIT %101\n  LIT 7 % 3\n")[..4]));
    }

    [Fact]
    public void Errors()
    {
        Assert.Contains(Asm.Errors("  CALL nowhere\n"), e => e.Contains("undefined symbol 'nowhere'"));
        Assert.Contains(Asm.Errors("x: NOP\nx: NOP\n"), e => e.Contains("already defined"));
        Assert.Contains(Asm.Errors("  FOO\n"), e => e.Contains("unknown instruction"));
        Assert.Contains(Asm.Errors("  .export x\n"), e => e.Contains("not defined"));
        Assert.Contains(Asm.Errors("  NOP 1\n"), e => e.Contains("operand"));
        Assert.Contains(Asm.Errors("  .if 1\n"), e => e.Contains(".endif"));
        Assert.Contains(Asm.Errors("a = b\nb = a\n LIT a\n"), e => e.Contains("itself"));
    }

    [Fact]
    public void GlobalExportsWhatIsDefinedAndImportsTheRest()
    {
        var m = Asm.Ok("  .global f, g\nf: CALL g\n");
        Assert.Equal("f", m.Exports.Single().Name);
        Assert.Equal("g", m.Imports.Single().Name);
    }

    [Fact]
    public void ListingShowsAddressesAndBytes()
    {
        var a = new Assembler.Assembler(new Assembler.AssemblerOptions { MakeListing = true });
        Assert.NotNull(a.AssembleText("start: DUP\n  LIT 1000\n", "t.s"));
        Assert.Contains("80 E8 03", a.Listing);
        Assert.Contains("start", a.Listing);
    }

    // ---- LISP

    [Theory]
    [InlineData("CAR", "2C")]
    [InlineData("CDR", "2D")]
    [InlineData("RPLACA", "2E")]
    [InlineData("RPLACD", "2F")]
    [InlineData("CONS", "31")]
    [InlineData("TADD", "32")]
    [InlineData("TSUB", "33")]
    [InlineData("LPUSH", "34")]
    [InlineData("LPOP", "35")]
    public void ListOps(string line, string bytes) =>
        Assert.Equal(bytes, Asm.Hex(Asm.Code($"  {line}\n")[..1]));

    [Theory]
    [InlineData("LSLI 2", "47 02")]
    [InlineData("LSRI 31", "47 3F")]
    [InlineData("ASRI 2", "47 42")]
    [InlineData("ROLI 1", "47 61")]
    [InlineData("RORI 8", "47 88")]
    [InlineData("LSLI 0", "47 00")]
    public void ShiftsByAConstant(string line, string bytes) =>
        Assert.Equal(bytes, Asm.Hex(Asm.Code($"  {line}\n")[..2]));

    [Theory]
    [InlineData("LSLI 32", "out of range")]
    [InlineData("ASRI -1", "out of range")]
    [InlineData("LSRI here", "constant")]
    public void ShiftCountErrors(string line, string error) =>
        Assert.Contains(Asm.Errors($"here: {line}\n"), e => e.Contains(error));

    [Theory]
    [InlineData("TTAG 3, 1", "87 03 01")]
    [InlineData("TTAG $FF, $0B", "87 FF 0B")]
    [InlineData("TTAG 7, 2", "87 07 02")]
    public void TagTests(string line, string bytes) =>
        Assert.Equal(bytes, Asm.Hex(Asm.Code($"  {line}\n")[..3]));

    [Theory]
    [InlineData("TTAG 256, 0", "mask")]
    [InlineData("TTAG 3, -1", "value")]
    [InlineData("TTAG 3", "operand")]
    public void TagTestErrors(string line, string error) =>
        Assert.Contains(Asm.Errors($"  {line}\n"), e => e.Contains(error));

    [Theory]
    [InlineData("MOVR HLIM, T", "4C 2B")]
    [InlineData("MOVR T, HLIM", "4C 6B")]
    [InlineData("MOVI2 HLIM, -1", "8C AB FF")]
    [InlineData("MOV2 HLIM, r3", "8C 2B 03")]
    public void HeapLimitRegister(string line, string bytes)
    {
        var code = Asm.Code($"  {line}\n");
        Assert.Equal(bytes, Asm.Hex(code[..((bytes.Length + 1) / 3)]));
    }

    [Fact]
    public void HeapLimitIsAStage3Register() =>
        Assert.Contains(Asm.Errors("  ADD2 FP, HLIM\n"), e => e.Contains("at most one"));

    [Theory]
    [InlineData("MOVR LSP, T", "4C 2D")]
    [InlineData("MOVR T, LSP", "4C 6D")]
    [InlineData("MOVR LSPL, T", "4C 2E")]
    [InlineData("MOVR T, LSPH", "4C 6F")]
    [InlineData("ADDI2 LSP, 8", "8A 2D 08")]
    [InlineData("LDR3 T, LSP, 4", "C4 A0 6D 04")]
    public void LispStackRegisters(string line, string bytes)
    {
        var code = Asm.Code($"  {line}\n");
        Assert.Equal(bytes, Asm.Hex(code[..((bytes.Length + 1) / 3)]));
    }

    [Fact]
    public void LispStackPointerIsAStage3Register() =>
        Assert.Contains(Asm.Errors("  ADD2 PSP, LSP\n"), e => e.Contains("at most one"));

    [Theory]
    [InlineData("INTR 0", "49 00")]
    [InlineData("INTR 48", "49 30")]
    [InlineData("INTR $FF", "49 FF")]
    [InlineData("EXC 1", "4A 01")]
    [InlineData("EXC 255", "4A FF")]
    [InlineData("CLRE", "7F 08")]
    [InlineData("SETE", "7F 09")]
    [InlineData("RTI", "36")]
    [InlineData("EXEC", "1F")]
    public void InterruptsAndExceptions(string line, string bytes) =>
        Assert.Equal(bytes, Asm.Hex(Asm.Code($"  {line}\n")[..((bytes.Length + 1) / 3)]));

    [Theory]
    [InlineData("CLRC", "7F 00")]
    [InlineData("SETC", "7F 01")]
    [InlineData("CLRZ", "7F 02")]
    [InlineData("SETZ", "7F 03")]
    [InlineData("CLRN", "7F 04")]
    [InlineData("SETN", "7F 05")]
    [InlineData("CLRV", "7F 06")]
    [InlineData("SETV", "7F 07")]
    [InlineData("clrc", "7F 00")]
    public void FlagOps(string line, string bytes) => Assert.Equal(bytes, Asm.Hex(Asm.Code($"  {line}\n")));

    [Theory]
    [InlineData("CLI")]
    [InlineData("SEI")]
    [InlineData("SETC 1")]
    public void NoCliSeiAndFlagOpsTakeNoOperand(string line) => Assert.NotEmpty(Asm.Errors($"  {line}\n"));

    [Theory]
    [InlineData("INTR 256", "out of range")]
    [InlineData("INTR -1", "out of range")]
    [InlineData("EXC", "operand")]
    public void InterruptNumberErrors(string line, string error) =>
        Assert.Contains(Asm.Errors($"  {line}\n"), e => e.Contains(error));

    [Theory]
    [InlineData("MOVR VEC, T", "4C 2C")]
    [InlineData("MOVR T, VEC", "4C 6C")]
    [InlineData("MOV2 VEC, r3", "8C 2C 03")]
    public void VectorRegister(string line, string bytes) =>
        Assert.Equal(bytes, Asm.Hex(Asm.Code($"  {line}\n")[..((bytes.Length + 1) / 3)]));

    [Fact]
    public void VectorRegisterIsAStage3Register() =>
        Assert.Contains(Asm.Errors("  ADD2 FP, VEC\n"), e => e.Contains("at most one"));

    private static string Bytes(string line, int n) => Asm.Hex(Asm.Code($"  {line}\n")[..n]);

    [Theory]
    [InlineData("WAIT", "37")]
    [InlineData("PUSHF", "38")]
    [InlineData("POPF", "39")]
    [InlineData("RDUP", "3A")]
    [InlineData("RDROP", "3B")]
    public void WaitAndTheStatusRegister(string line, string bytes) => Assert.Equal(bytes, Bytes(line, 1));

    [Theory]
    [InlineData("SET EQ", "4B 00")]
    [InlineData("SET TZ", "4B F0")]
    [InlineData("SETB LT", "4B B1")]
    [InlineData("SETB hs", "4B 21")]
    [InlineData("SET2 r3, GE", "8B 03 A0")]
    [InlineData("SETB2 T, NE", "8B 20 11")]
    [InlineData("SET2 L, TZ", "8B 23 F0")]
    public void ConditionToValue(string line, string bytes) =>
        Assert.Equal(bytes, Bytes(line, (bytes.Length + 1) / 3));

    [Theory]
    [InlineData("SET XX", "condition expected")]
    [InlineData("SET2 FP, EQ", "r0..r31, T, S, R or L")]
    [InlineData("SET2 r1", "operand")]
    public void ConditionToValueErrors(string line, string error) =>
        Assert.Contains(Asm.Errors($"  {line}\n"), e => e.Contains(error));

    [Theory]
    [InlineData("ADDI2 r1, -5", "8A 01 FB")]
    [InlineData("ADDI2 T, 127", "8A 20 7F")]
    [InlineData("CMPI2 PSP, 100", "8A 70 64")]
    [InlineData("CMPI2 r0, -128", "8A 40 80")]
    [InlineData("ADDI2 RSPH, 4", "8A 37 04")]
    public void AddAndCompareAConstant(string line, string bytes) => Assert.Equal(bytes, Bytes(line, 3));

    [Theory]
    [InlineData("ADDI2 r1, 128", "out of range")]
    [InlineData("CMPI2 r1, -129", "out of range")]
    [InlineData("ADDI2 PC, 1", "cannot be PC")]
    [InlineData("ADDI2 r1, label\nlabel:", "constant")]
    public void AddAndCompareAConstantErrors(string line, string error) =>
        Assert.Contains(Asm.Errors($"  {line}\n"), e => e.Contains(error));

    [Theory]
    [InlineData("ABS r1, r2", "89 01 02")]
    [InlineData("CLZ r4, T", "89 44 20")]
    [InlineData("PCNT S, L", "89 A1 23")]
    [InlineData("RBIT r1, r2", "89 C1 02")]
    [InlineData("RBIT", "89 E0 20")]
    [InlineData("CLZ r4", "89 44 04")]       // one register: itself
    [InlineData("ABS", "89 20 20")]          // none: T
    public void AbsCountLeadingZerosPopulationCount(string line, string bytes) => Assert.Equal(bytes, Bytes(line, 3));

    [Theory]
    [InlineData("LSL2 r1, r2", "98 01 02")]
    [InlineData("LSR2 T, S", "99 20 21")]
    [InlineData("ASR2 r31, L", "9A 1F 23")]
    [InlineData("ROL2 r0, R", "9B 00 22")]
    [InlineData("ROR2 r5, r6", "9C 05 06")]
    [InlineData("LSL3 T, S, r1", "D8 20 21 01")]
    [InlineData("LSR3 r1, r2, r3", "D9 01 02 03")]
    [InlineData("ASR3 r1, r2, r3", "DA 01 02 03")]
    [InlineData("ROL3 r1, r2, r3", "DB 01 02 03")]
    [InlineData("ROR3 r1, r2, r3", "DC 01 02 03")]
    public void ShiftsByARegister(string line, string bytes) =>
        Assert.Equal(bytes, Bytes(line, (bytes.Length + 1) / 3));

    [Theory]
    [InlineData("MIN2 r1, r2", "A0 01 02")]
    [InlineData("MAX2 r1, r2", "A1 01 02")]
    [InlineData("MINU2 r1, r2", "A2 01 02")]
    [InlineData("MAXU2 T, S", "A3 20 21")]
    [InlineData("MIN3 r1, r2, r3", "E0 01 02 03")]
    [InlineData("MAX3 r1, r2, r3", "E1 01 02 03")]
    [InlineData("MINU3 r1, r2, r3", "E2 01 02 03")]
    [InlineData("MAXU3 T, S, r9", "E3 20 21 09")]
    public void MinimumAndMaximum(string line, string bytes) =>
        Assert.Equal(bytes, Bytes(line, (bytes.Length + 1) / 3));

    [Theory]
    [InlineData("LSL2 PSP, r1")]
    [InlineData("LSR3 r1, r2, ST")]
    [InlineData("MIN2 r1, PC")]
    [InlineData("MAXU3 HLIM, r1, r2")]
    [InlineData("ABS r1, FP")]
    public void RegisterFileOnly(string line) =>
        Assert.Contains(Asm.Errors($"  {line}\n"), e => e.Contains("r0..r31, T, S, R or L"));

    [Theory]
    [InlineData("MOVR PSPL, T", "4C 34")]
    [InlineData("MOVR PSPH, T", "4C 35")]
    [InlineData("MOVR RSPL, T", "4C 36")]
    [InlineData("MOVR RSPH, T", "4C 37")]
    [InlineData("MOVR T, RSPH", "4C 77")]
    [InlineData("MOV2 RSPL, r4", "8C 36 04")]
    [InlineData("MOVI2 PSPH, 0", "8C B5 00")]
    [InlineData("MOVR iPSP, T", "4C 38")]
    [InlineData("MOVR T, iRSP", "4C 7A")]
    [InlineData("MOVR iPSPL, T", "4C 3C")]
    [InlineData("MOVR iRSPH, T", "4C 3F")]
    [InlineData("MOV2 iRSP, r5", "8C 3A 05")]
    [InlineData("LDR3 r1, iPSP, 8", "C4 81 78 08")]
    public void StackLimitRegisters(string line, string bytes) =>
        Assert.Equal(bytes, Bytes(line, (bytes.Length + 1) / 3));

    [Fact]
    public void StackLimitsAreStage3Registers() =>
        Assert.Contains(Asm.Errors("  ADD2 PSPL, RSP\n"), e => e.Contains("at most one"));

    // ---------------------------------------------------------------- the loop report

    private static string[] Loops(string source)
    {
        var a = new Assembler.Assembler(new Assembler.AssemblerOptions { MakeLoopReport = true });
        var m = a.AssembleText(source, "t.s");
        Assert.True(m is not null, string.Join("\n", a.Diagnostics.Items));
        return a.LoopReport!.Split('\n', StringSplitOptions.RemoveEmptyEntries).Select(l => l.Trim()).ToArray();
    }

    [Fact]
    public void LoopReportNamesALoopThatCrossesALine()
    {
        // 12 NOPs, then 4 + 3 bytes: offsets 12 .. 18
        var r = Loops("  .res 12, 0\nl:\n  NOP\n  NOP\n  NOP\n  NOP\n  NEXT r1, l\n");
        Assert.Equal(2, r.Length);
        Assert.StartsWith("t.s(2): loop: 7 bytes in 2 lines, 1 would do; starts at offset 12, .align 16 adds 4 bytes", r[0]);
        Assert.Contains("line 7", r[0]);
        Assert.StartsWith("1 loops up to 256 bytes, 1 would fit", r[1]);
    }

    [Theory]
    [InlineData("l:\n  NOP\n  NEXT r1, l\n", 1)]                                       // in one line
    [InlineData("  .res 12, 0\n  .align 16\nl:\n  NOP\n  NEXT r1, l\n", 1)]           // aligned
    [InlineData("  .res 4, 0\nl:\n  .res 25, 0\n  B NE, l\n", 1)]                      // 28 bytes: 2 lines either way
    [InlineData("  .res 12, 0\nl:\n  .res 5, 0\n  CALL l\n", 0)]                       // a call is no loop
    [InlineData("  .res 12, 0\n  B A, l\n  .res 5, 0\nl:\n  NOP\n", 0)]               // forward
    [InlineData("  .res 12, 0\nl:\n  .res 300, 0\n  B NE, l\n", 0)]                    // too long
    public void LoopReportIsSilent(string source, int loops)
    {
        var r = Loops(source);
        Assert.Single(r);
        Assert.StartsWith($"{loops} loops up to 256 bytes, 0 would fit", r[0]);
    }

    [Fact]
    public void LoopReportCountsThePaddingInsideTheLoop()
    {
        // 13 + 4 + 3 bytes from a line's start: the ADD3 is padded, so 2 lines, as now
        var r = Loops("  .res 1, 0\nl:\n  .res 13, 0\n  ADD3 r1, r2, r3\n  NEXT r1, l\n");
        Assert.Single(r);
    }

    [Fact]
    public void LoopReportTakesTheLastJumpToTheSamePlace()
    {
        var r = Loops("  .res 10, 0\nl:\n  NOP\n  B EQ, l\n  NOP\n  NOP\n  B NE, l\n");
        Assert.Equal(2, r.Length);
        Assert.Contains("line 7", r[0]);
        Assert.StartsWith("1 loops", r[1]);
    }

    [Fact]
    public void LoopReportKnowsUnextAndOffsetsAsNumbers()
    {
        Assert.StartsWith("1 loops", Loops("l:\n  NOP\n  UNEXT l\n")[^1]);
        var r = Loops("  .res 14, 0\n  NOP\n  NOP\n  B NE, -5\n");
        Assert.Contains("5 bytes in 2 lines, 1 would do", r[0]);
    }

    [Fact]
    public void LoopReportChangesNoByte()
    {
        const string src = "  .res 12, 0\nl:\n  NOP\n  NOP\n  NOP\n  NOP\n  NEXT r1, l\n";
        var a = new Assembler.Assembler(new Assembler.AssemblerOptions { MakeLoopReport = true });
        Assert.Equal(Asm.Ok(src).ToBytes(), a.AssembleText(src, "t.s")!.ToBytes());
    }
}
