# 31 — External 3D asset ingest

The `.fpm` modeling pipeline ([`16`](16-modeling.md)) authors 3D content from scratch in a tiny
parametric DSL, and the asset pipeline ([`19`](19-assets.md)) names binary importers as a
**closed engine battery**. This component connects the two for the dominant real-world case: a game
that consumes pre-authored, **textured, UV-mapped, optionally rigged** 3D content from artists,
third-party model packs, scanned-mesh libraries, or hand-authored glTF. The principle from
[`01`](01-axioms.md) §P3 is preserved exactly: **no user shaders, no user-authored importers, no
user-defined shading models** — only the engine vocabulary widens to ingest what artists already
deliver.

> **Thesis:** an external `.glb` is a content-hashed bundle whose importer extracts geometry, a
> closed per-slot `Material` description (textures included), an optional `Skeleton` + `Clip`s, and a
> typed seam with named per-slot overrides. The bundle is the artist's intent; overrides are the
> game's reskinning. Determinism is closed by pinning the decoder output formats, not by widening
> the language.

---

## 1. The load case

The worked example throughout this section is a **typical third-party 3D pack**: it ships as glTF
(or FBX converted once with `gltfpack`); each model has multiple material slots; the slots
reference a shared atlas PNG via baked UVs; many models are rigged to a common humanoid skeleton; a
small catalogue of animation clips (`idle`, `walk`, `run`) accompanies the rigged set. A
**separately-shipped animation library** adds more clips against the same humanoid topology. A
**scanned-mesh source** delivers static meshes with full PBR map sets (albedo / normal / ARM /
emissive).

Doctrine constraint: every byte of this content must thread through a **deterministic, content-hashed
importer** ([`19`](19-assets.md) §2) and surface in funpack as **typed, manifest-checked** handles
([`19`](19-assets.md) §3). No game code reads the raw glTF, the raw PNGs, or any importer-internal
state.

---

## 2. The `Model3` bundle

A single external 3D asset is bundled as **one** content-hashed `Model3`, regardless of how many
sub-meshes, materials, textures, or clips it contains. The bundle is the **unit of overriding,
hashing, residency, and dead-asset elimination** ([`19`](19-assets.md) §5).

The bundle carries:

| Bundled | Source in glTF | Notes |
|---|---|---|
| geometry | `meshes[].primitives[]` | each primitive's positions / normals / tangents / UVs / vertex colors |
| material slots | `materials[]` | per-slot **closed-coerced** `Material` (§4) |
| embedded textures | `images[]` | reseparated as content-hashed `TextureHandle`s under the bundle namespace |
| skin (optional) | `skins[]` | mapped to a `Skeleton` value (§6) — one skin per bundle |
| clips (optional) | `animations[]` | each becomes a named `Clip` under the bundle namespace |

A bundle's identity is the content hash of its **canonicalized source** (`gltfpack`-normalized
glTF + sorted textures + importer version, §7). Renaming a slot, swapping a texture, or
adding a clip changes the bundle's hash and reflows the dependency DAG ([`19`](19-assets.md) §4).

The handle type is **not generated** — it is declared once in the stdlib
([`stdlib/engine/assets.fun`](../stdlib/engine/assets.fun)), a reusable data type alongside
`MeshHandle` / `TextureHandle` / `SoundHandle`:

```funpack
data Model3Handle { name: String }   // engine.assets — one stdlib declaration for all bundles
```

What the bake **generates** is the per-asset seam ([`19`](19-assets.md) §5) — ordinary committed
funpack that *imports* the stdlib types and emits one typed handle constant plus one **typed draw
constructor** per asset, whose argument list is the bundle's named override slots (§5). In full:

```funpack
// assets/civilian_01.gen.fun — emitted by the model3 importer; committed, formatter-canonical
import engine.prelude.{Option}
import engine.math.{Vec3}
import engine.assets.{Model3Handle}
import engine.render3.{Draw3, Material, slot_overrides}

let civilian_01: Model3Handle = Model3Handle{ name: "civilian_01" }

fn civilian_01_draw(
  at: Vec3,
  body: Option[Material] = None,
  clothes: Option[Material] = None,
  hair: Option[Material] = None,
  eyes: Option[Material] = None,
) -> Draw3 {
  return Draw3::Model{
    handle: civilian_01,
    at: at,
    overrides: slot_overrides(civilian_01, [body, clothes, hair, eyes]),
  }
}
```

The seam is plain funpack, so it constructs `Model3Handle` like any record. The one piece of
engine plumbing is **`slot_overrides`** — a seam-internal `extern fn` that packs the option list
into an opaque `SlotOverrides` in the bundle's baked slot-declaration order. That positional list
is exactly the typo surface the named constructors exist to remove, which is why it appears
**only in generated code**: the generator wrote it against the bake's slot table, so order and
length are correct by construction. Game code calls `civilian_01_draw(at, clothes: Some(mud))`
and never touches the list.

The seam is the contract: the slot names are fixed at bake, the override args are exactly the
slot names, and a length / name mismatch is **impossible by construction** at every call site
the game can write.

---

## 3. Material widening — the closed PBR map set

`Material` ([`20`](20-render.md) §1) gains a **closed, optional** map set. No new shading model, no
user-defined fields, no extension hooks. The widened record:

```funpack
data Material {
  color:     Color,
  metallic:  Fixed,
  rough:     Fixed,
  albedo:    Option[TextureHandle] = None,
  normal:    Option[TextureHandle] = None,
  arm:       Option[TextureHandle] = None,   // packed AO / Roughness / Metallic, glTF-idiomatic
  emissive:  Option[TextureHandle] = None,
  uv_scale:  Vec2 = Vec2.one,
  uv_offset: Vec2 = Vec2.zero,
}
```

**`Option[TextureHandle]` everywhere** keeps existing `.fpm` materials (`pbr(color, rough,
metallic)`) and the matte / pbr helpers source-compatible: a flat-color externally-ingested
character and a hand-authored `.fpm` table use the same `Material` type, distinguishable only by
which fields are `Some`.

**`arm` over separate roughness / metallic / AO textures**: glTF's canonical PBR encoding packs
roughness into the green channel, metalness into the blue. Materials authored to that convention
ingest with no per-channel surgery; importers from non-glTF sources (FBX, OBJ-MTL) repack into the
same layout. The engine sampler reads ARM exclusively; per-channel separate maps are an importer
concern, not an authoring surface.

**`emissive` is float-permitted at the sampler** ([`20`](20-render.md) §5): like all of the visual
layer, emissive is off the determinism path. A render behavior emits `Material` (fixed-point
description); the engine's sampler is float.

**No clearcoat, no transmission, no sheen, no subsurface in v1.** glTF `KHR_materials_*` extensions
beyond the metallic-roughness core are silently dropped by the importer with a build report entry
([`19`](19-assets.md) §5). The engine vocabulary can grow these in a future rev; this rev declines.

---

## 4. The two new `Draw3` variants

The render command enum ([`20`](20-render.md) §1) gains two variants — one static, one rigged —
keyed by the new bundle handle. The existing `Draw3::Mesh{ handle: MeshHandle, at, material }` and
`Draw3::Rigged{ skeleton, parts, pose, at }` are **unchanged**; they remain the `.fpm` path for
single-slot procedural content.

```funpack
enum Draw3 {
  // existing
  Mesh{ handle: MeshHandle, at: Vec3, material: Material },
  Rigged{ skeleton: Skeleton, parts: PartSet, pose: Pose, at: Vec3 },
  Plane{ at: Vec3, size: Vec2, color: Color },
  Camera{ eye: Vec3, at: Vec3, fov: Fixed },
  Light{ dir: Vec3, color: Color },

  // added — external bundles
  Model{    handle: Model3Handle, at: Vec3, overrides: SlotOverrides },
  Skinned{  handle: Model3Handle, pose: Pose, at: Vec3, overrides: SlotOverrides },
}
```

The split is **four cells**: (internal, external) × (static, rigged). Each path has one obvious
call site; choosing between `.fpm`-authored and externally-ingested content is the choice the call
site makes visible.

`SlotOverrides` is engine-provided, **opaque, per-asset**: it is constructed only via the
seam-generated `<asset>_draw` constructor (§2) — which in turn calls the seam-internal
`slot_overrides` extern against the bake's slot table — so an authored value is always
shape-correct against its asset. The author never names `SlotOverrides` directly; the per-asset
constructor is the only way to make one. (See §10 — this is a closure choice that has
alternates.)

---

## 5. Slot overrides — bake-in defaults, per-slot reskin

The doctrine is **bake-in plus overrides** (the choice locked at the API level):

- The artist's intended materials, including textures, travel with the bundle as part of the
  content hash.
- A draw site supplies overrides **only for the slots it reskins**; un-overridden slots use the
  baked default.
- Override length and slot identity are enforced by the per-asset constructor's named arguments
  (§2) — there is no slot-list literal to typo and no length to mismatch.

Worked example. A civilian crowd where most spawns are clean and one in twenty is muddy:

```funpack
behavior render_civilian(self) -> [Draw3] {
  let mud = pbr(color: brown, rough: 0.95)
  return if self.dirty
    [ civilian_01_draw(at: self.pos, clothes: Some(mud)) ]
  else
    [ civilian_01_draw(at: self.pos) ]
}
```

The `body`, `hair`, and `eyes` slots use the baked-in materials in both branches; `clothes` is
overridden only when dirty. The call site reads one line per draw, and the override is exactly
the artist's slot vocabulary — not a positional index.

**Rigged variant** drives `Draw3::Skinned`, accepting a `Pose` produced by ordinary
funpack pose pipelines ([`16`](16-modeling.md) §7, [`07`](07-pipelines.md)):

```funpack
behavior render_civilian_rigged(self) -> [Draw3] {
  return [ civilian_01_skinned_draw(
    at: self.pos,
    pose: self.composed_pose,
    clothes: if self.dirty { Some(mud) } else { None },
  ) ]
}
```

The seam emits both `*_draw` (static) and `*_skinned_draw` (rigged) for bundles that carry a skin;
bundles without a skin emit only `*_draw` and a `*_skinned_draw` call is a compile error.

---

## 6. Rigged ingest — skin, skeleton, clips

A rigged external bundle is `Model3` plus the skin / skeleton / clip triple from glTF, mapped onto
the engine's existing rig vocabulary ([`16`](16-modeling.md) §7):

- **Skin** — glTF `skins[]` (joint indices, inverse bind matrices) become an engine-internal
  rigging table attached to the bundle. Not user-visible.
- **Skeleton** — the bundle's skin determines a `Skeleton` value, accessible via the seam as
  `civilian_01.skeleton: Skeleton`. The engine's closed `Bone` enum
  ([`stdlib/engine/anim.fun`](../stdlib/engine/anim.fun) — 16 humanoid + 8 generic joints) is the
  authoritative bone vocabulary; the importer **maps** glTF `nodes[].name` (canonicalized
  lowercase, ASCII-`/[a-z0-9_]/` only, run-length-collapsed underscores, deterministic) onto the
  engine variants. A pack ships with a small **bone-rename table** in its manifest entry —
  `vendor_lefthand → LHand` and so on — read by the importer once. Bones outside the closed
  vocabulary are dropped at import with a build-report entry, the same posture as the KHR
  materials extension policy (§3). Standard humanoid rigs map exhaustively; quadrupeds and robots
  map onto `quadruped()` / `robot()` and overflow joints fall to `Joint0..Joint7` in order of glTF
  declaration.
- **Clips** — glTF `animations[]` each become a named `Clip` under the bundle namespace:
  `civilian_01.idle: Clip`, `civilian_01.walk: Clip`, etc. A `Clip` is sampled by the
  existing `Pose` machinery — clips drive the pose pipeline, not the draw command:

```funpack
let p = Pose.empty()
  .blend(Pose.sample(civilian_01.walk, t: self.gait_clock), 1.0)
```

`Clip` is a new asset handle ([`19`](19-assets.md) §3) but is **bundle-namespaced**: a clip name
is `<bundle>.<clip>`, and the manifest registers the bundle plus its bundled clips as a single
deps-tracked unit. A clip cannot be referenced without the bundle that owns it; a cross-pack
animation retarget (the clips in one humanoid pack driving the meshes of another) requires both
bundles to share an interoperable canonicalized bone naming ([`16`](16-modeling.md) §7).

**Skeleton compatibility for cross-bundle retargeting** is **provisional** — see §10. The v1
contract is: two bundles share a skeleton iff their canonicalized bone names + parent topology
match exactly. Packs that vary in bone-prefix convention (one ships `vendor_prefix:Hips`, another
ships `Hips`) are reconciled by the importer-level **bone-rename map** documented per pack
([`19`](19-assets.md) §4), not by sim-time fuzzy matching.

---

## 7. The importer contract — pinning determinism

[`19`](19-assets.md) §4 names binary importers as Tier-1 native and "contracted deterministic." This
section is the contract for glTF and PNG, the two that load-bear external 3D ingest. Both pieces of
the contract — **canonicalization of input** and **deterministic output format** — must be
specified together or P1 ([`01`](01-axioms.md) §P1) does not close.

### 7.1 glTF importer

- **Input canonicalization** — every imported `.glb` or `.gltf + .bin` is first run through
  `gltfpack` (or an engine-equivalent canonicalizer) at a **pinned version** baked into the
  importer's `importer="model3@N"` tag. Canonicalization fixes node ordering, mesh primitive
  splitting, index width, vertex attribute layout, and texture compression input.
- **Extension policy** — glTF 2.0 metallic-roughness core + `KHR_materials_emissive_strength` +
  `KHR_lights_punctual` are recognized. All other `KHR_materials_*` and vendor extensions are
  **silently dropped with a build report entry** ([`19`](19-assets.md) §5). This rev declines to
  carry clearcoat / transmission / sheen / volume / specular / iridescence / anisotropy / IOR /
  dispersion / variants.
- **Lossy coercion is documented** — the importer's `coercion` notes are part of the asset's
  metadata (visible in `assets.report.txt`): for each material slot, the importer records what
  was dropped to reach the funpack closed `Material`.
- **Output format** — the bundle is serialized in a pinned engine container format
  (`.fp3` — funpack 3D bundle, content-hashed). The byte layout is fixed in the spec for the
  importer-version era; bumping `model3@N → model3@N+1` re-hashes every bundle (the standard
  importer-version invalidation, [`19`](19-assets.md) §2).

### 7.2 PNG importer (texture decoder)

- **Decode target** — `Rgba8` in **linear color space**, **straight (non-premultiplied) alpha**,
  **row-major top-to-bottom**. sRGB inputs are gamma-linearized at decode; the linearization curve
  is the standard sRGB EOTF. Inputs without color-space metadata are assumed sRGB.
- **Cross-platform invariance** — the decoder produces the **same byte stream** on every platform
  for the same input PNG. Implementations may use any backend, but the contract is on the output
  bytes, not the library.
- **Texture compression** (`BCn`/`ASTC`/`ETC`) is a per-target stage downstream of decode and folded
  into the importer version per [`19`](19-assets.md) §4; the contract above is the decode stage,
  before compression.

### 7.3 Runtime sampler

- The runtime sampler's filter mode (`Linear` minification with anisotropy = 1, `Linear`
  magnification, `Linear` mip), mip-bias (0), and wrap mode (`Repeat`) are **engine-fixed**, not
  per-material configuration. A `Material` with `uv_scale` ≠ `Vec2.one` or `uv_offset` ≠
  `Vec2.zero` shifts the sample coordinate before the sampler reads.
- Sampler output is **float** and lives entirely on the visual side of [`20`](20-render.md) §5; no
  sim code reads sampled values.

---

## 8. Manifest, residency, dead-asset elimination

External 3D bundles obey [`19`](19-assets.md) §3–§5 with one elaboration: a bundle is the residency
unit. The engine pages in / out the bundle, not its individual textures or clips. Dead-asset
elimination strips a bundle only when **no** typed handle to its `Model3Handle`, `Skeleton`, or any
of its `Clip`s is reachable. The asset report ([`19`](19-assets.md) §5) names bundles, lists each
bundle's slot count and clip count, and reports the per-bundle coercion log from §7.1.

Two practical consequences:

- A 500-model third-party pack registers 500 bundle entries in the manifest; a release build that
  uses only 12 of them strips the other 488. The bake report shows which bundles shipped and which
  were dropped.
- A bundle that is referenced for its `Skeleton` (e.g. as a retarget source) but never drawn is
  retained — its mesh, textures, and clips count as live.

---

## 9. Third-party trust and packages

Imported glTF is non-source-auditable in the same sense as a PNG ([`30`](30-packages.md) §7). A
package may ship `Model3` bundles; the consuming project pulls them through its own importer at its
own pinned `importer="model3@N"`, so two consumers of the same package can produce different
artifact bytes only if their importer versions differ — never because the package's content varied.

A package's `.fp3` bundles **do not pin a registry-curation policy**; registries are encouraged to
re-bake third-party 3D drops at curation time and surface importer coercion reports
alongside the audit trail.

---

## 10. Open / provisional

The doctrine is settled; the **shapes** below were chosen over close alternates and are flagged for
review before implementation locks them in.

- **`SlotOverrides` as opaque per-asset constructor (§4)** vs. **engine-generic `Slots[N, T]`
  fixed-arity tuple**. The chosen path closes mismatches by construction at the seam; the
  alternate is more uniform across assets but introduces per-arity engine generics. Reviewers:
  if the seam-emitted constructor pattern is acceptable, lock it.

- **Cross-bundle skeleton compatibility (§6)** is exact-name + exact-topology only in v1. A
  retargeting contract (rest-pose realignment, named-bone aliasing, height normalization) is
  deferred. Reviewers: confirm v1 ships without retargeting, or fold a minimal alias-table form
  in now.

- **Animation clip storage** — clips are bundle-namespaced and travel with their source bundle.
  An alternate is **first-class `Clip` assets** independent of any bundle (a clip-only pack with
  no meshes — the shape vendor-distributed animation libraries typically take). Reviewers: pick
  now, before importers encode it.

- **Vertex colors** are extracted by the canonicalizer but currently unused by the engine
  sampler. Closing the gap would add a `vertex_tint: Bool` Material field that multiplies vertex
  color into `albedo`. Deferred unless a reviewer flags scanned-mesh / decimation workflows that
  need it.

- **Lighting** ([`20`](20-render.md) §1 still has only `Draw3::Light{ dir, color }`) is not
  widened by this rev. The texture surface above is the priority closure for textured external
  content; lighting widening (point / spot / ambient / IBL / shadow knobs) is its own follow-up
  component.

- **Post-processing token set** ([`20`](20-render.md) §4) is unchanged. NPR / stylization
  (toon outline, posterize, color LUT) is its own follow-up — it is the *visual response* to the
  same content, not part of ingest.
