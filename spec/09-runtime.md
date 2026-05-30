# 09 — Runtime & execution

The runtime is the precompiled native binary that **executes** the artifact `funpack` emits. With
`warden` ([`29`](29-architecture-governance.md)) it forms the **two impure consumers of one pure
compiler's output**: `warden` consumes the index contract to govern the swarm; the runtime consumes
the artifact to run the game. `funpack` stays a pure `source → artifact` function. The runtime owns
**every play-time impurity** — the frame clock, device input, rendering, audio, the asset loader,
and the dev file-watch that drives hot-reload — and never writes source.

The agent-facing surface that observes and controls the runtime (inspection, stepping, time-travel,
screenshots) is [`28`](28-introspection.md).

---

## 1. funpack is interpreted — and that is load-bearing

The runtime **interprets** the artifact; the interpreter is the **canonical operational semantics**.
Two specified mechanisms require it:

- **Verify, don't trust** ([`27`](27-modding.md)) — the runtime re-runs the confinement analysis on
  every mod at load, which is only possible because mods ship as **interpreted funpack, not native
  artifacts**.
- **Logical-step metering** ([`27`](27-modding.md)) — a mod's per-tick budget is metered in
  **interpreter steps and allocations, never wall-clock**, so every machine faults at the same
  logical point and lockstep cannot desync.

Everything else is an accelerator that must *agree* with the interpreter, never replace it. The
on-disk artifact form (checked AST vs. bytecode) is an implementation detail, not a contract; only
the interpreter's observable behavior is.

## 2. Three execution strategies

Orthogonal to the stdlib Tier-1/Tier-2 split ([`26`](26-stdlib.md)): that axis is *native vs.
self-hosted*; this axis is *how a body runs*.

| Strategy | Speed | Hot-reload | Determinism | Metered | Used for |
|---|---|---|---|---|---|
| **Interpreted** | baseline | yes | warranted | yes (steps) | everything by default; the **only** mode for mods |
| **JIT** | fast | yes (re-JIT) | warranted iff bit-identical to interpreter | — | hot **trusted** (non-mod) code |
| **Native `extern`** | fastest | **no** (sealed) | non-warranted unless the native upholds its contract | no | the irreducible native core |

**Mods never JIT** (they must be verified and metered, both needing the interpreter). The JIT is the
*pressure valve that keeps `extern` rare*: it keeps hot-but-evolving trusted code fast **and**
reloadable **and** warranted, so `extern` stays reserved for genuine native-primitive gaps. The JIT
backend is a compiler implementation detail and is **not specified**; the contract is that its
output is warranted **bit-identical to the interpreter** (§5).

Hot trusted (non-mod) code tiers up to JIT at a **fixed compiler constant** — not configurable
(AX6, no knobs).

## 3. Hot-reload

A **dev-time**, tick-boundary, gated atomic swap. It is incompatible with lockstep replay by
construction (the code changed mid-sim), so it never ships in a session.

```
source change → funpack recompiles changed modules (pure)
              → runtime re-runs the gates on the new artifact:
                  typecheck · AX6 budgets · behavior contracts · effect closure · (confinement) · schema-diff
              → all pass ⇒ atomic swap at the next tick boundary
              → any fail ⇒ keep last-good code running + emit fix-criteria diagnostics
```

A failed reload is **non-destructive** (the self-healing loop extended to the live process). The
tick boundary is a clean seam for free: the per-tick bump arena is empty and only the COW
blackboards are live, so the swap is "replace the code/pipeline tables between tick N and N+1" — no
locks, no in-flight state. Granularity is AST-diff driven: a changed **behavior** swaps one
dispatch-table entry; a changed **pipeline** recomputes the flattened order + signal routing and
re-runs effect closure; a changed **`data` schema** migrates the live blackboards (§4).

## 4. State migration (shared with saves)

Hot-reload uses the **same schema-migration rules as save/load** ([`24`](24-persistence.md)) — one
mechanism shared with persistence. Because `data` is name-keyed (map-backed) with `Option` for
absence and serializable by construction ([`03`](03-data-model.md)), the schema-diff classifies
every change: field **reorder is a non-event**, **additive fields take defaults**, **removed fields
are dropped** — all automatic; **rename or retype is the only structural break**, requiring
`@migrate` or rejected with a diagnostic.

| Schema change | Verdict |
|---|---|
| add optional / defaulted field | **safe, automatic** (absent key → `None`/default) |
| remove field | **safe, automatic** |
| reorder fields | **no-op** (map-backed) |
| rename field | **breaking** — rejected with a diagnostic |
| change field type | **breaking** — rejected |
| add non-optional field, no default | **breaking** — "make it `Option` or give a default" |

This is the **same operation as save-file migration** ([`24`](24-persistence.md), [`08`](08-state.md)).
The dedicated breaking-change channel is `@migrate`.

## 5. Determinism across reload, JIT, custom runtimes

- **The interpreter is the determinism ground truth** — its semantics are identical on every
  machine, so bit-identity over fixed-point falls out with no host-codegen variance to audit (why
  lockstep is cheaper than flite's same-IEEE guarantee).
- **The JIT carries a bit-identity obligation** — a continuous differential-determinism (fuzz)
  invariant; trivial for fixed-point integer ops. Trusted code is unmetered, so only result-identity
  matters.
- **Custom runtimes are detectable, not silent** — a user `extern` makes a build non-warranted and
  changes the runtime binary; its **content-hash is pinned in the session header** and lockstep peers
  agree it at handshake and refuse a mismatch, exactly as they refuse a mod-manifest mismatch.

## 6. Implementation

The native runtime is implemented in **Odin**, chosen for its vendored output/IO/asset/transport
batteries (Vulkan/Metal/wgpu/SDL, miniaudio, stb + cgltf, ENet). The deterministic sim core
(physics + math feeding `thing` state) is **custom fixed-point regardless of language**; vendored
float physics is visual-only, never sim. This is a contract-level fact: the spec describes the
native *contract* (`extern`, the sealed runtime, custom-runtime mode), not the implementation.
