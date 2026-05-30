# funpack-spec

The specification for **funpack** — an LL(1), agent-first programming language for game
development. This repository is the **language definition, not an implementation.** There is no
compiler, runtime, or toolchain here; there is the doctrine that one would be built to satisfy,
and the worked examples that doctrine must accept.

> Prime directive: **programming with LLMs should be fun.**

## What funpack is

A deliberately *boring* language over a *rich* engine. The language surface is small and
unambiguous so an LLM agent reasons from prior training instead of decoding novelty; all the
expressiveness lives in the standard library, which *is* the engine. Three commitments drive
every rule:

1. **Determinism** — same source builds the same artifact; same inputs + seed produce
   bit-identical simulation on every machine. Simulation state is fixed-point, never float.
2. **Legibility over expressiveness** — one obvious way to do each thing. No macros, no
   user-defined operators, no inheritance, no reflection, no user generics.
3. **Self-healing dev loops** — the compiler is a quality gate that eliminates whole bug
   classes and emits structured, fix-criteria diagnostics, so write → check → fix converges.

The runtime model is **things, behaviors, and pipelines**: an entity (`thing`) owns its
colocated state; pure `behavior` transitions read and write only their own thing and emit
**signals** as the sole cross-thing channel; a `pipeline` is an explicit ordered schedule, and a
tick is a deterministic fold over it. Effects are data — a behavior returns commands
(`[Spawn]`, `[Draw]`, `[Save]`) rather than performing IO — so every behavior is a plain
function over plain values, unit-testable with no harness.

The toolchain it describes is **two binaries over one contract**: `funpack`, the pure
`source → artifact` compiler, and `warden`, the impure governance binary that owns the task DB
and keeps a swarm of agents on track. Flat text only — no editor, no GUI; a human operator
oversees the swarm.

## Repository layout

```
spec/        the authoritative, numbered specification (29 components + index)
examples/    nine golden reference projects — the normative source of idiom
stdlib/      the engine surface as funpack signatures (engine.* modules)
```

This is a documents-and-examples repository. The relationship between the two normative parts is
explicit and load-bearing:

> **The live `.fun` examples and stdlib lead; the prose follows. When sources disagree, the spec
> is the tie-breaker** — and the resolution is recorded with its rationale. funpack does not
> grammar-include what it cannot run.

## Reading order

Start with [`spec/index.md`](spec/index.md) for the full numbered tree. The foundations:

- [`spec/01-axioms.md`](spec/01-axioms.md) — the first principles every rule traces back to.
- [`spec/02-language-core.md`](spec/02-language-core.md) — lexis, grammar, the statement/expression split.
- [`spec/06-things-behaviors.md`](spec/06-things-behaviors.md) & [`spec/07-pipelines.md`](spec/07-pipelines.md) — the runtime model.
- [`spec/14-project-config.md`](spec/14-project-config.md) & [`spec/15-modules.md`](spec/15-modules.md) — the enforced project tree, the `.fcfg` config layer, and directory-derived modules.
- [`spec/29-architecture-governance.md`](spec/29-architecture-governance.md) — the two-binary split, the index contract, and the agent-governance surface.
- [`spec/30-packages.md`](spec/30-packages.md) — dependencies: the star graph, content-hash pins, vendoring, and `@expose` as the one public/private primitive.

## The examples

Each is a self-contained project in the enforced tree (`src/`, `funpack_configs/`, plus
subsystem and `gen/` directories as needed). Together they exercise the whole surface:

| Example | Demonstrates |
|---|---|
| [`pong`](examples/pong/) | the core idiom — behaviors on things, signals, pure render; fully deterministic |
| [`snake`](examples/snake/) | seeded RNG, spawn/despawn, a game-over state machine, signal→consumer flow |
| [`hunt`](examples/hunt/) | enemy AI as a blackboard `enum` + exhaustive `match` (no behavior-tree engine) |
| [`yard`](examples/yard/) | the physics pipeline — bodies, the engine-owned `physics:` stage, triggers; saves & settings |
| [`arena`](examples/arena/) | flat-text levels (`.flvl`) with prefabs and refs-by-name baked to a typed seam |
| [`krognid`](examples/krognid/) | the 3D modeling pipeline (`.fpm` rig → generated interface), pose blending |
| [`hud`](examples/hud/) | the UI pipeline (`.fui` templates → view-model/message seams), routing, both audio regimes |
| [`assets`](examples/assets/) | the asset pipeline — content-hashed manifest → typed-handle seam, dead-asset elimination |
| [`numerics`](examples/numerics/) | the fixed-point numeric contract as golden-value tests |

See [`examples/README.md`](examples/README.md) for the full catalog.

## Status

A specification under active design. The doctrine is settled and internally consistent across
`spec/`, `examples/`, and `stdlib/`; it is what an implementation will be built against, and what
any implementation is measured by.
