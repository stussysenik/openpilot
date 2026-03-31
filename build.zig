const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const openpilot_module = b.addModule("openpilot_zig", .{
        .root_source_file = b.path("src/openpilot/root.zig"),
        .target = target,
    });

    const exe = b.addExecutable(.{
        .name = "openpilot-zig",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "openpilot_zig", .module = openpilot_module },
            },
        }),
    });

    b.installArtifact(exe);

    const run_step = b.step("run", "Run the openpilot-zig CLI");
    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    if (b.args) |args| {
        run_cmd.addArgs(args);
    }
    run_step.dependOn(&run_cmd.step);

    const module_tests = b.addTest(.{
        .root_module = openpilot_module,
    });
    const run_module_tests = b.addRunArtifact(module_tests);

    const exe_tests = b.addTest(.{
        .root_module = exe.root_module,
    });
    const run_exe_tests = b.addRunArtifact(exe_tests);

    const test_step = b.step("test", "Run all tests");
    test_step.dependOn(&run_module_tests.step);
    test_step.dependOn(&run_exe_tests.step);
}
