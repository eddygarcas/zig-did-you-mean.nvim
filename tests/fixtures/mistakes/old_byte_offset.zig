const Header = struct { tag: u8, len: u32 };
pub fn lenOffset() usize {
    return @byteOffsetOf(Header, "len");
}
// ---- hidden from the model
const t = @import("std").testing;
test { try t.expect(lenOffset() < @sizeOf(Header)); }
