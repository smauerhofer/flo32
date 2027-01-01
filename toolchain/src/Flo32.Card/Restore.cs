using System.Buffers.Binary;

namespace Flo32.Card;

/// <summary>
/// A backup onto a card. What is written is the backup's blocks but for two things: the
/// range DATA goes to the end of this card, and the log of the files gets a new number.
/// The new number makes void what a log written on this card before has left behind the
/// end of the restored one: MOUNT would go on into it, were the number the same.
/// </summary>
public sealed class Restore
{
    private const int B = CardSource.BlockSize;

    private readonly CardSource _from;
    private readonly WritableCard _to;
    private readonly Volume _volume;
    private readonly uint _oldLog, _newLog;
    private readonly byte[] _block0;
    private readonly List<BlockRange> _missing;

    public Restore(CardSource from, Volume volume, WritableCard to)
    {
        _from = from;
        _missing = (from as BackupSource)?.Missing ?? [];
        _to = to;
        _volume = volume;
        _oldLog = volume.LogId;
        do { _newLog = (uint)Random.Shared.NextInt64(1, uint.MaxValue); } while (_newLog == _oldLog);
        CheckRoom(volume, to.Blocks, to.Name);
        _block0 = NewBlock0();
    }

    /// <summary>All blocks in use must fit, and all ranges but DATA, which can be shorter.</summary>
    public static void CheckRoom(Volume volume, long blocks, string name)
    {
        long needs = Math.Max(volume.DataEnd, volume.UsedBlocks().Max(r => r.End));
        needs = Math.Max(needs, volume.Ranges.Where(r => r.Name != "DATA").Max(r => r.End));
        if (needs > blocks)
            throw new CardException($"{name}: too small, {blocks * B >> 20} MB; the backup needs {(needs * B >> 20) + 1} MB");
    }

    private byte[] NewBlock0()
    {
        var b = _from.ReadBlock(0);
        if (_volume.HasLog) BinaryPrimitives.WriteUInt32LittleEndian(b.AsSpan(48), _newLog);
        int i = _volume.Ranges.FindIndex(r => r.Name == "DATA");
        if (i >= 0)
        {
            var data = _volume.Ranges[i];
            // up to the card's end, where it went there; else as it was, if there is room
            bool last = data.End >= _from.Blocks && _volume.Ranges.All(r => r.First <= data.First);
            long end = last ? _to.Blocks : Math.Min(data.End, _to.Blocks);
            BinaryPrimitives.WriteUInt32LittleEndian(b.AsSpan(64 + 16 * i + 12), (uint)Math.Max(end - data.First, 0));
        }
        return b;
    }

    /// <summary>What belongs at the blocks from first on (block 0 is not asked for).</summary>
    private void Wanted(long first, Span<byte> buffer)
    {
        _from.Read(first, buffer);
        if (!_volume.HasLog) return;
        long lo = Math.Max(first, _volume.LogFirst);
        long hi = Math.Min(first + buffer.Length / B, _volume.LogFirst + _volume.LogBlocks);
        for (long n = lo; n < hi; n++)
        {
            var b = buffer.Slice((int)(n - first) * B, B);
            if (Volume.Word(b, 0) != Volume.LogMagic || Volume.Word(b, 4) != _oldLog) continue;
            uint crc = Volume.Word(b, 28);
            b.Slice(28, 4).Clear();
            bool right = Crc32.Of(b) == crc;
            if (right)
            {
                BinaryPrimitives.WriteUInt32LittleEndian(b[4..], _newLog);
                crc = Crc32.Of(b);
            }
            BinaryPrimitives.WriteUInt32LittleEndian(b[28..], crc);      // a damaged one stays so
        }
    }

    /// <summary>
    /// Writes, reads what was written again, and writes block 0 as the last: a card that
    /// is not complete has none. Blocks that are right already are not written. Returns
    /// how many blocks were.
    /// </summary>
    public long Run(Func<string, Action<long, long>> progress)
    {
        var pieces = new List<(long First, int Count)>();
        foreach (var r in _volume.UsedBlocks())
            for (long n = Math.Max(r.First, 1); n < r.End;)
            {
                // what the backup does not have stays as it is on the card
                if (_missing.Find(m => m.First <= n && n < m.End) is { } gap) { n = gap.End; continue; }
                long end = _missing.Where(m => m.First > n).Select(m => m.First).Append(r.End).Min();
                int count = (int)Math.Min(Math.Min(end, r.End) - n, BackupSource.ChunkBlocks - n % BackupSource.ChunkBlocks);
                pieces.Add((n, count));
                n += count;
            }
        var want = new byte[BackupSource.ChunkBlocks * B];
        var have = new byte[want.Length];
        long total = pieces.Sum(p => (long)p.Count), done = 0;

        _to.Write(0, new byte[B]);
        _to.Flush();
        var written = new List<(long First, int Count)>();
        var step = progress("writing");
        foreach (var (first, count) in pieces)
        {
            var w = want.AsSpan(0, count * B);
            Wanted(first, w);
            if (!Same(first, w, have))
            {
                _to.Write(first, w);
                written.Add((first, count));
            }
            step(done += count, total);
        }
        _to.Flush();

        total = written.Sum(p => (long)p.Count);
        done = 0;
        step = progress("checking");
        foreach (var (first, count) in written)
        {
            var w = want.AsSpan(0, count * B);
            Wanted(first, w);
            if (!Same(first, w, have))
                throw new IOException($"{_to.Name}: the blocks {first} .. {first + count - 1} do not read back as they were written: a bad card?");
            step(done += count, total);
        }
        _to.Write(0, _block0);
        _to.Flush();
        if (!_to.ReadBlock(0).AsSpan().SequenceEqual(_block0))
            throw new IOException($"{_to.Name}: block 0 does not read back as it was written: a bad card?");
        return total + 1;
    }

    private bool Same(long first, ReadOnlySpan<byte> wanted, byte[] have)
    {
        var h = have.AsSpan(0, wanted.Length);
        try { _to.Read(first, h); }
        catch (IOException) { return false; }
        return h.SequenceEqual(wanted);
    }
}
