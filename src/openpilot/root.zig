pub const app = @import("app.zig");
pub const manifest = @import("manifest.zig");

pub const common = struct {
    pub const config = @import("common/config.zig");
    pub const service = @import("common/service.zig");
};

pub const cereal = struct {
    pub const bus = @import("cereal/bus.zig");
    pub const message = @import("cereal/message.zig");
    pub const schema = @import("cereal/schema.zig");
};

pub const selfdrive = struct {
    pub const controller = @import("selfdrive/controller.zig");
    pub const replay = @import("selfdrive/replay.zig");
};

pub const system = struct {
    pub const hardware = struct {
        pub const virtual = @import("system/hardware/virtual.zig");
    };
    pub const manager = @import("system/manager.zig");
    pub const process = @import("system/process.zig");
};
