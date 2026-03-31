const std = @import("std");
const message = @import("../../cereal/message.zig");
const schema = @import("../../cereal/schema.zig");
const manager = @import("../manager.zig");
const controller = @import("../../selfdrive/controller.zig");
const event_bus = @import("../../cereal/bus.zig");

pub const StreamHealth = enum {
    nominal,
    degraded,
    failed,

    pub fn label(self: StreamHealth) []const u8 {
        return switch (self) {
            .nominal => "nominal",
            .degraded => "degraded",
            .failed => "failed",
        };
    }
};

pub const VirtualStep = struct {
    tick_ms: u32,
    speed_mps: f32,
    target_speed_mps: f32,
    target_curvature: f32,
    can_rx_frames: u16,
    can_tx_frames: u16,
    camera_frames: u16,
    camera_latency_ms: u16,
    gps_satellites: u8,
    gps_horizontal_error_m: f32,
    driver_override: bool,
    note: []const u8,
};

pub const SensorAssessment = struct {
    can: StreamHealth,
    camera: StreamHealth,
    gps: StreamHealth,

    pub fn anyDegraded(self: SensorAssessment) bool {
        return self.can == .degraded or self.camera == .degraded or self.gps == .degraded;
    }

    pub fn anyFailed(self: SensorAssessment) bool {
        return self.can == .failed or self.camera == .failed or self.gps == .failed;
    }
};

pub const PlaybackArtifacts = struct {
    can_frames: [4]schema.CanFrame = undefined,
    can_frame_count: usize = 0,
    snapshot: schema.PlaybackSnapshot,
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

pub const SimulationState = struct {
    supervisor: manager.Supervisor,
    bus: event_bus.RuntimeBus,
};

pub const StepResult = struct {
    step: VirtualStep,
    plan: controller.PlannerOutput,
    command: controller.ActuatorCommand,
    sensors: SensorAssessment,
    playback: PlaybackArtifacts,
    snapshot: manager.RuntimeSnapshot,

    pub fn guardrailActive(self: StepResult) bool {
        return hasGuardrailAdjustment(self.step, self.plan);
    }
};

const builtin_name = "virtual-commute";
const legacy_header =
    "tick_ms,speed_mps,target_speed_mps,target_curvature,can_ok,camera_ok,gps_ok,driver_override,note";
const stream_header =
    "tick_ms,speed_mps,target_speed_mps,target_curvature,can_rx_frames,can_tx_frames,camera_frames,camera_latency_ms,gps_satellites,gps_horizontal_error_m,driver_override,note";

const ScenarioFormat = enum {
    legacy,
    streams,
};

pub const builtin_steps = [_]VirtualStep{
    .{
        .tick_ms = 0,
        .speed_mps = 0.0,
        .target_speed_mps = 4.0,
        .target_curvature = 0.0,
        .can_rx_frames = 128,
        .can_tx_frames = 42,
        .camera_frames = 12,
        .camera_latency_ms = 24,
        .gps_satellites = 10,
        .gps_horizontal_error_m = 0.7,
        .driver_override = false,
        .note = "boot-rollout",
    },
    .{
        .tick_ms = 500,
        .speed_mps = 3.0,
        .target_speed_mps = 8.0,
        .target_curvature = 0.01,
        .can_rx_frames = 122,
        .can_tx_frames = 40,
        .camera_frames = 12,
        .camera_latency_ms = 28,
        .gps_satellites = 10,
        .gps_horizontal_error_m = 0.8,
        .driver_override = false,
        .note = "merge-lane",
    },
    .{
        .tick_ms = 1000,
        .speed_mps = 7.0,
        .target_speed_mps = 11.0,
        .target_curvature = 0.03,
        .can_rx_frames = 118,
        .can_tx_frames = 39,
        .camera_frames = 12,
        .camera_latency_ms = 31,
        .gps_satellites = 9,
        .gps_horizontal_error_m = 0.9,
        .driver_override = false,
        .note = "highway-bend",
    },
    .{
        .tick_ms = 1500,
        .speed_mps = 10.0,
        .target_speed_mps = 12.0,
        .target_curvature = 0.04,
        .can_rx_frames = 112,
        .can_tx_frames = 36,
        .camera_frames = 2,
        .camera_latency_ms = 180,
        .gps_satellites = 9,
        .gps_horizontal_error_m = 1.0,
        .driver_override = false,
        .note = "camera-drop",
    },
    .{
        .tick_ms = 2000,
        .speed_mps = 9.0,
        .target_speed_mps = 10.5,
        .target_curvature = 0.02,
        .can_rx_frames = 108,
        .can_tx_frames = 34,
        .camera_frames = 11,
        .camera_latency_ms = 35,
        .gps_satellites = 4,
        .gps_horizontal_error_m = 6.5,
        .driver_override = false,
        .note = "gps-jitter",
    },
    .{
        .tick_ms = 2500,
        .speed_mps = 8.0,
        .target_speed_mps = 9.0,
        .target_curvature = 0.0,
        .can_rx_frames = 0,
        .can_tx_frames = 0,
        .camera_frames = 10,
        .camera_latency_ms = 42,
        .gps_satellites = 8,
        .gps_horizontal_error_m = 1.2,
        .driver_override = false,
        .note = "can-fault",
    },
    .{
        .tick_ms = 3000,
        .speed_mps = 6.0,
        .target_speed_mps = 6.0,
        .target_curvature = 0.01,
        .can_rx_frames = 126,
        .can_tx_frames = 41,
        .camera_frames = 12,
        .camera_latency_ms = 27,
        .gps_satellites = 9,
        .gps_horizontal_error_m = 0.8,
        .driver_override = true,
        .note = "driver-override",
    },
    .{
        .tick_ms = 3500,
        .speed_mps = 5.0,
        .target_speed_mps = 7.0,
        .target_curvature = 0.02,
        .can_rx_frames = 130,
        .can_tx_frames = 44,
        .camera_frames = 13,
        .camera_latency_ms = 23,
        .gps_satellites = 11,
        .gps_horizontal_error_m = 0.6,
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

    var format: ?ScenarioFormat = null;
    var saw_header = false;
    var lines = std.mem.tokenizeScalar(u8, bytes, '\n');
    while (lines.next()) |raw_line| {
        const line = std.mem.trim(u8, raw_line, " \r\t");
        if (line.len == 0 or line[0] == '#') continue;

        if (!saw_header) {
            format = if (std.mem.eql(u8, line, stream_header))
                .streams
            else if (std.mem.eql(u8, line, legacy_header))
                .legacy
            else
                return error.InvalidScenarioHeader;
            saw_header = true;
            continue;
        }

        try parsed.append(try parseStep(line, format.?));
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

    var state = try initSimulationState();

    try writer.print("Virtual hardware simulation\n", .{});
    try writer.print("Scenario: {s}\n", .{scenario.name});

    for (scenario.steps, 0..) |step, index| {
        const result = try simulateStep(&state, step);
        try writer.print(
            "{d}. {d} ms speed {d:.2} -> request {d:.2} plan {d:.2} accel {d:.2} brake {d:.2} steer {d:.2}\n",
            .{
                index + 1,
                result.step.tick_ms,
                result.step.speed_mps,
                result.step.target_speed_mps,
                result.plan.target_speed_mps,
                result.command.accel_mps2,
                result.command.brake_percent,
                result.command.steering_torque,
            },
        );
        try writer.print(
            "   streams can {d}/{d} [{s}] camera {d}f {d} ms [{s}] gps {d} sats {d:.1} m [{s}] override={s} guardrail={s} note={s}\n",
            .{
                result.step.can_rx_frames,
                result.step.can_tx_frames,
                result.sensors.can.label(),
                result.step.camera_frames,
                result.step.camera_latency_ms,
                result.sensors.camera.label(),
                result.step.gps_satellites,
                result.step.gps_horizontal_error_m,
                result.sensors.gps.label(),
                boolLabel(result.step.driver_override),
                boolLabel(result.guardrailActive()),
                result.step.note,
            },
        );
        try writer.print(
            "   runtime ready={d} degraded={d} failed={d} events={d}\n",
            .{
                result.snapshot.ready_services,
                result.snapshot.degraded_services,
                result.snapshot.failed_services,
                result.snapshot.published_events,
            },
        );
    }

    const final = state.supervisor.snapshot(state.bus.totalPublished());
    try writer.print("\nFinal runtime health\n", .{});
    try state.supervisor.renderHealth(writer);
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

    var state = try initSimulationState();

    try writer.print(
        "tick_ms|speed_mps|target_speed_mps|effective_target_speed_mps|accel_mps2|brake_percent|steering_torque|can_rx_frames|can_tx_frames|camera_frames|camera_latency_ms|gps_satellites|gps_horizontal_error_m|driver_override|can_state|camera_state|gps_state|ready_services|degraded_services|failed_services|note\n",
        .{},
    );

    for (scenario.steps) |step| {
        const result = try simulateStep(&state, step);

        try writer.print(
            "{d}|{d:.2}|{d:.2}|{d:.2}|{d:.2}|{d:.2}|{d:.2}|{d}|{d}|{d}|{d}|{d}|{d:.2}|{s}|{s}|{s}|{s}|{d}|{d}|{d}|{s}\n",
            .{
                result.step.tick_ms,
                result.step.speed_mps,
                result.step.target_speed_mps,
                result.plan.target_speed_mps,
                result.command.accel_mps2,
                result.command.brake_percent,
                result.command.steering_torque,
                result.step.can_rx_frames,
                result.step.can_tx_frames,
                result.step.camera_frames,
                result.step.camera_latency_ms,
                result.step.gps_satellites,
                result.step.gps_horizontal_error_m,
                boolLabel(result.step.driver_override),
                result.sensors.can.label(),
                result.sensors.camera.label(),
                result.sensors.gps.label(),
                result.snapshot.ready_services,
                result.snapshot.degraded_services,
                result.snapshot.failed_services,
                result.step.note,
            },
        );
    }
}

pub fn renderPlayback(writer: anytype, allocator: std.mem.Allocator, path: ?[]const u8) !void {
    var scenario = try loadScenario(allocator, path);
    defer scenario.deinit(allocator);

    var state = try initSimulationState();

    try writer.print("Virtual payload playback\n", .{});
    try writer.print("Scenario: {s}\n", .{scenario.name});

    for (scenario.steps, 0..) |step, index| {
        const result = try simulateStep(&state, step);
        const camera = result.playback.snapshot.road_camera_state;
        const car = result.playback.snapshot.car_state;
        const controls = result.playback.snapshot.controls_state;
        try writer.print(
            "{d}. {d} ms can frames {d} frame {d} {s} speed {d:.2}->{d:.2} accel {d:.2} brake {d:.2}\n",
            .{
                index + 1,
                result.step.tick_ms,
                result.playback.can_frame_count,
                camera.frame_id,
                camera.scene_tag,
                car.speed_mps,
                controls.target_speed_mps,
                controls.accel_mps2,
                controls.brake_percent,
            },
        );

        if (result.playback.can_frame_count == 0) {
            try writer.print("   can frames unavailable [{s}]\n", .{result.sensors.can.label()});
        } else {
            for (result.playback.can_frames[0..result.playback.can_frame_count]) |frame| {
                var payload_buffer: [16]u8 = undefined;
                try writer.print(
                    "   can bus {d} addr 0x{x:0>3} {s} payload {s}\n",
                    .{
                        frame.bus,
                        frame.address,
                        frame.label(),
                        schema.payloadHex(frame.payload, &payload_buffer),
                    },
                );
            }
        }

        try writer.print(
            "   frame {d}x{d} lane {d:.2} lead {d:.2} exposure {d:.2} sensors can={s} camera={s} gps={s} note={s}\n",
            .{
                camera.width,
                camera.height,
                camera.lane_confidence,
                camera.lead_distance_m,
                camera.exposure_ratio,
                result.sensors.can.label(),
                result.sensors.camera.label(),
                result.sensors.gps.label(),
                result.step.note,
            },
        );
    }
}

pub fn renderPlaybackTrace(writer: anytype, allocator: std.mem.Allocator, path: ?[]const u8) !void {
    var scenario = try loadScenario(allocator, path);
    defer scenario.deinit(allocator);

    var state = try initSimulationState();

    try writer.print(
        "tick_ms|can_frame_count|car_state_payload|model_v2_payload|controls_state_payload|device_state_payload|frame_id|frame_scene|frame_width|frame_height|lane_confidence|lead_distance_m|exposure_ratio|can_state|camera_state|gps_state|note\n",
        .{},
    );

    for (scenario.steps) |step| {
        const result = try simulateStep(&state, step);

        var speed_payload = [_]u8{ '-', '-' };
        var path_payload = [_]u8{ '-', '-' };
        var actuator_payload = [_]u8{ '-', '-' };
        var health_payload = [_]u8{ '-', '-' };

        const car_state_frame = findFrame(result.playback, .car_state);
        const model_v2_frame = findFrame(result.playback, .model_v2);
        const controls_state_frame = findFrame(result.playback, .controls_state);
        const device_state_frame = findFrame(result.playback, .device_state);

        var speed_buffer: [16]u8 = undefined;
        var path_buffer: [16]u8 = undefined;
        var actuator_buffer: [16]u8 = undefined;
        var health_buffer: [16]u8 = undefined;
        const camera = result.playback.snapshot.road_camera_state;

        try writer.print(
            "{d}|{d}|{s}|{s}|{s}|{s}|{d}|{s}|{d}|{d}|{d:.2}|{d:.2}|{d:.2}|{s}|{s}|{s}|{s}\n",
            .{
                result.step.tick_ms,
                result.playback.can_frame_count,
                if (car_state_frame) |frame| schema.payloadHex(frame.payload, &speed_buffer) else speed_payload[0..],
                if (model_v2_frame) |frame| schema.payloadHex(frame.payload, &path_buffer) else path_payload[0..],
                if (controls_state_frame) |frame| schema.payloadHex(frame.payload, &actuator_buffer) else actuator_payload[0..],
                if (device_state_frame) |frame| schema.payloadHex(frame.payload, &health_buffer) else health_payload[0..],
                camera.frame_id,
                camera.scene_tag,
                camera.width,
                camera.height,
                camera.lane_confidence,
                camera.lead_distance_m,
                camera.exposure_ratio,
                result.sensors.can.label(),
                result.sensors.camera.label(),
                result.sensors.gps.label(),
                result.step.note,
            },
        );
    }
}

pub fn renderPlaybackSchema(writer: anytype, allocator: std.mem.Allocator, path: ?[]const u8) !void {
    var scenario = try loadScenario(allocator, path);
    defer scenario.deinit(allocator);

    var state = try initSimulationState();

    try writer.print("Virtual playback schema\n", .{});
    try writer.print("Scenario: {s}\n", .{scenario.name});

    for (scenario.steps, 0..) |step, index| {
        const result = try simulateStep(&state, step);
        const snapshot = result.playback.snapshot;

        try writer.print(
            "{d}. {d} ms carState speed {d:.2} request {d:.2} rx {d} tx {d} can={s}\n",
            .{
                index + 1,
                result.step.tick_ms,
                snapshot.car_state.speed_mps,
                snapshot.car_state.requested_speed_mps,
                snapshot.car_state.can_rx_frames,
                snapshot.car_state.can_tx_frames,
                snapshot.car_state.can_state.label(),
            },
        );
        try writer.print(
            "   modelV2 request curvature {d:.3} target {d:.3} lane {d:.2} lead {d:.2} scene={s}\n",
            .{
                snapshot.model_v2.requested_curvature,
                snapshot.model_v2.target_curvature,
                snapshot.model_v2.lane_confidence,
                snapshot.model_v2.lead_distance_m,
                snapshot.model_v2.scene_tag,
            },
        );
        try writer.print(
            "   controlsState target {d:.2} accel {d:.2} brake {d:.2} steer {d:.2} override={s} guardrail={s}\n",
            .{
                snapshot.controls_state.target_speed_mps,
                snapshot.controls_state.accel_mps2,
                snapshot.controls_state.brake_percent,
                snapshot.controls_state.steering_torque,
                boolLabel(snapshot.controls_state.driver_override),
                boolLabel(snapshot.controls_state.guardrail_active),
            },
        );
        try writer.print(
            "   deviceState can={s} camera={s} gps={s} frames {d} latency {d}ms sats {d} err {d:.1}m\n",
            .{
                snapshot.device_state.can_state.label(),
                snapshot.device_state.camera_state.label(),
                snapshot.device_state.gps_state.label(),
                snapshot.device_state.camera_frames,
                snapshot.device_state.camera_latency_ms,
                snapshot.device_state.gps_satellites,
                snapshot.device_state.gps_horizontal_error_m,
            },
        );
        try writer.print(
            "   roadCameraState frame {d} {d}x{d} exposure {d:.2} note={s}\n",
            .{
                snapshot.road_camera_state.frame_id,
                snapshot.road_camera_state.width,
                snapshot.road_camera_state.height,
                snapshot.road_camera_state.exposure_ratio,
                step.note,
            },
        );
    }
}

pub fn renderPlaybackSchemaTrace(writer: anytype, allocator: std.mem.Allocator, path: ?[]const u8) !void {
    var scenario = try loadScenario(allocator, path);
    defer scenario.deinit(allocator);

    var state = try initSimulationState();

    try writer.print(
        "tick_ms|car_speed_mps|requested_speed_mps|effective_speed_mps|can_rx_frames|can_tx_frames|can_state|requested_curvature|effective_curvature|lane_confidence|lead_distance_m|accel_mps2|brake_percent|steering_torque|driver_override|guardrail|camera_width|camera_height|camera_state|gps_satellites|gps_error_m|gps_state|note\n",
        .{},
    );

    for (scenario.steps) |step| {
        const result = try simulateStep(&state, step);
        const snapshot = result.playback.snapshot;

        try writer.print(
            "{d}|{d:.2}|{d:.2}|{d:.2}|{d}|{d}|{s}|{d:.3}|{d:.3}|{d:.2}|{d:.2}|{d:.2}|{d:.2}|{d:.2}|{s}|{s}|{d}|{d}|{s}|{d}|{d:.2}|{s}|{s}\n",
            .{
                result.step.tick_ms,
                snapshot.car_state.speed_mps,
                snapshot.car_state.requested_speed_mps,
                snapshot.controls_state.target_speed_mps,
                snapshot.car_state.can_rx_frames,
                snapshot.car_state.can_tx_frames,
                snapshot.car_state.can_state.label(),
                snapshot.model_v2.requested_curvature,
                snapshot.model_v2.target_curvature,
                snapshot.model_v2.lane_confidence,
                snapshot.model_v2.lead_distance_m,
                snapshot.controls_state.accel_mps2,
                snapshot.controls_state.brake_percent,
                snapshot.controls_state.steering_torque,
                boolLabel(snapshot.controls_state.driver_override),
                boolLabel(snapshot.controls_state.guardrail_active),
                snapshot.road_camera_state.width,
                snapshot.road_camera_state.height,
                snapshot.road_camera_state.camera_state.label(),
                snapshot.live_pose.gps_satellites,
                snapshot.live_pose.gps_horizontal_error_m,
                snapshot.live_pose.gps_state.label(),
                step.note,
            },
        );
    }
}

pub fn renderMessageBus(writer: anytype, allocator: std.mem.Allocator, path: ?[]const u8) !void {
    var scenario = try loadScenario(allocator, path);
    defer scenario.deinit(allocator);

    var state = try initSimulationState();

    for (scenario.steps) |step| {
        _ = try simulateStep(&state, step);
    }

    try writer.print("Virtual runtime message bus\n", .{});
    try writer.print("Scenario: {s}\n", .{scenario.name});
    try writer.print("Retained frames: {d}\n", .{state.bus.len()});
    try writer.print("Total published frames: {d}\n\n", .{state.bus.totalPublished()});
    try state.bus.render(writer);
}

pub fn renderMessageBusTrace(writer: anytype, allocator: std.mem.Allocator, path: ?[]const u8) !void {
    var scenario = try loadScenario(allocator, path);
    defer scenario.deinit(allocator);

    var state = try initSimulationState();

    for (scenario.steps) |step| {
        _ = try simulateStep(&state, step);
    }

    try writer.print(
        "sequence|timestamp_ns|service_id|topic|state|payload_kind|payload_summary\n",
        .{},
    );

    var index: usize = 0;
    while (index < state.bus.len()) : (index += 1) {
        const frame = state.bus.at(index).?;
        var payload_buffer: [256]u8 = undefined;
        try writer.print(
            "{d}|{d}|{s}|{s}|{s}|{s}|{s}\n",
            .{
                frame.sequence,
                frame.timestamp_ns,
                frame.service_id,
                message.topicName(frame.topic),
                frame.state.label(),
                message.payloadKindName(frame.payload),
                message.payloadSummary(frame.payload, &payload_buffer),
            },
        );
    }
}

pub fn initSimulationState() !SimulationState {
    var bus = event_bus.RuntimeBus.init();
    const supervisor = try manager.bootSupervisor(&bus, "virtual startup");
    return .{
        .supervisor = supervisor,
        .bus = bus,
    };
}

pub fn simulateStep(state: *SimulationState, step: VirtualStep) !StepResult {
    const tick_ns = @as(i128, @intCast(step.tick_ms)) * 1_000_000;
    const sensors = assessStep(step);
    try applyHardwareState(&state.supervisor, &state.bus, sensors, tick_ns);

    const plan = derivePlannerOutput(step, sensors);

    const command = controller.computeCommand(plan, step.speed_mps);
    const playback = derivePlayback(step, plan, command, sensors);
    try publishPlaybackMessages(&state.supervisor, &state.bus, tick_ns, playback.snapshot);

    return .{
        .step = step,
        .plan = plan,
        .command = command,
        .sensors = sensors,
        .playback = playback,
        .snapshot = state.supervisor.snapshot(state.bus.totalPublished()),
    };
}

fn applyHardwareState(
    supervisor: *manager.Supervisor,
    runtime_bus: *event_bus.RuntimeBus,
    sensors: SensorAssessment,
    tick_ns: i128,
) !void {
    switch (sensors.can) {
        .nominal => try transitionIfNeeded(supervisor, runtime_bus, "pandad", .ready, tick_ns, "can traffic nominal"),
        .degraded => try transitionIfNeeded(supervisor, runtime_bus, "pandad", .degraded, tick_ns, "can traffic degraded"),
        .failed => try transitionIfNeeded(supervisor, runtime_bus, "pandad", .failed, tick_ns, "can traffic lost"),
    }

    switch (sensors.camera) {
        .nominal => {
            try transitionIfNeeded(supervisor, runtime_bus, "camerad", .ready, tick_ns, "camera stream nominal");
            try transitionIfNeeded(supervisor, runtime_bus, "modeld", .ready, tick_ns, "perception nominal");
            try transitionIfNeeded(supervisor, runtime_bus, "monitoringd", .ready, tick_ns, "driver monitoring nominal");
        },
        .degraded => {
            try transitionIfNeeded(supervisor, runtime_bus, "camerad", .degraded, tick_ns, "camera stream degraded");
            try transitionIfNeeded(supervisor, runtime_bus, "modeld", .degraded, tick_ns, "perception degraded");
            try transitionIfNeeded(supervisor, runtime_bus, "monitoringd", .degraded, tick_ns, "driver monitoring degraded");
        },
        .failed => {
            try transitionIfNeeded(supervisor, runtime_bus, "camerad", .failed, tick_ns, "camera stream lost");
            try transitionIfNeeded(supervisor, runtime_bus, "modeld", .failed, tick_ns, "perception lost");
            try transitionIfNeeded(supervisor, runtime_bus, "monitoringd", .failed, tick_ns, "driver monitoring lost");
        },
    }

    if (sensors.can == .failed) {
        try transitionIfNeeded(supervisor, runtime_bus, "locationd", .failed, tick_ns, "can dependency lost");
    } else {
        switch (sensors.gps) {
            .nominal => try transitionIfNeeded(supervisor, runtime_bus, "locationd", .ready, tick_ns, "gps solution nominal"),
            .degraded => try transitionIfNeeded(supervisor, runtime_bus, "locationd", .degraded, tick_ns, "gps solution degraded"),
            .failed => try transitionIfNeeded(supervisor, runtime_bus, "locationd", .failed, tick_ns, "gps solution lost"),
        }
    }

    if (sensors.anyFailed()) {
        try transitionIfNeeded(supervisor, runtime_bus, "selfdrived", .failed, tick_ns, "critical sensor stream lost");
        return;
    }

    if (sensors.anyDegraded()) {
        try transitionIfNeeded(supervisor, runtime_bus, "selfdrived", .degraded, tick_ns, "sensor stream degraded");
        return;
    }

    try transitionIfNeeded(supervisor, runtime_bus, "selfdrived", .ready, tick_ns, "control streams nominal");
}

fn publishPlaybackMessages(
    supervisor: *manager.Supervisor,
    runtime_bus: *event_bus.RuntimeBus,
    tick_ns: i128,
    snapshot: schema.PlaybackSnapshot,
) !void {
    try supervisor.publishMessage(runtime_bus, "manager", .device_state, tick_ns + 100, .{
        .device_state = snapshot.device_state,
    });
    try supervisor.publishMessage(runtime_bus, "pandad", .car_state, tick_ns + 200, .{
        .car_state = snapshot.car_state,
    });
    try supervisor.publishMessage(runtime_bus, "locationd", .live_pose, tick_ns + 300, .{
        .live_pose = snapshot.live_pose,
    });
    try supervisor.publishMessage(runtime_bus, "modeld", .model_v2, tick_ns + 400, .{
        .model_v2 = snapshot.model_v2,
    });
    try supervisor.publishMessage(runtime_bus, "selfdrived", .controls_state, tick_ns + 500, .{
        .controls_state = snapshot.controls_state,
    });
    try supervisor.publishMessage(runtime_bus, "camerad", .road_camera_state, tick_ns + 600, .{
        .road_camera_state = snapshot.road_camera_state,
    });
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

fn assessStep(step: VirtualStep) SensorAssessment {
    return .{
        .can = assessCan(step),
        .camera = assessCamera(step),
        .gps = assessGps(step),
    };
}

fn assessCan(step: VirtualStep) StreamHealth {
    if (step.can_rx_frames == 0 or step.can_tx_frames == 0) return .failed;
    if (step.can_rx_frames < 40 or step.can_tx_frames < 10) return .failed;
    if (step.can_rx_frames < 90 or step.can_tx_frames < 28) return .degraded;
    return .nominal;
}

fn assessCamera(step: VirtualStep) StreamHealth {
    if (step.camera_frames == 0) return .failed;
    if (step.camera_frames < 2 or step.camera_latency_ms > 240) return .failed;
    if (step.camera_frames < 8 or step.camera_latency_ms > 120) return .degraded;
    return .nominal;
}

fn assessGps(step: VirtualStep) StreamHealth {
    if (step.gps_satellites < 3 or step.gps_horizontal_error_m > 12.0) return .failed;
    if (step.gps_satellites < 6 or step.gps_horizontal_error_m > 4.5) return .degraded;
    return .nominal;
}

fn derivePlannerOutput(step: VirtualStep, sensors: SensorAssessment) controller.PlannerOutput {
    var target_speed_mps = step.target_speed_mps;
    var target_curvature = step.target_curvature;

    switch (sensors.can) {
        .nominal => {},
        .degraded => {
            target_speed_mps = @min(target_speed_mps, step.speed_mps + 0.5);
            target_curvature *= 0.75;
        },
        .failed => {
            target_speed_mps = 0.0;
            target_curvature = 0.0;
        },
    }

    switch (sensors.camera) {
        .nominal => {},
        .degraded => {
            target_speed_mps = @min(target_speed_mps, step.speed_mps);
            target_curvature *= 0.65;
        },
        .failed => {
            target_speed_mps = @min(target_speed_mps, step.speed_mps);
            target_curvature = 0.0;
        },
    }

    switch (sensors.gps) {
        .nominal => {},
        .degraded => {
            target_speed_mps = @min(target_speed_mps, step.speed_mps + 0.5);
            target_curvature *= 0.85;
        },
        .failed => {
            target_speed_mps = @min(target_speed_mps, step.speed_mps);
            target_curvature *= 0.5;
        },
    }

    return .{
        .target_speed_mps = target_speed_mps,
        .target_curvature = target_curvature,
        .driver_override = step.driver_override,
    };
}

fn derivePlayback(
    step: VirtualStep,
    plan: controller.PlannerOutput,
    command: controller.ActuatorCommand,
    sensors: SensorAssessment,
) PlaybackArtifacts {
    const road_camera_state = deriveRoadCameraState(step, plan, sensors);
    const snapshot = schema.PlaybackSnapshot{
        .car_state = buildCarState(step, sensors),
        .controls_state = buildControlsState(step, plan, command),
        .device_state = buildDeviceState(step, sensors),
        .live_pose = buildLivePose(step, sensors),
        .model_v2 = buildModelV2(step, plan, sensors, road_camera_state),
        .road_camera_state = road_camera_state,
    };
    var artifacts = PlaybackArtifacts{
        .snapshot = snapshot,
    };

    switch (sensors.can) {
        .failed => {},
        .degraded => {
            artifacts.can_frames[0] = snapshot.car_state.encode();
            artifacts.can_frames[1] = snapshot.device_state.encode();
            artifacts.can_frame_count = 2;
        },
        .nominal => {
            artifacts.can_frames[0] = snapshot.car_state.encode();
            artifacts.can_frames[1] = snapshot.model_v2.encode();
            artifacts.can_frames[2] = snapshot.controls_state.encode();
            artifacts.can_frames[3] = snapshot.device_state.encode();
            artifacts.can_frame_count = 4;
        },
    }

    return artifacts;
}

fn deriveRoadCameraState(
    step: VirtualStep,
    plan: controller.PlannerOutput,
    sensors: SensorAssessment,
) schema.RoadCameraState {
    var width: u16 = 1920;
    var height: u16 = 1080;
    var lane_confidence: f32 = clamp01(0.96 - (@abs(plan.target_curvature) * 3.5) - (@as(f32, @floatFromInt(step.camera_latency_ms)) / 500.0));
    var exposure_ratio: f32 = 1.0 + (@as(f32, @floatFromInt(step.camera_latency_ms)) / 220.0);

    switch (sensors.camera) {
        .nominal => {},
        .degraded => {
            width = 1280;
            height = 720;
            lane_confidence = @min(lane_confidence, 0.48);
            exposure_ratio = @max(exposure_ratio, 1.45);
        },
        .failed => {
            width = 640;
            height = 360;
            lane_confidence = 0.0;
            exposure_ratio = 2.0;
        },
    }

    if (sensors.gps == .degraded) lane_confidence = @max(0.0, lane_confidence - 0.08);
    if (step.driver_override) lane_confidence = @max(0.0, lane_confidence - 0.05);

    return .{
        .frame_id = step.tick_ms / 50,
        .scene_tag = step.note,
        .width = width,
        .height = height,
        .lane_confidence = lane_confidence,
        .lead_distance_m = @max(6.0, (step.speed_mps * 2.4) + 12.0 + ((plan.target_speed_mps - step.speed_mps) * 1.5)),
        .exposure_ratio = exposure_ratio,
        .camera_state = toSchemaState(sensors.camera),
    };
}

fn buildCarState(step: VirtualStep, sensors: SensorAssessment) schema.CarState {
    return .{
        .speed_mps = step.speed_mps,
        .requested_speed_mps = step.target_speed_mps,
        .can_rx_frames = step.can_rx_frames,
        .can_tx_frames = step.can_tx_frames,
        .can_state = toSchemaState(sensors.can),
        .gps_satellites = step.gps_satellites,
        .driver_override = step.driver_override,
    };
}

fn buildModelV2(
    step: VirtualStep,
    plan: controller.PlannerOutput,
    sensors: SensorAssessment,
    road_camera_state: schema.RoadCameraState,
) schema.ModelV2 {
    return .{
        .requested_curvature = step.target_curvature,
        .target_curvature = plan.target_curvature,
        .lane_confidence = road_camera_state.lane_confidence,
        .lead_distance_m = road_camera_state.lead_distance_m,
        .scene_tag = step.note,
        .camera_state = toSchemaState(sensors.camera),
    };
}

fn buildControlsState(
    step: VirtualStep,
    plan: controller.PlannerOutput,
    command: controller.ActuatorCommand,
) schema.ControlsState {
    return .{
        .target_speed_mps = plan.target_speed_mps,
        .accel_mps2 = command.accel_mps2,
        .brake_percent = command.brake_percent,
        .steering_torque = command.steering_torque,
        .driver_override = step.driver_override,
        .guardrail_active = hasGuardrailAdjustment(step, plan),
    };
}

fn buildDeviceState(step: VirtualStep, sensors: SensorAssessment) schema.DeviceState {
    return .{
        .can_state = toSchemaState(sensors.can),
        .camera_state = toSchemaState(sensors.camera),
        .gps_state = toSchemaState(sensors.gps),
        .camera_frames = step.camera_frames,
        .camera_latency_ms = step.camera_latency_ms,
        .gps_satellites = step.gps_satellites,
        .gps_horizontal_error_m = step.gps_horizontal_error_m,
    };
}

fn buildLivePose(step: VirtualStep, sensors: SensorAssessment) schema.LivePose {
    return .{
        .gps_satellites = step.gps_satellites,
        .gps_horizontal_error_m = step.gps_horizontal_error_m,
        .gps_state = toSchemaState(sensors.gps),
    };
}

fn findFrame(playback: PlaybackArtifacts, kind: schema.CanFrameKind) ?schema.CanFrame {
    for (playback.can_frames[0..playback.can_frame_count]) |frame| {
        if (frame.kind == kind) return frame;
    }
    return null;
}

fn toSchemaState(state: StreamHealth) schema.SensorState {
    return switch (state) {
        .nominal => .nominal,
        .degraded => .degraded,
        .failed => .failed,
    };
}

fn hasGuardrailAdjustment(step: VirtualStep, plan: controller.PlannerOutput) bool {
    return @abs(plan.target_speed_mps - step.target_speed_mps) > 0.01 or
        @abs(plan.target_curvature - step.target_curvature) > 0.0001;
}

fn clamp01(value: f32) f32 {
    return @min(@as(f32, 1.0), @max(@as(f32, 0.0), value));
}

fn parseStep(line: []const u8, format: ScenarioFormat) !VirtualStep {
    return switch (format) {
        .legacy => try parseLegacyStep(line),
        .streams => try parseStreamStep(line),
    };
}

fn parseStreamStep(line: []const u8) !VirtualStep {
    var fields = std.mem.tokenizeScalar(u8, line, ',');

    const tick_ms = try parseU32(fields.next() orelse return error.InvalidScenarioRow);
    const speed_mps = try parseF32(fields.next() orelse return error.InvalidScenarioRow);
    const target_speed_mps = try parseF32(fields.next() orelse return error.InvalidScenarioRow);
    const target_curvature = try parseF32(fields.next() orelse return error.InvalidScenarioRow);
    const can_rx_frames = try parseU16(fields.next() orelse return error.InvalidScenarioRow);
    const can_tx_frames = try parseU16(fields.next() orelse return error.InvalidScenarioRow);
    const camera_frames = try parseU16(fields.next() orelse return error.InvalidScenarioRow);
    const camera_latency_ms = try parseU16(fields.next() orelse return error.InvalidScenarioRow);
    const gps_satellites = try parseU8(fields.next() orelse return error.InvalidScenarioRow);
    const gps_horizontal_error_m = try parseF32(fields.next() orelse return error.InvalidScenarioRow);
    const driver_override = try parseBool(fields.next() orelse return error.InvalidScenarioRow);
    const note = std.mem.trim(u8, fields.next() orelse return error.InvalidScenarioRow, " \r\t");

    if (fields.next() != null) return error.InvalidScenarioRow;

    return .{
        .tick_ms = tick_ms,
        .speed_mps = speed_mps,
        .target_speed_mps = target_speed_mps,
        .target_curvature = target_curvature,
        .can_rx_frames = can_rx_frames,
        .can_tx_frames = can_tx_frames,
        .camera_frames = camera_frames,
        .camera_latency_ms = camera_latency_ms,
        .gps_satellites = gps_satellites,
        .gps_horizontal_error_m = gps_horizontal_error_m,
        .driver_override = driver_override,
        .note = note,
    };
}

fn parseLegacyStep(line: []const u8) !VirtualStep {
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
        .can_rx_frames = if (can_ok) 120 else 0,
        .can_tx_frames = if (can_ok) 40 else 0,
        .camera_frames = if (camera_ok) 12 else 2,
        .camera_latency_ms = if (camera_ok) 28 else 180,
        .gps_satellites = if (gps_ok) 10 else 4,
        .gps_horizontal_error_m = if (gps_ok) 0.8 else 6.5,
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

fn parseU16(raw: []const u8) !u16 {
    return std.fmt.parseInt(u16, std.mem.trim(u8, raw, " \r\t"), 10);
}

fn parseU8(raw: []const u8) !u8 {
    return std.fmt.parseInt(u8, std.mem.trim(u8, raw, " \r\t"), 10);
}

fn parseF32(raw: []const u8) !f32 {
    return std.fmt.parseFloat(f32, std.mem.trim(u8, raw, " \r\t"));
}

fn boolLabel(value: bool) []const u8 {
    return if (value) "true" else "false";
}

test "builtin scenario exercises degraded streams, faults, and override cases" {
    try std.testing.expectEqual(@as(usize, 8), builtin_steps.len);
    try std.testing.expectEqual(StreamHealth.degraded, assessCamera(builtin_steps[3]));
    try std.testing.expectEqual(StreamHealth.degraded, assessGps(builtin_steps[4]));
    try std.testing.expectEqual(StreamHealth.failed, assessCan(builtin_steps[5]));
    try std.testing.expect(builtin_steps[6].driver_override);
}

test "parse stream scenario row" {
    const row = "500,3.0,8.0,0.01,122,40,5,140,4,6.5,false,camera-drop";
    const step = try parseStreamStep(row);

    try std.testing.expectEqual(@as(u32, 500), step.tick_ms);
    try std.testing.expectEqual(@as(u16, 122), step.can_rx_frames);
    try std.testing.expectEqual(@as(u16, 5), step.camera_frames);
    try std.testing.expectEqual(@as(u8, 4), step.gps_satellites);
    try std.testing.expectEqualStrings("camera-drop", step.note);
}

test "derived planner output applies sensor guardrails" {
    const step = builtin_steps[3];
    const plan = derivePlannerOutput(step, assessStep(step));

    try std.testing.expect(plan.target_speed_mps < step.target_speed_mps);
    try std.testing.expect(plan.target_curvature < step.target_curvature);
}

test "can failure suppresses encoded playback frames" {
    var state = try initSimulationState();
    const result = try simulateStep(&state, builtin_steps[5]);

    try std.testing.expectEqual(@as(usize, 0), result.playback.can_frame_count);
}

test "camera degradation lowers playback schema fidelity" {
    const step = builtin_steps[3];
    const sensors = assessStep(step);
    const plan = derivePlannerOutput(step, sensors);
    const command = controller.computeCommand(plan, step.speed_mps);
    const playback = derivePlayback(step, plan, command, sensors);

    try std.testing.expectEqual(@as(u16, 1280), playback.snapshot.road_camera_state.width);
    try std.testing.expect(playback.snapshot.road_camera_state.lane_confidence <= 0.48);
}

test "simulate step publishes schema messages onto the runtime bus" {
    var state = try initSimulationState();
    _ = try simulateStep(&state, builtin_steps[0]);

    try std.testing.expectEqual(@as(usize, 14), state.bus.totalPublished());
    const latest = state.bus.latest().?;
    try std.testing.expectEqualStrings("camerad", latest.service_id);
    try std.testing.expectEqual(message.Topic.road_camera_state, latest.topic);

    switch (latest.payload) {
        .road_camera_state => |camera| {
            try std.testing.expectEqual(@as(u32, 0), camera.frame_id);
            try std.testing.expectEqualStrings("boot-rollout", camera.scene_tag);
        },
        else => return error.UnexpectedPayloadKind,
    }
}
