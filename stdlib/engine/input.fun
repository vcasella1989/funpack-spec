@doc("Device-agnostic input. Logic queries semantic actions (an Axis or Button you declare), never a physical key — devices live only in the one bindings function. Input is a recorded per-tick snapshot, so replays are device-independent.")

import engine.prelude.{Fixed, Bool}

@doc("The kind for an enum of analog actions (e.g. Move, Strafe). Declare it: enum Drive: Axis { Strafe, Forward }.")
extern type Axis

@doc("The kind for an enum of digital actions (e.g. Jump, Fire). Declare it: enum Act: Button { Jump }.")
extern type Button

@doc("A local player slot. Input is always queried per player.")
enum PlayerId { P1, P2, P3, P4 }

@doc("A physical key, used only inside bindings.")
enum Key { A, B, C, D, E, F, G, H, I, J, K, L, M, N, O, P, Q, R, S, T, U, V, W, X, Y, Z, Up, Down, Left, Right, Space, Enter, Escape, Shift, Tab }

@doc("A gamepad analog stick, used only inside bindings.")
enum Stick { Left, Right }

@doc("The per-tick recorded input snapshot. A read-only resource.")
extern type Input

@doc("An axis-to-device mapping for one player. Built fluently, applied by the engine.")
extern type Bindings

@doc("An axis source for bindings: two keys forming a -1..+1 axis (neg, pos).")
extern fn keys_axis(neg: Key, pos: Key) -> AxisSource
@doc("An axis source: the horizontal component of a stick.")
extern fn stick_x(stick: Stick) -> AxisSource
@doc("An axis source: the vertical component of a stick.")
extern fn stick_y(stick: Stick) -> AxisSource
@doc("A button source: a single key.")
extern fn key(k: Key) -> ButtonSource

@doc("An empty binding set to chain .axis / .button onto.")
extern fn empty() -> Bindings
@doc("Binds an analog action for a player to a device source. Multiple sources for one action are summed/clamped.")
extern fn axis(self: Bindings, player: PlayerId, action: Axis, source: AxisSource) -> Bindings
@doc("Binds a digital action for a player to a device source.")
extern fn button(self: Bindings, player: PlayerId, action: Button, source: ButtonSource) -> Bindings

@doc("The current value of an analog action for a player, in -1..+1. Total.")
extern fn value(self: Input, player: PlayerId, action: Axis) -> Fixed
@doc("Whether a digital action is held this tick.")
extern fn pressed(self: Input, player: PlayerId, action: Button) -> Bool
@doc("Whether a digital action transitioned to held this tick.")
extern fn just_pressed(self: Input, player: PlayerId, action: Button) -> Bool

@doc("An Input double for tests: no actions active. Chain .axis / .press to set values.")
extern fn none() -> Input
@doc("Sets an analog action's value on a test Input, returning the updated snapshot.")
extern fn with_axis(self: Input, player: PlayerId, action: Axis, value: Fixed) -> Input
@doc("Marks a digital action held on a test Input.")
extern fn with_press(self: Input, player: PlayerId, action: Button) -> Input
