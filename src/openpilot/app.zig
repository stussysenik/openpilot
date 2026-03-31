const std = @import("std");
const manifest = @import("manifest.zig");
const config = @import("common/config.zig");
const service = @import("common/service.zig");
const replay = @import("selfdrive/replay.zig");
const virtual_hardware = @import("system/hardware/virtual.zig");
const manager = @import("system/manager.zig");

pub fn run(args: []const []const u8) !void {
    const command = if (args.len > 1) args[1] else "overview";
    const stdout = std.fs.File.stdout().deprecatedWriter();
    const stderr = std.fs.File.stderr().deprecatedWriter();

    if (std.mem.eql(u8, command, "overview")) {
        try renderOverview(stdout);
        return;
    }

    if (std.mem.eql(u8, command, "services")) {
        try renderServices(stdout);
        return;
    }

    if (std.mem.eql(u8, command, "health")) {
        try renderHealth(stdout);
        return;
    }

    if (std.mem.eql(u8, command, "events")) {
        try renderEvents(stdout);
        return;
    }

    if (std.mem.eql(u8, command, "launch-plan")) {
        try renderLaunchPlan(stdout);
        return;
    }

    if (std.mem.eql(u8, command, "launch-demo")) {
        try renderLaunchDemo(stdout, args);
        return;
    }

    if (std.mem.eql(u8, command, "simulate")) {
        try renderSimulation(stdout, args);
        return;
    }

    if (std.mem.eql(u8, command, "simulate-trace")) {
        try renderSimulationTrace(stdout, args);
        return;
    }

    if (std.mem.eql(u8, command, "playback")) {
        try renderPlayback(stdout, args);
        return;
    }

    if (std.mem.eql(u8, command, "playback-trace")) {
        try renderPlaybackTrace(stdout, args);
        return;
    }

    if (std.mem.eql(u8, command, "playback-schema")) {
        try renderPlaybackSchema(stdout, args);
        return;
    }

    if (std.mem.eql(u8, command, "playback-schema-trace")) {
        try renderPlaybackSchemaTrace(stdout, args);
        return;
    }

    if (std.mem.eql(u8, command, "message-bus")) {
        try renderMessageBus(stdout, args);
        return;
    }

    if (std.mem.eql(u8, command, "message-bus-trace")) {
        try renderMessageBusTrace(stdout, args);
        return;
    }

    if (std.mem.eql(u8, command, "replay")) {
        try renderReplay(stdout, args);
        return;
    }

    if (std.mem.eql(u8, command, "replay-trace")) {
        try renderReplayTrace(stdout, args);
        return;
    }

    if (std.mem.eql(u8, command, "dashboard-live-sse")) {
        try renderDashboardLiveSse(stdout, args);
        return;
    }

    if (std.mem.eql(u8, command, "runtime-live-sse")) {
        try renderRuntimeLiveSse(stdout, args);
        return;
    }

    if (std.mem.eql(u8, command, "roadmap")) {
        try renderRoadmap(stdout);
        return;
    }

    if (std.mem.eql(u8, command, "help")) {
        try renderHelp(stdout);
        return;
    }

    try stderr.print("unknown command: {s}\n\n", .{command});
    try renderHelp(stderr);
    return error.UnknownCommand;
}

fn renderOverview(writer: anytype) !void {
    const defaults = config.RewriteConfig.defaults(.desktop);
    const summary = manifest.summary();
    const runtime = try manager.snapshot();

    try writer.print("openpilot-zig\n", .{});
    try writer.print("Source fork: https://github.com/stussysenik/openpilot\n", .{});
    try writer.print("Profile: {s}\n", .{defaults.profile.label()});
    try writer.print("Safety mode: {s}\n", .{defaults.safety_mode.label()});
    try writer.print("Subsystems: {d} total, {d} scaffolded, {d} active\n", .{
        summary.total,
        summary.scaffolded,
        summary.in_progress,
    });
    try writer.print("Services: {d} defined, {d} critical, {d} ready, {d} degraded, {d} events\n\n", .{
        runtime.total_services,
        runtime.critical_services,
        runtime.ready_services,
        runtime.degraded_services,
        runtime.published_events,
    });
    try manifest.render(writer);
}

fn renderServices(writer: anytype) !void {
    try writer.print("Runtime services\n", .{});
    try manager.render(writer);
    try writer.print("\nSource service inventory\n", .{});
    try service.render(writer);
}

fn renderHealth(writer: anytype) !void {
    try writer.print("Runtime health snapshot\n", .{});
    try manager.renderHealth(writer);
}

fn renderEvents(writer: anytype) !void {
    try writer.print("Runtime event stream\n", .{});
    try manager.renderEvents(writer);
}

fn renderLaunchPlan(writer: anytype) !void {
    try manager.renderLaunchPlan(writer);
}

fn renderLaunchDemo(writer: anytype, args: []const []const u8) !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();

    const fail_once_service = if (args.len > 2)
        if (std.mem.eql(u8, args[2], "none")) null else args[2]
    else
        "pandad";
    try manager.renderLaunchDemo(writer, gpa.allocator(), fail_once_service);
}

fn renderSimulation(writer: anytype, args: []const []const u8) !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();

    const scenario_path = if (args.len > 2) args[2] else null;
    try virtual_hardware.renderSimulation(writer, gpa.allocator(), scenario_path);
}

fn renderSimulationTrace(writer: anytype, args: []const []const u8) !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();

    const scenario_path = if (args.len > 2) args[2] else null;
    try virtual_hardware.renderTrace(writer, gpa.allocator(), scenario_path);
}

fn renderPlayback(writer: anytype, args: []const []const u8) !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();

    const scenario_path = if (args.len > 2) args[2] else null;
    try virtual_hardware.renderPlayback(writer, gpa.allocator(), scenario_path);
}

fn renderPlaybackTrace(writer: anytype, args: []const []const u8) !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();

    const scenario_path = if (args.len > 2) args[2] else null;
    try virtual_hardware.renderPlaybackTrace(writer, gpa.allocator(), scenario_path);
}

fn renderPlaybackSchema(writer: anytype, args: []const []const u8) !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();

    const scenario_path = if (args.len > 2) args[2] else null;
    try virtual_hardware.renderPlaybackSchema(writer, gpa.allocator(), scenario_path);
}

fn renderPlaybackSchemaTrace(writer: anytype, args: []const []const u8) !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();

    const scenario_path = if (args.len > 2) args[2] else null;
    try virtual_hardware.renderPlaybackSchemaTrace(writer, gpa.allocator(), scenario_path);
}

fn renderMessageBus(writer: anytype, args: []const []const u8) !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();

    const scenario_path = if (args.len > 2) args[2] else null;
    try virtual_hardware.renderMessageBus(writer, gpa.allocator(), scenario_path);
}

fn renderMessageBusTrace(writer: anytype, args: []const []const u8) !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();

    const scenario_path = if (args.len > 2) args[2] else null;
    try virtual_hardware.renderMessageBusTrace(writer, gpa.allocator(), scenario_path);
}

fn renderReplay(writer: anytype, args: []const []const u8) !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();

    const scenario_path = if (args.len > 2) args[2] else null;
    try replay.renderReplay(writer, gpa.allocator(), scenario_path);
}

fn renderReplayTrace(writer: anytype, args: []const []const u8) !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();

    const scenario_path = if (args.len > 2) args[2] else null;
    try replay.renderTrace(writer, gpa.allocator(), scenario_path);
}

fn renderDashboardLiveSse(writer: anytype, args: []const []const u8) !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();

    const scenario_path = if (args.len > 2) args[2] else null;
    const speed = if (args.len > 3)
        try std.fmt.parseFloat(f64, args[3])
    else
        4.0;
    if (speed <= 0) return error.InvalidSpeed;

    try replay.renderDashboardLiveSse(writer, gpa.allocator(), scenario_path, speed);
}

fn renderRuntimeLiveSse(writer: anytype, args: []const []const u8) !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();

    const fail_service = if (args.len > 2) args[2] else null;
    try manager.renderRuntimeLiveSse(writer, gpa.allocator(), fail_service);
}

fn renderRoadmap(writer: anytype) !void {
    try writer.print("Rewrite roadmap\n", .{});
    try writer.print("1. Stabilize the shared runtime primitives in `common` and `cereal`.\n", .{});
    try writer.print("2. Replace `system/manager` with a deterministic Zig supervisor.\n", .{});
    try writer.print("3. Port the selfdrive control path behind simulator-first interfaces.\n", .{});
    try writer.print("4. Introduce hardware bindings, CAN bridges, and safety validation.\n", .{});
    try writer.print("5. Rebuild diagnostics, tooling, and release packaging around the Zig runtime.\n", .{});
}

fn renderHelp(writer: anytype) !void {
    try writer.print("Usage: zig build run -- <command>\n", .{});
    try writer.print("Commands: overview, services, health, events, launch-plan, launch-demo, simulate, simulate-trace, playback, playback-trace, playback-schema, playback-schema-trace, message-bus, message-bus-trace, replay, replay-trace, dashboard-live-sse, runtime-live-sse, roadmap, help\n", .{});
}
