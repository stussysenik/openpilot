const std = @import("std");
const message = @import("../../cereal/message.zig");
const manager = @import("../manager.zig");
const controller = @import("../../selfdrive/controller.zig");
const event_bus = @import("../../cereal/bus.zig");

pub const VirtualStep = struct {
    tick_ms: u32,
    speed_mps: f32,
    target_speed_mps: f32,
    target_curvature: f32,
    can_ok: bool,
    camera_ok: bool,
    gps_ok: bool,
    driver_override: bool,
    note: []const u8,
};

pub const Scenario = struct {
    name: []const u8,
    steps: []const VirtualStep,
    owned_bytes: ?[]u8 = null,
    owned_steps: ?[]VirtualStep = null,

    pub fn deinit(self: *Scenario, allocator: std.mem.Allocator) void {
        if (self.owned_steps) |steps| allocator.free(steps);
        if (self.owned_bytes) |bytes| allocator.free(bytes);
        self.* = undefined;
    }
};

const builtin_name = "virtual-commute";

pub const builtin_steps = [_]VirtualStep{
    .{
        .tick_ms = 0,
        .speed_mps = 0.0,
        .target_speed_mps = 4.0,
        .target_curvature = 0.0,
        .can_ok = true,
        .camera_ok = true,
        .gps_ok = true,
        .driver_override = false,
        .note = "boot-rollout",
    },
    .{
        .tick_ms = 500,
        .speed_mps = 3.0,
        .target_speed_mps = 8.0,
        .target_curvature = 0.01,
        .can_ok = true,
        .camera_ok = true,
        .gps_ok = true,
        .driver_override = false,
        .note = "merge-lane",
    },
    .{
        .tick_ms = 1000,
        .speed_mps = 7.0,
        .target_speed_mps = 11.0,
        .target_curvature = 0.03,
        .can_ok = true,
        .camera_ok = true,
        .gps_ok = true,
        .driver_override = false,
        .note = "highway-bend",
    },
    .{
        .tick_ms = 1500,
        .speed_mps = 10.0,
        .target_speed_mps = 10.0,
        .target_curvature = 0.04,
        .can_ok = true,
        .camera_ok = false,
        .gps_ok = true,
        .driver_override = false,
        .note = "camera-drop",
    },
    .{
        .tick_ms = 2000,
        .speed_mps = 9.0,
        .target_speed_mps = 9.0,
        .target_curvature = 0.02,
        .can_ok = true,
        .camera_ok = true,
        .gps_ok = false,
        .driver_override = false,
        .note = "gps-jitter",
    },
    .{
        .tick_ms = 2500,
        .speed_mps = 8.0,
        .target_speed_mps = 0.0,
        .target_curvature = 0.0,
        .can_ok = false,
        .camera_ok = true,
        .gps_ok = true,
        .driver_override = false,
        .note = "can-fault",
    },
    .{
        .tick_ms = 3000,
        .speed_mps = 6.0,
        .target_speed_mps = 6.0,
        .target_curvature = 0.01,
        .can_ok = true,
        .camera_ok = true,
        .gps_ok = true,
        .driver_override = true,
        .note = "driver-override",
    },
    .{
        .tick_ms = 3500,
        .speed_mps = 5.0,
        .target_speed_mps = 7.0,
        .target_curvature = 0.02,
        .can_ok = true,
        .camera_ok = true,
        .gps_ok = true,
        .driver_override = false,
        .note = "recovery",
    },
};

pub fn loadScenario(allocator: std.mem.Allocator, path: ?[]const u8) !Scenario {
    if (path == null) {
        return .{
            .name = builtin_name,
            .steps = &builtin_steps,
        };
    }

    const input_path = path.?;
    const bytes = try std.fs.cwd().readFileAlloc(allocator, input_path, 1024 * 1024);
    errdefer allocator.free(bytes);

    var parsed = std.array_list.Managed(VirtualStep).init(allocator);
    errdefer parsed.deinit();

    var saw_header = false;
    var lines = std.mem.tokenizeScalar(u8, bytes, '\n');
    while (lines.next()) |raw_line| {
        const line = std.mem.trim(u8, raw_line, " \r\t");
        if (line.len == 0 or line[0] == '#') continue;

        if (!saw_header) {
            if (!std.mem.eql(u8, line, "tick_ms,speed_mps,target_speed_mps,target_curvature,can_ok,camera_ok,gps_ok,driver_override,note")) {
                return error.InvalidScenarioHeader;
            }
            saw_header = true;
            continue;
        }

        try parsed.append(try parseStep(line));
    }

    if (!saw_header or parsed.items.len == 0) return error.EmptyScenario;

    const steps = try parsed.toOwnedSlice();
    return .{
        .name = input_path,
        .steps = steps,
        .owned_bytes = bytes,
        .owned_steps = steps,
    };
}

pub fn renderSimulation(writer: anytype, allocator: std.mem.Allocator, path: ?[]const u8) !void {
    var scenario = try loadScenario(allocator, path);
    defer scenario.deinit(allocator);

    var runtime_bus = event_bus.RuntimeBus.init();
    var supervisor = try manager.bootSupervisor(&runtime_bus, "virtual startup");

    try writer.print("Virtual hardware simulation\n", .{});
    try writer.print("Scenario: {s}\n", .{scenario.name});

    for (scenario.steps, 0..) |step, index| {
        const tick_ns = @as(i128, @intCast(step.tick_ms)) * 1_000_000;
        try applyHardwareState(&supervisor, &runtime_bus, step, tick_ns);

        const command = controller.computeCommand(.{
            .target_speed_mps = step.target_speed_mps,
            .target_curvature = step.target_curvature,
            .driver_override = step.driver_override,
        }, step.speed_mps);

        const snapshot = supervisor.snapshot(runtime_bus.len());
        try writer.print(
            "{d}. {d} ms speed {d:.2} -> {d:.2} accel {d:.2} brake {d:.2} steer {d:.2}\n",
            .{
                index + 1,
                step.tick_ms,
                step.speed_mps,
                step.target_speed_mps,
                command.accel_mps2,
                command.brake_percent,
                command.steering_torque,
            },
        );
        try writer.print(
            "   sensors can={s} camera={s} gps={s} override={s} note={s}\n",
            .{
                boolLabel(step.can_ok),
                boolLabel(step.camera_ok),
                boolLabel(step.gps_ok),
                boolLabel(step.driver_override),
                step.note,
            },
        );
        try writer.print(
            "   runtime ready={d} degraded={d} failed={d} events={d}\n",
            .{
                snapshot.ready_services,
                snapshot.degraded_services,
                snapshot.failed_services,
                snapshot.published_events,
            },
        );
    }

    const final = supervisor.snapshot(runtime_bus.len());
    try writer.print("\nFinal runtime health\n", .{});
    try supervisor.renderHealth(writer);
    try writer.print("\nFinal snapshot: ready {d}, degraded {d}, failed {d}, restarts {d}, events {d}\n", .{
        final.ready_services,
        final.degraded_services,
        final.failed_services,
        final.total_restarts,
        final.published_events,
    });
}

pub fn renderTrace(writer: anytype, allocator: std.mem.Allocator, path: ?[]const u8) !void {
    var scenario = try loadScenario(allocator, path);
    defer scenario.deinit(allocator);

    var runtime_bus = event_bus.RuntimeBus.init();
    var supervisor = try manager.bootSupervisor(&runtime_bus, "virtual startup");

    try writer.print(
        "tick_ms|speed_mps|target_speed_mps|accel_mps2|brake_percent|steering_torque|can_ok|camera_ok|gps_ok|driver_override|ready_services|degraded_services|failed_services|note\n",
        .{},
    );

    for (scenario.steps) |step| {
        const tick_ns = @as(i128, @intCast(step.tick_ms)) * 1_000_000;
        try applyHardwareState(&supervisor, &runtime_bus, step, tick_ns);

        const command = controller.computeCommand(.{
            .target_speed_mps = step.target_speed_mps,
            .target_curvature = step.target_curvature,
            .driver_override = step.driver_override,
        }, step.speed_mps);
        const snapshot = supervisor.snapshot(runtime_bus.len());

        try writer.print(
            "{d}|{d:.2}|{d:.2}|{d:.2}|{d:.2}|{d:.2}|{s}|{s}|{s}|{s}|{d}|{d}|{d}|{s}\n",
            .{
                step.tick_ms,
                step.speed_mps,
                step.target_speed_mps,
                command.accel_mps2,
                command.brake_percent,
                command.steering_torque,
                boolLabel(step.can_ok),
                boolLabel(step.camera_ok),
                boolLabel(step.gps_ok),
                boolLabel(step.driver_override),
                snapshot.ready_services,
                snapshot.degraded_services,
                snapshot.failed_services,
                step.note,
            },
        );
    }
}

fn applyHardwareState(
    supervisor: *manager.Supervisor,
    runtime_bus: *event_bus.RuntimeBus,
    step: VirtualStep,
    tick_ns: i128,
) !void {
    if (step.can_ok) {
        try transitionIfNeeded(supervisor, runtime_bus, "pandad", .ready, tick_ns, "can recovered");
    } else {
        try transitionIfNeeded(supervisor, runtime_bus, "pandad", .failed, tick_ns, "can fault");
    }

    if (step.camera_ok) {
        try transitionIfNeeded(supervisor, runtime_bus, "camerad", .ready, tick_ns, "camera nominal");
        try transitionIfNeeded(supervisor, runtime_bus, "modeld", .ready, tick_ns, "perception nominal");
        try transitionIfNeeded(supervisor, runtime_bus, "monitoringd", .ready, tick_ns, "driver monitoring nominal");
    } else {
        try transitionIfNeeded(supervisor, runtime_bus, "camerad", .degraded, tick_ns, "camera degraded");
        try transitionIfNeeded(supervisor, runtime_bus, "modeld", .degraded, tick_ns, "camera degraded");
        try transitionIfNeeded(supervisor, runtime_bus, "monitoringd", .degraded, tick_ns, "camera degraded");
    }

    if (!step.can_ok) {
        try transitionIfNeeded(supervisor, runtime_bus, "locationd", .failed, tick_ns, "can dependency lost");
    } else if (step.gps_ok) {
        try transitionIfNeeded(supervisor, runtime_bus, "locationd", .ready, tick_ns, "gps nominal");
    } else {
        try transitionIfNeeded(supervisor, runtime_bus, "locationd", .degraded, tick_ns, "gps degraded");
    }

    if (!step.can_ok) {
        try transitionIfNeeded(supervisor, runtime_bus, "selfdrived", .failed, tick_ns, "vehicle bus fault");
        return;
    }

    if (!step.camera_ok or !step.gps_ok) {
        try transitionIfNeeded(supervisor, runtime_bus, "selfdrived", .degraded, tick_ns, "sensor degraded");
        return;
    }

    try transitionIfNeeded(supervisor, runtime_bus, "selfdrived", .ready, tick_ns, "control nominal");
}

fn transitionIfNeeded(
    supervisor: *manager.Supervisor,
    runtime_bus: *event_bus.RuntimeBus,
    id: []const u8,
    desired: message.ServiceState,
    tick_ns: i128,
    payload_hint: []const u8,
) !void {
    const current = try supervisor.stateOf(id);
    if (current == desired) return;

    switch (desired) {
        .bootstrapping => {},
        .ready => try supervisor.activate(id, tick_ns, runtime_bus, payload_hint),
        .degraded => try supervisor.degrade(id, tick_ns, runtime_bus, payload_hint),
        .failed => try supervisor.fail(id, tick_ns, runtime_bus, payload_hint),
    }
}

fn parseStep(line: []const u8) !VirtualStep {
    var fields = std.mem.tokenizeScalar(u8, line, ',');

    const tick_ms = try parseU32(fields.next() orelse return error.InvalidScenarioRow);
    const speed_mps = try parseF32(fields.next() orelse return error.InvalidScenarioRow);
    const target_speed_mps = try parseF32(fields.next() orelse return error.InvalidScenarioRow);
    const target_curvature = try parseF32(fields.next() orelse return error.InvalidScenarioRow);
    const can_ok = try parseBool(fields.next() orelse return error.InvalidScenarioRow);
    const camera_ok = try parseBool(fields.next() orelse return error.InvalidScenarioRow);
    const gps_ok = try parseBool(fields.next() orelse return error.InvalidScenarioRow);
    const driver_override = try parseBool(fields.next() orelse return error.InvalidScenarioRow);
    const note = std.mem.trim(u8, fields.next() orelse return error.InvalidScenarioRow, " \r\t");

    if (fields.next() != null) return error.InvalidScenarioRow;

    return .{
        .tick_ms = tick_ms,
        .speed_mps = speed_mps,
        .target_speed_mps = target_speed_mps,
        .target_curvature = target_curvature,
        .can_ok = can_ok,
        .camera_ok = camera_ok,
        .gps_ok = gps_ok,
        .driver_override = driver_override,
        .note = note,
    };
}

fn parseBool(raw: []const u8) !bool {
    const trimmed = std.mem.trim(u8, raw, " \r\t");
    if (std.ascii.eqlIgnoreCase(trimmed, "true") or std.mem.eql(u8, trimmed, "1")) return true;
    if (std.ascii.eqlIgnoreCase(trimmed, "false") or std.mem.eql(u8, trimmed, "0")) return false;
    return error.InvalidScenarioBoolean;
}

fn parseU32(raw: []const u8) !u32 {
    return std.fmt.parseInt(u32, std.mem.trim(u8, raw, " \r\t"), 10);
}

fn parseF32(raw: []const u8) !f32 {
    return std.fmt.parseFloat(f32, std.mem.trim(u8, raw, " \r\t"));
}

fn boolLabel(value: bool) []const u8 {
    return if (value) "true" else "false";
}

test "builtin scenario exercises camera, gps, can, and override cases" {
    try std.testing.expectEqual(@as(usize, 8), builtin_steps.len);
    try std.testing.expect(!builtin_steps[3].camera_ok);
    try std.testing.expect(!builtin_steps[4].gps_ok);
    try std.testing.expect(!builtin_steps[5].can_ok);
    try std.testing.expect(builtin_steps[6].driver_override);
}

test "parse scenario row" {
    const row = "500,3.0,8.0,0.01,true,false,true,false,camera-drop";
    const step = try parseStep(row);

    try std.testing.expectEqual(@as(u32, 500), step.tick_ms);
    try std.testing.expect(step.can_ok);
    try std.testing.expect(!step.camera_ok);
    try std.testing.expectEqualStrings("camera-drop", step.note);
}
