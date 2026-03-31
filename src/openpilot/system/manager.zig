const std = @import("std");
const service = @import("../common/service.zig");

pub const RuntimeSnapshot = struct {
    total_services: usize,
    critical_services: usize,
};

pub const startup_plan = [_][]const u8{
    "manager",
    "logmessaged",
    "pandad",
    "camerad",
    "locationd",
    "modeld",
    "monitoringd",
    "selfdrived",
};

pub fn snapshot() RuntimeSnapshot {
    return .{
        .total_services = service.services.len,
        .critical_services = service.countCritical(),
    };
}

pub fn render(writer: anytype) !void {
    try writer.print("Deterministic startup order\n", .{});
    for (startup_plan, 0..) |entry, index| {
        try writer.print("{d}. {s}\n", .{ index + 1, entry });
    }
}

test "startup plan ends with selfdrived" {
    try std.testing.expectEqualStrings("selfdrived", startup_plan[startup_plan.len - 1]);
}
