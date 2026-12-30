using System.Globalization;

namespace Flo32.Card;

public static class Program
{
    private const string Usage = """
        flo32card - reads the SD card of the flo32 on the PC. It never writes to the card.

        usage: flo32card drives                    the drives of the PC, which may be the card
               flo32card info                      the card: its name, its ranges, how full
               flo32card ls [-r] [path]            the files (-r: of all directories)
               flo32card get [-o dir] path ...     files or whole directories onto the PC
               flo32card backup file.zip           everything in use into one file

          -c <card>        the card: the number of the drive (drives), its letter (E:), a
                           backup (.zip) or an image file. Without it: the drive that has
                           a flo32 card in it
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
        try { return Run(args, Console.Out, Console.Error); }
        catch (Exception ex) when (ex is CardException or IOException or UnauthorizedAccessException or InvalidDataException)
        {
            Console.Error.WriteLine($"flo32card: error: {ex.Message}");
            return 1;
        }
    }

    public static int Run(string[] args, TextWriter stdout, TextWriter stderr)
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
            case "drives" or "info" or "ls" or "backup": return Wrong($"{command}: too many or too few names");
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
        if (int.TryParse(card, NumberStyles.None, CultureInfo.InvariantCulture, out int n)) return new DriveSource(n);
        if (card.Length is 2 or 3 && char.IsAsciiLetter(card[0]) && card[1] == ':' && card[2..] is "" or "\\" or "/")
            return new DriveSource(DriveSource.NumberOf(card[0]));
        if (!File.Exists(card)) throw new CardException($"{card}: no such file (a drive: its number, or its letter with a colon)");
        return card.EndsWith(".zip", StringComparison.OrdinalIgnoreCase) ? new BackupSource(card) : new ImageSource(card);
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
        List<long> bad = [];
        WriteNew(path, force, s => bad = BackupSource.Write(card, v, s, Progress("reading")));
        using (var back = new BackupSource(path))
        {
            back.Verify(Progress("checking"));
            var again = new Volume(back);
            if (again.LogHead != v.LogHead || again.AllRecords.Count() != v.AllRecords.Count())
                throw new IOException($"{path}: the backup does not have the same files as the card");
        }
        o.WriteLine($"{path}: {Size(new FileInfo(path).Length)}, {v.Files.Count()} files; read again and checked");
        if (bad.Count == 0) return 0;
        e.WriteLine($"flo32card: warning: {bad.Count} blocks could not be read, they are 0 in the backup (card.txt lists them)");
        return 1;

        Action<long, long> Progress(string what)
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
    }

    private static string Size(long bytes) => bytes switch
    {
        < 10_000 => $"{bytes} bytes",
        < 10L << 20 => $"{bytes >> 10} KB",
        < 10L << 30 => $"{bytes >> 20} MB",
        _ => $"{bytes >> 30} GB",
    };
}
