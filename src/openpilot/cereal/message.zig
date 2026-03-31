const std = @import("std");
const schema = @import("schema.zig");

pub const Topic = enum {
    car_state,
    controls_state,
    device_state,
    live_pose,
    model_v2,
    road_camera_state,
    monitoring_state,
};

pub const ServiceState = enum {
    bootstrapping,
    ready,
    degraded,
    failed,

    pub fn label(self: ServiceState) []const u8 {
        return switch (self) {
            .bootstrapping => "bootstrapping",
            .ready => "ready",
            .degraded => "degraded",
            .failed => "failed",
        };
    }
};

pub const Frame = struct {
    sequence: u64,
    timestamp_ns: i128,
    service_id: []const u8,
    topic: Topic,
    state: ServiceState,
    payload: Payload,
};

pub const Payload = union(enum) {
    hint: []const u8,
    car_state: schema.CarState,
    controls_state: schema.ControlsState,
    device_state: schema.DeviceState,
    live_pose: schema.LivePose,
    model_v2: schema.ModelV2,
    road_camera_state: schema.RoadCameraState,
};

pub fn topicName(topic: Topic) []const u8 {
    return switch (topic) {
        .car_state => "carState",
        .controls_state => "controlsState",
        .device_state => "deviceState",
        .live_pose => "livePose",
        .model_v2 => "modelV2",
        .road_camera_state => "roadCameraState",
        .monitoring_state => "monitoringState",
    };
}

pub fn renderFrame(writer: anytype, frame: Frame) !void {
    try writer.print("{d}. {s} :: {s} [{s}] ", .{
        frame.sequence,
        frame.service_id,
        topicName(frame.topic),
        frame.state.label(),
    });
    try renderPayload(writer, frame.payload);
    try writer.print("\n", .{});
}

pub fn payloadKindName(payload: Payload) []const u8 {
    return switch (payload) {
        .hint => "hint",
        .car_state => "carState",
        .controls_state => "controlsState",
        .device_state => "deviceState",
        .live_pose => "livePose",
        .model_v2 => "modelV2",
        .road_camera_state => "roadCameraState",
    };
}

pub fn payloadSummary(payload: Payload, buffer: []u8) []const u8 {
    var stream = std.io.fixedBufferStream(buffer);
    renderPayload(stream.writer(), payload) catch return "render-error";
    return stream.getWritten();
}

pub fn renderPayload(writer: anytype, payload: Payload) !void {
    switch (payload) {
        .hint => |value| try writer.print("{s}", .{value}),
        .car_state => |value| try writer.print(
            "speed={d:.2} request={d:.2} rx={d} tx={d} can={s} override={s}",
            .{
                value.speed_mps,
                value.requested_speed_mps,
                value.can_rx_frames,
                value.can_tx_frames,
                value.can_state.label(),
                boolLabel(value.driver_override),
            },
        ),
        .controls_state => |value| try writer.print(
            "target={d:.2} accel={d:.2} brake={d:.2} steer={d:.2} override={s} guardrail={s}",
            .{
                value.target_speed_mps,
                value.accel_mps2,
                value.brake_percent,
                value.steering_torque,
                boolLabel(value.driver_override),
                boolLabel(value.guardrail_active),
            },
        ),
        .device_state => |value| try writer.print(
            "can={s} camera={s} gps={s} frames={d} latency={d}ms sats={d} err={d:.1}m",
            .{
                value.can_state.label(),
                value.camera_state.label(),
                value.gps_state.label(),
                value.camera_frames,
                value.camera_latency_ms,
                value.gps_satellites,
                value.gps_horizontal_error_m,
            },
        ),
        .live_pose => |value| try writer.print(
            "gps={s} sats={d} err={d:.1}m",
            .{
                value.gps_state.label(),
                value.gps_satellites,
                value.gps_horizontal_error_m,
            },
        ),
        .model_v2 => |value| try writer.print(
            "curvature={d:.3}->{d:.3} lane={d:.2} lead={d:.2} camera={s} scene={s}",
            .{
                value.requested_curvature,
                value.target_curvature,
                value.lane_confidence,
                value.lead_distance_m,
                value.camera_state.label(),
                value.scene_tag,
            },
        ),
        .road_camera_state => |value| try writer.print(
            "frame={d} {d}x{d} lane={d:.2} exposure={d:.2} camera={s} scene={s}",
            .{
                value.frame_id,
                value.width,
                value.height,
                value.lane_confidence,
                value.exposure_ratio,
                value.camera_state.label(),
                value.scene_tag,
            },
        ),
    }
}

fn boolLabel(value: bool) []const u8 {
    return if (value) "true" else "false";
}

test "topic names stay stable for downstream logs" {
    try std.testing.expectEqualStrings("modelV2", topicName(.model_v2));
    try std.testing.expectEqualStrings("roadCameraState", topicName(.road_camera_state));
}

test "frame keeps service identity alongside topic state" {
    const frame = Frame{
        .sequence = 1,
        .timestamp_ns = 10,
        .service_id = "modeld",
        .topic = .model_v2,
        .state = .ready,
        .payload = .{ .hint = "warm" },
    };

    try std.testing.expectEqualStrings("modeld", frame.service_id);
    try std.testing.expectEqualStrings("modelV2", topicName(frame.topic));
}

test "payload summary renders schema payloads compactly" {
    var buffer: [160]u8 = undefined;
    const summary = payloadSummary(.{
        .car_state = .{
            .speed_mps = 7.0,
            .requested_speed_mps = 9.5,
            .can_rx_frames = 120,
            .can_tx_frames = 42,
            .can_state = .nominal,
            .gps_satellites = 9,
            .driver_override = false,
        },
    }, &buffer);

    try std.testing.expect(std.mem.indexOf(u8, summary, "speed=7.00") != null);
    try std.testing.expect(std.mem.indexOf(u8, summary, "can=nominal") != null);
}
