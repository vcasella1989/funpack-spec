@doc("3D draw commands, as data. A render behavior is a pure fn(state) -> [Draw3]; the engine submits the scene. Camera and lights are commands too, so a scene is fully described by returned data. Coordinates here are visual; floats are permitted only in this render context.")

import engine.prelude.{Option}
import engine.math.{Vec2, Vec3, Fixed}
import engine.render.Color
import engine.anim.{Skeleton, PartSet, Pose}
import engine.assets.{MeshHandle, TextureHandle, Model3Handle, SlotOverrides}

@doc("A surface appearance. Engine PBR; there are no user-authored shaders (AX2/AX3). The optional texture-map fields are populated by the glTF importer (spec §31) for externally-ingested materials; .fpm-authored materials leave them None and read as flat-color PBR.")
data Material {
  color:     Color,
  metallic:  Fixed,
  rough:     Fixed,
  albedo:    Option[TextureHandle] = None,
  normal:    Option[TextureHandle] = None,
  arm:       Option[TextureHandle] = None,
  emissive:  Option[TextureHandle] = None,
  uv_scale:  Vec2 = Vec2.one,
  uv_offset: Vec2 = Vec2.zero,
}

@doc("A 3D draw command. Returned in a list from a render behavior. Two pairs: .fpm-authored (Mesh, Rigged) and externally-ingested (Model, Skinned, spec §31).")
enum Draw3 {
  @doc("An .fpm-authored static mesh placed at a world point with a single user-supplied Material.")
  Mesh{ handle: MeshHandle, at: Vec3, material: Material },
  @doc("An .fpm-authored, posed, part-bound character: the skeleton, its bound parts, the per-frame pose, and a world anchor.")
  Rigged{ skeleton: Skeleton, parts: PartSet, pose: Pose, at: Vec3 },
  @doc("An externally-ingested static glTF bundle (Model3) drawn at `at` with named per-slot material overrides. SlotOverrides is constructed only via the per-asset seam constructor (spec §31 §4), so slot identity and count cannot be mis-authored.")
  Model{ handle: Model3Handle, at: Vec3, overrides: SlotOverrides },
  @doc("An externally-ingested rigged glTF bundle drawn at `at` with a per-frame Pose and per-slot overrides. The bundle's Skeleton and namespaced Clips drive `pose` via ordinary pose pipelines (spec §31 §5–§6).")
  Skinned{ handle: Model3Handle, pose: Pose, at: Vec3, overrides: SlotOverrides },
  @doc("A flat ground/quad of the given XZ extent and color, centered at a point.")
  Plane{ at: Vec3, size: Vec2, color: Color },
  @doc("The view camera: eye position, look-at target, and vertical field of view in degrees.")
  Camera{ eye: Vec3, at: Vec3, fov: Fixed },
  @doc("A directional light: its direction and color.")
  Light{ dir: Vec3, color: Color }
}

@doc("Seam-internal: pack per-slot override options into an opaque SlotOverrides, in the bundle's baked slot-declaration order. Called only by the generated *_draw / *_skinned_draw seam constructors (spec §31 §2); game code uses those named-argument constructors instead — the positional list here is exactly the typo surface they exist to remove.")
extern fn slot_overrides(handle: Model3Handle, slots: [Option[Material]]) -> SlotOverrides

@doc("A matte PBR material of a given color: full roughness, no metalness. The common case.")
fn matte(color: Color) -> Material {
  return Material{ color: color, metallic: 0.0, rough: 1.0 }
}

@doc("A PBR material with explicit roughness and metalness.")
fn pbr(color: Color, rough: Fixed, metallic: Fixed) -> Material {
  return Material{ color: color, metallic: metallic, rough: rough }
}

@doc("A textured PBR material with an albedo map. Tint multiplies the sampled albedo; metallic and rough are scalar defaults when ARM is None. For the canonical glTF-idiomatic full surface, supply `albedo`, `normal`, and `arm` together.")
fn textured(albedo: TextureHandle, tint: Color, rough: Fixed, metallic: Fixed) -> Material {
  return Material{
    color: tint, metallic: metallic, rough: rough,
    albedo: Some(albedo),
  }
}
