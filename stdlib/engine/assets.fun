@doc("Content handles. A handle is a small serializable reference to a baked, content-hashed asset — resolved by the engine, cheap to store in a blackboard, stable across replays. Loading is by stable name, checked against the build manifest (an unknown name is a compile error), and the bake also generates typed handle constants per asset; the string constructors here are the dynamic, manifest-checked form. See spec/19-assets.md for the pipeline; spec/31-external-3d-ingest.md for the Model3 bundle.")

import engine.prelude.{Int, Fixed}

@doc("A reference to a baked mesh, by stable name. Produced by the .fpm bake; resolved at render time. For externally-ingested textured/rigged 3D content, use Model3Handle (spec §31).")
data MeshHandle { name: String }

@doc("A reference to a texture, by stable name.")
data TextureHandle { name: String }

@doc("A reference to a sound, by stable name.")
data SoundHandle { name: String }

@doc("A reference to a baked sprite atlas (a sheet of named cells and named animation clips), by stable name.")
data AtlasHandle { name: String }

@doc("A reference to an externally-ingested glTF 3D bundle — geometry, per-slot Materials (textures included), and an optional skin + animation clips. The unit of overriding, hashing, residency, and dead-asset elimination (spec §31 §2).")
data Model3Handle { name: String }

@doc("A reference to an animation clip bundled with a Model3, by `<bundle>.<clip>` stable name. Sampled by the Pose machinery — clips drive the pose pipeline, not the draw command (spec §31 §6).")
data Clip { name: String }

@doc("An opaque per-asset overrides record. Constructed only via the seam-generated <asset>_draw / <asset>_skinned_draw constructors emitted by the glTF importer (spec §31 §4), which pack it through the seam-internal engine.render3.slot_overrides extern; each bundle's constructor has named optional Material args matching its glTF material slots, so slot identity and length are correct by construction.")
extern type SlotOverrides

@doc("The mesh handle for a baked model name. Total: an unknown name is a build-time error, not a runtime failure.")
extern fn mesh(name: String) -> MeshHandle
@doc("The texture handle for a name.")
extern fn texture(name: String) -> TextureHandle
@doc("The sound handle for a name.")
extern fn sound(name: String) -> SoundHandle
@doc("The atlas handle for a baked sprite-sheet name.")
extern fn atlas(name: String) -> AtlasHandle
@doc("The Model3 bundle handle for a name. Manifest-checked; prefer the seam-emitted typed constant (e.g. assets.civilian_01) over the string form.")
extern fn model3(name: String) -> Model3Handle
@doc("The clip handle for a `<bundle>.<clip>` name. Manifest-checked; prefer the seam-emitted typed constant (e.g. assets.civilian_01.walk) over the string form.")
extern fn clip(name: String) -> Clip

@doc("The region id of a grid cell (column, row) in an atlas, for Draw::Sprite.cell.")
extern fn cell(self: AtlasHandle, col: Int, row: Int) -> String
@doc("The region id of a named animation clip at time t — deterministic (fixed-point clock), so animated sprites replay identically.")
extern fn frame(self: AtlasHandle, clip: String, t: Fixed) -> String
