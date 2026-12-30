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
        long length = 0;
        unsafe
        {
            if (!Native.DeviceIoControl(_handle, Native.GetLengthInfo, null, 0, &length, sizeof(long), out _, 0))
            {
                int error = Marshal.GetLastPInvokeError();
                _handle.Dispose();
                throw new IOException($"drive {number}: {new Win32Exception(error).Message}");
            }
        }
        Blocks = length / BlockSize;
    }

    public override string Name => $"drive {_number}";
    public override long Blocks { get; }

    protected override unsafe void ReadBlocks(long block, Span<byte> buffer)
    {
        if (!Native.SetFilePointerEx(_handle, block * BlockSize, out _, 0)) throw Failed(block);
        while (buffer.Length > 0)
        {
            int part = Math.Min(buffer.Length, 1 << 20);
            fixed (byte* p = buffer)
                if (!Native.ReadFile(_handle, p, part, out int got, 0) || got != part) throw Failed(block);
            buffer = buffer[part..];
        }
    }

    private IOException Failed(long block) =>
        new($"{Name}, block {block}: {new Win32Exception(Marshal.GetLastPInvokeError()).Message}");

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

internal static unsafe partial class Native
{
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
