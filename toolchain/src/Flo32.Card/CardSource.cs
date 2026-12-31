namespace Flo32.Card;

/// <summary>What is wrong with a card, an image or a path: a message for the user.</summary>
public sealed class CardException(string message) : Exception(message);

/// <summary>
/// Something that has a card's blocks: the card itself (<see cref="DriveSource"/>), an
/// image file (<see cref="ImageSource"/>) or a backup (<see cref="BackupSource"/>).
/// Only a <see cref="WritableCard"/> can be written to; nothing but restore opens one.
/// </summary>
public abstract class CardSource : IDisposable
{
    /// <summary>FORTH's block: 8 sectors of the card.</summary>
    public const int BlockSize = 4096;

    public abstract string Name { get; }

    /// <summary>How many whole blocks the card has.</summary>
    public abstract long Blocks { get; }

    /// <summary>Reads whole blocks, from <paramref name="block"/> on.</summary>
    protected abstract void ReadBlocks(long block, Span<byte> buffer);

    public void Read(long block, Span<byte> buffer)
    {
        if (buffer.Length % BlockSize != 0) throw new ArgumentException("not whole blocks", nameof(buffer));
        if (block < 0 || block + buffer.Length / BlockSize > Blocks)
            throw new IOException($"block {block} is not on the card ({Blocks} blocks)");
        ReadBlocks(block, buffer);
    }

    public byte[] ReadBlock(long block)
    {
        var b = new byte[BlockSize];
        Read(block, b);
        return b;
    }

    public virtual void Dispose() => GC.SuppressFinalize(this);
}

/// <summary>A card, or an image file, to put a backup onto.</summary>
public abstract class WritableCard : CardSource
{
    protected abstract void WriteBlocks(long block, ReadOnlySpan<byte> data);

    public void Write(long block, ReadOnlySpan<byte> data)
    {
        if (data.Length % BlockSize != 0) throw new ArgumentException("not whole blocks", nameof(data));
        if (block < 0 || block + data.Length / BlockSize > Blocks)
            throw new IOException($"block {block} is not on the card ({Blocks} blocks)");
        WriteBlocks(block, data);
    }

    /// <summary>All that was written is on the card when it returns.</summary>
    public abstract void Flush();
}

/// <summary>An image file that is there already, of the size of a card, to write to.</summary>
public sealed class ImageTarget(string path) : WritableCard
{
    private readonly FileStream _file = new(path, FileMode.Open, FileAccess.ReadWrite, FileShare.None);

    public override string Name => _file.Name;
    public override long Blocks => _file.Length / BlockSize;

    protected override void ReadBlocks(long block, Span<byte> buffer)
    {
        _file.Position = block * BlockSize;
        _file.ReadExactly(buffer);
    }

    protected override void WriteBlocks(long block, ReadOnlySpan<byte> data)
    {
        _file.Position = block * BlockSize;
        _file.Write(data);
    }

    public override void Flush() => _file.Flush(true);

    public override void Dispose()
    {
        _file.Dispose();
        base.Dispose();
    }
}

/// <summary>A file with the card's bytes from its first sector on. It may be shorter than the card.</summary>
public sealed class ImageSource : CardSource
{
    private readonly FileStream _file;

    public ImageSource(string path) =>
        _file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read);

    public override string Name => _file.Name;
    public override long Blocks => _file.Length / BlockSize;

    protected override void ReadBlocks(long block, Span<byte> buffer)
    {
        _file.Position = block * BlockSize;
        _file.ReadExactly(buffer);
    }

    public override void Dispose()
    {
        _file.Dispose();
        base.Dispose();
    }
}
