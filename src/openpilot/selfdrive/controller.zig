const std = @import("std");

pub const PlannerOutput = struct {
    target_speed_mps: f32,
    target_curvature: f32,
    driver_override: bool,
};

pub const ActuatorCommand = struct {
    accel_mps2: f32,
    brake_percent: f32,
    steering_torque: f32,
};

pub fn computeCommand(plan: PlannerOutput, current_speed_mps: f32) ActuatorCommand {
    if (plan.driver_override) {
        return .{
            .accel_mps2 = 0,
            .brake_percent = 0,
            .steering_torque = 0,
        };
    }

    const speed_error = plan.target_speed_mps - current_speed_mps;
    const accel = clamp(speed_error * 0.55, -3.5, 2.0);
    const brake = if (accel < 0) clamp((-accel / 3.5) * 100.0, 0.0, 100.0) else 0.0;
    const steer = clamp(plan.target_curvature * 7.5, -1.0, 1.0);

    return .{
        .accel_mps2 = accel,
        .brake_percent = brake,
        .steering_torque = steer,
    };
}

fn clamp(value: f32, min_value: f32, max_value: f32) f32 {
    return @min(max_value, @max(min_value, value));
}

test "controller zeros outputs during override" {
    const command = computeCommand(.{
        .target_speed_mps = 15,
        .target_curvature = 0.2,
        .driver_override = true,
    }, 10);

    try std.testing.expectEqual(@as(f32, 0), command.accel_mps2);
    try std.testing.expectEqual(@as(f32, 0), command.brake_percent);
    try std.testing.expectEqual(@as(f32, 0), command.steering_torque);
}

test "controller clamps braking demand" {
    const command = computeCommand(.{
        .target_speed_mps = 0,
        .target_curvature = 0,
        .driver_override = false,
    }, 30);

    try std.testing.expectApproxEqAbs(@as(f32, -3.5), command.accel_mps2, 0.001);
    try std.testing.expectApproxEqAbs(@as(f32, 100), command.brake_percent, 0.001);
}
