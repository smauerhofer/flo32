using System.Buffers.Binary;
using System.IO.Compression;
using System.Text;
using Flo32.Card;

namespace Flo32.Tests;

/// <summary>
/// flo32card on cards made here, block by block as forth/source/file.fb writes them
/// (LOG-WRITE, LOG-REC, CHECKPOINT).
/// </summary>
public sealed class CardTests : IDisposable
{
    private const int B = 4096;
    private const int Dir = 2048, LogFirst = Dir + 1024, LogBlocks = 32, Data = 4096, DataCount = 4096;
    private const uint LogId = 0x1234567;

    private readonly string _tmp = Directory.CreateTempSubdirectory("flo32card").FullName;
    private readonly byte[] _card = new byte[(Data + DataCount) * B];
    private uint _seq, _checkpoint, _high = Data;

    public void Dispose() => Directory.Delete(_tmp, true);

    private static void Put(Span<byte> b, int at, uint x) => BinaryPrimitives.WriteUInt32LittleEndian(b[at..], x);
    private Span<byte> Block(long n, int count = 1) => _card.AsSpan((int)n * B, count * B);

    private void MakeVolume()
    {
        var b = Block(0);
        Put(b, 0, 0x900DCA4D);
        Put(b, 4, 2);
        Encoding.Latin1.GetBytes("test card".PadRight(32)).CopyTo(b[16..]);
        Put(b, 48, LogId);
        int at = 64;
        foreach (var (name, first, n) in new[] { ("BOOT", 1, 255), ("FONTS", 256, 256), ("SYSTEM", 512, 512),
                     ("SOURCE", 1024, 1024), ("DIR", Dir, 1024 + LogBlocks), ("DATA", Data, DataCount) })
        {
            Encoding.Latin1.GetBytes(name.PadRight(8)).CopyTo(b[at..]);
            Put(b, at + 8, (uint)first);
            Put(b, at + 12, (uint)n);
            at += 16;
        }
    }

    private static byte[] Rec(int row, string name, int up = 0, uint first = 0, uint count = 0, uint length = 0,
        byte kind = 16, byte format = 1, byte state = 1, uint serial = 0, uint offset = 0, uint more = 0, uint time = 86400)
    {
        var r = new byte[128];
        Put(r, 0, serial == 0 ? (uint)row + 100 : serial);
        Put(r, 4, (uint)up); Put(r, 8, first); Put(r, 12, count); Put(r, 16, length); Put(r, 20, time);
        r[24] = kind; r[25] = format; r[27] = state;
        Put(r, 36, offset); Put(r, 40, more); Put(r, 44, (uint)row);
        r[64] = (byte)name.Length;
        Encoding.Latin1.GetBytes(name).CopyTo(r, 65);
        return r;
    }

    private static readonly byte[] RootRec = Rec(0, "/", kind: 3);

    private void Log(uint type, params byte[][] records)
    {
        var b = Block(LogFirst + _seq % LogBlocks);
        b.Clear();
        if (type == 3) _checkpoint = _seq;
        Put(b, 0, 0x900D106B); Put(b, 4, LogId); Put(b, 8, _seq); Put(b, 12, type); Put(b, 16, _checkpoint);
        Put(b, 20, (uint)records.Length); Put(b, 32, _high);
        for (int i = 0; i < records.Length; i++) records[i].CopyTo(b[(64 + i * 128)..]);
        Put(b, 28, Crc32.Of(b));
        _seq++;
    }

    private byte[] Bytes(uint first, int count, int length, int seed)
    {
        var data = new byte[length];
        new Random(seed).NextBytes(data);
        data.CopyTo(Block(first, count));
        _high = Math.Max(_high, first + (uint)count);
        return data;
    }

    private string Save(string name = "card.img")
    {
        var path = Path.Combine(_tmp, name);
        File.WriteAllBytes(path, _card);
        return path;
    }

    private static (int Code, string Out, string Err) Run(params string[] args)
    {
        var o = new StringWriter();
        var e = new StringWriter();
        try { return (Card.Program.Run(args, o, e), o.ToString(), e.ToString()); }
        catch (CardException ex) { return (1, o.ToString(), ex.Message); }
    }

    private static string[] Names(string image)
    {
        using var s = new ImageSource(image);
        return new Volume(s).Files.Select(f => f.Name).ToArray();
    }

    [Fact]
    public void TheCrcIsZlibs() => Assert.Equal(0xCBF43926u, Crc32.Of("123456789"u8));

    [Fact]
    public void GetsFilesDirectoriesAndPieces()
    {
        MakeVolume();
        var a = Bytes(Data, 3, 2 * B + 5, 1);
        var big1 = Bytes(Data + 10, 300, 300 * B, 2);                  // more than one read of 256 blocks
        var big2 = Bytes(Data + 400, 2, B + 9, 3);
        Log(3, RootRec,
            Rec(1, "Games", kind: 3), Rec(2, "a.txt", 1, Data, 3, 2 * B + 5),
            Rec(3, "big.bin", 0, Data + 10, 300, 301 * B + 9, kind: 21, format: 2, more: 1, serial: 77),
            Rec(4, "", 3, Data + 400, 2, kind: 255, serial: 77, offset: 300),
            Rec(5, "", 3, Data + 500, 2, kind: 255, serial: 76, offset: 302),   // of an older file: not a piece
            Rec(6, "empty", 1));
        var image = Save();
        var to = Path.Combine(_tmp, "out");
        var r = Run("get", "-c", image, "-o", to, ".");
        Assert.Equal((0, ""), (r.Code, r.Err));
        Assert.Equal(a, File.ReadAllBytes(Path.Combine(to, "Games", "a.txt")));
        Assert.Equal(new DateTime(2020, 1, 2), File.GetLastWriteTime(Path.Combine(to, "Games", "a.txt")));
        Assert.Equal([.. big1, .. big2], File.ReadAllBytes(Path.Combine(to, "big.bin")));
        Assert.Empty(File.ReadAllBytes(Path.Combine(to, "Games", "empty")));

        var again = Run("get", "-c", image, "-o", to, "games/A.TXT");     // one file: into the directory itself
        Assert.Equal(0, again.Code);
        Assert.Equal(a, File.ReadAllBytes(Path.Combine(to, "a.txt")));
        Assert.Equal(1, Run("get", "-c", image, "-o", to, "games/a.txt").Code);        // there already
        Assert.Equal(0, Run("get", "-f", "-c", image, "-o", to, "games/a.txt").Code);
        Assert.Equal(1, Run("get", "-c", image, "-o", to, "games/b.txt").Code);        // not on the card
        Assert.Equal(2, Run("get", "-c", image, "C:/Program Files/Git/games").Code);
    }

    [Fact]
    public void ListsAsDir()
    {
        MakeVolume();
        Log(3, RootRec, Rec(1, "sub", kind: 3), Rec(2, "b.pix", 1, Data, 1, 10, kind: 17));
        var r = Run("ls", "-r", "-c", Save());
        Assert.Contains("/sub", r.Out);
        Assert.Matches(@"b\.pix +image PIX +10  2020-01-02 00:00", r.Out);
        Assert.Contains("test card", Run("info", "-c", Path.Combine(_tmp, "card.img")).Out);
    }

    [Theory]
    [InlineData(1)]
    [InlineData(31)]
    [InlineData(32)]
    [InlineData(33)]
    [InlineData(50)]
    [InlineData(64)]
    [InlineData(100)]
    public void FindsTheEndOfTheLogWhereverItIs(int blocks)
    {
        MakeVolume();
        Log(3, RootRec);
        for (int i = 1; i < blocks; i++)
            if (i % 10 == 0) Log(3, RootRec, Rec(1, $"f{i}")); else Log(1, Rec(1, $"f{i}"));
        Assert.Equal(blocks == 1 ? [] : new[] { $"f{blocks - 1}" }, Names(Save()));
    }

    [Fact]
    public void ChangesDeletionsAndDamage()
    {
        MakeVolume();
        Log(3, RootRec, Rec(1, "one"), Rec(2, "two"));
        Log(1, Rec(1, "one", state: 0), Rec(3, "three"));
        Log(1, Rec(2, "deux"));
        Log(1, Rec(4, "four"));
        Assert.Equal(["deux", "three", "four"], Names(Save()));

        Block(LogFirst + 2)[70] ^= 1;                                  // one bit of the third
        using (var s = new ImageSource(Save("bad.img")))
        {
            var v = new Volume(s);
            Assert.Equal(1, v.BadLogBlocks);
            Assert.Equal(["two", "three", "four"], v.Files.Select(f => f.Name));
        }

        _seq--;                                                        // the last one was cut off
        Block(LogFirst + 3)[3000] ^= 1;
        Block(LogFirst + 2)[70] ^= 1;
        Assert.Equal(["deux", "three"], Names(Save("cut.img")));
    }

    [Fact]
    public void ABackupStandsInForTheCard()
    {
        MakeVolume();
        var boot = Bytes(1, 2, 2 * B, 5);
        var a = Bytes(Data, 3, 3 * B, 6);
        var far = Bytes(Data + 1500, 2, 2 * B, 7);
        _high = Data + 1502;
        Log(3, RootRec, Rec(1, "a", 0, Data, 3, 3 * B), Rec(2, "far", 0, Data + 1500, 2, 2 * B));
        Bytes(Data + 3000, 1, B, 8);                                   // behind the last file: not in use
        var image = Save();
        var zip = Path.Combine(_tmp, "b.zip");
        var r = Run("backup", "-c", image, zip);
        Assert.Equal((0, ""), (r.Code, r.Err));
        Assert.Equal(1, Run("backup", "-c", image, zip).Code);         // not over another one

        using (var s = new BackupSource(zip))
        {
            Assert.Equal(_card.Length / B, s.Blocks);
            for (int n = 0; n < s.Blocks; n++)
                if (n != Data + 3000) Assert.True(Block(n).SequenceEqual(s.ReadBlock(n)), $"block {n}");
            Assert.All(s.ReadBlock(Data + 3000), b => Assert.Equal(0, b));
            var both = new byte[2 * B];
            s.Read(1023, both);                                        // over the end of a chunk
            Assert.True(Block(1023, 2).SequenceEqual(both));
        }
        var to = Path.Combine(_tmp, "back");
        Assert.Equal(0, Run("get", "-c", zip, "-o", to, ".").Code);
        Assert.Equal(a, File.ReadAllBytes(Path.Combine(to, "a")));
        Assert.Equal(far, File.ReadAllBytes(Path.Combine(to, "far")));
        Assert.Equal(boot, _card.AsSpan(B, 2 * B).ToArray());

        // a byte of the packed data changed
        string victim;
        using (var z = ZipFile.OpenRead(zip)) victim = z.Entries.First(e => e.FullName.EndsWith($"{Data:D10}.bin")).FullName;
        var raw = File.ReadAllBytes(zip);
        int name = raw.AsSpan().IndexOf(Encoding.ASCII.GetBytes(victim));
        raw[name + victim.Length + 5000] ^= 0x10;
        File.WriteAllBytes(zip, raw);
        using var broken = new BackupSource(zip);
        Assert.Throws<IOException>(() => broken.Verify());
    }

    // ---- restore: onto image files in the temporary directory only, never a drive -----

    private (int Code, string Out, string Err) RestoreTo(string zip, string card, string? answer)
    {
        Assert.StartsWith(_tmp, card);
        var o = new StringWriter();
        var e = new StringWriter();
        try { return (Card.Program.Run(["restore", zip, "-c", card], o, e, new StringReader(answer ?? "")), o.ToString(), e.ToString()); }
        catch (CardException ex) { return (1, o.ToString(), ex.Message); }
    }

    /// <summary>A card with two files, its backup; what the files hold.</summary>
    private (string Zip, byte[] A, byte[] Far) MakeBackup()
    {
        MakeVolume();
        Bytes(1, 2, 2 * B, 5);
        var a = Bytes(Data, 3, 3 * B, 6);
        var far = Bytes(Data + 1500, 2, 2 * B, 7);
        Log(3, RootRec, Rec(1, "a", 0, Data, 3, 3 * B), Rec(2, "far", 0, Data + 1500, 2, 2 * B));
        Log(1, Rec(3, "none"));
        var zip = Path.Combine(_tmp, "r.zip");
        Assert.Equal(0, Run("backup", "-c", Save(), zip).Code);
        return (zip, a, far);
    }

    private string Junk(int blocks)
    {
        var path = Path.Combine(_tmp, $"junk{blocks}.img");
        var data = new byte[blocks * B];
        new Random(99).NextBytes(data);
        File.WriteAllBytes(path, data);
        return path;
    }

    [Theory]
    [InlineData(Data + DataCount)]          // as large
    [InlineData(Data + DataCount + 1000)]   // larger
    [InlineData(Data + 1502)]               // just enough
    public void ARestoredCardIsAsTheOldOne(int blocks)
    {
        var (zip, a, far) = MakeBackup();
        var card = Junk(blocks);
        var r = RestoreTo(zip, card, "yes");
        Assert.Equal((0, ""), (r.Code, r.Err));
        var to = Path.Combine(_tmp, "back");
        Assert.Equal(1, Run("get", "-c", card, "-o", to, "nothere").Code);
        Assert.Equal(0, Run("get", "-c", card, "-o", to, ".").Code);
        Assert.Equal(a, File.ReadAllBytes(Path.Combine(to, "a")));
        Assert.Equal(far, File.ReadAllBytes(Path.Combine(to, "far")));
        using var s = new ImageSource(card);
        var v = new Volume(s);
        Assert.Equal(blocks, v.Range("DATA")!.End);
        Assert.NotEqual(LogId, v.LogId);
        Assert.Equal(0, v.BadLogBlocks);
        for (int n = 1; n < LogFirst; n++)                             // BOOT .. SOURCE, the zeros too
            Assert.True(Block(n).SequenceEqual(s.ReadBlock(n)), $"block {n}");
    }

    /// <summary>A backup of forth/tools/backup.py: the blocks of "far" were left out.</summary>
    [Fact]
    public void ABackupWithoutTheContentsOfAFile()
    {
        var (zip, a, far) = MakeBackup();
        var whole = Save("whole.img");
        using (var z = ZipFile.Open(zip, ZipArchiveMode.Update))
        {
            string info;
            using (var r = new StreamReader(z.GetEntry("card.txt")!.Open())) info = r.ReadToEnd();
            z.GetEntry("card.txt")!.Delete();
            using var w = new StreamWriter(z.CreateEntry("card.txt").Open());
            w.Write(info + $"missing: {Data + 3} .. {Data + 1501}\n");
        }
        Assert.Contains("far", Run("ls", "-c", zip).Out);
        var to = Path.Combine(_tmp, "back");
        Assert.Equal(0, Run("get", "-c", zip, "-o", to, "a").Code);
        Assert.Equal(a, File.ReadAllBytes(Path.Combine(to, "a")));
        var e = Record.Exception(() => Assert.NotEqual(0, Run("get", "-c", zip, "-o", to, "far").Code));
        Assert.True(e is null or IOException);
        Assert.False(File.Exists(Path.Combine(to, "far")));             // no file of zeros
        Assert.Throws<CardException>(() => Card.Program.Run(["backup", "-c", zip, Path.Combine(_tmp, "two.zip")],
            TextWriter.Null, TextWriter.Null, TextReader.Null));

        var res = RestoreTo(zip, whole, "yes");                         // onto its own card: far stays
        Assert.Equal(0, res.Code);
        Assert.Contains("NOT COMPLETE: 1 files", res.Out);
        Assert.Equal(0, Run("get", "-c", whole, "-o", Path.Combine(_tmp, "all"), ".").Code);
        Assert.Equal(far, File.ReadAllBytes(Path.Combine(_tmp, "all", "far")));
        Assert.Equal(a, File.ReadAllBytes(Path.Combine(_tmp, "all", "a")));
    }

    [Fact]
    public void AnOlderBackupOntoTheSameCard()
    {
        var (zip, _, _) = MakeBackup();
        for (int i = 0; i < 9; i++) Log(1, Rec(4 + i, $"later{i}"));    // the card was used on
        var card = Save("used.img");
        Assert.Equal(12, Names(card).Length);
        var r = RestoreTo(zip, card, "yes");
        Assert.Contains("THE FLO32 CARD \"test card\", 12 files", r.Out);
        Assert.Equal(0, r.Code);
        Assert.Equal(["a", "far", "none"], Names(card));               // the later log is void
        Assert.Equal(0, RestoreTo(zip, card, "yes").Code);             // and once more over it
        Assert.Equal(["a", "far", "none"], Names(card));
    }

    [Theory]
    [InlineData("no")]
    [InlineData("")]
    [InlineData(null)]
    public void WithoutAYesNothingIsWritten(string? answer)
    {
        var (zip, _, _) = MakeBackup();
        var card = Junk(Data + DataCount);
        var before = File.ReadAllBytes(card);
        var r = RestoreTo(zip, card, answer);
        Assert.Equal(1, r.Code);
        Assert.Contains("nothing was written", r.Out);
        Assert.Equal(before, File.ReadAllBytes(card));
    }

    [Fact]
    public void WhatIsNotRestored()
    {
        var (zip, _, _) = MakeBackup();
        var small = Junk(Data + 1501);
        var before = File.ReadAllBytes(small);
        Assert.Contains("too small", RestoreTo(zip, small, "yes").Err);
        Assert.Equal(before, File.ReadAllBytes(small));
        Assert.Equal(2, Run("restore", zip).Code);                     // no card named
        Assert.Contains("not into a .zip", RestoreTo(zip, zip, "yes").Err);
        Assert.Contains("no such file", RestoreTo(zip, Path.Combine(_tmp, "none.img"), "yes").Err);

        // a damaged backup: found before anything is asked or written
        var raw = File.ReadAllBytes(zip);
        int name = raw.AsSpan().IndexOf(Encoding.ASCII.GetBytes($"{Data:D10}.bin"));
        raw[name + 5000] ^= 0x10;
        File.WriteAllBytes(zip, raw);
        var card = Junk(Data + DataCount);
        before = File.ReadAllBytes(card);
        Assert.Throws<IOException>(() => RestoreTo(zip, card, "yes"));
        Assert.Equal(before, File.ReadAllBytes(card));
    }

    /// <summary>Drives that are only described here; none is opened.</summary>
    [Theory]
    [InlineData("NVMe", false, 1L << 40, "is a disk of the PC")]
    [InlineData("SATA", false, 1L << 39, "is a disk of the PC")]
    [InlineData("USB", true, 0L, "no card in it")]
    [InlineData("USB", false, 8L << 40, "no SD card is so large")]
    public void DrivesThatAreNoCardAreRefused(string bus, bool removable, long size, string why)
    {
        var ex = Assert.Throws<CardException>(() =>
            Card.Program.RefuseOtherDrives(new DriveInfo32(9999, "a drive", bus, removable, size), "b.zip"));
        Assert.Contains(why, ex.Message);
    }

    /// <summary>A card, in memory, that does not keep a block as it was written.</summary>
    private sealed class BadCard(int blocks, long broken) : WritableCard
    {
        private readonly byte[] _b = new byte[blocks * BlockSize];
        public override string Name => "bad";
        public override long Blocks => blocks;
        protected override void ReadBlocks(long n, Span<byte> to) => _b.AsSpan((int)n * BlockSize, to.Length).CopyTo(to);
        protected override void WriteBlocks(long n, ReadOnlySpan<byte> data)
        {
            data.CopyTo(_b.AsSpan((int)n * BlockSize));
            if (n <= broken && broken < n + data.Length / BlockSize) _b[broken * BlockSize + 9] ^= 1;
        }
        public override void Flush() { }
    }

    [Fact]
    public void ABadCardIsFound()
    {
        var (zip, _, _) = MakeBackup();
        using var from = new BackupSource(zip);
        var bad = new BadCard(Data + DataCount, Data + 1);
        Assert.Throws<IOException>(() => new Restore(from, new Volume(from), bad).Run(_ => (_, _) => { }));
        Assert.False(Volume.IsVolume(bad));                            // it is left without a volume block
    }

    [Fact]
    public void AFileWithoutItsBlocksIsNotCopied()
    {
        MakeVolume();
        Log(3, RootRec, Rec(1, "short", 0, Data, 1, 3 * B), Rec(2, "outside", 0, 900000, 1, B), Rec(3, "good", 0, Data, 1, 4));
        var to = Path.Combine(_tmp, "out");
        var r = Run("get", "-c", Save(), "-o", to, ".");
        Assert.Equal(1, r.Code);
        Assert.Equal(["good"], Directory.GetFiles(to).Select(Path.GetFileName));
    }

    [Theory]
    [InlineData("a:b?", "a_b_")]
    [InlineData("..", "._")]
    [InlineData("x/..\\y", "x_.._y")]
    [InlineData("com1.txt", "_com1.txt")]
    [InlineData("nul", "_nul")]
    [InlineData("Grüße.txt", "Grüße.txt")]
    public void NamesFitForThePc(string name, string expected) => Assert.Equal(expected, Card.Program.PcName(name));

    [Fact]
    public void AnotherDiskIsRefused()
    {
        var r = Run("info", "-c", Save());
        Assert.Equal(1, r.Code);
        Assert.Contains("no flo32 card", r.Err);
    }
}
