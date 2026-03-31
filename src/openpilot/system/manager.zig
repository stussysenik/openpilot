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

pub fn renderRuntimeLiveSse(
    writer: anytype,
    allocator: std.mem.Allocator,
    fail_service: ?[]const u8,
) !void {
    var runtime_bus = event_bus.RuntimeBus.init();
    var supervisor = Supervisor.init();
    var children: [startup_plan.len]?process.PersistentChild = [_]?process.PersistentChild{null} ** startup_plan.len;
    defer cleanupPersistentChildren(&children, allocator);

    const injected_service = fail_service orelse "pandad";
    const total_ticks = startup_plan.len + 3;
    try renderSseEvent(writer, "reset", .{
        .scenarioName = "runtime-daemons",
        .scenarioPath = "runtime-daemons",
        .totalTicks = total_ticks,
        .speed = 1.0,
        .source = "runtimeDaemonSupervisor",
        .failService = injected_service,
    });

    var previous_sequence: u64 = 0;
    var timestamp_ns: i128 = 1_000_000;

    for (startup_plan, 0..) |entry, index| {
        const descriptor = service.descriptorFor(entry) orelse return error.UnknownService;
        const mode_override: ?[]const u8 = if (std.mem.eql(u8, injected_service, descriptor.id)) "daemon-fail" else "daemon";
        children[index] = try process.spawnPersistent(allocator, descriptor.launch, mode_override);

        var note_buffer: [96]u8 = undefined;
        const child = &children[index].?;
        const note = try std.fmt.bufPrint(&note_buffer, "{s} daemon ready pid={d}", .{
            descriptor.id,
            child.pid(),
        });

        try supervisor.activate(descriptor.id, timestamp_ns, &runtime_bus, "daemon launched");
        try supervisor.publishMessage(&runtime_bus, descriptor.id, descriptor.topic, timestamp_ns + 100, .{
            .hint = note,
        });
        try renderRuntimeTickSse(
            writer,
            &supervisor,
            runtime_bus,
            previous_sequence,
            index,
            total_ticks,
            timestamp_ns,
            note,
        );
        previous_sequence = @as(u64, @intCast(runtime_bus.totalPublished()));
        timestamp_ns += 1_000_000;
        std.Thread.sleep(60 * std.time.ns_per_ms);
    }

    try publishHeartbeatSweep(&supervisor, &runtime_bus, timestamp_ns, "daemon heartbeat sweep");
    try renderRuntimeTickSse(
        writer,
        &supervisor,
        runtime_bus,
        previous_sequence,
        startup_plan.len,
        total_ticks,
        timestamp_ns,
        "steady-state heartbeat sweep",
    );
    previous_sequence = @as(u64, @intCast(runtime_bus.totalPublished()));
    timestamp_ns += 1_000_000;
    std.Thread.sleep(260 * std.time.ns_per_ms);

    const failing_index = indexOfStartupService(injected_service) orelse return error.UnknownService;
    var term_buffer: [32]u8 = undefined;
    if (children[failing_index]) |*child| {
        const term = try child.wait();
        const term_label = process.termLabel(term, &term_buffer);
        child.deinit(allocator);
        children[failing_index] = null;

        var failure_note_buffer: [128]u8 = undefined;
        const failure_note = try std.fmt.bufPrint(&failure_note_buffer, "{s} daemon exited {s}", .{
            injected_service,
            term_label,
        });
        try supervisor.fail(injected_service, timestamp_ns, &runtime_bus, "daemon exited with failure");
        try cascadeDependencyLoss(&supervisor, &runtime_bus, timestamp_ns + 100, injected_service);
        try renderRuntimeTickSse(
            writer,
            &supervisor,
            runtime_bus,
            previous_sequence,
            startup_plan.len + 1,
            total_ticks,
            timestamp_ns,
            failure_note,
        );
        previous_sequence = @as(u64, @intCast(runtime_bus.totalPublished()));
        timestamp_ns += 1_000_000;
        std.Thread.sleep(160 * std.time.ns_per_ms);
    }

    const failing_descriptor = service.descriptorFor(injected_service) orelse return error.UnknownService;
    children[failing_index] = try process.spawnPersistent(allocator, failing_descriptor.launch, "daemon");
    var recovery_note_buffer: [128]u8 = undefined;
    const recovery_note = try std.fmt.bufPrint(&recovery_note_buffer, "{s} daemon restarted pid={d}", .{
        injected_service,
        children[failing_index].?.pid(),
    });
    try supervisor.activate(injected_service, timestamp_ns, &runtime_bus, "daemon restarted");
    try recoverDependencyGraph(&supervisor, &runtime_bus, timestamp_ns + 100);
    try publishHeartbeatSweep(&supervisor, &runtime_bus, timestamp_ns + 200, "post-restart heartbeat");
    try renderRuntimeTickSse(
        writer,
        &supervisor,
        runtime_bus,
        previous_sequence,
        startup_plan.len + 2,
        total_ticks,
        timestamp_ns,
        recovery_note,
    );

    try renderSseEvent(writer, "complete", .{
        .scenarioName = "runtime-daemons",
        .totalTicks = total_ticks,
        .publishedFrames = runtime_bus.totalPublished(),
        .source = "runtimeDaemonSupervisor",
    });
}

fn cleanupPersistentChildren(children: []?process.PersistentChild, allocator: std.mem.Allocator) void {
    for (children) |*maybe_child| {
        if (maybe_child.*) |*child| {
            _ = child.stop() catch {};
            child.deinit(allocator);
            maybe_child.* = null;
        }
    }
}

fn publishHeartbeatSweep(
    supervisor: *Supervisor,
    runtime_bus: *event_bus.RuntimeBus,
    timestamp_ns: i128,
    label: []const u8,
) !void {
    for (supervisor.services, 0..) |managed, index| {
        if (managed.state == .bootstrapping) continue;
        try supervisor.publishMessage(runtime_bus, managed.descriptor.id, managed.descriptor.topic, timestamp_ns + @as(i128, @intCast(index)), .{
            .hint = label,
        });
    }
}

fn cascadeDependencyLoss(
    supervisor: *Supervisor,
    runtime_bus: *event_bus.RuntimeBus,
    timestamp_ns: i128,
    failed_service: []const u8,
) !void {
    var changed = true;
    while (changed) {
        changed = false;
        for (startup_plan, 0..) |entry, index| {
            const descriptor = service.descriptorFor(entry) orelse return error.UnknownService;
            const current_state = try supervisor.stateOf(entry);
            if (current_state == .bootstrapping or current_state == .failed) continue;
            if (!hasUnavailableDependency(supervisor, descriptor)) continue;

            const target_state: message.ServiceState = if (std.mem.eql(u8, entry, "selfdrived")) .failed else .degraded;
            if (current_state == target_state) continue;

            const note = if (std.mem.eql(u8, failed_service, "pandad"))
                "critical dependency lost"
            else
                "dependency lost";

            switch (target_state) {
                .ready => unreachable,
                .degraded => try supervisor.degrade(entry, timestamp_ns + @as(i128, @intCast(index)), runtime_bus, note),
                .failed => try supervisor.fail(entry, timestamp_ns + @as(i128, @intCast(index)), runtime_bus, note),
                .bootstrapping => unreachable,
            }
            changed = true;
        }
    }
}

fn recoverDependencyGraph(
    supervisor: *Supervisor,
    runtime_bus: *event_bus.RuntimeBus,
    timestamp_ns: i128,
) !void {
    var changed = true;
    while (changed) {
        changed = false;
        for (startup_plan, 0..) |entry, index| {
            const current_state = try supervisor.stateOf(entry);
            if (current_state == .ready) continue;

            supervisor.ensureDependenciesReady(entry) catch continue;
            try supervisor.activate(entry, timestamp_ns + @as(i128, @intCast(index)), runtime_bus, "dependency restored");
            changed = true;
        }
    }
}

fn hasUnavailableDependency(supervisor: *Supervisor, descriptor: *const service.ServiceDescriptor) bool {
    for (descriptor.depends_on) |dependency| {
        const dependency_state = supervisor.stateOf(dependency) catch return true;
        if (dependency_state != .ready) return true;
    }
    return false;
}

fn indexOfStartupService(id: []const u8) ?usize {
    for (startup_plan, 0..) |entry, index| {
        if (std.mem.eql(u8, entry, id)) return index;
    }
    return null;
}

fn renderRuntimeTickSse(
    writer: anytype,
    supervisor: *Supervisor,
    runtime_bus: event_bus.RuntimeBus,
    previous_sequence: u64,
    tick_index: usize,
    total_ticks: usize,
    tick_ns: i128,
    note: []const u8,
) !void {
    var payload_buffers: [service.services.len][256]u8 = undefined;
    var frames: [service.services.len]ServiceFrameView = undefined;
    var frame_count: usize = 0;
    var tick_frame_count: usize = 0;

    var bus_index: usize = 0;
    while (bus_index < runtime_bus.len()) : (bus_index += 1) {
        const frame = runtime_bus.at(bus_index).?;
        if (frame.sequence <= previous_sequence) continue;

        tick_frame_count += 1;

        const existing_index = findServiceFrameIndex(frames[0..frame_count], frame.service_id);
        const target_index = existing_index orelse blk: {
            const appended_index = frame_count;
            frame_count += 1;
            break :blk appended_index;
        };

        frames[target_index] = .{
            .sequence = frame.sequence,
            .timestampNs = frame.timestamp_ns,
            .serviceId = frame.service_id,
            .topic = message.topicName(frame.topic),
            .state = frame.state.label(),
            .payloadKind = message.payloadKindName(frame.payload),
            .payloadSummary = message.payloadSummary(frame.payload, &payload_buffers[target_index]),
            .tickMs = @as(u32, @intCast(@divTrunc(tick_ns, 1_000_000))),
        };
    }

    sortServiceFrames(frames[0..frame_count]);

    const runtime_snapshot = supervisor.snapshot(runtime_bus.totalPublished());
    const tick = RuntimeDashboardTick{
        .tickMs = @as(u32, @intCast(@divTrunc(tick_ns, 1_000_000))),
        .note = note,
        .risk = runtimeRiskLabel(runtime_snapshot),
        .canState = sensorStateLabel(try supervisor.stateOf("pandad")),
        .cameraState = sensorStateLabel(try supervisor.stateOf("camerad")),
        .gpsState = sensorStateLabel(try supervisor.stateOf("locationd")),
        .guardrail = false,
        .override = false,
        .requestedSpeedMps = 0,
        .effectiveSpeedMps = 0,
        .accelMps2 = 0,
        .brakePercent = 0,
        .steeringTorque = 0,
        .laneConfidence = 0,
        .leadDistanceM = 0,
        .cameraWidth = 0,
        .cameraHeight = 0,
        .busFrameCount = tick_frame_count,
        .publishedFrames = runtime_snapshot.published_events,
        .readyServices = runtime_snapshot.ready_services,
        .degradedServices = runtime_snapshot.degraded_services,
        .failedServices = runtime_snapshot.failed_services,
        .totalServices = runtime_snapshot.total_services,
        .criticalServices = runtime_snapshot.critical_services,
        .totalRestarts = runtime_snapshot.total_restarts,
        .serviceFrames = frames[0..frame_count],
    };

    try renderSseEvent(writer, "tick", .{
        .index = tick_index,
        .totalTicks = total_ticks,
        .tick = tick,
    });
}

fn renderSseEvent(writer: anytype, event_name: []const u8, payload: anytype) !void {
    try writer.print("event: {s}\n", .{event_name});
    try writer.print("data: {f}\n\n", .{std.json.fmt(payload, .{})});
}

fn runtimeRiskLabel(runtime_snapshot: RuntimeSnapshot) []const u8 {
    if (runtime_snapshot.failed_services > 0) return "intervention";
    if (runtime_snapshot.degraded_services > 0) return "caution";
    return "nominal";
}

fn sensorStateLabel(state: message.ServiceState) []const u8 {
    return switch (state) {
        .bootstrapping => "bootstrapping",
        .ready => "nominal",
        .degraded => "degraded",
        .failed => "failed",
    };
}

fn findServiceFrameIndex(frames: []const ServiceFrameView, service_id: []const u8) ?usize {
    for (frames, 0..) |frame, index| {
        if (std.mem.eql(u8, frame.serviceId, service_id)) return index;
    }
    return null;
}

fn sortServiceFrames(frames: []ServiceFrameView) void {
    var index: usize = 0;
    while (index < frames.len) : (index += 1) {
        var inner: usize = index + 1;
        while (inner < frames.len) : (inner += 1) {
            if (std.mem.order(u8, frames[index].serviceId, frames[inner].serviceId) == .gt) {
                const temp = frames[index];
                frames[index] = frames[inner];
                frames[inner] = temp;
            }
        }
    }
}

const ServiceFrameView = struct {
    sequence: u64,
    timestampNs: i128,
    serviceId: []const u8,
    topic: []const u8,
    state: []const u8,
    payloadKind: []const u8,
    payloadSummary: []const u8,
    tickMs: u32,
};

const RuntimeDashboardTick = struct {
    tickMs: u32,
    note: []const u8,
    risk: []const u8,
    canState: []const u8,
    cameraState: []const u8,
    gpsState: []const u8,
    guardrail: bool,
    override: bool,
    requestedSpeedMps: f32,
    effectiveSpeedMps: f32,
    accelMps2: f32,
    brakePercent: f32,
    steeringTorque: f32,
    laneConfidence: f32,
    leadDistanceM: f32,
    cameraWidth: u16,
    cameraHeight: u16,
    busFrameCount: usize,
    publishedFrames: usize,
    readyServices: usize,
    degradedServices: usize,
    failedServices: usize,
    totalServices: usize,
    criticalServices: usize,
    totalRestarts: usize,
    serviceFrames: []const ServiceFrameView,
};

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

test "runtime daemon live stream emits reset tick and completion events" {
    var output = std.ArrayList(u8).empty;
    defer output.deinit(std.testing.allocator);

    try renderRuntimeLiveSse(output.writer(std.testing.allocator), std.testing.allocator, "pandad");
    const rendered = output.items;

    try std.testing.expect(std.mem.indexOf(u8, rendered, "event: reset") != null);
    try std.testing.expect(std.mem.indexOf(u8, rendered, "\"source\":\"runtimeDaemonSupervisor\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, rendered, "\"pandad daemon exited exited:17\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, rendered, "\"pandad daemon restarted pid=") != null);
    try std.testing.expect(std.mem.indexOf(u8, rendered, "event: complete") != null);
}
