const std = @import("std");
const Io = std.Io;
const Duration = Io.Duration;

const core = @import("core");
const rl = core.rl;
const Engine = core.Engine;
const Player = core.Player;
const float = core.float;
const screen_size = core.screen.Vector.screen;

pub fn main(init: std.process.Init) !void {
    rl.initWindow(screen_size.h, screen_size.v, "argh");
    defer rl.closeWindow();

    var engine: Engine = try .init(init.io);
    defer engine.deinit();

    rl.setTargetFPS(120);

    while (!rl.windowShouldClose()) {
        const elapsed_seconds: float = rl.frameTime();
        const elapsed: Duration = .fromNanoseconds(@intFromFloat(elapsed_seconds * std.time.ns_per_s));

        if (engine.queryMut(Player)) |player| {
            processPlayerInput(player);
        }

        rl.beginDrawing();
        defer rl.endDrawing();
        rl.clearBackground(.black);
        engine.physicsStep(elapsed);
        engine.draw(elapsed_seconds);
    }
}

fn processPlayerInput(player: *Player) void {
    player.input.horizontal_input = 0;
    if (rl.isKeyDown(.a)) player.input.horizontal_input -= 1;
    if (rl.isKeyDown(.d)) player.input.horizontal_input += 1;

    player.input.is_jump_held = rl.isKeyDown(.space);
    if (rl.isKeyPressed(.space)) {
        player.requestJump();
    }
    if (rl.isKeyReleased(.space)) {
        player.input.is_jump_released = true;
    }
    if (rl.isKeyPressed(.b)) {
        player.show_collision_box = !player.show_collision_box;
    }
}
