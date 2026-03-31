const std = @import("std");
const message = @import("message.zig");

pub const SensorState = enum(u8) {
    nominal = 0,
    degraded = 1,
    failed = 2,

    pub fn label(self: SensorState) []const u8 {
        return switch (self) {
            .nominal => "nominal",
            .degraded => "degraded",
            .failed => "failed",
        };
    }

    pub fn fromByte(value: u8) !SensorState {
        return std.meta.intToEnum(SensorState, value) catch error.InvalidSensorState;
    }
};

pub const CanFrameKind = enum {
    car_state,
    model_v2,
    controls_state,
    device_state,

    pub fn label(self: CanFrameKind) []const u8 {
        return switch (self) {
            .car_state => "carState",
            .model_v2 => "modelV2",
            .controls_state => "controlsState",
            .device_state => "deviceState",
        };
    }

    pub fn topic(self: CanFrameKind) message.Topic {
        return switch (self) {
            .car_state => .car_state,
            .model_v2 => .model_v2,
            .controls_state => .controls_state,
            .device_state => .device_state,
        };
    }
};

pub const CanFrame = struct {
    bus: u8,
    address: u16,
    kind: CanFrameKind,
    payload: [8]u8,

    pub fn label(self: CanFrame) []const u8 {
        return self.kind.label();
    }
};

pub const CarState = struct {
    speed_mps: f32,
    requested_speed_mps: f32,
    can_rx_frames: u16,
    can_tx_frames: u16,
    can_state: SensorState,
    gps_satellites: u8,
    driver_override: bool,

    pub fn encode(self: CarState) CanFrame {
        var payload = [_]u8{0} ** 8;
        writeU16Le(payload[0..2], saturatingCastU16(self.speed_mps * 100.0));
        writeU16Le(payload[2..4], saturatingCastU16(self.requested_speed_mps * 100.0));
        payload[4] = saturatingCastU8(@floatFromInt(self.can_rx_frames));
        payload[5] = saturatingCastU8(@floatFromInt(self.can_tx_frames));
        payload[6] = (@intFromEnum(self.can_state) << 1) | boolToByte(self.driver_override);
        payload[7] = self.gps_satellites;

        return .{
            .bus = 0,
            .address = 0x1A0,
            .kind = .car_state,
            .payload = payload,
        };
    }

    pub fn decode(frame: CanFrame) !CarState {
        if (frame.kind != .car_state) return error.UnexpectedFrameKind;

        return .{
            .speed_mps = @as(f32, @floatFromInt(readU16Le(frame.payload[0..2]))) / 100.0,
            .requested_speed_mps = @as(f32, @floatFromInt(readU16Le(frame.payload[2..4]))) / 100.0,
            .can_rx_frames = frame.payload[4],
            .can_tx_frames = frame.payload[5],
            .can_state = try SensorState.fromByte(frame.payload[6] >> 1),
            .gps_satellites = frame.payload[7],
            .driver_override = (frame.payload[6] & 0x1) == 1,
        };
    }
};

pub const ModelV2 = struct {
    requested_curvature: f32,
    target_curvature: f32,
    lane_confidence: f32,
    lead_distance_m: f32,
    scene_tag: []const u8,
    camera_state: SensorState,

    pub fn encode(self: ModelV2) CanFrame {
        var payload = [_]u8{0} ** 8;
        writeI16Le(payload[0..2], saturatingCastI16(self.requested_curvature * 1000.0));
        writeI16Le(payload[2..4], saturatingCastI16(self.target_curvature * 1000.0));
        writeU16Le(payload[4..6], saturatingCastU16(self.lane_confidence * 1000.0));
        writeU16Le(payload[6..8], saturatingCastU16(self.lead_distance_m * 10.0));

        return .{
            .bus = 0,
            .address = 0x2B0,
            .kind = .model_v2,
            .payload = payload,
        };
    }

    pub fn decode(frame: CanFrame) !ModelV2 {
        if (frame.kind != .model_v2) return error.UnexpectedFrameKind;

        return .{
            .requested_curvature = @as(f32, @floatFromInt(readI16Le(frame.payload[0..2]))) / 1000.0,
            .target_curvature = @as(f32, @floatFromInt(readI16Le(frame.payload[2..4]))) / 1000.0,
            .lane_confidence = @as(f32, @floatFromInt(readU16Le(frame.payload[4..6]))) / 1000.0,
            .lead_distance_m = @as(f32, @floatFromInt(readU16Le(frame.payload[6..8]))) / 10.0,
            .scene_tag = "decoded",
            .camera_state = .nominal,
        };
    }
};

pub const ControlsState = struct {
    target_speed_mps: f32,
    accel_mps2: f32,
    brake_percent: f32,
    steering_torque: f32,
    driver_override: bool,
    guardrail_active: bool,

    pub fn encode(self: ControlsState) CanFrame {
        var payload = [_]u8{0} ** 8;
        writeI16Le(payload[0..2], saturatingCastI16(self.accel_mps2 * 100.0));
        writeU16Le(payload[2..4], saturatingCastU16(self.brake_percent * 10.0));
        writeI16Le(payload[4..6], saturatingCastI16(self.steering_torque * 1000.0));
        payload[6] = boolToByte(self.driver_override);
        payload[7] = boolToByte(self.guardrail_active);

        return .{
            .bus = 0,
            .address = 0x30C,
            .kind = .controls_state,
            .payload = payload,
        };
    }

    pub fn decode(frame: CanFrame) !ControlsState {
        if (frame.kind != .controls_state) return error.UnexpectedFrameKind;

        return .{
            .target_speed_mps = 0.0,
            .accel_mps2 = @as(f32, @floatFromInt(readI16Le(frame.payload[0..2]))) / 100.0,
            .brake_percent = @as(f32, @floatFromInt(readU16Le(frame.payload[2..4]))) / 10.0,
            .steering_torque = @as(f32, @floatFromInt(readI16Le(frame.payload[4..6]))) / 1000.0,
            .driver_override = frame.payload[6] == 1,
            .guardrail_active = frame.payload[7] == 1,
        };
    }
};

pub const DeviceState = struct {
    can_state: SensorState,
    camera_state: SensorState,
    gps_state: SensorState,
    camera_frames: u16,
    camera_latency_ms: u16,
    gps_satellites: u8,
    gps_horizontal_error_m: f32,

    pub fn encode(self: DeviceState) CanFrame {
        var payload = [_]u8{0} ** 8;
        payload[0] = @intFromEnum(self.can_state);
        payload[1] = @intFromEnum(self.camera_state);
        payload[2] = @intFromEnum(self.gps_state);
        payload[3] = saturatingCastU8(@floatFromInt(self.camera_frames));
        payload[4] = saturatingCastU8(@floatFromInt(self.camera_latency_ms));
        payload[5] = self.gps_satellites;
        payload[6] = saturatingCastU8(self.gps_horizontal_error_m * 10.0);
        payload[7] = 0;

        return .{
            .bus = 1,
            .address = 0x7A0,
            .kind = .device_state,
            .payload = payload,
        };
    }

    pub fn decode(frame: CanFrame) !DeviceState {
        if (frame.kind != .device_state) return error.UnexpectedFrameKind;

        return .{
            .can_state = try SensorState.fromByte(frame.payload[0]),
            .camera_state = try SensorState.fromByte(frame.payload[1]),
            .gps_state = try SensorState.fromByte(frame.payload[2]),
            .camera_frames = frame.payload[3],
            .camera_latency_ms = frame.payload[4],
            .gps_satellites = frame.payload[5],
            .gps_horizontal_error_m = @as(f32, @floatFromInt(frame.payload[6])) / 10.0,
        };
    }
};

pub const LivePose = struct {
    gps_satellites: u8,
    gps_horizontal_error_m: f32,
    gps_state: SensorState,
};

pub const RoadCameraState = struct {
    frame_id: u32,
    scene_tag: []const u8,
    width: u16,
    height: u16,
    lane_confidence: f32,
    lead_distance_m: f32,
    exposure_ratio: f32,
    camera_state: SensorState,
};

pub const PlaybackSnapshot = struct {
    car_state: CarState,
    controls_state: ControlsState,
    device_state: DeviceState,
    live_pose: LivePose,
    model_v2: ModelV2,
    road_camera_state: RoadCameraState,
};

pub fn payloadHex(payload: [8]u8, buffer: *[16]u8) []const u8 {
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

fn readU16Le(src: []const u8) u16 {
    return @as(u16, src[0]) | (@as(u16, src[1]) << 8);
}

fn readI16Le(src: []const u8) i16 {
    const bits = readU16Le(src);
    return @bitCast(bits);
}

fn boolToByte(value: bool) u8 {
    return if (value) 1 else 0;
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

test "car state frame round-trips core fields" {
    const frame = (CarState{
        .speed_mps = 7.25,
        .requested_speed_mps = 8.5,
        .can_rx_frames = 120,
        .can_tx_frames = 42,
        .can_state = .nominal,
        .gps_satellites = 9,
        .driver_override = true,
    }).encode();

    const decoded = try CarState.decode(frame);
    try std.testing.expectEqual(CanFrameKind.car_state, frame.kind);
    try std.testing.expectEqual(@as(u16, 120), decoded.can_rx_frames);
    try std.testing.expectEqual(@as(u16, 42), decoded.can_tx_frames);
    try std.testing.expectEqual(SensorState.nominal, decoded.can_state);
    try std.testing.expect(decoded.driver_override);
}

test "model and device frames preserve schema values" {
    const model_frame = (ModelV2{
        .requested_curvature = 0.03,
        .target_curvature = 0.02,
        .lane_confidence = 0.81,
        .lead_distance_m = 24.7,
        .scene_tag = "curve",
        .camera_state = .degraded,
    }).encode();
    const device_frame = (DeviceState{
        .can_state = .nominal,
        .camera_state = .degraded,
        .gps_state = .failed,
        .camera_frames = 3,
        .camera_latency_ms = 180,
        .gps_satellites = 4,
        .gps_horizontal_error_m = 6.4,
    }).encode();

    const decoded_model = try ModelV2.decode(model_frame);
    const decoded_device = try DeviceState.decode(device_frame);

    try std.testing.expectEqual(CanFrameKind.model_v2, model_frame.kind);
    try std.testing.expectApproxEqAbs(@as(f32, 0.03), decoded_model.requested_curvature, 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 24.7), decoded_model.lead_distance_m, 0.1);
    try std.testing.expectEqual(SensorState.failed, decoded_device.gps_state);
    try std.testing.expectEqual(@as(u8, 4), decoded_device.gps_satellites);
}
