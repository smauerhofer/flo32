using System.Globalization;
using System.IO.Compression;

namespace Flo32.Card;

/// <summary>
/// A backup: a ZIP file with card.txt (what it is, the card's size) and the blocks in
/// use in chunks of 4 MB, blocks/NNNNNNNNNN.bin, named by their first block. A chunk that
/// is not there is all zeros. It can be used in place of the card.
/// </summary>
public sealed class BackupSource : CardSource
{
    public const string InfoName = "card.txt";
    public const int ChunkBlocks = 1024;

    private readonly ZipArchive _zip;
    private readonly string _path;
    private long _loaded = -1;
    private byte[]? _chunk;

    public BackupSource(string path)
    {
        _path = path;
        _zip = ZipFile.OpenRead(path);
        try
        {
            var info = _zip.GetEntry(InfoName) ?? throw new CardException($"{path}: no backup of a flo32 card");
            using var reader = new StreamReader(info.Open());
            var lines = reader.ReadToEnd().Split('\n');
            var line = lines.FirstOrDefault(l => l.StartsWith("blocks:", StringComparison.Ordinal));
            Unreadable = lines.Count(l => l.StartsWith("unreadable:", StringComparison.Ordinal));
            Blocks = long.TryParse(line?[7..], NumberStyles.Integer, CultureInfo.InvariantCulture, out var n)
                ? n : throw new CardException($"{path}: {InfoName} has no size");
            foreach (var l in lines.Where(l => l.StartsWith("missing:", StringComparison.Ordinal)))
            {
                var p = l[8..].Split("..");
                if (p.Length != 2 || !long.TryParse(p[0], NumberStyles.Integer, CultureInfo.InvariantCulture, out var lo)
                    || !long.TryParse(p[1], NumberStyles.Integer, CultureInfo.InvariantCulture, out var hi) || hi < lo)
                    throw new CardException($"{path}: {InfoName}: {l.Trim()}?");
                Missing.Add(new BlockRange("missing", lo, hi - lo + 1));
            }
        }
        catch { _zip.Dispose(); throw; }
    }

    public override string Name => _path;
    public override long Blocks { get; }

    /// <summary>Blocks that could not be read when it was made.</summary>
    public int Unreadable { get; }

    /// <summary>
    /// Blocks that were left out when it was made (forth/tools/backup.py, over the serial
    /// port): they are not known, so they are not zeros, and reading them is an error.
    /// </summary>
    public List<BlockRange> Missing { get; } = [];

    public static string ChunkName(long first) => $"blocks/{first:D10}.bin";

    protected override void ReadBlocks(long block, Span<byte> buffer)
    {
        long end = block + buffer.Length / BlockSize;
        if (Missing.Find(r => r.First < end && block < r.End) is { } m)
            throw new IOException($"{_path}: the blocks {m.First} .. {m.End - 1} were left out of this backup");
        while (buffer.Length > 0)
        {
            long first = block - block % ChunkBlocks;
            int at = (int)(block - first) * BlockSize;
            int part = Math.Min(buffer.Length, ChunkBlocks * BlockSize - at);
            if (_loaded != first) { _chunk = Load(first); _loaded = first; }
            if (_chunk == null) buffer[..part].Clear(); else _chunk.AsSpan(at, part).CopyTo(buffer);
            buffer = buffer[part..];
            block += part / BlockSize;
        }
    }

    private byte[]? Load(long first)
    {
        var entry = _zip.GetEntry(ChunkName(first));
        if (entry == null) return null;
        var data = new byte[ChunkBlocks * BlockSize];
        try
        {
            using var s = entry.Open();
            s.ReadExactly(data);
        }
        catch (Exception ex) when (ex is InvalidDataException or EndOfStreamException)
        { throw new IOException($"{_path}: {entry.FullName} is damaged"); }
        if (Crc32.Of(data) != entry.Crc32) throw new IOException($"{_path}: {entry.FullName} is damaged");
        return data;
    }

    /// <summary>Reads every chunk again: throws when one is damaged.</summary>
    public void Verify(Action<long, long>? progress = null)
    {
        var chunks = _zip.Entries.Where(e => e.FullName.StartsWith("blocks/", StringComparison.Ordinal)).ToList();
        for (int i = 0; i < chunks.Count; i++)
        {
            Load(long.Parse(Path.GetFileNameWithoutExtension(chunks[i].Name), CultureInfo.InvariantCulture));
            progress?.Invoke(i + 1, chunks.Count);
        }
    }

    public override void Dispose()
    {
        _zip.Dispose();
        base.Dispose();
    }

    /// <summary>
    /// The blocks in use of a card into a new ZIP file. Returns the blocks that could not
    /// be read (they are zeros in the backup).
    /// </summary>
    public static List<long> Write(CardSource card, Volume volume, Stream to, Action<long, long>? progress = null)
    {
        var bad = new List<long>();
        var used = volume.UsedBlocks();
        long total = used.Sum(r => r.Count), done = 0;
        var chunk = new byte[ChunkBlocks * BlockSize];
        using var zip = new ZipArchive(to, ZipArchiveMode.Create, leaveOpen: true);
        for (int i = 0; i < used.Count;)
        {
            long first = Math.Max(used[i].First, 0) / ChunkBlocks * ChunkBlocks;
            // all of the ranges that is in the chunks from this one on, up to a gap
            for (; i < used.Count && used[i].First < first + ChunkBlocks; first += ChunkBlocks)
            {
                Array.Clear(chunk);
                for (int k = i; k < used.Count && used[k].First < first + ChunkBlocks; k++)
                {
                    long lo = Math.Max(used[k].First, first), hi = Math.Min(used[k].End, first + ChunkBlocks);
                    if (hi <= lo) continue;
                    ReadWhatGoes(card, lo, chunk.AsSpan((int)(lo - first) * BlockSize, (int)(hi - lo) * BlockSize), bad);
                    done += hi - lo;
                }
                while (i < used.Count && used[i].End <= first + ChunkBlocks) i++;
                if (chunk.AsSpan().ContainsAnyExcept((byte)0))
                {
                    var entry = zip.CreateEntry(ChunkName(first), CompressionLevel.Fastest);
                    using var s = entry.Open();
                    s.Write(chunk);
                }
                progress?.Invoke(done, total);
            }
        }
        using (var info = new StreamWriter(zip.CreateEntry(InfoName).Open()))
        {
            info.NewLine = "\n";
            info.WriteLine("A backup of a flo32 SD card, made by flo32card. Each file in blocks/ is 4 MB of the");
            info.WriteLine("card, 1024 blocks of 4 KB, from the block in its name on; what is not there is 0.");
            info.WriteLine($"name: {volume.Name}");
            info.WriteLine($"blocks: {card.Blocks}");
            info.WriteLine($"made: {DateTime.Now:yyyy-MM-dd HH:mm:ss}");
            foreach (var r in used) info.WriteLine($"saved: {r.First} .. {r.End - 1}");
            foreach (var b in bad) info.WriteLine($"unreadable: {b}");
        }
        return bad;
    }

    private static void ReadWhatGoes(CardSource card, long block, Span<byte> buffer, List<long> bad)
    {
        try { card.Read(block, buffer); return; }
        catch (IOException) { /* one by one, to lose only what is damaged */ }
        for (int at = 0; at < buffer.Length; at += BlockSize, block++)
        {
            try { card.Read(block, buffer.Slice(at, BlockSize)); }
            catch (IOException) when (bad.Count < 1000)
            {
                buffer.Slice(at, BlockSize).Clear();
                bad.Add(block);
            }
        }
    }
}
