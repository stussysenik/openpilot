const std = @import("std");
const message = @import("../cereal/message.zig");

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

pub const StartupPhase = enum {
    bootstrap,
    devices,
    localization,
    perception,
    control,
    observability,

    pub fn label(self: StartupPhase) []const u8 {
        return switch (self) {
            .bootstrap => "bootstrap",
            .devices => "devices",
            .localization => "localization",
            .perception => "perception",
            .control => "control",
            .observability => "observability",
        };
    }
};

pub const RestartPolicy = enum {
    manual,
    on_failure,
    always,

    pub fn label(self: RestartPolicy) []const u8 {
        return switch (self) {
            .manual => "manual",
            .on_failure => "on-failure",
            .always => "always",
        };
    }
};

pub const LaunchSpec = struct {
    argv: []const []const u8,
    cwd: ?[]const u8 = null,
    expected_exit_code: u8 = 0,
    mode_arg_index: ?usize = null,
};

pub const ServiceDescriptor = struct {
    id: []const u8,
    source_path: []const u8,
    topic: message.Topic,
    kind: ServiceKind,
    startup_phase: StartupPhase,
    restart_policy: RestartPolicy,
    loop_hz: u16,
    depends_on: []const []const u8,
    notes: []const u8,
    launch: LaunchSpec,
};

pub const services = [_]ServiceDescriptor{
    .{
        .id = "manager",
        .source_path = "system/manager",
        .topic = .device_state,
        .kind = .critical,
        .startup_phase = .bootstrap,
        .restart_policy = .always,
        .loop_hz = 1,
        .depends_on = &.{},
        .notes = "Owns process supervision and lifecycle management.",
        .launch = .{
            .argv = &.{ "elixir", "tools/elixir/service_stub.exs", "manager", "ok", "bootstrap", "tools/elixir/service_profiles.exs" },
            .mode_arg_index = 3,
        },
    },
    .{
        .id = "logmessaged",
        .source_path = "system/logmessaged.py",
        .topic = .device_state,
        .kind = .observability,
        .startup_phase = .observability,
        .restart_policy = .always,
        .loop_hz = 10,
        .depends_on = &.{"manager"},
        .notes = "Central structured logging fan-out.",
        .launch = .{
            .argv = &.{ "elixir", "tools/elixir/service_stub.exs", "logmessaged", "ok", "observability", "tools/elixir/service_profiles.exs" },
            .mode_arg_index = 3,
        },
    },
    .{
        .id = "pandad",
        .source_path = "selfdrive/pandad",
        .topic = .car_state,
        .kind = .critical,
        .startup_phase = .devices,
        .restart_policy = .on_failure,
        .loop_hz = 100,
        .depends_on = &.{"manager"},
        .notes = "CAN interface and safety boundary with vehicle hardware.",
        .launch = .{
            .argv = &.{ "elixir", "tools/elixir/service_stub.exs", "pandad", "ok", "devices", "tools/elixir/service_profiles.exs" },
            .mode_arg_index = 3,
        },
    },
    .{
        .id = "camerad",
        .source_path = "system/camerad",
        .topic = .device_state,
        .kind = .realtime,
        .startup_phase = .devices,
        .restart_policy = .on_failure,
        .loop_hz = 20,
        .depends_on = &.{"manager"},
        .notes = "Camera ingestion and frame publication.",
        .launch = .{
            .argv = &.{ "elixir", "tools/elixir/service_stub.exs", "camerad", "ok", "devices", "tools/elixir/service_profiles.exs" },
            .mode_arg_index = 3,
        },
    },
    .{
        .id = "locationd",
        .source_path = "selfdrive/locationd",
        .topic = .live_pose,
        .kind = .realtime,
        .startup_phase = .localization,
        .restart_policy = .on_failure,
        .loop_hz = 20,
        .depends_on = &.{ "manager", "pandad" },
        .notes = "Localization, pose estimation, and calibration.",
        .launch = .{
            .argv = &.{ "elixir", "tools/elixir/service_stub.exs", "locationd", "ok", "localization", "tools/elixir/service_profiles.exs" },
            .mode_arg_index = 3,
        },
    },
    .{
        .id = "modeld",
        .source_path = "selfdrive/modeld",
        .topic = .model_v2,
        .kind = .realtime,
        .startup_phase = .perception,
        .restart_policy = .on_failure,
        .loop_hz = 20,
        .depends_on = &.{ "manager", "camerad" },
        .notes = "Model inference pipeline for path and scene understanding.",
        .launch = .{
            .argv = &.{ "elixir", "tools/elixir/service_stub.exs", "modeld", "ok", "perception", "tools/elixir/service_profiles.exs" },
            .mode_arg_index = 3,
        },
    },
    .{
        .id = "monitoringd",
        .source_path = "selfdrive/monitoring",
        .topic = .monitoring_state,
        .kind = .critical,
        .startup_phase = .perception,
        .restart_policy = .on_failure,
        .loop_hz = 10,
        .depends_on = &.{ "manager", "camerad" },
        .notes = "Driver monitoring and watchdog behavior.",
        .launch = .{
            .argv = &.{ "elixir", "tools/elixir/service_stub.exs", "monitoringd", "ok", "perception", "tools/elixir/service_profiles.exs" },
            .mode_arg_index = 3,
        },
    },
    .{
        .id = "selfdrived",
        .source_path = "selfdrive/selfdrived",
        .topic = .controls_state,
        .kind = .critical,
        .startup_phase = .control,
        .restart_policy = .on_failure,
        .loop_hz = 100,
        .depends_on = &.{ "manager", "pandad", "locationd", "modeld", "monitoringd" },
        .notes = "High-level driving policy and actuator orchestration.",
        .launch = .{
            .argv = &.{ "elixir", "tools/elixir/service_stub.exs", "selfdrived", "ok", "control", "tools/elixir/service_profiles.exs" },
            .mode_arg_index = 3,
        },
    },
};

pub fn countCritical() usize {
    var total: usize = 0;
    for (services) |svc| {
        if (svc.kind == .critical) total += 1;
    }
    return total;
}

pub fn indexOf(id: []const u8) ?usize {
    for (services, 0..) |svc, idx| {
        if (std.mem.eql(u8, svc.id, id)) return idx;
    }
    return null;
}

pub fn descriptorFor(id: []const u8) ?*const ServiceDescriptor {
    const index = indexOf(id) orelse return null;
    return &services[index];
}

pub fn render(writer: anytype) !void {
    for (services) |svc| {
        try writer.print("- {s} [{s}] {s}, restart {s}, {d} Hz :: {s}\n", .{
            svc.id,
            svc.kind.label(),
            svc.startup_phase.label(),
            svc.restart_policy.label(),
            svc.loop_hz,
            svc.notes,
        });
    }
}

test "critical service count stays explicit" {
    try std.testing.expectEqual(@as(usize, 4), countCritical());
}

test "service lookup stays stable for runtime supervision" {
    try std.testing.expectEqual(@as(?usize, 5), indexOf("modeld"));
    try std.testing.expectEqual(@as(?usize, null), indexOf("missingd"));
}

test "service descriptors expose launch metadata for process hooks" {
    const descriptor = descriptorFor("pandad").?;

    try std.testing.expectEqualStrings("elixir", descriptor.launch.argv[0]);
    try std.testing.expectEqual(@as(?usize, 3), descriptor.launch.mode_arg_index);
    try std.testing.expectEqualStrings("tools/elixir/service_profiles.exs", descriptor.launch.argv[5]);
}
