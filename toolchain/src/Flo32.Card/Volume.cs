using System.Buffers.Binary;
using System.Text;

namespace Flo32.Card;

/// <summary>A range of the volume block: BOOT, FONTS, SYSTEM, SOURCE, DIR, DATA ...</summary>
public sealed record BlockRange(string Name, long First, long Count)
{
    public long End => First + Count;
}

/// <summary>A record of the log, 128 bytes: a file, a directory or a piece of a file.</summary>
public sealed class Entry
{
    public const int Size = 128;
    public const int KindDirectory = 3, KindPiece = 255;

    public required int Row { get; init; }
    public uint Serial { get; init; }
    public uint Up { get; init; }
    public uint First { get; init; }
    public uint Count { get; init; }
    public uint Length { get; init; }
    public uint Time { get; init; }
    public byte Kind { get; init; }
    public byte Format { get; init; }
    public uint Offset { get; init; }
    public uint More { get; init; }
    public string Name { get; init; } = "";

    public bool IsDirectory => Kind == KindDirectory;

    /// <summary>When it was written, by the board's clock (0: not known).</summary>
    public DateTime? Written => Time == 0 ? null : new DateTime(2020, 1, 1).AddSeconds(Time);

    public static Entry Parse(ReadOnlySpan<byte> r, int row) => new()
    {
        Row = row,
        Serial = Volume.Word(r, 0),
        Up = Volume.Word(r, 4),
        First = Volume.Word(r, 8),
        Count = Volume.Word(r, 12),
        Length = Volume.Word(r, 16),
        Time = Volume.Word(r, 20),
        Kind = r[24],
        Format = r[25],
        Offset = Volume.Word(r, 36),
        More = Volume.Word(r, 40),
        Name = Encoding.Latin1.GetString(r.Slice(65, Math.Min((int)r[64], 63))),
    };
}

/// <summary>
/// The volume on a card and its files. The same as MOUNT in forth/source/file.fb: the
/// log in DIR is read from its last checkpoint on (forth/memory.md, the SD card).
/// </summary>
public sealed class Volume
{
    public const uint VolumeMagic = 0x900DCA4D, LogMagic = 0x900D106B;
    private const int TypeCleaned = 4;

    /// <summary>4 MB, the card's erase unit; the log begins that far into DIR.</summary>
    public const int Unit = 1024;

    private readonly CardSource _card;
    private readonly byte[] _log = new byte[CardSource.BlockSize];      // the last block of ReadLog
    private readonly uint _logId;
    private readonly long _logFirst;
    private readonly long _logBlocks;
    private readonly SortedDictionary<int, Entry> _rows = [];
    private readonly ILookup<uint, Entry> _children, _pieces;

    public Volume(CardSource card)
    {
        _card = card;
        if (!IsVolume(card)) throw new CardException($"{card.Name}: no flo32 card (block 0 is not a volume block)");
        var b = card.ReadBlock(0);
        Version = Word(b, 4);
        Startup = Word(b, 8);
        Name = Encoding.Latin1.GetString(b, 16, 32).TrimEnd(' ', '\0');
        _logId = Word(b, 48);
        for (int at = 64; at + 16 <= b.Length && Word(b, at) != 0; at += 16)
            Ranges.Add(new BlockRange(Encoding.Latin1.GetString(b, at, 8).TrimEnd(), Word(b, at + 8), Word(b, at + 12)));

        var dir = Range("DIR");
        if (dir is { Count: > Unit } && _logId != 0)
        {
            _logFirst = dir.First + Unit;
            _logBlocks = dir.Count - Unit;
            Mount();
        }
        _children = _rows.Values.Where(e => e.Row != 0 && e.Kind != Entry.KindPiece).ToLookup(e => e.Up);
        _pieces = _rows.Values.Where(e => e.Row != 0 && e.Kind == Entry.KindPiece).ToLookup(e => e.Up);
    }

    public string Name { get; }
    public uint Version { get; }
    public uint Startup { get; }
    public List<BlockRange> Ranges { get; } = [];

    /// <summary>The log's number, its first block and how many it has.</summary>
    public uint LogId => _logId;
    public long LogFirst => _logFirst;
    public long LogBlocks => _logBlocks;

    /// <summary>False: a card without a log (its files were never used, or are of the older kind).</summary>
    public bool HasLog => _logBlocks > 0;

    /// <summary>The number of the log's last block.</summary>
    public long LogHead { get; private set; } = -1;

    /// <summary>Damaged blocks of the log that were left out.</summary>
    public int BadLogBlocks { get; private set; }

    /// <summary>DATA: behind the last block ever given out.</summary>
    public long DataEnd { get; private set; }

    public IEnumerable<Entry> Files => _rows.Values.Where(e => e.Row != 0 && !e.IsDirectory && e.Kind != Entry.KindPiece);
    public IEnumerable<Entry> Directories => _rows.Values.Where(e => e.Row != 0 && e.IsDirectory);
    public IEnumerable<Entry> AllRecords => _rows.Values;

    public static bool IsVolume(CardSource card) =>
        card.Blocks > 0 && Word(card.ReadBlock(0), 0) == VolumeMagic;

    public BlockRange? Range(string name) => Ranges.Find(r => r.Name == name);

    internal static uint Word(ReadOnlySpan<byte> b, int at) => BinaryPrimitives.ReadUInt32LittleEndian(b[at..]);

    // ---- the log --------------------------------------------------------------------

    /// <summary>Block number q into _log. False: another one is there, or it is damaged.</summary>
    private bool ReadLog(long q)
    {
        try { _card.Read(_logFirst + q % _logBlocks, _log); }
        catch (IOException) { return false; }
        if (Word(_log, 0) != LogMagic || Word(_log, 4) != _logId || Word(_log, 8) != q) return false;
        uint crc = Word(_log, 28);
        _log.AsSpan(28, 4).Clear();
        return Crc32.Of(_log) == crc;
    }

    /// <summary>The number of the block at a place of the log (-1: none).</summary>
    private long NumberAt(long place)
    {
        try { _card.Read(_logFirst + place, _log); }
        catch (IOException) { return -1; }
        long q = Word(_log, 8);
        return q <= int.MaxValue && q % _logBlocks == place && ReadLog(q) ? q : -1;
    }

    /// <summary>Block q is there, or one of the two behind it: one damaged block does not end the log.</summary>
    private bool InLog(long q) => ReadLog(q) || ReadLog(q + 1) || ReadLog(q + 2);

    private long FindHead()
    {
        // In this round of the log the numbers go up from place 0; behind the last there
        // are older ones or none
        long start = -1;
        for (int place = 0; place < 3 && start < 0; place++)
            if (NumberAt(place) is >= 0 and var q) start = q - place;
        if (start < 0) return NumberAt(_logBlocks - 1);
        long lo = 0, hi = _logBlocks;
        while (lo < hi - 1)
        {
            long middle = (lo + hi) / 2;
            if (InLog(start + middle)) lo = middle; else hi = middle;
        }
        // the search may stop one or two in front of or behind a damaged block
        long head = start + lo;
        while (head > start && !ReadLog(head)) head--;
        return head;
    }

    private void Mount()
    {
        LogHead = FindHead();
        if (LogHead < 0 || !ReadLog(LogHead)) throw new CardException($"{_card.Name}: the log of the files cannot be read");
        for (long q = Word(_log, 16); q <= LogHead; q++)
        {
            if (!ReadLog(q)) { BadLogBlocks++; continue; }
            DataEnd = Math.Max(DataEnd, Word(_log, 32));
            int records = (int)Math.Min(Word(_log, 20), 31);
            for (int i = 0; i < records; i++)
            {
                var r = _log.AsSpan(64 + i * Entry.Size, Entry.Size);
                int row = (int)Word(r, 44);
                if (r[27] != 0) _rows[row] = Entry.Parse(r, row); else _rows.Remove(row);
            }
            if (Word(_log, 12) == TypeCleaned) DataEnd = 0;
        }
        // pieces without their file: the power was lost while it was closed
        foreach (var e in _rows.Values.Where(e => e.Kind == Entry.KindPiece).ToList())
            if (!_rows.TryGetValue((int)e.Up, out var file) || file.Serial != e.Serial) _rows.Remove(e.Row);
        if (Range("DATA") is { } data)
        {
            DataEnd = Math.Max(DataEnd, data.First);
            foreach (var e in _rows.Values)
                if (e.Count > 0 && e.First >= data.First && e.First < data.End)
                    DataEnd = Math.Max(DataEnd, (long)e.First + e.Count);
        }
    }

    // ---- files and directories ------------------------------------------------------

    public static Entry Root { get; } = new() { Row = 0, Kind = Entry.KindDirectory, Name = "/" };

    /// <summary>What is in a directory, in the order of DIR.</summary>
    public IEnumerable<Entry> Children(Entry directory) => _children[(uint)directory.Row];

    /// <summary>The entry of a path from the root on; the / at its beginning may be left out.</summary>
    public Entry Find(string path)
    {
        var at = Root;
        foreach (var name in path.Split('/', StringSplitOptions.RemoveEmptyEntries))
        {
            if (name == ".") continue;
            at = Children(at).FirstOrDefault(e => SameName(e.Name, name))
                 ?? throw new CardException($"{path}: not on the card");
        }
        return at;
    }

    /// <summary>As NAME= : only a .. z are the same as A .. Z.</summary>
    private static bool SameName(string a, string b)
    {
        static char Up(char c) => c is >= 'a' and <= 'z' ? (char)(c - 32) : c;
        return a.Length == b.Length && a.Zip(b).All(p => Up(p.First) == Up(p.Second));
    }

    /// <summary>The bytes of a file into a stream.</summary>
    public void CopyTo(Entry file, Stream to)
    {
        var parts = new List<Entry> { file };
        parts.AddRange(_pieces[(uint)file.Row].OrderBy(p => p.Offset));
        long left = file.Length, block = 0;
        var buffer = new byte[256 * CardSource.BlockSize];
        foreach (var part in parts)
        {
            if (left == 0) break;
            if (part != file && part.Offset != block) break;
            for (long done = 0; done < part.Count && left > 0;)
            {
                int n = (int)Math.Min(Math.Min(part.Count - done, 256), (left + CardSource.BlockSize - 1) / CardSource.BlockSize);
                var b = buffer.AsSpan(0, n * CardSource.BlockSize);
                _card.Read(part.First + done, b);
                int bytes = (int)Math.Min(left, b.Length);
                to.Write(b[..bytes]);
                left -= bytes;
                done += n;
                block += n;
            }
        }
        if (left > 0) throw new IOException($"{file.Name}: the last {left} bytes have no blocks on the card");
    }

    // ---- what a backup needs --------------------------------------------------------

    /// <summary>The blocks in use, in rising order, none twice.</summary>
    public List<BlockRange> UsedBlocks()
    {
        var used = new List<BlockRange> { new("volume", 0, 1) };
        foreach (var r in Ranges)
        {
            if (r.Name == "DATA") used.Add(r with { Count = Math.Clamp(DataEnd - r.First, 0, r.Count) });
            else if (r.Name == "DIR" && HasLog) used.Add(r with { Count = Unit + Math.Min(LogHead + 1, _logBlocks) });
            else if (r.Name == "DIR") used.Add(r with { Count = Math.Min(r.Count, Unit) });
            else used.Add(r);
        }
        foreach (var e in _rows.Values) used.Add(new BlockRange("files", e.First, e.Count));   // any that are elsewhere

        var merged = new List<BlockRange>();
        foreach (var r in used.OrderBy(r => r.First))
        {
            long first = r.First, end = Math.Min(r.End, _card.Blocks);
            if (merged.Count > 0 && first <= merged[^1].End)
            {
                var last = merged[^1];
                merged[^1] = last with { Count = Math.Max(last.End, end) - last.First };
            }
            else if (end > first) merged.Add(new BlockRange("", first, end - first));
        }
        return merged;
    }
}

/// <summary>The kinds and formats of files: KIND-NAME and FORMATS of forth/source/file.fb.</summary>
public static class Kinds
{
    public static string Name(byte kind) => kind switch
    {
        0 => "source", 1 => "part", 2 => "app", 3 => "dir", 4 => "doc",
        16 => "text", 17 => "image", 18 => "sound", 19 => "video", 20 => "font", 21 => "binary", _ => "?",
    };

    public static string FormatName(byte kind, byte format) => (kind, format) switch
    {
        (2, 0) => "FB", (0 or 1 or 2 or 4, 1) => "SCM",
        (16, 1) => "TXT", (16, 2) => "UTF8", (16, 3) => "MD", (16, 4) => "DOC", (16, 5) => "DOCX",
        (16, 6) => "PDF", (16, 7) => "HTML", (16, 8) => "CSV", (16, 9) => "RTF",
        (17, 1) => "PIX", (17, 2) => "BMP", (17, 3) => "PNG", (17, 4) => "JPEG", (17, 5) => "GIF",
        (18, 1) => "PCM", (18, 2) => "WAV", (18, 3) => "MP3",
        (19, 1) => "VID", (19, 2) => "AVI", (19, 3) => "MP4",
        (20, 1) => "FNT", (21, 1) => "IMG", (21, 2) => "BIN",
        (_, 0) => "-", _ => "?",
    };
}
