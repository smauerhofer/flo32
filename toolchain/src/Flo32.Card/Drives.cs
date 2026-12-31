using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

namespace Flo32.Card;

/// <summary>A drive of the PC, as Windows describes it.</summary>
public sealed record DriveInfo32(int Number, string Model, string Bus, bool Removable, long Size)
{
    /// <summary>It may be a card: in a USB reader, or in a slot of the PC.</summary>
    public bool MayBeCard => Removable || Bus is "USB" or "SD" or "MMC";
}

/// <summary>A whole drive, opened for reading only (GENERIC_READ).</summary>
public sealed class DriveSource : CardSource
{
    private readonly SafeFileHandle _handle;
    private readonly int _number;

    public DriveSource(int number)
    {
        _number = number;
        _handle = Native.Open(number, Native.GenericRead);
        try { Blocks = Native.Length(_handle, Name) / BlockSize; }
        catch { _handle.Dispose(); throw; }
    }

    public override string Name => $"drive {_number}";
    public override long Blocks { get; }

    protected override void ReadBlocks(long block, Span<byte> buffer) => Native.Read(_handle, Name, block, buffer);

    public override void Dispose()
    {
        _handle.Dispose();
        base.Dispose();
    }

    /// <summary>The drives there are. Needs no administrator: they are asked, not read.</summary>
    public static List<DriveInfo32> List()
    {
        var drives = new List<DriveInfo32>();
        if (!OperatingSystem.IsWindows()) return drives;
        for (int n = 0; n < 32; n++)
        {
            SafeFileHandle handle;
            try { handle = Native.Open(n, 0); }
            catch (Exception ex) when (ex is IOException or CardException) { continue; }
            using (handle) drives.Add(Describe(n, handle));
        }
        return drives;
    }

    private static unsafe DriveInfo32 Describe(int number, SafeFileHandle handle)
    {
        // STORAGE_DEVICE_DESCRIPTOR: +10 removable, +12 vendor and +16 product (offsets
        // of texts in it), +28 the bus
        string model = "?", bus = "?";
        bool removable = false;
        long size = 0;
        var query = stackalloc int[3];                      // StorageDeviceProperty, standard query
        query[0] = query[1] = query[2] = 0;
        var d = new byte[1024];
        fixed (byte* p = d)
        {
            if (Native.DeviceIoControl(handle, Native.QueryProperty, query, 12, p, d.Length, out int got, 0) && got >= 32)
            {
                removable = d[10] != 0;
                model = (Text(d, BitConverter.ToInt32(d, 12)) + " " + Text(d, BitConverter.ToInt32(d, 16))).Trim();
                int type = BitConverter.ToInt32(d, 28);
                bus = type switch
                {
                    3 => "ATA", 7 => "USB", 11 => "SATA", 12 => "SD", 13 => "MMC", 17 => "NVMe", _ => $"bus {type}",
                };
            }
            // DISK_GEOMETRY_EX: +24 the size. A reader without a card has none.
            if (Native.DeviceIoControl(handle, Native.GetGeometry, null, 0, p, d.Length, out got, 0) && got >= 32)
                size = BitConverter.ToInt64(d, 24);
        }
        return new DriveInfo32(number, model, bus, removable, size);
    }

    private static string Text(byte[] d, int at)
    {
        if (at <= 0 || at >= d.Length) return "";
        int end = Array.IndexOf(d, (byte)0, at);
        return Encoding.ASCII.GetString(d, at, (end < 0 ? d.Length : end) - at).Trim();
    }

    /// <summary>The number of the drive that a letter (E:) is on.</summary>
    public static unsafe int NumberOf(char letter)
    {
        using var handle = Native.Open($@"\\.\{letter}:", 0, $"{letter}:");
        var d = stackalloc int[3];                          // STORAGE_DEVICE_NUMBER: +4 the number
        if (!Native.DeviceIoControl(handle, Native.GetDeviceNumber, null, 0, d, 12, out _, 0))
            throw new CardException($"{letter}: has no drive number; look for it with: flo32card drives");
        return d[1];
    }
}

/// <summary>
/// A whole drive to write to. Windows lets nobody write into a volume it has mounted, so
/// the volumes of the drive are locked (nothing may have a file open on them) and
/// dismounted, until this is closed.
/// </summary>
public sealed class DriveTarget : WritableCard
{
    private readonly List<SafeFileHandle> _volumes = [];
    private readonly SafeFileHandle _handle;
    private readonly int _number;

    public DriveTarget(int number)
    {
        _number = number;
        _handle = Native.Open(number, Native.GenericRead | Native.GenericWrite);
        try
        {
            Blocks = Native.Length(_handle, Name) / BlockSize;
            foreach (var volume in Native.VolumesOf(number))
            {
                var h = Native.Open(volume, Native.GenericRead | Native.GenericWrite, Name);
                _volumes.Add(h);
                if (!Native.Control(h, Native.LockVolume))
                    throw new CardException($"{Name}: a program has something on it open; close it (an Explorer window?) and try again");
                if (!Native.Control(h, Native.DismountVolume)) throw Native.Failed(Name, 0);
            }
        }
        catch { Dispose(); throw; }
    }

    public override string Name => $"drive {_number}";
    public override long Blocks { get; }

    protected override void ReadBlocks(long block, Span<byte> buffer) => Native.Read(_handle, Name, block, buffer);
    protected override void WriteBlocks(long block, ReadOnlySpan<byte> data) => Native.Write(_handle, Name, block, data);

    public override void Flush()
    {
        if (!Native.FlushFileBuffers(_handle)) throw Native.Failed(Name, 0);
    }

    public override void Dispose()
    {
        // the volumes that were there are gone: Windows looks at the drive anew
        if (!_handle.IsClosed) Native.Control(_handle, Native.UpdateProperties);
        foreach (var v in _volumes) v.Dispose();
        _handle.Dispose();
        base.Dispose();
    }
}

internal static unsafe partial class Native
{
    public const uint GenericWrite = 0x4000_0000;
    public const uint LockVolume = 0x0009_0018, DismountVolume = 0x0009_0020, UpdateProperties = 0x0007_0140;

    public static long Length(SafeFileHandle handle, string name)
    {
        long length = 0;
        return DeviceIoControl(handle, GetLengthInfo, null, 0, &length, sizeof(long), out _, 0) ? length
            : throw new IOException($"{name}: {new Win32Exception(Marshal.GetLastPInvokeError()).Message}");
    }

    public static bool Control(SafeFileHandle handle, uint code) => DeviceIoControl(handle, code, null, 0, null, 0, out _, 0);

    public static IOException Failed(string name, long block) =>
        new($"{name}, block {block}: {new Win32Exception(Marshal.GetLastPInvokeError()).Message}");

    public static void Read(SafeFileHandle handle, string name, long block, Span<byte> buffer)
    {
        if (!SetFilePointerEx(handle, block * CardSource.BlockSize, out _, 0)) throw Failed(name, block);
        while (buffer.Length > 0)
        {
            int part = Math.Min(buffer.Length, 1 << 20);
            fixed (byte* p = buffer)
                if (!ReadFile(handle, p, part, out int got, 0) || got != part) throw Failed(name, block);
            buffer = buffer[part..];
        }
    }

    public static void Write(SafeFileHandle handle, string name, long block, ReadOnlySpan<byte> data)
    {
        if (!SetFilePointerEx(handle, block * CardSource.BlockSize, out _, 0)) throw Failed(name, block);
        while (data.Length > 0)
        {
            int part = Math.Min(data.Length, 1 << 20);
            fixed (byte* p = data)
                if (!WriteFile(handle, p, part, out int put, 0) || put != part) throw Failed(name, block);
            data = data[part..];
        }
    }

    /// <summary>The volumes of a drive, with a letter or without: \\?\Volume{...}</summary>
    public static List<string> VolumesOf(int number)
    {
        var volumes = new List<string>();
        var name = stackalloc char[260];
        var d = stackalloc int[3];                          // STORAGE_DEVICE_NUMBER: +0 7 a disk, +4 the number
        nint find = FindFirstVolume(name, 260);
        if (find == -1) throw new IOException($"the volumes: {new Win32Exception(Marshal.GetLastPInvokeError()).Message}");
        try
        {
            do
            {
                var path = new string(name).TrimEnd('\\');
                try
                {
                    using var h = Open(path, 0, path);
                    if (DeviceIoControl(h, GetDeviceNumber, null, 0, d, 12, out _, 0) && d[0] == 7 && d[1] == number)
                        volumes.Add(path);
                }
                catch (Exception ex) when (ex is IOException or CardException) { /* an empty reader */ }
            }
            while (FindNextVolume(find, name, 260));
        }
        finally { FindVolumeClose(find); }
        return volumes;
    }

    [LibraryImport("kernel32", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static partial bool WriteFile(SafeFileHandle handle, byte* data, int n, out int put, nint overlapped);

    [LibraryImport("kernel32", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static partial bool FlushFileBuffers(SafeFileHandle handle);

    [LibraryImport("kernel32", EntryPoint = "FindFirstVolumeW", SetLastError = true)]
    private static partial nint FindFirstVolume(char* name, int n);

    [LibraryImport("kernel32", EntryPoint = "FindNextVolumeW", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool FindNextVolume(nint find, char* name, int n);

    [LibraryImport("kernel32")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool FindVolumeClose(nint find);

    public const uint GenericRead = 0x8000_0000;
    public const uint GetLengthInfo = 0x0007_405C, GetGeometry = 0x0007_00A0;
    public const uint QueryProperty = 0x002D_1400, GetDeviceNumber = 0x002D_1080;

    public static SafeFileHandle Open(int number, uint access) =>
        Open($@"\\.\PhysicalDrive{number}", access, $"drive {number}");

    public static SafeFileHandle Open(string path, uint access, string name)
    {
        if (!OperatingSystem.IsWindows())
            throw new CardException("a card can be read on Windows only; elsewhere: an image or a backup");
        const uint shareReadWrite = 3, openExisting = 3;
        var handle = CreateFile(path, access, shareReadWrite, 0, openExisting, 0, 0);
        if (!handle.IsInvalid) return handle;
        int error = Marshal.GetLastPInvokeError();
        handle.Dispose();
        throw error switch
        {
            5 => new CardException($"{name}: Windows lets only an administrator read a whole drive: "
                                   + "start the shell with \"Run as administrator\""),
            2 or 3 => new CardException($"{name}: there is no such drive"),
            _ => new IOException($"{name}: {new Win32Exception(error).Message}"),
        };
    }

    [LibraryImport("kernel32", EntryPoint = "CreateFileW", SetLastError = true, StringMarshalling = StringMarshalling.Utf16)]
    private static partial SafeFileHandle CreateFile(string name, uint access, uint share, nint security, uint how, uint flags, nint template);

    [LibraryImport("kernel32", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static partial bool ReadFile(SafeFileHandle handle, byte* buffer, int n, out int got, nint overlapped);

    [LibraryImport("kernel32", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static partial bool SetFilePointerEx(SafeFileHandle handle, long to, out long at, uint method);

    [LibraryImport("kernel32", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static partial bool DeviceIoControl(SafeFileHandle handle, uint code, void* input, int inputSize,
        void* output, int outputSize, out int got, nint overlapped);
}
