const std = @import("std");

pub const TargetProfile = enum {
    desktop,
    simulator,
    vehicle,

    pub fn label(self: TargetProfile) []const u8 {
        return switch (self) {
            .desktop => "desktop",
            .simulator => "simulator",
            .vehicle => "vehicle",
        };
    }
};

pub const SafetyMode = enum {
    observer,
    guarded,
    engaged,

    pub fn label(self: SafetyMode) []const u8 {
        return switch (self) {
            .observer => "observer",
            .guarded => "guarded",
            .engaged => "engaged",
        };
    }
};

pub const RewriteConfig = struct {
    profile: TargetProfile,
    enable_can_bridge: bool,
    enable_log_replay: bool,
    enable_telemetry: bool,
    safety_mode: SafetyMode,

    pub fn defaults(profile: TargetProfile) RewriteConfig {
        return switch (profile) {
            .desktop => .{
                .profile = .desktop,
                .enable_can_bridge = false,
                .enable_log_replay = true,
                .enable_telemetry = true,
                .safety_mode = .observer,
            },
            .simulator => .{
                .profile = .simulator,
                .enable_can_bridge = true,
                .enable_log_replay = true,
                .enable_telemetry = true,
                .safety_mode = .guarded,
            },
            .vehicle => .{
                .profile = .vehicle,
                .enable_can_bridge = true,
                .enable_log_replay = false,
                .enable_telemetry = true,
                .safety_mode = .engaged,
            },
        };
    }
};

test "vehicle profile enables the can bridge" {
    const cfg = RewriteConfig.defaults(.vehicle);
    try std.testing.expect(cfg.enable_can_bridge);
    try std.testing.expectEqual(SafetyMode.engaged, cfg.safety_mode);
}
