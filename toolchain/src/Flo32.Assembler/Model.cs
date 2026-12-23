using Flo32.Core;

namespace Flo32.Assembler;

/// <summary>One line of source, after includes and macro expansion.</summary>
public sealed record SourceLine(string File, int Line, string Text, string? Macro = null);

internal sealed class Section(string name, bool isBss, int index)
{
    public string Name { get; } = name;
    public bool IsBss { get; } = isBss;
    public int Index { get; } = index;
    public int Align { get; set; } = Isa.LineSize;
    public int Pos { get; set; }
    public int Size { get; set; }
    public List<Symbol> Pending { get; } = [];
    public byte[] Data { get; set; } = [];
    public List<ObjReloc> Relocs { get; } = [];
    public int SymbolIndex { get; set; }
}

internal enum SymbolState { Undefined, Label, Equate, Import }

internal sealed class Symbol(string name)
{
    public string Name { get; } = name;
    public SymbolState State { get; set; }
    public Section? Section { get; set; }
    public int Offset { get; set; }
    public Expr? Equate { get; set; }
    public bool Export { get; set; }
    public bool GlobalDecl { get; set; }
    public bool Hidden { get; set; }
    public SourceLine? DefinedAt { get; set; }
    public SourceLine? FirstUse { get; set; }
    public bool Evaluating { get; set; }
    public int ObjIndex { get; set; } = -1;
}

internal abstract class Stmt
{
    public required SourceLine Src { get; init; }
    public required Section Sec { get; init; }
    /// <summary>Offset in the section, set by the layout.</summary>
    public int Addr { get; set; }
}

internal sealed class LabelStmt : Stmt
{
    public required Symbol Symbol { get; init; }
}

internal enum InstrMode
{
    /// <summary>An opcode named exactly: its length is fixed.</summary>
    Fixed,
    /// <summary>LIT: the shortest of LIT8, LIT16, LIT24; a constant beyond 24 bits LIT24 + LITH (6 bytes).</summary>
    LitAuto,
    /// <summary>CALL: the shortest of JSRS, JSR, JSRL.</summary>
    CallAuto,
    /// <summary>GOTO: the shortest of JMPS, JMP, JMPL (a tail call: CALL x, RET = GOTO x).</summary>
    JumpAuto,
    /// <summary>B cond, target: CBR or CBRL.</summary>
    BranchAuto,
    /// <summary>LEA target: LIT24 + ADDR T, PC, 6 bytes, PC-relative.</summary>
    Lea,
    /// <summary>NEXT reg, target: NEXT2 or NEXT3.</summary>
    NextAuto,
}

internal sealed class InstrPart
{
    /// <summary>Its length by the opcode; 0: there is no such part.</summary>
    public int Size { get; set; }
    /// <summary>Its bytes laid down: fewer than Size when it is cut off by the line's end.</summary>
    public int Kept { get; set; }
    /// <summary>The padding before it.</summary>
    public int Pad { get; set; }
    public int Addr { get; set; }
    /// <summary>Bit n: it was cut off to n bytes, then the bytes cut off were not 0: not again.</summary>
    public int NoCut { get; set; }
}

internal sealed class InstrStmt : Stmt
{
    public Instruction? Op { get; init; }
    public InstrMode Mode { get; init; }
    public OperandForm Form { get; init; }
    /// <summary>The length chosen; only grows while the assembler relaxes.</summary>
    public int Size { get; set; }
    /// <summary>
    /// The padding put before the instruction (a SKIP, then 0s) when it does not fit in
    /// the 16-byte line and its bytes past the line's end are not all 0.
    /// </summary>
    public int Pad => Part[0].Pad;
    /// <summary>
    /// The instructions of the statement: one, or two for a LEA (LIT24, ADDR) and a LIT
    /// beyond 24 bits (LIT24, LITH). Each keeps the line rule by itself.
    /// </summary>
    public InstrPart[] Part { get; } = [new(), new()];
    /// <summary>The bytes from Addr to the statement's end.</summary>
    public int Length { get; set; }
    public int Cond { get; init; }
    public int Register { get; init; }
    /// <summary>RegReg: the second register (byte 2).</summary>
    public int Register2 { get; init; }
    /// <summary>RegRegReg: the third register (byte 3).</summary>
    public int Register3 { get; init; }
    public int Direction { get; init; }
    public Expr? Operand { get; init; }
    /// <summary>Tag (TTAG): the second constant (the value; Operand is the mask).</summary>
    public Expr? Operand2 { get; init; }
}

internal sealed class DataStmt : Stmt
{
    /// <summary>1, 2 or 4 bytes per item.</summary>
    public int Unit { get; init; }
    /// <summary>Each item is an <see cref="Expr"/> or a byte[] (a string, for .byte).</summary>
    public required List<object> Items { get; init; }
    public int Size => Items.Sum(i => i is byte[] b ? b.Length : Unit);
}

internal sealed class ResStmt : Stmt
{
    public required Expr Count { get; init; }
    public Expr? Fill { get; init; }
    public int Size { get; set; }
}

internal sealed class AlignStmt : Stmt
{
    public int Align { get; init; }
    public byte Fill { get; init; }
    public bool HasFill { get; init; }       // a fill byte was given: no SKIP in the padding
    public int Pad { get; set; }
}

internal sealed class BytesStmt : Stmt
{
    public required byte[] Bytes { get; init; }
}
