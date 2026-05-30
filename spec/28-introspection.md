# 28 — Introspection & debugging

The runtime does not merely execute the artifact — it is **fully observable and controllable by an
agent at every tick, by construction**. The **introspection contract** is the fourth structured
contract (`runtime → agent`). There is no visual debugger; the channel is programmatic, flat-text,
and JSON-first, and the lone visual artifact (a screenshot) is requested programmatically.

> **Total observability is a theorem, not a feature.** Every lever an agent needs is already a
> consequence of an axiom; the contract only exposes it.

## 1. Observability is a theorem

| Axiom / mechanism | Lever it already grants |
|---|---|
| Serialization closure | dump any blackboard, or the whole world, at any tick — no instrumentation |
| Simulation determinism | replay, step, rewind, branch — bit-identical; no heisenbugs |
| Pure behaviors | replay one behavior in isolation from captured inputs |
| Explicit pipeline | stepping granularity *is* the schedule: tick → stage → behavior → instance |
| Signals are data | the live dataflow is observable; causality = walk the recorded graph backward |
| Self-index (`@gtag`) / world-as-DB (`query`, `@index`) | query live state by tag, index, relationship, nearest — no bespoke engine |
| COW-persistent store | snapshots ≈ retaining a root pointer → cheap rewind |

The work is the *surface*, not the observability.

## 2. The contract & the warranty line

Transport is **NDJSON** over a local duplex stream; the shape is a **JSON envelope with funpack
payloads** — any *expression* (a breakpoint predicate, an injected value, a query) is a **funpack
string** the runtime compiles and evaluates. **Remote attach** serves the same contract on an
**auth-gated port** — auth is **required**, never optional; the auth mechanism (token, mTLS) is
**operator deployment configuration, not language doctrine**. **There is no debugger DSL**: the query and value
languages are funpack, exactly as the test doubles are. Addressing **reuses index identity** —
`Snake`, `Food#1`, `Eaten`, `Snake.eat` — so static structure and live state share one namespace. It
is versioned exact-match.

Commands split into two classes, and the split **is** the determinism warranty:

- **Observe — non-perturbing by construction.** Reading immutable serialized state copies nothing
  (structural sharing); replay is a pure re-fold; predicates are pure funpack. Observation can never
  change behavior — **no heisenbugs.** An observe-only session is safe to run in CI against a
  warranted recording.
- **Control — perturbing, so it forks.** Injecting input, forcing a field, spawning, emitting, or
  hot-reloading creates a **branch**: a new recording lineage off a snapshot, marked
  **non-warranted**; the trunk recording is never mutated. "What if?" is a git-like fork.

This is [`08`](08-state.md)'s CQRS split exposed: observe is the read side; control is a debug-only
write *outside* the normal own-blackboard/signal/command path, which is why it forks.

## 3. Time travel & the command surface

**Rewind** = nearest snapshot ≤ target + bounded replay forward, over a **fixed-cadence ring of COW
snapshots** (structural sharing makes the ring nearly free; cadence is a fixed engine constant). The
trace/time-travel buffer is **bounded by a fixed engine budget and is dev-only** — no spec numbers,
no per-build size knob. Time-travel and introspection are **dev-build only by construction and
stripped from release builds** — like the debug directives (§ 4), not a per-build opt-in toggle: a
release artifact carries no introspection machinery to enable.
**Causality is recomputed, not stored** — `trace "Snake.body"` answers *why is this so?* by a bounded
re-fold capturing the writes and signals that touched the target, so there is no always-on provenance
tax. **Sessions are themselves replayable** — the command stream is NDJSON and logged, so a debug
session (recording + command log) re-runs bit-identically and is shareable.

| Group | Commands | Class |
|---|---|---|
| time | `load run pause step rewind reset status` | observe |
| break | `break watch clear` (`break{when:<pred>}`, `break{on_signal}`) | observe |
| inspect | `inspect signals pipeline trace diff replay_behavior screenshot` | observe |
| control | `inject_input set spawn despawn emit reload branch checkout` | control |
| self-heal | `capture_test audit` | observe |

Async events flow back: `breakpoint_hit`, `watch_fired`, `paused`, `reload_result`, `diverged`.

## 4. Debug directives — the in-code, auditable form

The command surface is the *live* face; its in-code counterpart is the debug-directive family that
puts the same primitives in **source, where they are auditable** — the persisted, reviewed form of a
live command:

| Directive | On | Effect (debug mode) |
|---|---|---|
| `@break(<pred>)` | a behavior | pause when `<pred>` (over `self`/signals/resources) holds |
| `@log(<expr>)` | a behavior | emit the **structured, serialized value** each step, with tick/thing context |
| `@watch(<expr>)` | a behavior or `data` field | fire `watch_fired` when the value changes |
| `@trace` | a behavior or stage | record the full per-step `(in → out)` transition |

Three properties make them safe (the `@stub`/`@todo` discipline applied to debugging): **inert
w.r.t. logic / observe-class** (non-perturbing, warranty-preserving — active only in debug mode);
**dev-only, release-forbidden** (a `@break`/`@log` in a `--release` build is a compile error, so debug
residue cannot rot or ship); **task-DB-registered** (each auto-registers via the index contract, so
the operator sees every outstanding probe). `@log` is the printf-debugging killer — there is no
`print("here")`; there is `@log(self.head)`, which emits typed, queryable NDJSON.
Their persistence is the R2 argument: a live `break` evaporates with the session, a `@break` is
re-read on the next run and appears in the diff the operator reviews.

## 5. Debugging runs interpreted; the capture → test loop

Full stepping needs the interpreter (the semantic ground truth, [`09`](09-runtime.md)): setting a
behavior breakpoint **deoptimizes** that behavior from the JIT for the session; an `extern` body is
observable only at its call boundary; mods are always interpreted, so always fully debuggable.

The surface exists for one payoff — **the debugger's output is a regression test**. A watchpoint
predicate *is* a test assertion; **`capture_test`** extracts a behavior's `(self, resources, inbound
signals)` at tick N from the recording, runs the pure `step`, and emits a complete, idiomatic `test
"…" { … }` from the deterministic constructors — indistinguishable from a hand-written test. The
agent fixes the behavior, **hot-reloads**, re-runs the captured test, and **`warden`** registers it as
a permanent, never-flaky regression and closes the task. The live channel is hosted by the runtime
(impure); the durable artifacts (captured tests, branch recordings) flow into the ordinary
`funpack`/`warden` pipeline — `warden` never hosts the live channel.
