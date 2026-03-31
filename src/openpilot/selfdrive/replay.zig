const std = @import("std");
const controller = @import("controller.zig");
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
