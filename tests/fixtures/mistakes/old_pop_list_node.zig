const std = @import("std");
pub fn lastNode(list: *std.DoublyLinkedList) ?*std.DoublyLinkedList.Node {
    return list.pop();
}
// ---- hidden from the model
test { var l: std.DoublyLinkedList = .{}; var n: std.DoublyLinkedList.Node = .{}; l.append(&n); try std.testing.expectEqual(&n, lastNode(&l).?); }
