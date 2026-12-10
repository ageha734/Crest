using System.Buffers.Binary;

using CrestCore.Application;

using Xunit;

namespace CrestCore.Tests;

/// Binary property lists reject container lengths that do not have reference
/// storage without changing ordinary container decoding.
public sealed class PropertyListTests {
    #region Actions - Reading

    [Theory]
    [InlineData(0xAF)]
    [InlineData(0xDF)]
    public void ContainersRejectDeclaredLengthsWithoutReferences(int marker) {
        var contents = Contents([(byte)marker, 0x12, 0x7F, 0xFF, 0xFF, 0xFF], 8);

        Assert.Null(PropertyList.Read(contents));
    }

    [Theory]
    [InlineData(0xA1)]
    [InlineData(0xD1)]
    public void ContainersRejectTruncatedReferenceTables(int marker) {
        var contents = Contents([(byte)marker], 8);

        Assert.Null(PropertyList.Read(contents));
    }

    [Fact]
    public void ArrayWithBackedReferenceStillReads() {
        var contents = Contents([0xA1, 0x01, 0x08], 8, 10);

        var items = Assert.IsAssignableFrom<IReadOnlyList<object>>(PropertyList.Read(contents));
        Assert.False(Assert.IsType<bool>(Assert.Single(items)));
    }

    /// A binary property list with `objects`, one-byte offsets, references and
    /// top-object index zero.
    private static byte[] Contents(byte[] objects, params byte[] offsets) {
        const int headerLength = 8;
        const int trailerLength = 32;
        int table = headerLength + objects.Length;
        var contents = new byte[table + offsets.Length + trailerLength];
        "bplist00"u8.CopyTo(contents);
        objects.AsSpan().CopyTo(contents.AsSpan(headerLength));
        offsets.AsSpan().CopyTo(contents.AsSpan(table));
        var trailer = contents.AsSpan(contents.Length - trailerLength);
        trailer[6] = 1;
        trailer[7] = 1;
        BinaryPrimitives.WriteUInt64BigEndian(trailer[8..], (ulong)offsets.Length);
        BinaryPrimitives.WriteUInt64BigEndian(trailer[24..], (ulong)table);
        return contents;
    }

    #endregion
}
