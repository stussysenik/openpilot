const std = @import("std");
const message = @import("message.zig");

pub fn EventBus(comptime capacity: usize) type {
    if (capacity == 0) {
        @compileError("EventBus capacity must be greater than zero");
    }

    return struct {
        const Self = @This();

        frames: [capacity]message.Frame = undefined,
        head: usize = 0,
        count: usize = 0,
        total_published: usize = 0,

        pub fn init() Self {
            return .{};
        }

        pub fn publish(self: *Self, frame: message.Frame) void {
            self.total_published += 1;
            if (self.count < capacity) {
                const tail = (self.head + self.count) % capacity;
                self.frames[tail] = frame;
                self.count += 1;
                return;
            }

            self.frames[self.head] = frame;
            self.head = (self.head + 1) % capacity;
        }

        pub fn len(self: Self) usize {
            return self.count;
        }

        pub fn totalPublished(self: Self) usize {
            return self.total_published;
        }

        pub fn at(self: Self, index: usize) ?message.Frame {
            if (index >= self.count) return null;
            return self.frames[(self.head + index) % capacity];
        }

        pub fn latest(self: Self) ?message.Frame {
            if (self.count == 0) return null;
            return self.at(self.count - 1);
        }

        pub fn countByTopic(self: Self, topic: message.Topic) usize {
            var total: usize = 0;
            var index: usize = 0;
            while (index < self.count) : (index += 1) {
                if (self.at(index).?.topic == topic) total += 1;
            }
            return total;
        }

        pub fn render(self: Self, writer: anytype) !void {
            if (self.count == 0) {
                try writer.print("- no events published\n", .{});
                return;
            }

            var index: usize = 0;
            while (index < self.count) : (index += 1) {
                try message.renderFrame(writer, self.at(index).?);
            }
        }
    };
}

pub const RuntimeBus = EventBus(128);

test "event bus evicts oldest frames when full" {
    var bus = EventBus(2).init();

    bus.publish(.{
        .sequence = 1,
        .timestamp_ns = 1,
        .service_id = "manager",
        .topic = .device_state,
        .state = .bootstrapping,
        .payload = .{ .hint = "a" },
    });
    bus.publish(.{
        .sequence = 2,
        .timestamp_ns = 2,
        .service_id = "pandad",
        .topic = .car_state,
        .state = .ready,
        .payload = .{ .hint = "b" },
    });
    bus.publish(.{
        .sequence = 3,
        .timestamp_ns = 3,
        .service_id = "modeld",
        .topic = .model_v2,
        .state = .degraded,
        .payload = .{ .hint = "c" },
    });

    try std.testing.expectEqual(@as(usize, 2), bus.len());
    try std.testing.expectEqual(@as(usize, 3), bus.totalPublished());
    try std.testing.expectEqual(@as(u64, 2), bus.at(0).?.sequence);
    try std.testing.expectEqual(@as(u64, 3), bus.latest().?.sequence);
}

test "event bus counts topics without allocation" {
    var bus = EventBus(4).init();

    bus.publish(.{
        .sequence = 1,
        .timestamp_ns = 1,
        .service_id = "pandad",
        .topic = .car_state,
        .state = .ready,
        .payload = .{ .hint = "ready" },
    });
    bus.publish(.{
        .sequence = 2,
        .timestamp_ns = 2,
        .service_id = "modeld",
        .topic = .model_v2,
        .state = .ready,
        .payload = .{ .hint = "ready" },
    });
    bus.publish(.{
        .sequence = 3,
        .timestamp_ns = 3,
        .service_id = "selfdrived",
        .topic = .controls_state,
        .state = .ready,
        .payload = .{ .hint = "ready" },
    });
    bus.publish(.{
        .sequence = 4,
        .timestamp_ns = 4,
        .service_id = "locationd",
        .topic = .live_pose,
        .state = .degraded,
        .payload = .{ .hint = "lag" },
    });

    try std.testing.expectEqual(@as(usize, 1), bus.countByTopic(.model_v2));
    try std.testing.expectEqual(@as(usize, 1), bus.countByTopic(.controls_state));
}
