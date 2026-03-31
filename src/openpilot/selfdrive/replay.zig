const std = @import("std");
const controller = @import("controller.zig");
const message = @import("../cereal/message.zig");
const service = @import("../common/service.zig");
const virtual = @import("../system/hardware/virtual.zig");

pub const RiskLevel = enum {
    nominal,
    caution,
    intervention,

    pub fn label(self: RiskLevel) []const u8 {
        return switch (self) {
            .nominal => "nominal",
            .caution => "caution",
            .intervention => "intervention",
        };
    }
};

pub const ReplaySample = struct {
    result: virtual.StepResult,
    risk: RiskLevel,
    jerk_mps3: f32,
};

pub const ReplaySummary = struct {
    ticks: usize = 0,
    nominal_ticks: usize = 0,
    caution_ticks: usize = 0,
    intervention_ticks: usize = 0,
    override_ticks: usize = 0,
    guardrail_ticks: usize = 0,
    degraded_ticks: usize = 0,
    failed_ticks: usize = 0,
    max_brake_percent: f32 = 0,
    max_abs_jerk_mps3: f32 = 0,
};

pub fn renderReplay(writer: anytype, allocator: std.mem.Allocator, path: ?[]const u8) !void {
    var scenario = try virtual.loadScenario(allocator, path);
    defer scenario.deinit(allocator);

    var state = try virtual.initSimulationState();
    var summary = ReplaySummary{};
    var previous_accel: ?f32 = null;
    var previous_tick_ms: ?u32 = null;

    try writer.print("Replay control analysis\n", .{});
    try writer.print("Scenario: {s}\n", .{scenario.name});

    for (scenario.steps, 0..) |step, index| {
        const sample = try runSample(&state, step, previous_accel, previous_tick_ms);
        updateSummary(&summary, sample);

        try writer.print(
            "{d}. {d} ms risk {s} request {d:.2} plan {d:.2} accel {d:.2} brake {d:.2} steer {d:.2} jerk {d:.2}\n",
            .{
                index + 1,
                sample.result.step.tick_ms,
                sample.risk.label(),
                sample.result.step.target_speed_mps,
                sample.result.plan.target_speed_mps,
                sample.result.command.accel_mps2,
                sample.result.command.brake_percent,
                sample.result.command.steering_torque,
                sample.jerk_mps3,
            },
        );
        try writer.print(
            "   sensors can={s} camera={s} gps={s} guardrail={s} ready={d} degraded={d} failed={d} override={s} note={s}\n",
            .{
                sample.result.sensors.can.label(),
                sample.result.sensors.camera.label(),
                sample.result.sensors.gps.label(),
                boolLabel(sample.result.guardrailActive()),
                sample.result.snapshot.ready_services,
                sample.result.snapshot.degraded_services,
                sample.result.snapshot.failed_services,
                boolLabel(sample.result.step.driver_override),
                sample.result.step.note,
            },
        );

        previous_accel = sample.result.command.accel_mps2;
        previous_tick_ms = sample.result.step.tick_ms;
    }

    try writer.print(
        "\nReplay summary: nominal {d}, caution {d}, intervention {d}, overrides {d}, guardrails {d}, max brake {d:.2}, max |jerk| {d:.2}\n",
        .{
            summary.nominal_ticks,
            summary.caution_ticks,
            summary.intervention_ticks,
            summary.override_ticks,
            summary.guardrail_ticks,
            summary.max_brake_percent,
            summary.max_abs_jerk_mps3,
        },
    );
}

pub fn renderTrace(writer: anytype, allocator: std.mem.Allocator, path: ?[]const u8) !void {
    var scenario = try virtual.loadScenario(allocator, path);
    defer scenario.deinit(allocator);

    var state = try virtual.initSimulationState();
    var previous_accel: ?f32 = null;
    var previous_tick_ms: ?u32 = null;

    try writer.print(
        "tick_ms|risk|speed_mps|target_speed_mps|effective_target_speed_mps|accel_mps2|brake_percent|steering_torque|jerk_mps3|override|guardrail|can_state|camera_state|gps_state|ready_services|degraded_services|failed_services|note\n",
        .{},
    );

    for (scenario.steps) |step| {
        const sample = try runSample(&state, step, previous_accel, previous_tick_ms);
        try writer.print(
            "{d}|{s}|{d:.2}|{d:.2}|{d:.2}|{d:.2}|{d:.2}|{d:.2}|{d:.2}|{s}|{s}|{s}|{s}|{s}|{d}|{d}|{d}|{s}\n",
            .{
                sample.result.step.tick_ms,
                sample.risk.label(),
                sample.result.step.speed_mps,
                sample.result.step.target_speed_mps,
                sample.result.plan.target_speed_mps,
                sample.result.command.accel_mps2,
                sample.result.command.brake_percent,
                sample.result.command.steering_torque,
                sample.jerk_mps3,
                boolLabel(sample.result.step.driver_override),
                boolLabel(sample.result.guardrailActive()),
                sample.result.sensors.can.label(),
                sample.result.sensors.camera.label(),
                sample.result.sensors.gps.label(),
                sample.result.snapshot.ready_services,
                sample.result.snapshot.degraded_services,
                sample.result.snapshot.failed_services,
                sample.result.step.note,
            },
        );

        previous_accel = sample.result.command.accel_mps2;
        previous_tick_ms = sample.result.step.tick_ms;
    }
}

pub fn renderDashboardLiveSse(
    writer: anytype,
    allocator: std.mem.Allocator,
    path: ?[]const u8,
    speed: f64,
) !void {
    var scenario = try virtual.loadScenario(allocator, path);
    defer scenario.deinit(allocator);

    var state = try virtual.initSimulationState();
    var previous_accel: ?f32 = null;
    var previous_tick_ms: ?u32 = null;
    var previous_sequence: u64 = 0;

    try renderSseEvent(writer, "reset", .{
        .scenarioName = std.fs.path.basename(scenario.name),
        .scenarioPath = scenario.name,
        .totalTicks = scenario.steps.len,
        .speed = speed,
        .source = "zigRuntimeStream",
    });

    for (scenario.steps, 0..) |step, index| {
        const sample = try runSample(&state, step, previous_accel, previous_tick_ms);
        try renderDashboardTickSse(writer, sample, state.bus, previous_sequence, index, scenario.steps.len);

        previous_accel = sample.result.command.accel_mps2;
        previous_tick_ms = sample.result.step.tick_ms;
        previous_sequence = @as(u64, @intCast(sample.result.snapshot.published_events));

        if (index + 1 < scenario.steps.len) {
            const delay_ns = computeLiveDelayNs(step.tick_ms, scenario.steps[index + 1].tick_ms, speed);
            if (delay_ns > 0) std.Thread.sleep(delay_ns);
        }
    }

    try renderSseEvent(writer, "complete", .{
        .scenarioName = std.fs.path.basename(scenario.name),
        .totalTicks = scenario.steps.len,
        .publishedFrames = state.bus.totalPublished(),
        .source = "zigRuntimeStream",
    });
}

pub fn summarize(allocator: std.mem.Allocator, path: ?[]const u8) !ReplaySummary {
    var scenario = try virtual.loadScenario(allocator, path);
    defer scenario.deinit(allocator);

    var state = try virtual.initSimulationState();
    var summary = ReplaySummary{};
    var previous_accel: ?f32 = null;
    var previous_tick_ms: ?u32 = null;

    for (scenario.steps) |step| {
        const sample = try runSample(&state, step, previous_accel, previous_tick_ms);
        updateSummary(&summary, sample);
        previous_accel = sample.result.command.accel_mps2;
        previous_tick_ms = sample.result.step.tick_ms;
    }

    return summary;
}

fn runSample(
    state: *virtual.SimulationState,
    step: virtual.VirtualStep,
    previous_accel: ?f32,
    previous_tick_ms: ?u32,
) !ReplaySample {
    const result = try virtual.simulateStep(state, step);
    const jerk = computeJerk(previous_accel, previous_tick_ms, result);
    return .{
        .result = result,
        .risk = classifyRisk(result, jerk),
        .jerk_mps3 = jerk,
    };
}

fn renderSseEvent(writer: anytype, event_name: []const u8, payload: anytype) !void {
    try writer.print("event: {s}\n", .{event_name});
    try writer.print("data: {f}\n\n", .{std.json.fmt(payload, .{})});
}

fn computeLiveDelayNs(current_tick_ms: u32, next_tick_ms: u32, speed: f64) u64 {
    if (speed <= 0) return 0;
    if (next_tick_ms <= current_tick_ms) return 0;

    const delta_ms = @as(f64, @floatFromInt(next_tick_ms - current_tick_ms));
    const delay_ns = (delta_ms / speed) * @as(f64, @floatFromInt(std.time.ns_per_ms));
    if (delay_ns <= 0) return 0;
    return @as(u64, @intFromFloat(delay_ns));
}

fn renderDashboardTickSse(
    writer: anytype,
    sample: ReplaySample,
    bus: anytype,
    previous_sequence: u64,
    index: usize,
    total_ticks: usize,
) !void {
    var payload_buffers: [service.services.len][256]u8 = undefined;
    var frames: [service.services.len]ServiceFrameView = undefined;
    var frame_count: usize = 0;
    var tick_frame_count: usize = 0;

    var bus_index: usize = 0;
    while (bus_index < bus.len()) : (bus_index += 1) {
        const frame = bus.at(bus_index).?;
        if (frame.sequence <= previous_sequence) continue;

        tick_frame_count += 1;

        const existing_index = findServiceFrameIndex(frames[0..frame_count], frame.service_id);
        const target_index = existing_index orelse blk: {
            const appended_index = frame_count;
            frame_count += 1;
            break :blk appended_index;
        };

        frames[target_index] = .{
            .sequence = frame.sequence,
            .timestampNs = frame.timestamp_ns,
            .serviceId = frame.service_id,
            .topic = message.topicName(frame.topic),
            .state = frame.state.label(),
            .payloadKind = message.payloadKindName(frame.payload),
            .payloadSummary = message.payloadSummary(frame.payload, &payload_buffers[target_index]),
            .tickMs = sample.result.step.tick_ms,
        };
    }

    sortServiceFrames(frames[0..frame_count]);

    const tick = DashboardTick{
        .tickMs = sample.result.step.tick_ms,
        .note = sample.result.step.note,
        .risk = sample.risk.label(),
        .canState = sample.result.sensors.can.label(),
        .cameraState = sample.result.sensors.camera.label(),
        .gpsState = sample.result.sensors.gps.label(),
        .guardrail = sample.result.guardrailActive(),
        .override = sample.result.step.driver_override,
        .requestedSpeedMps = sample.result.step.target_speed_mps,
        .effectiveSpeedMps = sample.result.plan.target_speed_mps,
        .accelMps2 = sample.result.command.accel_mps2,
        .brakePercent = sample.result.command.brake_percent,
        .steeringTorque = sample.result.command.steering_torque,
        .laneConfidence = sample.result.playback.snapshot.model_v2.lane_confidence,
        .leadDistanceM = sample.result.playback.snapshot.model_v2.lead_distance_m,
        .cameraWidth = sample.result.playback.snapshot.road_camera_state.width,
        .cameraHeight = sample.result.playback.snapshot.road_camera_state.height,
        .busFrameCount = tick_frame_count,
        .publishedFrames = sample.result.snapshot.published_events,
        .degradedServices = sample.result.snapshot.degraded_services,
        .failedServices = sample.result.snapshot.failed_services,
        .serviceFrames = frames[0..frame_count],
    };

    try renderSseEvent(writer, "tick", .{
        .index = index,
        .totalTicks = total_ticks,
        .tick = tick,
    });
}

fn findServiceFrameIndex(frames: []const ServiceFrameView, service_id: []const u8) ?usize {
    for (frames, 0..) |frame, index| {
        if (std.mem.eql(u8, frame.serviceId, service_id)) return index;
    }
    return null;
}

fn sortServiceFrames(frames: []ServiceFrameView) void {
    var index: usize = 0;
    while (index < frames.len) : (index += 1) {
        var inner: usize = index + 1;
        while (inner < frames.len) : (inner += 1) {
            if (std.mem.order(u8, frames[index].serviceId, frames[inner].serviceId) == .gt) {
                const temp = frames[index];
                frames[index] = frames[inner];
                frames[inner] = temp;
            }
        }
    }
}

fn classifyRisk(result: virtual.StepResult, jerk_mps3: f32) RiskLevel {
    if (result.snapshot.failed_services > 0) return .intervention;
    if (result.command.brake_percent >= 75.0) return .intervention;
    if (@abs(jerk_mps3) >= 6.0) return .intervention;

    if (result.step.driver_override) return .caution;
    if (result.snapshot.degraded_services > 0) return .caution;
    if (result.command.brake_percent >= 25.0) return .caution;
    if (@abs(result.command.steering_torque) >= 0.75) return .caution;
    if (@abs(jerk_mps3) >= 3.0) return .caution;

    return .nominal;
}

fn computeJerk(
    previous_accel: ?f32,
    previous_tick_ms: ?u32,
    result: virtual.StepResult,
) f32 {
    if (previous_accel == null or previous_tick_ms == null) return 0.0;

    const delta_ms = result.step.tick_ms - previous_tick_ms.?;
    if (delta_ms == 0) return 0.0;

    const delta_seconds = @as(f32, @floatFromInt(delta_ms)) / 1000.0;
    return (result.command.accel_mps2 - previous_accel.?) / delta_seconds;
}

fn updateSummary(summary: *ReplaySummary, sample: ReplaySample) void {
    summary.ticks += 1;
    if (sample.result.step.driver_override) summary.override_ticks += 1;
    if (sample.result.guardrailActive()) summary.guardrail_ticks += 1;
    if (sample.result.snapshot.degraded_services > 0) summary.degraded_ticks += 1;
    if (sample.result.snapshot.failed_services > 0) summary.failed_ticks += 1;
    summary.max_brake_percent = @max(summary.max_brake_percent, sample.result.command.brake_percent);
    summary.max_abs_jerk_mps3 = @max(summary.max_abs_jerk_mps3, @abs(sample.jerk_mps3));

    switch (sample.risk) {
        .nominal => summary.nominal_ticks += 1,
        .caution => summary.caution_ticks += 1,
        .intervention => summary.intervention_ticks += 1,
    }
}

fn boolLabel(value: bool) []const u8 {
    return if (value) "true" else "false";
}

const ServiceFrameView = struct {
    sequence: u64,
    timestampNs: i128,
    serviceId: []const u8,
    topic: []const u8,
    state: []const u8,
    payloadKind: []const u8,
    payloadSummary: []const u8,
    tickMs: u32,
};

const DashboardTick = struct {
    tickMs: u32,
    note: []const u8,
    risk: []const u8,
    canState: []const u8,
    cameraState: []const u8,
    gpsState: []const u8,
    guardrail: bool,
    override: bool,
    requestedSpeedMps: f32,
    effectiveSpeedMps: f32,
    accelMps2: f32,
    brakePercent: f32,
    steeringTorque: f32,
    laneConfidence: f32,
    leadDistanceM: f32,
    cameraWidth: u16,
    cameraHeight: u16,
    busFrameCount: usize,
    publishedFrames: usize,
    degradedServices: usize,
    failedServices: usize,
    serviceFrames: []const ServiceFrameView,
};

test "replay summary flags caution and intervention ticks" {
    const summary = try summarize(std.testing.allocator, null);

    try std.testing.expectEqual(@as(usize, 8), summary.ticks);
    try std.testing.expect(summary.caution_ticks > 0);
    try std.testing.expect(summary.intervention_ticks > 0);
    try std.testing.expect(summary.guardrail_ticks > 0);
    try std.testing.expect(summary.max_brake_percent >= 100.0);
}

test "driver override keeps controller outputs zero in replay path" {
    const command = controller.computeCommand(.{
        .target_speed_mps = 6.0,
        .target_curvature = 0.1,
        .driver_override = true,
    }, 6.0);

    try std.testing.expectEqual(@as(f32, 0), command.accel_mps2);
    try std.testing.expectEqual(@as(f32, 0), command.brake_percent);
}

test "dashboard live SSE includes reset, tick, and complete events" {
    var list = std.ArrayList(u8).init(std.testing.allocator);
    defer list.deinit();

    try renderDashboardLiveSse(list.writer(), std.testing.allocator, null, 1000.0);

    try std.testing.expect(std.mem.indexOf(u8, list.items, "event: reset") != null);
    try std.testing.expect(std.mem.indexOf(u8, list.items, "\"publishedFrames\":14") != null);
    try std.testing.expect(std.mem.indexOf(u8, list.items, "event: complete") != null);
    try std.testing.expect(std.mem.indexOf(u8, list.items, "\"source\":\"zigRuntimeStream\"") != null);
}
