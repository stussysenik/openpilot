const std = @import("std");
const event_bus = @import("../cereal/bus.zig");
const message = @import("../cereal/message.zig");
const service = @import("../common/service.zig");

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
        self.next_sequence += 1;
        bus.publish(.{
            .sequence = self.next_sequence,
            .timestamp_ns = managed.last_transition_ns,
            .service_id = managed.descriptor.id,
            .topic = managed.descriptor.topic,
            .state = managed.state,
            .payload_hint = payload_hint,
        });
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
    return demo.supervisor.snapshot(demo.bus.len());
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

test "startup plan ends with selfdrived" {
    try std.testing.expectEqualStrings("selfdrived", startup_plan[startup_plan.len - 1]);
}

test "boot supervisor readies the startup plan in order" {
    var runtime_bus = event_bus.RuntimeBus.init();
    var supervisor = try bootSupervisor(&runtime_bus, "boot");

    try std.testing.expectEqual(message.ServiceState.ready, try supervisor.stateOf("selfdrived"));
    try std.testing.expectEqual(@as(usize, startup_plan.len), runtime_bus.len());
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
    const summary = demo.supervisor.snapshot(demo.bus.len());

    try std.testing.expectEqual(@as(usize, service.services.len), summary.total_services);
    try std.testing.expectEqual(@as(usize, 7), summary.ready_services);
    try std.testing.expectEqual(@as(usize, 1), summary.degraded_services);
    try std.testing.expectEqual(@as(usize, 9), summary.published_events);
    try std.testing.expectEqualStrings("modeld", demo.bus.latest().?.service_id);
    try std.testing.expectEqual(message.ServiceState.degraded, demo.bus.latest().?.state);
}
