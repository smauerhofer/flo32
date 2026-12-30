namespace Flo32.Card;

/// <summary>The CRC-32 of zlib and ZIP, which is FORTH's CRC32 too. Eight bytes a step.</summary>
public static class Crc32
{
    private static readonly uint[][] Tables = MakeTables();

    private static uint[][] MakeTables()
    {
        var t = new uint[8][];
        t[0] = new uint[256];
        for (uint i = 0; i < 256; i++)
        {
            uint c = i;
            for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? (c >> 1) ^ 0xEDB88320 : c >> 1;
            t[0][i] = c;
        }
        for (int n = 1; n < 8; n++)
        {
            t[n] = new uint[256];
            for (int i = 0; i < 256; i++) t[n][i] = (t[n - 1][i] >> 8) ^ t[0][t[n - 1][i] & 255];
        }
        return t;
    }

    public static uint Of(ReadOnlySpan<byte> data)
    {
        var t = Tables;
        uint c = 0xFFFFFFFF;
        for (; data.Length >= 8; data = data[8..])
        {
            c ^= (uint)(data[0] | data[1] << 8 | data[2] << 16 | data[3] << 24);
            c = t[7][c & 255] ^ t[6][(c >> 8) & 255] ^ t[5][(c >> 16) & 255] ^ t[4][c >> 24]
                ^ t[3][data[4]] ^ t[2][data[5]] ^ t[1][data[6]] ^ t[0][data[7]];
        }
        foreach (byte b in data) c = (c >> 8) ^ t[0][(c ^ b) & 255];
        return ~c;
    }
}
