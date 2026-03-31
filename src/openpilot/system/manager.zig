const std = @import("std");
const event_bus = @import("../cereal/bus.zig");
const message = @import("../cereal/message.zig");
const service = @import("../common/service.zig");
const process = @import("process.zig");

pub const HealthStatus = enum {
    nominal,
    warning,
    critical,

    pub fn label(self: HealthStatus) []const u8 {
        return switch (self) {
            .nominal => "nominal",
            .warning => "warning",
            .critical => "critical",
        };
    }
};

pub const ManagedService = struct {
    descriptor: *const service.ServiceDescriptor,
    state: message.ServiceState,
    health: HealthStatus,
    starts: u32,
    restarts: u32,
    last_transition_ns: i128,
};

pub const RuntimeSnapshot = struct {
    total_services: usize,
    critical_services: usize,
    ready_services: usize,
    degraded_services: usize,
    failed_services: usize,
    total_restarts: usize,
    published_events: usize,
};

pub const startup_plan = [_][]const u8{
    "manager",
    "logmessaged",
    "pandad",
    "camerad",
    "locationd",
    "modeld",
    "monitoringd",
    "selfdrived",
};

pub const DemoRuntime = struct {
    supervisor: Supervisor,
    bus: event_bus.RuntimeBus,
};

pub const Supervisor = struct {
    services: [service.services.len]ManagedService,
    next_sequence: u64 = 0,

    pub fn init() Supervisor {
        var managed: [service.services.len]ManagedService = undefined;
        for (service.services, 0..) |_, index| {
            managed[index] = .{
                .descriptor = &service.services[index],
                .state = .bootstrapping,
                .health = .warning,
                .starts = 0,
                .restarts = 0,
                .last_transition_ns = 0,
            };
        }

        return .{
            .services = managed,
        };
    }

    pub fn activate(
        self: *Supervisor,
        id: []const u8,
        timestamp_ns: i128,
        bus: anytype,
        payload_hint: []const u8,
    ) !void {
        try self.ensureDependenciesReady(id);
        const managed = try self.lookupMut(id);

        if (managed.state == .failed and managed.descriptor.restart_policy != .manual) {
            managed.restarts += 1;
        }

        managed.state = .ready;
        managed.health = .nominal;
        managed.starts += 1;
        managed.last_transition_ns = timestamp_ns;
        self.publish(bus, managed, payload_hint);
    }

    pub fn degrade(
        self: *Supervisor,
        id: []const u8,
        timestamp_ns: i128,
        bus: anytype,
        payload_hint: []const u8,
    ) !void {
        const managed = try self.lookupMut(id);
        managed.state = .degraded;
        managed.health = .warning;
        managed.last_transition_ns = timestamp_ns;
        self.publish(bus, managed, payload_hint);
    }

    pub fn fail(
        self: *Supervisor,
        id: []const u8,
        timestamp_ns: i128,
        bus: anytype,
        payload_hint: []const u8,
    ) !void {
        const managed = try self.lookupMut(id);
        managed.state = .failed;
        managed.health = .critical;
        managed.last_transition_ns = timestamp_ns;
        self.publish(bus, managed, payload_hint);
    }

    pub fn snapshot(self: *const Supervisor, published_events: usize) RuntimeSnapshot {
        var ready_services: usize = 0;
        var degraded_services: usize = 0;
        var failed_services: usize = 0;
        var total_restarts: usize = 0;

        for (self.services) |managed| {
            switch (managed.state) {
                .bootstrapping => {},
                .ready => ready_services += 1,
                .degraded => degraded_services += 1,
                .failed => failed_services += 1,
            }
            total_restarts += managed.restarts;
        }

        return .{
            .total_services = self.services.len,
            .critical_services = service.countCritical(),
            .ready_services = ready_services,
            .degraded_services = degraded_services,
            .failed_services = failed_services,
            .total_restarts = total_restarts,
            .published_events = published_events,
        };
    }

    pub fn renderHealth(self: *const Supervisor, writer: anytype) !void {
        for (self.services) |managed| {
            try writer.print(
                "- {s}: {s}, health {s}, starts {d}, restarts {d}, phase {s}\n",
                .{
                    managed.descriptor.id,
                    managed.state.label(),
                    managed.health.label(),
                    managed.starts,
                    managed.restarts,
                    managed.descriptor.startup_phase.label(),
                },
            );
        }
    }

    pub fn stateOf(self: *const Supervisor, id: []const u8) !message.ServiceState {
        const managed = self.lookup(id) orelse return error.UnknownService;
        return managed.state;
    }

    fn lookupMut(self: *Supervisor, id: []const u8) !*ManagedService {
        for (&self.services) |*managed| {
            if (std.mem.eql(u8, managed.descriptor.id, id)) return managed;
        }
        return error.UnknownService;
    }

    fn lookup(self: *const Supervisor, id: []const u8) ?*const ManagedService {
        for (&self.services) |*managed| {
            if (std.mem.eql(u8, managed.descriptor.id, id)) return managed;
        }
        return null;
    }

    fn ensureDependenciesReady(self: *const Supervisor, id: []const u8) !void {
        const index = service.indexOf(id) orelse return error.UnknownService;
        const descriptor = &service.services[index];

        for (descriptor.depends_on) |dependency| {
            const dep = self.lookup(dependency) orelse return error.UnknownService;
            if (dep.state != .ready) return error.DependencyNotReady;
        }
    }

    fn publish(self: *Supervisor, bus: anytype, managed: *const ManagedService, payload_hint: []const u8) void {
        const sequence = self.nextSequence();
        bus.publish(.{
            .sequence = sequence,
            .timestamp_ns = managed.last_transition_ns,
            .service_id = managed.descriptor.id,
            .topic = managed.descriptor.topic,
            .state = managed.state,
            .payload = .{ .hint = payload_hint },
        });
    }

    pub fn publishMessage(
        self: *Supervisor,
        bus: anytype,
        service_id: []const u8,
        topic: message.Topic,
        timestamp_ns: i128,
        payload: message.Payload,
    ) !void {
        const managed = self.lookup(service_id) orelse return error.UnknownService;
        const sequence = self.nextSequence();
        bus.publish(.{
            .sequence = sequence,
            .timestamp_ns = timestamp_ns,
            .service_id = service_id,
            .topic = topic,
            .state = managed.state,
            .payload = payload,
        });
    }

    fn nextSequence(self: *Supervisor) u64 {
        self.next_sequence += 1;
        return self.next_sequence;
    }
};

pub fn bootSupervisor(bus: anytype, payload_hint: []const u8) !Supervisor {
    var supervisor = Supervisor.init();

    for (startup_plan, 0..) |entry, index| {
        const timestamp_ns = @as(i128, @intCast(index + 1)) * 1_000_000;
        try supervisor.activate(entry, timestamp_ns, bus, payload_hint);
    }

    return supervisor;
}

pub fn buildDemoRuntime() !DemoRuntime {
    var runtime_bus = event_bus.RuntimeBus.init();
    var supervisor = try bootSupervisor(&runtime_bus, "startup sequence");

    try supervisor.degrade(
        "modeld",
        @as(i128, @intCast(startup_plan.len + 1)) * 1_000_000,
        &runtime_bus,
        "simulated inference lag",
    );

    return .{
        .supervisor = supervisor,
        .bus = runtime_bus,
    };
}

pub fn snapshot() !RuntimeSnapshot {
    var demo = try buildDemoRuntime();
    return demo.supervisor.snapshot(demo.bus.totalPublished());
}

pub fn render(writer: anytype) !void {
    try writer.print("Deterministic startup order\n", .{});
    for (startup_plan, 0..) |entry, index| {
        try writer.print("{d}. {s}\n", .{ index + 1, entry });
    }

    var demo = try buildDemoRuntime();
    try writer.print("\nRuntime health\n", .{});
    try demo.supervisor.renderHealth(writer);
}

pub fn renderHealth(writer: anytype) !void {
    var demo = try buildDemoRuntime();
    try demo.supervisor.renderHealth(writer);
}

pub fn renderEvents(writer: anytype) !void {
    var demo = try buildDemoRuntime();
    try demo.bus.render(writer);
}

pub fn renderLaunchPlan(writer: anytype) !void {
    try writer.print("Runtime launch plan\n", .{});

    var descriptors: [startup_plan.len]*const service.ServiceDescriptor = undefined;
    for (startup_plan, 0..) |entry, index| {
        descriptors[index] = service.descriptorFor(entry) orelse return error.UnknownService;
    }

    try process.renderPlan(writer, &descriptors);
}

pub fn renderLaunchDemo(
    writer: anytype,
    allocator: std.mem.Allocator,
    fail_once_service: ?[]const u8,
) !void {
    var runtime_bus = event_bus.RuntimeBus.init();
    var supervisor = Supervisor.init();
    var injected_failure = false;

    try writer.print("Supervised process launch demo\n", .{});
    try writer.print("Failure injection: {s}\n", .{fail_once_service orelse "none"});

    for (startup_plan, 0..) |entry, index| {
        const descriptor = service.descriptorFor(entry) orelse return error.UnknownService;
        var attempt: u32 = 0;

        while (true) {
            attempt += 1;
            const should_fail = fail_once_service != null and
                !injected_failure and
                std.mem.eql(u8, fail_once_service.?, descriptor.id);
            const mode_override: ?[]const u8 = if (should_fail) "fail" else null;
            if (should_fail) injected_failure = true;

            var execution = try process.run(allocator, descriptor.launch, mode_override);
            defer execution.deinit(allocator);

            const timestamp_ns = (@as(i128, @intCast(index)) * 10 + @as(i128, @intCast(attempt))) * 1_000_000;
            var term_buffer: [32]u8 = undefined;
            const term_label = process.termLabel(execution.term, &term_buffer);

            if (execution.succeeded(descriptor.launch.expected_exit_code)) {
                try supervisor.activate(descriptor.id, timestamp_ns, &runtime_bus, "process exited cleanly");
                try writer.print(
                    "{d}. {s} attempt {d} -> {s}, ready in {d} ms\n",
                    .{ index + 1, descriptor.id, attempt, term_label, execution.duration_ms },
                );
                try renderExecutionOutput(writer, execution);
                break;
            }

            try supervisor.fail(descriptor.id, timestamp_ns, &runtime_bus, "process exited with failure");
            try writer.print(
                "{d}. {s} attempt {d} -> {s}, failed in {d} ms\n",
                .{ index + 1, descriptor.id, attempt, term_label, execution.duration_ms },
            );
            try renderExecutionOutput(writer, execution);

            if (descriptor.restart_policy == .manual) {
                try writer.print("   restart policy {s} -> manual intervention required\n", .{
                    descriptor.restart_policy.label(),
                });
                return error.ManualRestartRequired;
            }

            try writer.print("   restart policy {s} -> retrying\n", .{
                descriptor.restart_policy.label(),
            });
        }
    }

    const final = supervisor.snapshot(runtime_bus.totalPublished());
    try writer.print("\nFinal runtime health\n", .{});
    try supervisor.renderHealth(writer);
    try writer.print("\nFinal snapshot: ready {d}, degraded {d}, failed {d}, restarts {d}, events {d}\n", .{
        final.ready_services,
        final.degraded_services,
        final.failed_services,
        final.total_restarts,
        final.published_events,
    });
}

fn renderExecutionOutput(writer: anytype, execution: process.ExecutionResult) !void {
    const stdout = std.mem.trim(u8, execution.stdout, " \r\n\t");
    const stderr = std.mem.trim(u8, execution.stderr, " \r\n\t");

    if (stdout.len > 0) {
        try writer.print("   stdout: {s}\n", .{stdout});
    }

    if (stderr.len > 0) {
        try writer.print("   stderr: {s}\n", .{stderr});
    }
}

test "startup plan ends with selfdrived" {
    try std.testing.expectEqualStrings("selfdrived", startup_plan[startup_plan.len - 1]);
}

test "boot supervisor readies the startup plan in order" {
    var runtime_bus = event_bus.RuntimeBus.init();
    var supervisor = try bootSupervisor(&runtime_bus, "boot");

    try std.testing.expectEqual(message.ServiceState.ready, try supervisor.stateOf("selfdrived"));
    try std.testing.expectEqual(@as(usize, startup_plan.len), runtime_bus.len());
    try std.testing.expectEqual(@as(usize, startup_plan.len), runtime_bus.totalPublished());
}

test "selfdrived waits for dependencies before activation" {
    var runtime_bus = event_bus.RuntimeBus.init();
    var supervisor = Supervisor.init();

    try std.testing.expectError(
        error.DependencyNotReady,
        supervisor.activate("selfdrived", 1, &runtime_bus, "too early"),
    );
}

test "demo runtime publishes startup and degradation events" {
    var demo = try buildDemoRuntime();
    const summary = demo.supervisor.snapshot(demo.bus.totalPublished());

    try std.testing.expectEqual(@as(usize, service.services.len), summary.total_services);
    try std.testing.expectEqual(@as(usize, 7), summary.ready_services);
    try std.testing.expectEqual(@as(usize, 1), summary.degraded_services);
    try std.testing.expectEqual(@as(usize, 9), summary.published_events);
    try std.testing.expectEqualStrings("modeld", demo.bus.latest().?.service_id);
    try std.testing.expectEqual(message.ServiceState.degraded, demo.bus.latest().?.state);
}

test "launch plan includes process-backed descriptors for startup services" {
    for (startup_plan) |entry| {
        const descriptor = service.descriptorFor(entry).?;
        try std.testing.expect(descriptor.launch.argv.len >= 4);
    }
}
