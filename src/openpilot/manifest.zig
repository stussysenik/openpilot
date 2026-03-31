const std = @import("std");

pub const RewriteStatus = enum {
    planned,
    scaffolded,
    in_progress,
    implemented,
    validated,

    pub fn label(self: RewriteStatus) []const u8 {
        return switch (self) {
            .planned => "planned",
            .scaffolded => "scaffolded",
            .in_progress => "in-progress",
            .implemented => "implemented",
            .validated => "validated",
        };
    }
};

pub const Subsystem = struct {
    name: []const u8,
    source_path: []const u8,
    zig_path: []const u8,
    phase: []const u8,
    status: RewriteStatus,
    priority: u8,
    notes: []const u8,
    depends_on: []const []const u8,
};

pub const Summary = struct {
    total: usize = 0,
    planned: usize = 0,
    scaffolded: usize = 0,
    in_progress: usize = 0,
    implemented: usize = 0,
    validated: usize = 0,
};

pub const subsystems = [_]Subsystem{
    .{
        .name = "common",
        .source_path = "common",
        .zig_path = "src/openpilot/common",
        .phase = "foundation",
        .status = .scaffolded,
        .priority = 1,
        .notes = "Shared runtime configuration, parameters, timing, and utility helpers.",
        .depends_on = &.{},
    },
    .{
        .name = "cereal",
        .source_path = "cereal",
        .zig_path = "src/openpilot/cereal",
        .phase = "foundation",
        .status = .in_progress,
        .priority = 1,
        .notes = "Typed message schemas now include an in-memory event bus, runtime payload publication, and shared playback contracts replacing Python and Cap'n Proto glue incrementally.",
        .depends_on = &.{"common"},
    },
    .{
        .name = "system/manager",
        .source_path = "system/manager",
        .zig_path = "src/openpilot/system/manager.zig",
        .phase = "runtime",
        .status = .in_progress,
        .priority = 1,
        .notes = "Deterministic service supervision now includes startup sequencing, runtime health snapshots, process launch hooks, and a persistent daemon live stream with restart modeling plus worker-fed typed runtime payload publication.",
        .depends_on = &.{ "common", "cereal" },
    },
    .{
        .name = "system/hardware",
        .source_path = "system/hardware",
        .zig_path = "src/openpilot/system/hardware/virtual.zig",
        .phase = "runtime",
        .status = .in_progress,
        .priority = 2,
        .notes = "Virtual hardware abstraction now models simulator-first CAN traffic, schema-backed frame playback, road-camera metadata, GPS quality, recovery testing, and runtime bus publication.",
        .depends_on = &.{"common"},
    },
    .{
        .name = "selfdrive/control",
        .source_path = "selfdrive/controls",
        .zig_path = "src/openpilot/selfdrive/controller.zig",
        .phase = "vehicle",
        .status = .in_progress,
        .priority = 1,
        .notes = "Simulator-first actuator control path now includes replay analysis, risk scoring, and sensor-driven guardrails.",
        .depends_on = &.{ "common", "cereal", "system/manager" },
    },
    .{
        .name = "selfdrive/location",
        .source_path = "selfdrive/locationd",
        .zig_path = "src/openpilot/selfdrive",
        .phase = "vehicle",
        .status = .planned,
        .priority = 2,
        .notes = "Pose, calibration, and localization pipelines.",
        .depends_on = &.{ "common", "cereal" },
    },
    .{
        .name = "selfdrive/model",
        .source_path = "selfdrive/modeld",
        .zig_path = "src/openpilot/selfdrive",
        .phase = "vehicle",
        .status = .planned,
        .priority = 2,
        .notes = "Model ingestion, inference adapters, and planner inputs.",
        .depends_on = &.{ "common", "cereal" },
    },
    .{
        .name = "selfdrive/monitoring",
        .source_path = "selfdrive/monitoring",
        .zig_path = "src/openpilot/selfdrive",
        .phase = "safety",
        .status = .planned,
        .priority = 3,
        .notes = "Driver state, health monitoring, and watchdog logic.",
        .depends_on = &.{ "common", "cereal", "system/manager" },
    },
    .{
        .name = "tools/cli",
        .source_path = "tools",
        .zig_path = "src/openpilot/app.zig",
        .phase = "tooling",
        .status = .in_progress,
        .priority = 2,
        .notes = "Native Zig diagnostics now include launch planning, process demos, runtime daemon live streaming with worker-fed typed service payloads, payload playback, schema inspection, runtime message-bus inspection, and simulator/runtime dashboard inputs consumed by Bun.",
        .depends_on = &.{ "common", "system/manager" },
    },
};

pub fn summary() Summary {
    var result = Summary{ .total = subsystems.len };
    for (subsystems) |subsystem| {
        switch (subsystem.status) {
            .planned => result.planned += 1,
            .scaffolded => result.scaffolded += 1,
            .in_progress => result.in_progress += 1,
            .implemented => result.implemented += 1,
            .validated => result.validated += 1,
        }
    }
    return result;
}

pub fn render(writer: anytype) !void {
    try writer.print("Subsystem inventory\n", .{});
    for (subsystems) |subsystem| {
        try writer.print("- {s}: {s} -> {s} [{s}] ({s})\n", .{
            subsystem.name,
            subsystem.source_path,
            subsystem.zig_path,
            subsystem.status.label(),
            subsystem.phase,
        });
    }
}

test "rewrite summary counts match subsystem inventory" {
    const result = summary();
    try std.testing.expectEqual(@as(usize, subsystems.len), result.total);
    try std.testing.expectEqual(@as(usize, 1), result.scaffolded);
    try std.testing.expectEqual(@as(usize, 5), result.in_progress);
    try std.testing.expectEqual(@as(usize, 3), result.planned);
}
