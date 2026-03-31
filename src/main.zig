const std = @import("std");
const openpilot = @import("openpilot_zig");

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();

    const allocator = gpa.allocator();
    const args = try std.process.argsAlloc(allocator);
    defer std.process.argsFree(allocator, args);

    openpilot.app.run(args) catch |err| switch (err) {
        error.UnknownCommand => std.process.exit(1),
        else => return err,
    };
}
