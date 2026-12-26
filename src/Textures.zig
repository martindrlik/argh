const core = @import("core.zig");
const rl = core.rl;

const Textures = @This();

penguin: rl.Texture2D,

pub fn init() !Textures {
    return .{
        .penguin = try rl.loadTexture("assets/penguin.png"),
    };
}

pub fn deinit(self: *const Textures) void {
    rl.unloadTexture(self.penguin);
}
