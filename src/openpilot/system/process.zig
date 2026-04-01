const std = @import("std");
const service = @import("../common/service.zig");

pub const ExecutionResult = struct {
    stdout: []u8,
    stderr: []u8,
    term: std.process.Child.Term,
    duration_ms: u64,

    pub fn deinit(self: *ExecutionResult, allocator: std.mem.Allocator) void {
        allocator.free(self.stdout);
        allocator.free(self.stderr);
        self.* = undefined;
    }

    pub fn succeeded(self: ExecutionResult, expected_exit_code: u8) bool {
        return switch (self.term) {
            .Exited => |code| code == expected_exit_code,
            else => false,
        };
    }
};

pub const PersistentChild = struct {
    child: std.process.Child,
    owned_argv: ?[]const []const u8 = null,

    pub fn pid(self: *const PersistentChild) i64 {
        return @as(i64, @intCast(self.child.id));
    }

    pub fn wait(self: *PersistentChild) !std.process.Child.Term {
        return self.child.wait();
    }

    pub fn stop(self: *PersistentChild) !std.process.Child.Term {
        return self.child.kill() catch |err| switch (err) {
            error.AlreadyTerminated => try self.child.wait(),
            else => return err,
        };
    }

    pub fn readStdoutLine(
        self: *PersistentChild,
        allocator: std.mem.Allocator,
        max_bytes: usize,
    ) !?[]u8 {
        const stdout = self.child.stdout orelse return null;
        return try stdout.deprecatedReader().readUntilDelimiterOrEofAlloc(allocator, '\n', max_bytes);
    }

    pub fn deinit(self: *PersistentChild, allocator: std.mem.Allocator) void {
        if (self.child.stdout) |stdout| stdout.close();
        if (self.child.stderr) |stderr| stderr.close();
        if (self.owned_argv) |argv| allocator.free(argv);
        self.* = undefined;
    }
};

pub fn run(
    allocator: std.mem.Allocator,
    launch: service.LaunchSpec,
    mode_override: ?[]const u8,
) !ExecutionResult {
    const argv = if (mode_override) |mode|
        try buildOverrideArgv(allocator, launch, mode)
    else
        null;
    defer if (argv) |owned_argv| allocator.free(owned_argv);

    const started_at = try std.time.Instant.now();
    const output = try std.process.Child.run(.{
        .allocator = allocator,
        .argv = if (argv) |owned_argv| owned_argv else launch.argv,
        .cwd = launch.cwd,
        .max_output_bytes = 16 * 1024,
    });
    const stopped_at = try std.time.Instant.now();

    return .{
        .stdout = output.stdout,
        .stderr = output.stderr,
        .term = output.term,
        .duration_ms = stopped_at.since(started_at) / std.time.ns_per_ms,
    };
}

pub fn spawnPersistent(
    allocator: std.mem.Allocator,
    launch: service.LaunchSpec,
    mode_override: ?[]const u8,
) !PersistentChild {
    const argv = if (mode_override) |mode|
        try buildOverrideArgv(allocator, launch, mode)
    else
        null;
    errdefer if (argv) |owned_argv| allocator.free(owned_argv);

    var child = std.process.Child.init(if (argv) |owned_argv| owned_argv else launch.argv, allocator);
    child.stdin_behavior = .Ignore;
    child.stdout_behavior = .Pipe;
    child.stderr_behavior = .Ignore;
    child.cwd = launch.cwd;
    try child.spawn();
    try child.waitForSpawn();

    return .{
        .child = child,
        .owned_argv = argv,
    };
}

pub fn renderPlan(writer: anytype, descriptors: []const *const service.ServiceDescriptor) !void {
    for (descriptors, 0..) |descriptor, index| {
        try writer.print(
            "{d}. {s} [{s}] restart {s}, {d} Hz\n",
            .{
                index + 1,
                descriptor.id,
                descriptor.startup_phase.label(),
                descriptor.restart_policy.label(),
                descriptor.loop_hz,
            },
        );
        try renderLaunch(writer, descriptor.launch);
    }
}

pub fn renderLaunch(writer: anytype, launch: service.LaunchSpec) !void {
    try writer.print("   argv:", .{});
    for (launch.argv) |arg| {
        try writer.print(" {s}", .{arg});
    }
    if (launch.cwd) |cwd| {
        try writer.print(" (cwd {s})", .{cwd});
    }
    try writer.print("\n", .{});
}

pub fn termLabel(term: std.process.Child.Term, buffer: *[32]u8) []const u8 {
    return switch (term) {
        .Exited => |code| std.fmt.bufPrint(buffer, "exited:{d}", .{code}) catch "exited",
        .Signal => |signal| std.fmt.bufPrint(buffer, "signal:{d}", .{signal}) catch "signal",
        .Stopped => |signal| std.fmt.bufPrint(buffer, "stopped:{d}", .{signal}) catch "stopped",
        .Unknown => |value| std.fmt.bufPrint(buffer, "unknown:{d}", .{value}) catch "unknown",
    };
}

fn buildOverrideArgv(
    allocator: std.mem.Allocator,
    launch: service.LaunchSpec,
    mode_override: []const u8,
) ![]const []const u8 {
    const index = launch.mode_arg_index orelse return error.ModeOverrideUnsupported;
    if (index >= launch.argv.len) return error.ModeOverrideUnsupported;

    const argv = try allocator.alloc([]const u8, launch.argv.len);
    for (launch.argv, 0..) |arg, arg_index| {
        argv[arg_index] = arg;
    }
    argv[index] = mode_override;
    return argv;
}

test "mode override swaps the configured launch argument" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();

    const owned = try buildOverrideArgv(arena.allocator(), .{
        .argv = &.{ "/bin/sh", "ok", "phase" },
        .mode_arg_index = 1,
    }, "fail");

    try std.testing.expectEqualStrings("/bin/sh", owned[0]);
    try std.testing.expectEqualStrings("fail", owned[1]);
}

test "child execution captures exit code and stdout" {
    var result = try run(std.testing.allocator, .{
        .argv = &.{ "/bin/sh", "-c", "printf 'ready'; exit 0" },
    }, null);
    defer result.deinit(std.testing.allocator);

    try std.testing.expect(result.succeeded(0));
    try std.testing.expectEqualStrings("ready", result.stdout);
}

test "persistent child can be spawned and stopped" {
    var child = try spawnPersistent(std.testing.allocator, .{
        .argv = &.{ "/bin/sh", "-c", "sleep 5" },
    }, null);
    defer child.deinit(std.testing.allocator);

    const term = try child.stop();
    switch (term) {
        .Exited, .Signal, .Stopped, .Unknown => {},
    }
}

test "persistent child stdout line can be read from profiled worker" {
    var child = try spawnPersistent(std.testing.allocator, .{
        .argv = &.{
            "elixir",
            "tools/elixir/service_stub.exs",
            "pandad",
            "daemon",
            "devices",
            "tools/elixir/service_profiles.exs",
        },
        .mode_arg_index = 3,
    }, null);
    defer child.deinit(std.testing.allocator);

    const line = (try child.readStdoutLine(std.testing.allocator, 4096)).?;
    defer std.testing.allocator.free(line);

    try std.testing.expect(std.mem.indexOf(u8, line, "\"kind\":\"telemetry\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, line, "\"service\":\"pandad\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, line, "can-safety-boundary") != null);

    _ = try child.stop();
}
