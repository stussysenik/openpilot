const std = @import("std");

pub const Topic = enum {
    car_state,
    controls_state,
    device_state,
    live_pose,
    model_v2,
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
    topic: Topic,
    state: ServiceState,
    payload_hint: []const u8,
};

pub fn topicName(topic: Topic) []const u8 {
    return switch (topic) {
        .car_state => "carState",
        .controls_state => "controlsState",
        .device_state => "deviceState",
        .live_pose => "livePose",
        .model_v2 => "modelV2",
        .monitoring_state => "monitoringState",
    };
}

test "topic names stay stable for downstream logs" {
    try std.testing.expectEqualStrings("modelV2", topicName(.model_v2));
}
