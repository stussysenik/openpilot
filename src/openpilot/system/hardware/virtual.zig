const std = @import("std");
const message = @import("../../cereal/message.zig");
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

pub const CanPacket = struct {
    bus: u8,
    address: u16,
    label: []const u8,
    payload: [8]u8,
};

pub const CameraFrame = struct {
    frame_id: u32,
    scene_tag: []const u8,
    width: u16,
    height: u16,
    lane_confidence: f32,
    lead_distance_m: f32,
    exposure_ratio: f32,
};

pub const PlaybackArtifacts = struct {
    can_packets: [4]CanPacket = undefined,
    can_packet_count: usize = 0,
    camera_frame: CameraFrame,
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
        return @abs(self.plan.target_speed_mps - self.step.target_speed_mps) > 0.01 or
            @abs(self.plan.target_curvature - self.step.target_curvature) > 0.0001;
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

    const final = state.supervisor.snapshot(state.bus.len());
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
        try writer.print(
            "{d}. {d} ms can packets {d} frame {d} {s} lane {d:.2} lead {d:.2} exposure {d:.2}\n",
            .{
                index + 1,
                result.step.tick_ms,
                result.playback.can_packet_count,
                result.playback.camera_frame.frame_id,
                result.playback.camera_frame.scene_tag,
                result.playback.camera_frame.lane_confidence,
                result.playback.camera_frame.lead_distance_m,
                result.playback.camera_frame.exposure_ratio,
            },
        );

        if (result.playback.can_packet_count == 0) {
            try writer.print("   can packets unavailable [{s}]\n", .{result.sensors.can.label()});
        } else {
            for (result.playback.can_packets[0..result.playback.can_packet_count]) |packet| {
                var payload_buffer: [16]u8 = undefined;
                try writer.print(
                    "   can bus {d} addr 0x{x:0>3} {s} payload {s}\n",
                    .{
                        packet.bus,
                        packet.address,
                        packet.label,
                        payloadHex(packet.payload, &payload_buffer),
                    },
                );
            }
        }

        try writer.print(
            "   frame {d}x{d} sensors can={s} camera={s} gps={s} note={s}\n",
            .{
                result.playback.camera_frame.width,
                result.playback.camera_frame.height,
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
        "tick_ms|can_packet_count|speed_payload|path_payload|actuator_payload|health_payload|frame_id|frame_scene|frame_width|frame_height|lane_confidence|lead_distance_m|exposure_ratio|can_state|camera_state|gps_state|note\n",
        .{},
    );

    for (scenario.steps) |step| {
        const result = try simulateStep(&state, step);

        var speed_payload = [_]u8{ '-', '-' };
        var path_payload = [_]u8{ '-', '-' };
        var actuator_payload = [_]u8{ '-', '-' };
        var health_payload = [_]u8{ '-', '-' };

        const speed_packet = findPacket(result.playback, "speedState");
        const path_packet = findPacket(result.playback, "pathPlan");
        const actuator_packet = findPacket(result.playback, "actuatorCmd");
        const health_packet = findPacket(result.playback, "sensorHealth");

        var speed_buffer: [16]u8 = undefined;
        var path_buffer: [16]u8 = undefined;
        var actuator_buffer: [16]u8 = undefined;
        var health_buffer: [16]u8 = undefined;

        try writer.print(
            "{d}|{d}|{s}|{s}|{s}|{s}|{d}|{s}|{d}|{d}|{d:.2}|{d:.2}|{d:.2}|{s}|{s}|{s}|{s}\n",
            .{
                result.step.tick_ms,
                result.playback.can_packet_count,
                if (speed_packet) |packet| payloadHex(packet.payload, &speed_buffer) else speed_payload[0..],
                if (path_packet) |packet| payloadHex(packet.payload, &path_buffer) else path_payload[0..],
                if (actuator_packet) |packet| payloadHex(packet.payload, &actuator_buffer) else actuator_payload[0..],
                if (health_packet) |packet| payloadHex(packet.payload, &health_buffer) else health_payload[0..],
                result.playback.camera_frame.frame_id,
                result.playback.camera_frame.scene_tag,
                result.playback.camera_frame.width,
                result.playback.camera_frame.height,
                result.playback.camera_frame.lane_confidence,
                result.playback.camera_frame.lead_distance_m,
                result.playback.camera_frame.exposure_ratio,
                result.sensors.can.label(),
                result.sensors.camera.label(),
                result.sensors.gps.label(),
                result.step.note,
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

    return .{
        .step = step,
        .plan = plan,
        .command = command,
        .sensors = sensors,
        .playback = playback,
        .snapshot = state.supervisor.snapshot(state.bus.len()),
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
    var artifacts = PlaybackArtifacts{
        .camera_frame = deriveCameraFrame(step, plan, sensors),
    };

    switch (sensors.can) {
        .failed => {},
        .degraded => {
            artifacts.can_packets[0] = buildSpeedPacket(step, plan, sensors);
            artifacts.can_packets[1] = buildHealthPacket(step, sensors);
            artifacts.can_packet_count = 2;
        },
        .nominal => {
            artifacts.can_packets[0] = buildSpeedPacket(step, plan, sensors);
            artifacts.can_packets[1] = buildPathPacket(step, plan);
            artifacts.can_packets[2] = buildActuatorPacket(command);
            artifacts.can_packets[3] = buildHealthPacket(step, sensors);
            artifacts.can_packet_count = 4;
        },
    }

    return artifacts;
}

fn deriveCameraFrame(
    step: VirtualStep,
    plan: controller.PlannerOutput,
    sensors: SensorAssessment,
) CameraFrame {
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
    };
}

fn buildSpeedPacket(step: VirtualStep, plan: controller.PlannerOutput, sensors: SensorAssessment) CanPacket {
    var payload = [_]u8{0} ** 8;
    writeU16Le(payload[0..2], saturatingCastU16(step.speed_mps * 100.0));
    writeU16Le(payload[2..4], saturatingCastU16(plan.target_speed_mps * 100.0));
    payload[4] = @intFromEnum(sensors.can);
    payload[5] = step.gps_satellites;
    payload[6] = boolToByte(step.driver_override);
    payload[7] = if (step.note.len > 0) step.note[0] else 0;

    return .{
        .bus = 0,
        .address = 0x1A0,
        .label = "speedState",
        .payload = payload,
    };
}

fn buildPathPacket(step: VirtualStep, plan: controller.PlannerOutput) CanPacket {
    var payload = [_]u8{0} ** 8;
    writeI16Le(payload[0..2], saturatingCastI16(plan.target_curvature * 1000.0));
    writeI16Le(payload[2..4], saturatingCastI16(step.target_curvature * 1000.0));
    writeU16Le(payload[4..6], saturatingCastU16(step.target_speed_mps * 100.0));
    writeU16Le(payload[6..8], saturatingCastU16(plan.target_speed_mps * 100.0));

    return .{
        .bus = 0,
        .address = 0x2B0,
        .label = "pathPlan",
        .payload = payload,
    };
}

fn buildActuatorPacket(command: controller.ActuatorCommand) CanPacket {
    var payload = [_]u8{0} ** 8;
    writeI16Le(payload[0..2], saturatingCastI16(command.accel_mps2 * 100.0));
    writeU16Le(payload[2..4], saturatingCastU16(command.brake_percent * 10.0));
    writeI16Le(payload[4..6], saturatingCastI16(command.steering_torque * 1000.0));
    writeU16Le(payload[6..8], 0xA501);

    return .{
        .bus = 0,
        .address = 0x30C,
        .label = "actuatorCmd",
        .payload = payload,
    };
}

fn buildHealthPacket(step: VirtualStep, sensors: SensorAssessment) CanPacket {
    var payload = [_]u8{0} ** 8;
    payload[0] = @intFromEnum(sensors.can);
    payload[1] = @intFromEnum(sensors.camera);
    payload[2] = @intFromEnum(sensors.gps);
    payload[3] = @min(step.camera_frames, 255);
    payload[4] = @intCast(@min(step.camera_latency_ms, 255));
    payload[5] = step.gps_satellites;
    payload[6] = saturatingCastU8(step.gps_horizontal_error_m * 10.0);
    payload[7] = boolToByte(step.driver_override);

    return .{
        .bus = 1,
        .address = 0x7A0,
        .label = "sensorHealth",
        .payload = payload,
    };
}

fn findPacket(playback: PlaybackArtifacts, label: []const u8) ?CanPacket {
    for (playback.can_packets[0..playback.can_packet_count]) |packet| {
        if (std.mem.eql(u8, packet.label, label)) return packet;
    }
    return null;
}

fn payloadHex(payload: [8]u8, buffer: *[16]u8) []const u8 {
    buffer.* = std.fmt.bytesToHex(payload, .lower);
    return buffer[0..];
}

fn writeU16Le(dst: []u8, value: u16) void {
    dst[0] = @truncate(value);
    dst[1] = @truncate(value >> 8);
}

fn writeI16Le(dst: []u8, value: i16) void {
    const bits: u16 = @bitCast(value);
    writeU16Le(dst, bits);
}

fn boolToByte(value: bool) u8 {
    return if (value) 1 else 0;
}

fn clamp01(value: f32) f32 {
    return @min(@as(f32, 1.0), @max(@as(f32, 0.0), value));
}

fn saturatingCastU16(value: f32) u16 {
    if (value <= 0.0) return 0;
    if (value >= 65535.0) return 65535;
    return @intFromFloat(value);
}

fn saturatingCastU8(value: f32) u8 {
    if (value <= 0.0) return 0;
    if (value >= 255.0) return 255;
    return @intFromFloat(value);
}

fn saturatingCastI16(value: f32) i16 {
    if (value <= -32768.0) return -32768;
    if (value >= 32767.0) return 32767;
    return @intFromFloat(value);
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

test "can failure suppresses payload playback packets" {
    var state = try initSimulationState();
    const result = try simulateStep(&state, builtin_steps[5]);

    try std.testing.expectEqual(@as(usize, 0), result.playback.can_packet_count);
}

test "camera degradation lowers playback frame fidelity" {
    const step = builtin_steps[3];
    const sensors = assessStep(step);
    const plan = derivePlannerOutput(step, sensors);
    const command = controller.computeCommand(plan, step.speed_mps);
    const playback = derivePlayback(step, plan, command, sensors);

    try std.testing.expectEqual(@as(u16, 1280), playback.camera_frame.width);
    try std.testing.expect(playback.camera_frame.lane_confidence <= 0.48);
}
