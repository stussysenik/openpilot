const std = @import("std");

pub const ServiceKind = enum {
    critical,
    realtime,
    peripheral,
    observability,

    pub fn label(self: ServiceKind) []const u8 {
        return switch (self) {
            .critical => "critical",
            .realtime => "realtime",
            .peripheral => "peripheral",
            .observability => "observability",
        };
    }
};

pub const ServiceDescriptor = struct {
    id: []const u8,
    source_path: []const u8,
    kind: ServiceKind,
    loop_hz: u16,
    depends_on: []const []const u8,
    notes: []const u8,
};

pub const services = [_]ServiceDescriptor{
    .{
        .id = "manager",
        .source_path = "system/manager",
        .kind = .critical,
        .loop_hz = 1,
        .depends_on = &.{},
        .notes = "Owns process supervision and lifecycle management.",
    },
    .{
        .id = "logmessaged",
        .source_path = "system/logmessaged.py",
        .kind = .observability,
        .loop_hz = 10,
        .depends_on = &.{"manager"},
        .notes = "Central structured logging fan-out.",
    },
    .{
        .id = "pandad",
        .source_path = "selfdrive/pandad",
        .kind = .critical,
        .loop_hz = 100,
        .depends_on = &.{"manager"},
        .notes = "CAN interface and safety boundary with vehicle hardware.",
    },
    .{
        .id = "camerad",
        .source_path = "system/camerad",
        .kind = .realtime,
        .loop_hz = 20,
        .depends_on = &.{"manager"},
        .notes = "Camera ingestion and frame publication.",
    },
    .{
        .id = "locationd",
        .source_path = "selfdrive/locationd",
        .kind = .realtime,
        .loop_hz = 20,
        .depends_on = &.{ "manager", "pandad" },
        .notes = "Localization, pose estimation, and calibration.",
    },
    .{
        .id = "modeld",
        .source_path = "selfdrive/modeld",
        .kind = .realtime,
        .loop_hz = 20,
        .depends_on = &.{ "manager", "camerad" },
        .notes = "Model inference pipeline for path and scene understanding.",
    },
    .{
        .id = "monitoringd",
        .source_path = "selfdrive/monitoring",
        .kind = .critical,
        .loop_hz = 10,
        .depends_on = &.{ "manager", "camerad" },
        .notes = "Driver monitoring and watchdog behavior.",
    },
    .{
        .id = "selfdrived",
        .source_path = "selfdrive/selfdrived",
        .kind = .critical,
        .loop_hz = 100,
        .depends_on = &.{ "manager", "pandad", "locationd", "modeld", "monitoringd" },
        .notes = "High-level driving policy and actuator orchestration.",
    },
};

pub fn countCritical() usize {
    var total: usize = 0;
    for (services) |svc| {
        if (svc.kind == .critical) total += 1;
    }
    return total;
}

pub fn render(writer: anytype) !void {
    for (services) |svc| {
        try writer.print("- {s} [{s}] {d} Hz :: {s}\n", .{
            svc.id,
            svc.kind.label(),
            svc.loop_hz,
            svc.notes,
        });
    }
}

test "critical service count stays explicit" {
    try std.testing.expectEqual(@as(usize, 4), countCritical());
}
