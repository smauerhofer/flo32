using System.Globalization;

namespace Flo32.Card;

public static class Program
{
    private const string Usage = """
        flo32card - reads the SD card of the flo32 on the PC, and puts a backup onto one.

        usage: flo32card drives                    the drives of the PC, which may be the card
               flo32card info                      the card: its name, its ranges, how full
               flo32card ls [-r] [path]            the files (-r: of all directories)
               flo32card get [-o dir] path ...     files or whole directories onto the PC
               flo32card backup file.zip           everything in use into one file
               flo32card restore file.zip -c <card>   a backup onto a card: WHAT IS ON THE
                                                   CARD IS LOST; it is shown, then asked

          -c <card>        the card: the number of the drive (drives), its letter (E:), a
                           backup (.zip) or an image file. Without it: the drive that has
                           a flo32 card in it (restore: it must be given)
          -o <dir>         get: where the files go (default: here)
          -f, --force      write over files that are there already
          -h, --help       show this help
          --version        show the version

        A path begins at the root of the card; leave out the / in front of it: the MINGW64
        shell would make a Windows path of it. All of the card: flo32card get .
        Reading a card needs a shell started with "Run as administrator". Windows does
        not know the card and wants to format it: answer Cancel.

        """;

    public static int Main(string[] args)
    {
        try { return Run(args, Console.Out, Console.Error, Console.In); }
        catch (Exception ex) when (ex is CardException or IOException or UnauthorizedAccessException or InvalidDataException)
        {
            Console.Error.WriteLine($"flo32card: error: {ex.Message}");
            return 1;
        }
    }

    public static int Run(string[] args, TextWriter stdout, TextWriter stderr, TextReader? stdin = null)
    {
        string? card = null, output = null;
        bool recursive = false, force = false;
        var words = new List<string>();
        for (int i = 0; i < args.Length; i++)
        {
            var a = args[i];
            switch (a)
            {
                case "-h" or "--help" or "/?": stdout.Write(Usage); return 0;
                case "--version":
                    stdout.WriteLine($"flo32card {typeof(Program).Assembly.GetName().Version}");
                    return 0;
                case "-c" or "-o":
                    if (++i == args.Length) return Wrong($"{a} needs a value");
                    if (a == "-c") card = args[i]; else output = args[i];
                    break;
                case "-r": recursive = true; break;
                case "-f" or "--force": force = true; break;
                default:
                    if (a.StartsWith('-')) return Wrong($"unknown option {a}");
                    words.Add(a);
                    break;
            }
        }
        if (words.Count == 0) { stderr.Write(Usage); return 2; }
        var command = words[0];
        var paths = words.Skip(1).ToList();

        switch (command)
        {
            case "drives" when paths.Count == 0: Drives(stdout); return 0;
            case "info" when paths.Count == 0:
            case "ls" when paths.Count <= 1:
            case "get" when paths.Count >= 1:
            case "backup" when paths.Count == 1: break;
            case "restore" when paths.Count == 1:
                if (card == null) return Wrong("restore: onto which card? -c and the number of its drive (flo32card drives)");
                return RestoreCard(paths[0], card, stdout, stderr, stdin ?? TextReader.Null);
            case "drives" or "info" or "ls" or "backup" or "restore": return Wrong($"{command}: too many or too few names");
            case "get": return Wrong("get: which files? (all: flo32card get .)");
            default: return Wrong($"unknown command {command}");
        }
        if (command is "ls" or "get")
            foreach (var p in paths)
                if (p.Length > 1 && p[1] == ':')
                    return Wrong($"{p}: not a path on the card (the shell changes one that begins with /: leave the / out)");

        using var source = OpenCard(card);
        var volume = new Volume(source);
        if (volume.BadLogBlocks > 0)
            stderr.WriteLine($"flo32card: warning: {volume.BadLogBlocks} damaged blocks in the log: files may be missing");
        if (!volume.HasLog && command is "ls" or "get")
            throw new CardException($"{source.Name}: no log of files on it yet (type DIR on the board once)");
        return command switch
        {
            "info" => Info(source, volume, stdout),
            "ls" => List(volume, paths.FirstOrDefault() ?? "", recursive, stdout),
            "get" => Get(volume, paths, output ?? ".", force, stdout, stderr),
            _ => Backup(source, volume, paths[0], force, stdout, stderr),
        };

        int Wrong(string message)
        {
            stderr.WriteLine($"flo32card: error: {message}");
            stderr.WriteLine("flo32card --help shows how it is used");
            return 2;
        }
    }

    // ---- which card -----------------------------------------------------------------

    private static CardSource OpenCard(string? card)
    {
        if (card == null) return FindCard();
        if (DriveNumber(card) is { } n) return new DriveSource(n);
        if (!File.Exists(card)) throw new CardException($"{card}: no such file (a drive: its number, or its letter with a colon)");
        return card.EndsWith(".zip", StringComparison.OrdinalIgnoreCase) ? new BackupSource(card) : new ImageSource(card);
    }

    /// <summary>The drive that is meant by its number or its letter; null: a file.</summary>
    private static int? DriveNumber(string card)
    {
        if (int.TryParse(card, NumberStyles.None, CultureInfo.InvariantCulture, out int n)) return n;
        return card.Length is 2 or 3 && char.IsAsciiLetter(card[0]) && card[1] == ':' && card[2..] is "" or "\\" or "/"
            ? DriveSource.NumberOf(card[0]) : null;
    }

    private static DriveSource FindCard()
    {
        var candidates = DriveSource.List().Where(d => d.MayBeCard && d.Size > 0).ToList();
        if (candidates.Count == 0)
            throw new CardException("no card found (is it in the reader? flo32card drives lists the drives; -c takes a backup or an image)");
        DriveSource? found = null;
        IOException? unreadable = null;
        foreach (var d in candidates)
        {
            DriveSource? source = null;
            try
            {
                source = new DriveSource(d.Number);
                if (Volume.IsVolume(source))
                {
                    if (found != null)
                    {
                        found.Dispose();
                        throw new CardException("more than one flo32 card: say which with -c (flo32card drives)");
                    }
                    found = source;
                    source = null;
                }
            }
            catch (IOException ex) { unreadable = ex; }
            finally { source?.Dispose(); }
        }
        return found ?? throw new CardException("no flo32 card in the drives "
            + string.Join(", ", candidates.Select(d => d.Number)) + (unreadable == null ? "" : $" ({unreadable.Message})"));
    }

    // ---- the commands ---------------------------------------------------------------

    private static void Drives(TextWriter o)
    {
        o.WriteLine("drive  bus     size       may be the card  model");
        foreach (var d in DriveSource.List())
            o.WriteLine($"{d.Number,5}  {d.Bus,-6}  {(d.Size == 0 ? "empty" : Size(d.Size)),-9}  {(d.MayBeCard && d.Size > 0 ? "yes" : "no"),-15}  {d.Model}");
    }

    private static int Info(CardSource card, Volume v, TextWriter o)
    {
        o.WriteLine($"{card.Name}: the flo32 card \"{v.Name}\", {Size(card.Blocks * CardSource.BlockSize)}");
        o.WriteLine($"startup block: {(v.Startup == 0 ? "none" : v.Startup)}");
        o.WriteLine();
        o.WriteLine("range     first block  last block  size");
        foreach (var r in v.Ranges)
            o.WriteLine($"{r.Name,-8}  {r.First,11}  {r.End - 1,10}  {Size(r.Count * CardSource.BlockSize)}");
        o.WriteLine();
        if (!v.HasLog) { o.WriteLine("no log of files on it yet"); return 0; }
        o.WriteLine($"{v.Files.Count()} files, {Size(v.Files.Sum(f => (long)f.Length))}, in {v.Directories.Count()} directories");
        if (v.Range("DATA") is { } data)
            o.WriteLine($"DATA: {Size((v.DataEnd - data.First) * CardSource.BlockSize)} given out (deleted files are in it), {Size((data.End - v.DataEnd) * CardSource.BlockSize)} free");
        o.WriteLine($"a backup reads {Size(v.UsedBlocks().Sum(r => r.Count) * CardSource.BlockSize)}");
        return 0;
    }

    private static int List(Volume v, string path, bool recursive, TextWriter o)
    {
        var at = v.Find(path);
        if (!at.IsDirectory) { Line(at); return 0; }
        ListDirectory(at, "/" + string.Join('/', path.Split('/', StringSplitOptions.RemoveEmptyEntries).Where(p => p != ".")), 0);
        return 0;

        void Line(Entry e)
        {
            var bytes = e.IsDirectory ? "" : e.Length.ToString(CultureInfo.InvariantCulture);
            var kind = Kinds.Name(e.Kind) + (e.IsDirectory ? "" : " " + Kinds.FormatName(e.Kind, e.Format));
            o.WriteLine($"{Shown(e.Name),-32}  {kind,-11}  {bytes,10}  {e.Written:yyyy-MM-dd HH:mm}".TrimEnd());
        }

        void ListDirectory(Entry d, string name, int depth)
        {
            if (depth > 0) o.WriteLine();
            o.WriteLine(Shown(name));
            var all = v.Children(d).ToList();
            foreach (var e in all) Line(e);
            if (!recursive || depth > 100) return;
            foreach (var e in all.Where(e => e.IsDirectory)) ListDirectory(e, name.TrimEnd('/') + "/" + e.Name, depth + 1);
        }
    }

    /// <summary>A name for the terminal: control characters could do anything there.</summary>
    private static string Shown(string s) => string.Concat(s.Select(c => char.IsControl(c) ? '?' : c));

    private static int Get(Volume v, List<string> paths, string output, bool force, TextWriter o, TextWriter e)
    {
        int files = 0, failed = 0;
        long bytes = 0;
        foreach (var path in paths)
        {
            var at = v.Find(path);
            if (at.Row == 0) GetAll(at, output, 0); else GetOne(at, output, 0);
        }
        o.WriteLine($"{files} files, {bytes} bytes" + (failed > 0 ? $"; {failed} NOT copied" : ""));
        return failed > 0 ? 1 : 0;

        void GetAll(Entry d, string to, int depth)
        {
            Directory.CreateDirectory(to);
            var taken = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var c in v.Children(d)) GetOne(c, to, depth, taken);
        }

        void GetOne(Entry c, string to, int depth, HashSet<string>? taken = null)
        {
            var name = PcName(c.Name);
            for (int n = 2; taken != null && !taken.Add(name); n++) name = $"{PcName(c.Name)}~{n}";
            var full = Path.Combine(to, name);
            if (c.IsDirectory)
            {
                if (depth < 100) GetAll(c, full, depth + 1);
                return;
            }
            try
            {
                Directory.CreateDirectory(to);
                WriteNew(full, force, s => v.CopyTo(c, s));
                if (c.Written is { } t) File.SetLastWriteTime(full, t);
                files++;
                bytes += c.Length;
                o.WriteLine(full);
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or CardException)
            {
                failed++;
                e.WriteLine($"flo32card: error: {ex.Message}");
            }
        }
    }

    /// <summary>A name as a file name of Windows: what is not allowed there becomes _.</summary>
    public static string PcName(string name)
    {
        var s = string.Concat(name.Select(c => c < 32 || "<>:\"/\\|?*".Contains(c) ? '_' : c));
        if (s.Length == 0) return "_";
        if (s[^1] is '.' or ' ') s = s[..^1] + "_";
        var stem = s.Split('.')[0].TrimEnd(' ').ToUpperInvariant();
        bool device = stem is "CON" or "PRN" or "AUX" or "NUL"
            || stem.Length == 4 && (stem.StartsWith("COM") || stem.StartsWith("LPT")) && char.IsAsciiDigit(stem[3]);
        return device ? "_" + s : s;
    }

    /// <summary>A file that is there complete or not at all: written beside it, then renamed.</summary>
    private static void WriteNew(string path, bool force, Action<Stream> write)
    {
        if (Directory.Exists(path)) throw new CardException($"{path}: there is a directory of this name");
        if (File.Exists(path) && !force) throw new CardException($"{path}: is there already (-f writes over it)");
        var part = path + ".part";
        if (File.Exists(part)) throw new CardException($"{part}: is there already; delete it if it is left over");
        try
        {
            using (var s = new FileStream(part, FileMode.CreateNew)) write(s);
            File.Move(part, path, force);
        }
        catch
        {
            File.Delete(part);
            throw;
        }
    }

    private static int Backup(CardSource card, Volume v, string path, bool force, TextWriter o, TextWriter e)
    {
        if (!path.EndsWith(".zip", StringComparison.OrdinalIgnoreCase)) path += ".zip";
        if (card is not DriveSource && Path.GetFullPath(card.Name) == Path.GetFullPath(path))
            throw new CardException($"{path}: is what is being read");
        if (card is BackupSource { Missing.Count: > 0 })
            throw new CardException($"{card.Name}: is not complete (card.txt), copy the file itself");
        List<long> bad = [];
        WriteNew(path, force, s => bad = BackupSource.Write(card, v, s, Progress(e, "reading")));
        using (var back = new BackupSource(path))
        {
            back.Verify(Progress(e, "checking"));
            var again = new Volume(back);
            if (again.LogHead != v.LogHead || again.AllRecords.Count() != v.AllRecords.Count())
                throw new IOException($"{path}: the backup does not have the same files as the card");
        }
        o.WriteLine($"{path}: {Size(new FileInfo(path).Length)}, {v.Files.Count()} files; read again and checked");
        if (bad.Count == 0) return 0;
        e.WriteLine($"flo32card: warning: {bad.Count} blocks could not be read, they are 0 in the backup (card.txt lists them)");
        return 1;
    }

    private static Action<long, long> Progress(TextWriter e, string what)
    {
        long last = -1;
        return (done, total) =>
        {
            long percent = total == 0 ? 100 : done * 100 / total;
            if (Console.IsErrorRedirected || percent == last) return;
            last = percent;
            e.Write($"\r{what} {percent} %   " + (percent == 100 ? "\n" : ""));
        };
    }

    // ---- restore: the only one that writes to a card --------------------------------

    private static int RestoreCard(string path, string card, TextWriter o, TextWriter e, TextReader i)
    {
        if (!File.Exists(path)) throw new CardException($"{path}: no such file");
        using var from = new BackupSource(path);
        var volume = new Volume(from);
        int? number = DriveNumber(card);
        string answer;
        if (number is { } n)
        {
            var drive = DriveSource.List().Find(d => d.Number == n) ?? throw new CardException($"drive {n}: there is no such drive");
            RefuseOtherDrives(drive, path);
            Restore.CheckRoom(volume, drive.Size / CardSource.BlockSize, $"drive {n}");
            o.WriteLine($"drive {n}: {Shown(drive.Model)}, {drive.Bus}, {Size(drive.Size)}");
            answer = card.TrimEnd('\\', '/');
        }
        else
        {
            if (!File.Exists(card)) throw new CardException($"{card}: no such file (a drive: its number, or its letter with a colon)");
            if (Path.GetFullPath(card) == Path.GetFullPath(path) || card.EndsWith(".zip", StringComparison.OrdinalIgnoreCase))
                throw new CardException($"{card}: a backup goes onto a card or into an image file, not into a .zip");
            Restore.CheckRoom(volume, new FileInfo(card).Length / CardSource.BlockSize, card);
            o.WriteLine($"image file {card}: {Size(new FileInfo(card).Length)}");
            answer = "yes";
        }
        o.WriteLine($"  on it now: {OnIt(number, card)}");
        o.WriteLine($"backup {path}, {File.GetLastWriteTime(path):yyyy-MM-dd HH:mm}:");
        o.WriteLine($"  the flo32 card \"{Shown(volume.Name)}\", {volume.Files.Count()} files, {Size(volume.UsedBlocks().Sum(r => r.Count) * CardSource.BlockSize)}");
        if (from.Unreadable > 0)
            o.WriteLine($"  {from.Unreadable} blocks of it could not be read when it was made (card.txt): they become 0");
        if (from.Missing.Count > 0)
        {
            int without = volume.AllRecords.Where(r => r.Count > 0 && from.Missing.Exists(m => m.First < (long)r.First + r.Count && r.First < m.End))
                .Select(r => r.Kind == Entry.KindPiece ? (int)r.Up : r.Row).Distinct().Count();
            o.WriteLine($"  IT IS NOT COMPLETE: {without} files have only their names in it. Their blocks stay as they are on the card:");
            o.WriteLine("  right on the card it was made from, rubbish on another one");
        }
        o.WriteLine("checking the backup first ...");
        from.Verify(Progress(e, "checking"));
        o.WriteLine();
        o.WriteLine($"ALL THAT IS ON {(number == null ? card : $"DRIVE {number}")} WILL BE LOST. This cannot be undone.");
        o.Write($"Type {answer} to go on, anything else to stop: ");
        o.Flush();
        if (!string.Equals(i.ReadLine()?.Trim(), answer, StringComparison.OrdinalIgnoreCase))
        {
            o.WriteLine();
            o.WriteLine("stopped, nothing was written");
            return 1;
        }

        using WritableCard to = number is { } m ? new DriveTarget(m) : new ImageTarget(card);
        var restore = new Restore(from, volume, to);             // throws when the card is too small
        long written;
        try { written = restore.Run(what => Progress(e, what)); }
        catch (IOException ex)
        {
            throw new IOException($"{ex.Message}\nThe card is not complete and has no volume block: restore it again, or take another one");
        }
        var now = new Volume(to);
        if (now.AllRecords.Count() != volume.AllRecords.Count() || now.LogHead != volume.LogHead)
            throw new IOException($"{to.Name}: it does not have the same files as the backup");
        o.WriteLine($"{to.Name}: restored, {now.Files.Count()} files; {Size(written * CardSource.BlockSize)} written, read again and right");
        if (number != null) o.WriteLine("Windows may want to format it: answer Cancel, and take the card out.");
        return 0;
    }

    /// <summary>Not a disk of the PC, nor the drive the backup or this program is on.</summary>
    public static void RefuseOtherDrives(DriveInfo32 d, string backup)
    {
        if (d.Size == 0) throw new CardException($"drive {d.Number}: there is no card in it");
        if (!d.MayBeCard) throw new CardException($"drive {d.Number}: {Shown(d.Model)} ({d.Bus}) is a disk of the PC, not a card");
        if (d.Size > 2L << 40) throw new CardException($"drive {d.Number}: {Size(d.Size)}, no SD card is so large");
        foreach (var path in new[] { Environment.SystemDirectory, Path.GetFullPath(backup), AppContext.BaseDirectory })
        {
            if (path.Length < 2 || path[1] != ':') continue;                     // a share
            int n;
            try { n = DriveSource.NumberOf(path[0]); }
            catch (Exception ex) when (ex is IOException or CardException) { continue; }
            if (n == d.Number) throw new CardException($"drive {n}: {path} is on it");
        }
    }

    /// <summary>What is on a drive or in an image, as far as it can be said.</summary>
    private static string OnIt(int? number, string card)
    {
        var what = new List<string>();
        try
        {
            using CardSource s = number is { } n ? new DriveSource(n) : new ImageSource(card);
            if (Volume.IsVolume(s))
                try
                {
                    var v = new Volume(s);
                    what.Add($"THE FLO32 CARD \"{Shown(v.Name)}\", {v.Files.Count()} files");
                }
                catch (CardException) { what.Add("A FLO32 CARD, its files cannot be read"); }
        }
        catch (IOException ex) { what.Add($"it cannot be read ({ex.Message})"); }
        if (number != null)
            foreach (var d in DriveInfo.GetDrives())
                try
                {
                    if (d.Name.Length < 2 || DriveSource.NumberOf(d.Name[0]) != number) continue;
                    what.Add(d.IsReady ? $"{d.Name[..2]} \"{Shown(d.VolumeLabel)}\" {d.DriveFormat}, {Size(d.TotalSize - d.TotalFreeSpace)} in use"
                                       : $"{d.Name[..2]} not formatted for Windows");
                }
                catch (Exception ex) when (ex is IOException or CardException or UnauthorizedAccessException) { /* not a disk */ }
        return what.Count == 0 ? "no flo32 card, nothing Windows knows" : string.Join("; ", what);
    }

    private static string Size(long bytes) => bytes switch
    {
        < 10_000 => $"{bytes} bytes",
        < 10L << 20 => $"{bytes >> 10} KB",
        < 10L << 30 => $"{bytes >> 20} MB",
        _ => $"{bytes >> 30} GB",
    };
}
