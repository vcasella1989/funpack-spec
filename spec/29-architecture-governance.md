# 29 — Architecture & governance

funpack's dev toolchain is **two first-party binaries over one versioned contract**, plus a runtime:

- **`funpack`** — the language toolchain. Parses, typechecks, runs the structural quality gates,
  formats, tests, resolves dependencies, runs the asset pipeline, and **emits a versioned Index
  Contract**. A pure `source → artifact` function.
- **`warden`** — the governance binary. Owns the task DB, leases, swarm dispatch, `@todo` expiry,
  escalation, and provenance (the [`01`](01-axioms.md) P5/P6/P7/P8/P9 surface). Game- and
  language-**decoupled**: it works *with* the toolchain but depends on neither the engine nor the
  grammar.
- **the runtime** ([`09`](09-runtime.md)) — executes the artifact; the execution-side counterpart to
  `warden`. `warden` and the runtime are the **two impure consumers of the one pure compiler's
  output**.

## 1. The split *is* the determinism boundary

`funpack` has no clock, no database, no network, and no mutable cross-run state in scope — it is
bit-identical **by construction**, not because a rule excludes the clock, but because the clock lives
in `warden`. `warden` owns everything impure (the build clock, the task DB, leases, dispatch,
escalation). Every mechanism sorts cleanly onto one side, and the gates bisect with no leftovers:
the structural gates (cyclomatic/nesting/fn-size/arity, exhaustiveness, effect-closure, duplication,
the `--release` hole-ban — pure AST or a mode flag) stay in `funpack`; `@todo` expiry, lease conflict,
acceptance-criterion adjudication, fix-loop escalation, and debt-trend live in `warden` because they
need the clock or run-history.

```
agent → │ funpack (pure: src → artifact + index) │ ──Index Contract──► │ warden (impure: clock, DB, leases) │ ← operator
        └────────────────────────────────────────┘                     └────────────────────────────────────┘
                one-way data: source → index → warden.  warden NEVER writes source.
```

## 2. The Index Contract

The **only** coupling between the two: a process boundary plus a data contract (the Unix way), not a
library link. `funpack` emits it; `warden` consumes it; **`warden` invokes `funpack` as a subprocess**
— the process boundary is what preserves the pure-function determinism boundary of § 1 — but could
invoke any toolchain that emits the contract; a **persistent compiler server is an invisible
optimization behind that boundary, not doctrine**. It is a **structural interface** (the
[`06`](06-things-behaviors.md) idea applied to the toolchain seam): closed, versioned,
**exact-match with all fields mandatory** — `funpack` stamps the schema version and `warden` refuses a
mismatch with a fix-it rather than best-effort parsing; an under- or over-shaped contract is an error,
**there are no optional fields**. The contract is a **whole-stream emission per build** — its meaning
is the complete index; **incremental per-file deltas are an invisible compiler optimization** that
does not change the contract's meaning. The transport is NDJSON (greppable, diffable, an ephemeral build
product). Payload: a `schema_version`; one **`decl`** record per declaration (`qualified_name`, `kind`,
file/span, `@doc`, `gtags`, `stub`, `todo`, `debug` probes, `emits`/`consumes`, `calls`, `dup_class`
normalized-AST hash, `mut_data`); and one **`project`** record (`tag_registry`, `pipeline_flattened`,
`gate_results`). Sufficient for every `warden` feature — never the AST, never the grammar. That is
what "does not depend on the language" means concretely. This is the **first** of five structured
contracts (then stdlib-interface, modapi, introspection, netcode).

## 3. One-way data flow & two determinism tiers

`warden` **never writes source** — it reports ("`T-0042`'s hole is still open"); the *agent* edits
source; recompilation regenerates the index; `warden` re-projects. The agent is the sole writer; this
removes the two-writers-on-one-file class before it starts. The storage split follows: **derived**
data (holes, todos, tags — a projection of the index; ephemeral, gitignored, rebuilt) vs. **authored**
data (goals, decomposition, leases, criteria — `warden`'s own state; flat-text, committed). Each
binary carries a determinism tier: **`funpack`**: source → bit-identical artifact; **`warden`**:
event-log → bit-identical state (the task DB is a deterministic fold over an ordered event log, so any
two swarm merges reconcile to the same state). The operator lives in `warden` (the front door —
`warden build`/`check`/`test`/`dispatch` shell out to `funpack`); the engine never depends on
governance. **`--release` is a `funpack` compiler mode** — it gates holes and debug directives, and
the mode lives in the pure compiler; **`warden release` orchestrates the release act** (sequencing,
provenance, the clock) but delegates the gating to the `funpack --release` invocation, so the
release-defining decision stays on the pure side of the boundary.

## 4. Governance — every swarm rot-mode hits a backstop

"Keep agents on track" is an enumerated set of failure modes, each bound to a mechanical backstop —
no advisory warnings, no knobs:

| Agent failure mode | Backstop |
|---|---|
| reimplements an existing helper | duplication gate (post-hoc) + `warden find` (pre-hoc) |
| leaves debt and walks away | `@todo` expiry → build error |
| ships incomplete code | `@stub` forbidden under `--release` |
| two agents grab the same work | task **lease** |
| drifts from operator intent | task **acceptance criterion**, mechanically checked |
| scope creep inside one function | fixed per-function budgets force decomposition |
| loses context between runs | task-scoped decision log |
| monotonic debt accretion | expiry + release hole-ban → debt has a deadline |
| stuck in a fix-loop | a diagnostic surviving N attempts auto-escalates to an operator task |
| tag namespace rots | `@gtag` registry; an unregistered tag is a compile error |

### The task DB

A task is both the **unit of agent dispatch** and the **unit of operator governance** (function-budget
sized). Schema: `id` (content-addressed, merge-stable), `title`, `status`
(`open|leased|review|done|expired`), `parent`, `anchors` (bound to source via the index), `criterion`,
`lease`, `tags`, `events` (append-only `@evt` log). On disk it is **one file per task**
(`.warden/tasks/T-NNNN.task` — frontmatter + `@evt` log), so independent tasks never merge-conflict
and a same-task conflict correctly surfaces a lease violation. Concurrency is a deterministic fold
over the `@evt` lines sorted `(build_clock, agent_id, seq)`.

### Anchors, criteria, the operator surface

`@stub` has two flavors: `@stub(T)` (typechecks only) and `@stub(T, fallback)` (runs with the
approximation, so the game stays *playable* with every system stubbed — self-healing applied to
construction). `@todo` windows are relative / absolute / build-count / **task-ref** (`T-0042`, the
recommended default — the debt lives exactly as long as the work that justifies it). `warden`'s query
surface (`find`/`holes`/`debt`/`graph`/`pipeline`) is reuse-before-write. **Acceptance criteria are
earned, not self-attested** — `warden` adjudicates a task's `criterion` by shelling out to `funpack`
(a named `test` passes, a `@gtag` query returns the expected cardinality, a structural gate clears, a
diff property holds). The operator reviews **debt and intent**, never threshold knobs (there are
none); because the authored DB is flat-text and committed, **operator review is code review of
task-state diffs**, with a full provenance chain (code change → anchor → task → agent run → goal).

## 5. Strategic payoff

Keeping a swarm on track is a general problem, so by depending only on the contract, `warden` is a
**general agent-governance substrate** — the language is the showcase, the governance layer the more
broadly valuable artifact, and the opinionated contract its moat. A monolithic *language* toolchain
plus a separate governance binary over one contract is an internal boundary, not a plugin ecosystem.
