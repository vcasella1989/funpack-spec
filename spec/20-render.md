# 20 — The render pipeline

A render behavior is a pure `fn(self) -> [Draw]` (or `[Draw3]`) over **one committed tick** of
fixed-point state — that is what makes it testable by exact equality. Everything a game needs beyond
that (a moving camera, faster-than-tick display, layered draw-lists, post) lives in the **engine**,
operating on the deterministic draw-list the behaviors emit.

> **Thesis:** render behaviors emit a deterministic, fixed-point draw-list of a single committed
> tick; the engine owns camera, frame-rate interpolation, compositing, and post — all visual-only,
> off the determinism path. The draw-list is the assertion ground truth; the pixels are display.

This is the fixed-vs-float boundary drawn at the render seam: the sim produces fixed-point *intent to
draw*; the engine produces float *pixels*.

## 1. Draw commands

**2D** (`engine.render`): `enum Draw { Rect, Line, Text, Fill, Stroke, Sprite, Camera }`.

> `Draw::Camera{ at: Vec2, zoom: Fixed, rotation: Fixed }` (with an optional viewport for
> split-screen) is the 2D twin of `Draw3::Camera`.

`Color` is a closed palette plus `Rgb{ r, g, b }`; `Sprite{ atlas, cell, at, size, tint, flip,
layer }` ([`18`](18-tilemaps.md)); `Fill`/`Stroke` take a `Sketch` ([`16`](16-modeling.md)).

**3D** (`engine.render3`): `enum Draw3 { Mesh{handle, at, material}, Rigged{skeleton, parts, pose,
at}, Model{handle, at, overrides}, Skinned{handle, pose, at, overrides}, Plane{at, size, color},
Camera{eye, at, fov}, Light{dir, color} }`. `Mesh`/`Rigged` are the `.fpm`-authored path
([`16`](16-modeling.md)); `Model`/`Skinned` are the externally-ingested glTF bundle path with
named per-slot overrides ([`31`](31-external-3d-ingest.md)). `Material{ color, metallic, rough,
albedo?, normal?, arm?, emissive?, uv_scale, uv_offset }` (helpers `matte`/`pbr`/`textured`) — the
texture-map fields are **`Option[TextureHandle]`** so a flat `.fpm` material and an
externally-textured glTF-ingested material use the same `Material` type. Engine PBR, **no user-authored
shaders**; the glTF extension policy ([`31`](31-external-3d-ingest.md) §3, §7) closes the import
surface without widening the shading model.

## 2. Two clocks — tick vs. frame

The sim advances at the fixed `tick`; the display refreshes at the monitor rate. **Render runs once
per tick** (pure, fixed-point, exactly what its unit test asserts). The engine **tweens the draw-list
to the display frame**: it holds the tick-N and tick-N+1 draw-lists (the COW version store retains
recent ticks for free, [`08`](08-state.md)) and emits, each frame, an **interpolated** draw-list at
`alpha = accumulator / tick_dt`.

Correlation is automatic: a command is matched across the two ticks by **the id of the producing
thing** (the engine already iterates in stable id order) plus the command's index. For each matched
pair the engine **lerps continuous fields** (`at`, rotation, scale, `tint`/alpha) and **snaps
discrete ones** (sprite `cell`, `text`, mesh handle, `layer`); a despawn culls at the boundary, a
spawn (or a grown list) appears at the boundary. Interpolation is **float and visual-only**: it is
never recorded, synced, or asserted — the committed tick states are the deterministic truth.

## 3. The camera is state; the view is a command

There is no camera subsystem to configure. The camera is **ordinary sim state** — a `singleton
Camera` (or a `thing`, for split-screen) — driven by **ordinary behaviors**, so follow/deadzone/shake
are pure fixed-point transitions, deterministic and unit-testable. A `view` render behavior emits
`Draw::Camera{ at, zoom, rotation }`; camera-as-data keeps the model uniform and the view interpolates
for free.

- **Logical space, engine letterbox** — the game draws in a fixed logical space (Pong's 160×120); the
  engine scales and letterboxes to the window. Sim coordinates never depend on window size.
- **World↔screen is deterministic** (fixed-point camera), and only the engine reads it; it delivers a
  world-space pointer as an input resource ([`23`](23-input.md)) — sim code never sees screen pixels.
- **Multiple camera things → split-screen**, each carrying a viewport rect; the engine renders the
  scene once per camera.

## 4. Compositing & post

All `render:` `[Draw]` lists concatenate in flattened-pipeline order, then the engine orders the
merged list deterministically:

- **2D depth is the explicit `layer: Int`** — a stable sort, ties broken by producing-thing id;
  discrete, so it snaps under interpolation. No implicit list-order depth.
- **3D depth is the camera + z-buffer** (`Draw3::Mesh` depth-tested against the active `Draw3::Camera`).
- **`ui:` composites over `render:` by stage order** ([`21`](21-ui.md)); `audio:` emits no pixels.

**Post-processing** (tonemap, bloom, vignette, grade) is **engine batteries from a closed token set**,
not user shaders — float, visual-only, never sim-readable.

## 5. Determinism

The **draw-list is the deterministic artifact** — a render behavior is a pure fixed-point function of
a committed tick, so its `[Draw]`/`[Draw3]` is bit-identical everywhere and is the assertion ground
truth (`screenshot{include_drawlist}` returns it as data, [`28`](28-introspection.md)). **Pixels are
not deterministic and need not be**: interpolation, letterboxing, rasterization, and post are
float/visual, never recorded, synced, or asserted.

## 6. Scope

The fit policy defaults to letterbox; integer-scale and stretch are presentation config, not a sim
knob. Draw-list correlation is keyed by producing-thing id plus command index (§2). External 3D
content (textured external meshes, rigged characters, animation libraries) enters through
[`31`](31-external-3d-ingest.md); this section's `Draw3::Model` / `Draw3::Skinned` rows are the
draw-side seam, and the importer / determinism contract for glTF and PNG decoding lives there.
