const std = @import("std");
const event_bus = @import("../cereal/bus.zig");
const message = @import("../cereal/message.zig");
const schema = @import("../cereal/schema.zig");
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
        var telemetry = startupRuntimeTelemetry(index);

        var note_buffer: [96]u8 = undefined;
        const child = &children[index].?;
        const note = try std.fmt.bufPrint(&note_buffer, "{s} daemon ready pid={d}", .{
            descriptor.id,
            child.pid(),
        });

        mergeWorkerTelemetry(allocator, child, descriptor.id, &telemetry);

        try supervisor.activate(descriptor.id, timestamp_ns, &runtime_bus, "daemon launched");
        try publishRuntimeTelemetry(&supervisor, &runtime_bus, timestamp_ns + 100, telemetry);
        try renderRuntimeTickSse(
            writer,
            &supervisor,
            runtime_bus,
            previous_sequence,
            index,
            total_ticks,
            timestamp_ns,
            telemetry,
            note,
        );
        previous_sequence = @as(u64, @intCast(runtime_bus.totalPublished()));
        timestamp_ns += 1_000_000;
        std.Thread.sleep(60 * std.time.ns_per_ms);
    }

    var steady_state = steadyStateRuntimeTelemetry();
    try mergeActiveWorkerTelemetry(allocator, &children, &steady_state);
    try publishRuntimeTelemetry(&supervisor, &runtime_bus, timestamp_ns, steady_state);
    try renderRuntimeTickSse(
        writer,
        &supervisor,
        runtime_bus,
        previous_sequence,
        startup_plan.len,
        total_ticks,
        timestamp_ns,
        steady_state,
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
        var failure_telemetry = failureRuntimeTelemetry(injected_service);
        try mergeActiveWorkerTelemetry(allocator, &children, &failure_telemetry);
        try publishRuntimeTelemetry(&supervisor, &runtime_bus, timestamp_ns + 200, failure_telemetry);
        try renderRuntimeTickSse(
            writer,
            &supervisor,
            runtime_bus,
            previous_sequence,
            startup_plan.len + 1,
            total_ticks,
            timestamp_ns,
            failure_telemetry,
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
    var recovery_telemetry = recoveryRuntimeTelemetry(injected_service);
    if (children[failing_index]) |*child| {
        mergeWorkerTelemetry(allocator, child, injected_service, &recovery_telemetry);
    }
    try mergeActiveWorkerTelemetry(allocator, &children, &recovery_telemetry);
    try publishRuntimeTelemetry(&supervisor, &runtime_bus, timestamp_ns + 200, recovery_telemetry);
    try renderRuntimeTickSse(
        writer,
        &supervisor,
        runtime_bus,
        previous_sequence,
        startup_plan.len + 2,
        total_ticks,
        timestamp_ns,
        recovery_telemetry,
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

fn mergeActiveWorkerTelemetry(
    allocator: std.mem.Allocator,
    children: []?process.PersistentChild,
    telemetry: *RuntimeTelemetry,
) !void {
    for (children, 0..) |*maybe_child, index| {
        if (maybe_child.*) |*child| {
            mergeWorkerTelemetry(allocator, child, startup_plan[index], telemetry);
        }
    }
}

fn mergeWorkerTelemetry(
    allocator: std.mem.Allocator,
    child: *process.PersistentChild,
    expected_service: []const u8,
    telemetry: *RuntimeTelemetry,
) void {
    const line = child.readStdoutLine(allocator, 4096) catch return;
    const owned_line = line orelse return;
    defer allocator.free(owned_line);

    const parsed = std.json.parseFromSlice(RuntimeWorkerSample, allocator, owned_line, .{
        .ignore_unknown_fields = true,
    }) catch return;
    defer parsed.deinit();

    const sample = parsed.value;
    if (!std.mem.eql(u8, sample.kind, "telemetry")) return;
    if (!std.mem.eql(u8, sample.service, expected_service)) return;

    overlayWorkerTelemetry(telemetry, sample);
}

fn overlayWorkerTelemetry(telemetry: *RuntimeTelemetry, sample: RuntimeWorkerSample) void {
    if (sample.speed_mps) |value| telemetry.speed_mps = value;
    if (sample.requested_speed_mps) |value| telemetry.requested_speed_mps = value;
    if (sample.effective_speed_mps) |value| telemetry.effective_speed_mps = value;
    if (sample.accel_mps2) |value| telemetry.accel_mps2 = value;
    if (sample.brake_percent) |value| telemetry.brake_percent = value;
    if (sample.steering_torque) |value| telemetry.steering_torque = value;
    if (sample.requested_curvature) |value| telemetry.requested_curvature = value;
    if (sample.effective_curvature) |value| telemetry.effective_curvature = value;
    if (sample.can_rx_frames) |value| telemetry.can_rx_frames = value;
    if (sample.can_tx_frames) |value| telemetry.can_tx_frames = value;
    if (sample.camera_frames) |value| telemetry.camera_frames = value;
    if (sample.camera_latency_ms) |value| telemetry.camera_latency_ms = value;
    if (sample.gps_satellites) |value| telemetry.gps_satellites = value;
    if (sample.gps_horizontal_error_m) |value| telemetry.gps_horizontal_error_m = value;
    if (sample.lane_confidence) |value| telemetry.lane_confidence = value;
    if (sample.lead_distance_m) |value| telemetry.lead_distance_m = value;
    if (sample.camera_width) |value| telemetry.camera_width = value;
    if (sample.camera_height) |value| telemetry.camera_height = value;
    if (sample.exposure_ratio) |value| telemetry.exposure_ratio = value;
    if (sample.driver_override) |value| telemetry.driver_override = value;
    if (sample.guardrail) |value| telemetry.guardrail = value;
}

fn publishRuntimeTelemetry(
    supervisor: *Supervisor,
    runtime_bus: *event_bus.RuntimeBus,
    timestamp_ns: i128,
    telemetry: RuntimeTelemetry,
) !void {
    const playback = try buildRuntimePlayback(supervisor, telemetry);

    if (serviceVisible(try supervisor.stateOf("manager"))) {
        try supervisor.publishMessage(runtime_bus, "manager", .device_state, timestamp_ns + 100, .{
            .device_state = playback.device_state,
        });
    }
    if (serviceVisible(try supervisor.stateOf("logmessaged"))) {
        try supervisor.publishMessage(runtime_bus, "logmessaged", .device_state, timestamp_ns + 110, .{
            .hint = telemetry.log_note,
        });
    }
    if (serviceVisible(try supervisor.stateOf("pandad"))) {
        try supervisor.publishMessage(runtime_bus, "pandad", .car_state, timestamp_ns + 200, .{
            .car_state = playback.car_state,
        });
    }
    if (serviceVisible(try supervisor.stateOf("camerad"))) {
        try supervisor.publishMessage(runtime_bus, "camerad", .road_camera_state, timestamp_ns + 300, .{
            .road_camera_state = playback.road_camera_state,
        });
    }
    if (serviceVisible(try supervisor.stateOf("locationd"))) {
        try supervisor.publishMessage(runtime_bus, "locationd", .live_pose, timestamp_ns + 400, .{
            .live_pose = playback.live_pose,
        });
    }
    if (serviceVisible(try supervisor.stateOf("modeld"))) {
        try supervisor.publishMessage(runtime_bus, "modeld", .model_v2, timestamp_ns + 500, .{
            .model_v2 = playback.model_v2,
        });
    }
    if (serviceVisible(try supervisor.stateOf("monitoringd"))) {
        try supervisor.publishMessage(runtime_bus, "monitoringd", .monitoring_state, timestamp_ns + 510, .{
            .hint = telemetry.monitoring_note,
        });
    }
    if (serviceVisible(try supervisor.stateOf("selfdrived"))) {
        try supervisor.publishMessage(runtime_bus, "selfdrived", .controls_state, timestamp_ns + 600, .{
            .controls_state = playback.controls_state,
        });
    }
}

fn buildRuntimePlayback(
    supervisor: *Supervisor,
    telemetry: RuntimeTelemetry,
) !schema.PlaybackSnapshot {
    const can_service_state = try supervisor.stateOf("pandad");
    const camera_service_state = try supervisor.stateOf("camerad");
    const gps_service_state = try supervisor.stateOf("locationd");

    const can_state = toSchemaSensorState(can_service_state);
    const camera_state = toSchemaSensorState(camera_service_state);
    const gps_state = toSchemaSensorState(gps_service_state);

    var camera_frames = telemetry.camera_frames;
    if (camera_state == .failed) {
        camera_frames = 0;
    } else if (camera_state == .degraded) {
        camera_frames = @min(camera_frames, @as(u16, 6));
    }

    var camera_latency_ms = telemetry.camera_latency_ms;
    if (camera_state == .failed) {
        camera_latency_ms = @max(camera_latency_ms, @as(u16, 260));
    } else if (camera_state == .degraded) {
        camera_latency_ms = @max(camera_latency_ms, @as(u16, 140));
    }

    var gps_satellites = telemetry.gps_satellites;
    var gps_error_m = telemetry.gps_horizontal_error_m;
    if (gps_state == .failed) {
        gps_satellites = @min(gps_satellites, @as(u8, 2));
        gps_error_m = @max(gps_error_m, @as(f32, 12.5));
    } else if (gps_state == .degraded) {
        gps_satellites = @min(gps_satellites, @as(u8, 5));
        gps_error_m = @max(gps_error_m, @as(f32, 5.5));
    }

    var can_rx_frames = telemetry.can_rx_frames;
    var can_tx_frames = telemetry.can_tx_frames;
    if (can_state == .failed) {
        can_rx_frames = 0;
        can_tx_frames = 0;
    } else if (can_state == .degraded) {
        can_rx_frames = @min(can_rx_frames, @as(u16, 68));
        can_tx_frames = @min(can_tx_frames, @as(u16, 18));
    }

    var camera_width = telemetry.camera_width;
    var camera_height = telemetry.camera_height;
    var lane_confidence = telemetry.lane_confidence;
    var exposure_ratio = telemetry.exposure_ratio;
    if (camera_state == .failed) {
        camera_width = 640;
        camera_height = 360;
        lane_confidence = 0;
        exposure_ratio = @max(exposure_ratio, @as(f32, 2.0));
    } else if (camera_state == .degraded) {
        camera_width = @min(camera_width, @as(u16, 1280));
        camera_height = @min(camera_height, @as(u16, 720));
        lane_confidence = @min(lane_confidence, @as(f32, 0.46));
        exposure_ratio = @max(exposure_ratio, @as(f32, 1.5));
    }

    if (gps_state == .degraded) lane_confidence = @max(@as(f32, 0), lane_confidence - 0.08);
    if (telemetry.driver_override) lane_confidence = @max(@as(f32, 0), lane_confidence - 0.05);

    return .{
        .car_state = .{
            .speed_mps = telemetry.speed_mps,
            .requested_speed_mps = telemetry.requested_speed_mps,
            .can_rx_frames = can_rx_frames,
            .can_tx_frames = can_tx_frames,
            .can_state = can_state,
            .gps_satellites = gps_satellites,
            .driver_override = telemetry.driver_override,
        },
        .controls_state = .{
            .target_speed_mps = telemetry.effective_speed_mps,
            .accel_mps2 = telemetry.accel_mps2,
            .brake_percent = telemetry.brake_percent,
            .steering_torque = telemetry.steering_torque,
            .driver_override = telemetry.driver_override,
            .guardrail_active = telemetry.guardrail,
        },
        .device_state = .{
            .can_state = can_state,
            .camera_state = camera_state,
            .gps_state = gps_state,
            .camera_frames = camera_frames,
            .camera_latency_ms = camera_latency_ms,
            .gps_satellites = gps_satellites,
            .gps_horizontal_error_m = gps_error_m,
        },
        .live_pose = .{
            .gps_satellites = gps_satellites,
            .gps_horizontal_error_m = gps_error_m,
            .gps_state = gps_state,
        },
        .model_v2 = .{
            .requested_curvature = telemetry.requested_curvature,
            .target_curvature = telemetry.effective_curvature,
            .lane_confidence = lane_confidence,
            .lead_distance_m = telemetry.lead_distance_m,
            .scene_tag = telemetry.scene_tag,
            .camera_state = camera_state,
        },
        .road_camera_state = .{
            .frame_id = telemetry.tick_ms * 10,
            .scene_tag = telemetry.scene_tag,
            .width = camera_width,
            .height = camera_height,
            .lane_confidence = lane_confidence,
            .lead_distance_m = telemetry.lead_distance_m,
            .exposure_ratio = exposure_ratio,
            .camera_state = camera_state,
        },
    };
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

fn startupRuntimeTelemetry(index: usize) RuntimeTelemetry {
    const progress = @as(f32, @floatFromInt(index + 1)) / @as(f32, @floatFromInt(startup_plan.len));
    const requested_speed_mps: f32 = if (index < 2) 0 else 2.5 + (progress * 8.5);
    const effective_speed_mps: f32 = if (requested_speed_mps == 0)
        0
    else if (index < 5)
        @max(@as(f32, 0), requested_speed_mps - 1.25)
    else
        requested_speed_mps - 0.35;

    return .{
        .tick_ms = @as(u32, @intCast(index + 1)),
        .scene_tag = switch (index) {
            0 => "runtime-bootstrap",
            1 => "runtime-observability",
            2 => "runtime-can-online",
            3 => "runtime-camera-online",
            4 => "runtime-gps-lock",
            5 => "runtime-perception-online",
            6 => "runtime-monitoring-online",
            7 => "runtime-control-online",
            else => "runtime-startup",
        },
        .log_note = "runtime telemetry emitted",
        .monitoring_note = if (index < 6) "driver monitoring bootstrapping" else "driver monitoring nominal",
        .speed_mps = if (index < 2) 0 else 1.8 + (progress * 7.6),
        .requested_speed_mps = requested_speed_mps,
        .effective_speed_mps = effective_speed_mps,
        .accel_mps2 = if (requested_speed_mps == 0) 0 else @min(@as(f32, 2.0), requested_speed_mps / 5.0),
        .brake_percent = 0,
        .steering_torque = if (index < 4) 0 else 0.04 * @as(f32, @floatFromInt(index - 3)),
        .requested_curvature = if (index < 4) 0 else 0.01 * @as(f32, @floatFromInt(index - 3)),
        .effective_curvature = if (index < 5) 0 else 0.008 * @as(f32, @floatFromInt(index - 4)),
        .can_rx_frames = 124 - (@as(u16, @intCast(index)) * 2),
        .can_tx_frames = 40 - @as(u16, @intCast(index / 2)),
        .camera_frames = 12,
        .camera_latency_ms = 24 + (@as(u16, @intCast(index)) * 3),
        .gps_satellites = 8 + @as(u8, @intCast(index / 2)),
        .gps_horizontal_error_m = @max(@as(f32, 0.6), 1.2 - (progress * 0.5)),
        .lane_confidence = @min(@as(f32, 0.94), 0.72 + (progress * 0.2)),
        .lead_distance_m = 18.0 + (progress * 16.0),
        .camera_width = 1920,
        .camera_height = 1080,
        .exposure_ratio = 1.04 + (progress * 0.14),
        .driver_override = false,
        .guardrail = false,
    };
}

fn steadyStateRuntimeTelemetry() RuntimeTelemetry {
    return .{
        .tick_ms = @as(u32, startup_plan.len + 1),
        .scene_tag = "runtime-heartbeat",
        .log_note = "steady-state heartbeat",
        .monitoring_note = "driver monitoring nominal",
        .speed_mps = 11.4,
        .requested_speed_mps = 12.0,
        .effective_speed_mps = 11.9,
        .accel_mps2 = 0.35,
        .brake_percent = 0,
        .steering_torque = 0.12,
        .requested_curvature = 0.02,
        .effective_curvature = 0.018,
        .can_rx_frames = 130,
        .can_tx_frames = 44,
        .camera_frames = 14,
        .camera_latency_ms = 21,
        .gps_satellites = 11,
        .gps_horizontal_error_m = 0.5,
        .lane_confidence = 0.93,
        .lead_distance_m = 38.5,
        .camera_width = 1920,
        .camera_height = 1080,
        .exposure_ratio = 1.08,
        .driver_override = false,
        .guardrail = false,
    };
}

fn failureRuntimeTelemetry(failed_service: []const u8) RuntimeTelemetry {
    if (std.mem.eql(u8, failed_service, "pandad")) {
        return .{
            .tick_ms = @as(u32, startup_plan.len + 2),
            .scene_tag = "runtime-can-fault",
            .log_note = "critical dependency loss recorded",
            .monitoring_note = "driver monitoring nominal",
            .speed_mps = 8.4,
            .requested_speed_mps = 9.2,
            .effective_speed_mps = 0,
            .accel_mps2 = -3.8,
            .brake_percent = 100,
            .steering_torque = 0,
            .requested_curvature = 0.01,
            .effective_curvature = 0,
            .can_rx_frames = 0,
            .can_tx_frames = 0,
            .camera_frames = 11,
            .camera_latency_ms = 32,
            .gps_satellites = 5,
            .gps_horizontal_error_m = 5.8,
            .lane_confidence = 0.81,
            .lead_distance_m = 22.0,
            .camera_width = 1920,
            .camera_height = 1080,
            .exposure_ratio = 1.12,
            .driver_override = false,
            .guardrail = true,
        };
    }

    const camera_failed = std.mem.eql(u8, failed_service, "camerad") or std.mem.eql(u8, failed_service, "modeld");
    const gps_failed = std.mem.eql(u8, failed_service, "locationd");
    return .{
        .tick_ms = @as(u32, startup_plan.len + 2),
        .scene_tag = "runtime-daemon-failure",
        .log_note = "daemon failure recorded",
        .monitoring_note = if (camera_failed) "driver monitoring degraded" else "driver monitoring nominal",
        .speed_mps = 9.1,
        .requested_speed_mps = 10.0,
        .effective_speed_mps = if (camera_failed or gps_failed) 7.8 else 8.8,
        .accel_mps2 = if (camera_failed or gps_failed) -0.4 else 0.1,
        .brake_percent = if (camera_failed or gps_failed) 18 else 6,
        .steering_torque = if (camera_failed) 0.06 else 0.1,
        .requested_curvature = 0.018,
        .effective_curvature = if (camera_failed) 0.006 else 0.012,
        .can_rx_frames = 122,
        .can_tx_frames = 38,
        .camera_frames = if (camera_failed) 0 else 11,
        .camera_latency_ms = if (camera_failed) 260 else 34,
        .gps_satellites = if (gps_failed) 2 else 7,
        .gps_horizontal_error_m = if (gps_failed) 13.4 else 2.2,
        .lane_confidence = if (camera_failed) 0.18 else 0.68,
        .lead_distance_m = 25.0,
        .camera_width = if (camera_failed) 640 else 1920,
        .camera_height = if (camera_failed) 360 else 1080,
        .exposure_ratio = if (camera_failed) 2.0 else 1.18,
        .driver_override = false,
        .guardrail = camera_failed or gps_failed,
    };
}

fn recoveryRuntimeTelemetry(failed_service: []const u8) RuntimeTelemetry {
    return .{
        .tick_ms = @as(u32, startup_plan.len + 3),
        .scene_tag = if (std.mem.eql(u8, failed_service, "pandad"))
            "runtime-can-recovery"
        else
            "runtime-daemon-recovery",
        .log_note = "restart telemetry published",
        .monitoring_note = "driver monitoring nominal",
        .speed_mps = 7.0,
        .requested_speed_mps = 8.6,
        .effective_speed_mps = 8.4,
        .accel_mps2 = 1.15,
        .brake_percent = 0,
        .steering_torque = 0.14,
        .requested_curvature = 0.014,
        .effective_curvature = 0.014,
        .can_rx_frames = 128,
        .can_tx_frames = 42,
        .camera_frames = 13,
        .camera_latency_ms = 23,
        .gps_satellites = 10,
        .gps_horizontal_error_m = 0.7,
        .lane_confidence = 0.87,
        .lead_distance_m = 28.4,
        .camera_width = 1920,
        .camera_height = 1080,
        .exposure_ratio = 1.07,
        .driver_override = false,
        .guardrail = false,
    };
}

fn renderRuntimeTickSse(
    writer: anytype,
    supervisor: *Supervisor,
    runtime_bus: event_bus.RuntimeBus,
    previous_sequence: u64,
    tick_index: usize,
    total_ticks: usize,
    tick_ns: i128,
    telemetry: RuntimeTelemetry,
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
    const pandad_visible = serviceVisible(try supervisor.stateOf("pandad"));
    const camerad_visible = serviceVisible(try supervisor.stateOf("camerad"));
    const modeld_visible = serviceVisible(try supervisor.stateOf("modeld"));
    const selfdrived_visible = serviceVisible(try supervisor.stateOf("selfdrived"));
    const tick = RuntimeDashboardTick{
        .tickMs = @as(u32, @intCast(@divTrunc(tick_ns, 1_000_000))),
        .note = note,
        .risk = runtimeRiskLabel(runtime_snapshot),
        .canState = sensorStateLabel(try supervisor.stateOf("pandad")),
        .cameraState = sensorStateLabel(try supervisor.stateOf("camerad")),
        .gpsState = sensorStateLabel(try supervisor.stateOf("locationd")),
        .guardrail = if (selfdrived_visible) telemetry.guardrail else false,
        .override = if (selfdrived_visible) telemetry.driver_override else false,
        .requestedSpeedMps = if (pandad_visible) telemetry.requested_speed_mps else 0,
        .effectiveSpeedMps = if (selfdrived_visible) telemetry.effective_speed_mps else 0,
        .accelMps2 = if (selfdrived_visible) telemetry.accel_mps2 else 0,
        .brakePercent = if (selfdrived_visible) telemetry.brake_percent else 0,
        .steeringTorque = if (selfdrived_visible) telemetry.steering_torque else 0,
        .laneConfidence = if (modeld_visible and camerad_visible) telemetry.lane_confidence else 0,
        .leadDistanceM = if (modeld_visible) telemetry.lead_distance_m else 0,
        .cameraWidth = if (camerad_visible) telemetry.camera_width else 0,
        .cameraHeight = if (camerad_visible) telemetry.camera_height else 0,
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

fn toSchemaSensorState(state: message.ServiceState) schema.SensorState {
    return switch (state) {
        .bootstrapping => .degraded,
        .ready => .nominal,
        .degraded => .degraded,
        .failed => .failed,
    };
}

fn serviceVisible(state: message.ServiceState) bool {
    return state != .bootstrapping;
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

const RuntimeTelemetry = struct {
    tick_ms: u32,
    scene_tag: []const u8,
    log_note: []const u8,
    monitoring_note: []const u8,
    speed_mps: f32,
    requested_speed_mps: f32,
    effective_speed_mps: f32,
    accel_mps2: f32,
    brake_percent: f32,
    steering_torque: f32,
    requested_curvature: f32,
    effective_curvature: f32,
    can_rx_frames: u16,
    can_tx_frames: u16,
    camera_frames: u16,
    camera_latency_ms: u16,
    gps_satellites: u8,
    gps_horizontal_error_m: f32,
    lane_confidence: f32,
    lead_distance_m: f32,
    camera_width: u16,
    camera_height: u16,
    exposure_ratio: f32,
    driver_override: bool,
    guardrail: bool,
};

const RuntimeWorkerSample = struct {
    kind: []const u8,
    service: []const u8,
    phase: []const u8,
    tick: u32,
    scene_tag: []const u8,
    log_note: ?[]const u8 = null,
    monitoring_note: ?[]const u8 = null,
    speed_mps: ?f32 = null,
    requested_speed_mps: ?f32 = null,
    effective_speed_mps: ?f32 = null,
    accel_mps2: ?f32 = null,
    brake_percent: ?f32 = null,
    steering_torque: ?f32 = null,
    requested_curvature: ?f32 = null,
    effective_curvature: ?f32 = null,
    can_rx_frames: ?u16 = null,
    can_tx_frames: ?u16 = null,
    camera_frames: ?u16 = null,
    camera_latency_ms: ?u16 = null,
    gps_satellites: ?u8 = null,
    gps_horizontal_error_m: ?f32 = null,
    lane_confidence: ?f32 = null,
    lead_distance_m: ?f32 = null,
    camera_width: ?u16 = null,
    camera_height: ?u16 = null,
    exposure_ratio: ?f32 = null,
    driver_override: ?bool = null,
    guardrail: ?bool = null,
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
        try std.testing.expect(descriptor.launch.argv.len >= 6);
    }
}

test "runtime daemon live stream emits reset tick and completion events" {
    var output = std.ArrayList(u8).empty;
    defer output.deinit(std.testing.allocator);

    try renderRuntimeLiveSse(output.writer(std.testing.allocator), std.testing.allocator, "pandad");
    const rendered = output.items;

    try std.testing.expect(std.mem.indexOf(u8, rendered, "event: reset") != null);
    try std.testing.expect(std.mem.indexOf(u8, rendered, "\"source\":\"runtimeDaemonSupervisor\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, rendered, "\"payloadKind\":\"carState\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, rendered, "\"payloadKind\":\"controlsState\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, rendered, "\"payloadKind\":\"modelV2\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, rendered, "\"topic\":\"monitoringState\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, rendered, "\"pandad daemon exited exited:17\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, rendered, "\"pandad daemon restarted pid=") != null);
    try std.testing.expect(std.mem.indexOf(u8, rendered, "\"guardrail\":true") != null);
    try std.testing.expect(std.mem.indexOf(u8, rendered, "event: complete") != null);
}
