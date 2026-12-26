const std = @import("std");
const Duration = std.Io.Duration;

const core = @import("core.zig");
const rl = core.rl;
const Engine = core.Engine;
const Entity = core.Entity;
const Layer = core.Layer;
const Position = core.Position;
const Properties = core.Properties;
const Vector = core.Vector;
const float = core.float;
const physics_step = Engine.physics_step;
const physics_step_seconds = Engine.physics_step_seconds;
const screen = core.screen;

const Player = @This();

const Input = struct {
    horizontal_input: float,
    is_jump_held: bool,
    is_jump_released: bool,
    remaining_coyote_time: Duration,
    remaining_jump_buffer: Duration,

    pub const none = Input{
        .horizontal_input = 0,
        .is_jump_held = false,
        .is_jump_released = false,
        .remaining_coyote_time = .zero,
        .remaining_jump_buffer = .zero,
    };
};

input: Input,
is_grounded: bool,
position: Position,
properties: Properties,
texture: rl.Texture2D,
velocity: Vector,
walk_time: float = 0,

show_collision_box: bool = false,

pub fn new(position: Position, is_grounded: bool, texture: rl.Texture2D) Player {
    return .{
        .input = .none,
        .is_grounded = is_grounded,
        .position = position,
        .properties = .player,
        .texture = texture,
        .velocity = .zero,
    };
}

pub fn parentEntity(self: *Player) *Entity {
    return @fieldParentPtr("player", self);
}

pub fn requestJump(self: *Player) void {
    self.input.remaining_jump_buffer = self.properties.jump_buffer;
}

pub fn physicsStep(self: *Player, layer: *Layer) void {
    self.position.previous = self.position.current;
    self.jump();
    self.horizontalMovement(layer);
    self.verticalMovement(layer);

    self.walk_time = if (self.isWalking())
        @mod(
            self.walk_time + physics_step_seconds,
            0.2,
        )
    else
        0;
}

fn jump(self: *Player) void {
    const can_jump =
        self.is_grounded or
        self.input.remaining_coyote_time.nanoseconds > 0;
    const started_jump =
        self.input.remaining_jump_buffer.nanoseconds > 0 and
        can_jump;

    if (started_jump) {
        self.velocity.v = self.properties.jumpVelocity();
        self.is_grounded = false;
        self.input.remaining_jump_buffer = .zero;
        self.input.remaining_coyote_time = .zero;
    }

    const should_cut_jump =
        self.input.is_jump_released or
        (started_jump and !self.input.is_jump_held);

    if (should_cut_jump and self.velocity.v < 0) {
        self.velocity.v *= 0.5;
    }

    self.input.is_jump_released = false;

    self.input.remaining_jump_buffer = .{
        .nanoseconds = @max(
            0,
            self.input.remaining_jump_buffer.nanoseconds - physics_step.nanoseconds,
        ),
    };

    if (self.is_grounded) {
        self.input.remaining_coyote_time = self.properties.coyote_time;
    } else {
        self.input.remaining_coyote_time.nanoseconds = @max(
            0,
            self.input.remaining_coyote_time.nanoseconds - physics_step.nanoseconds,
        );
    }
}

fn horizontalMovement(
    self: *Player,
    scene: *Layer,
) void {
    const target_velocity = self.input.horizontal_input * self.properties.move_speed;
    const rate = if (self.input.horizontal_input == 0) self.properties.deceleration else self.properties.acceleration;
    const maximum_change = rate * physics_step_seconds;
    if (self.velocity.h < target_velocity) {
        self.velocity.h = @min(
            self.velocity.h + maximum_change,
            target_velocity,
        );
    } else {
        self.velocity.h = @max(
            self.velocity.h - maximum_change,
            target_velocity,
        );
    }
    self.position.current.h += self.velocity.h * physics_step_seconds;
    self.horizontalCollision(scene);
}

fn verticalMovement(
    self: *Player,
    scene: *Layer,
) void {
    var remaining = physics_step_seconds;
    const max_speed = self.properties.max_fall_speed;

    self.is_grounded = false;
    self.velocity.v = @min(self.velocity.v, max_speed);

    while (remaining > 0) {
        const start_v = self.position.current.v;
        const initial_velocity = self.velocity.v;
        const rising = initial_velocity < 0;

        const gravity: float = if (rising)
            self.properties.gravity(initial_velocity)
        else if (initial_velocity < max_speed)
            self.properties.gravity_fall
        else
            0;

        var duration = remaining;
        var boundary_velocity: ?float = null;

        if (rising) {
            const time_to_peak = -initial_velocity / gravity;
            if (time_to_peak <= duration) {
                duration = time_to_peak;
                boundary_velocity = 0;
            }
        } else if (gravity > 0) {
            const time_to_cap = (max_speed - initial_velocity) / gravity;
            if (time_to_cap <= duration) {
                duration = time_to_cap;
                boundary_velocity = max_speed;
            }
        }

        self.position.current.v = start_v +
            initial_velocity * duration +
            0.5 * gravity * duration * duration;

        if (scene.verticalCollision(self.parentEntity(), start_v)) |collision| {
            const contact_v = switch (collision) {
                .ceiling => |surface| surface,
                .ground => |surface| surface - self.properties.floatSize().v,
            };

            const impact_time = timeToVerticalContact(
                initial_velocity,
                gravity,
                contact_v - start_v,
            );

            const consumed = @max(0, @min(duration, impact_time));
            remaining = @max(0, remaining - consumed);

            self.position.current.v = contact_v;
            self.velocity.v = 0;

            switch (collision) {
                .ground => {
                    self.is_grounded = true;
                    return;
                },
                .ceiling => {
                    // Continue with falling gravity for the remaining time.
                },
            }
        } else {
            self.velocity.v = boundary_velocity orelse
                (initial_velocity + gravity * duration);

            remaining = @max(0, remaining - duration);
        }
    }
}

fn timeToVerticalContact(
    velocity: float,
    gravity: float,
    distance: float,
) float {
    if (distance == 0) return 0;
    if (gravity == 0) return distance / velocity;

    const discriminant = @max(
        0,
        velocity * velocity + 2 * gravity * distance,
    );
    const speed_at_contact = @sqrt(discriminant);

    const denominator = if (velocity < 0)
        velocity - speed_at_contact
    else
        velocity + speed_at_contact;

    return 2 * distance / denominator;
}

fn horizontalCollision(
    self: *Player,
    scene: *Layer,
) void {
    if (self.position.current.h != self.position.previous.h) {
        if (scene.horizontalCollision(self.parentEntity())) |hc| switch (hc) {
            .left => |surface| {
                self.velocity.h = 0;
                self.position.current.h = surface - self.properties.floatSize().h;
            },
            .right => |surface| {
                self.velocity.h = 0;
                self.position.current.h = surface;
            },
        };
    }
}

pub fn draw(
    self: *const Player,
    alpha: float,
) void {
    const rec = self.position.screenRectangle(
        self.properties.size,
        alpha,
    );

    const frame: u8 = if (!self.isWalking())
        0
    else if (self.walk_time < 0.1)
        1
    else
        2;

    const source = rl.Rectangle{
        .x = @as(rl.float, @floatFromInt(frame)) * 32,
        .y = 0,
        .width = 32,
        .height = 32,
    };

    rl.drawTextureRec(
        self.texture,
        source,
        .{
            .x = rec.x + (rec.width - source.width) / 2,
            .y = rec.y + rec.height - source.height,
        },
        .white,
    );
    if (self.show_collision_box) {
        // interpolated collision box
        rl.drawRectangleLinesEx(rec, 1, .green);

        // physics collision box
        const physics_rec: rl.Rectangle = .{
            .x = @floatCast(self.position.current.h),
            .y = @floatCast(self.position.current.v),
            .width = rec.width,
            .height = rec.height,
        };
        rl.drawRectangleLinesEx(physics_rec, 1, .red);
    }
}

fn isWalking(self: *const Player) bool {
    return self.is_grounded and
        self.position.current.h != self.position.previous.h;
}
