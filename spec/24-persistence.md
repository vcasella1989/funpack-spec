# 24 — Persistence: saves & settings

Two kinds of disk data, kept rigorously apart because they sit on opposite sides of the determinism
boundary:

- **A save is a serialized sim snapshot** — the world and its progress. It *is* sim state, so it
  rides the [`08`](08-state.md) serialization machinery; this component adds the player-facing layer
  (slots, the command surface, migration).
- **Settings are per-machine player preferences** — volume, keybinds, graphics, accessibility. They
  are **not sim state**, are **never read by a behavior**, and never cross the wire; they feed the
  *impure* runtime consumers (the mixer, the binding resolver, the renderer).

Both reach disk the one way funpack does IO: **a command out, a `Result` signal back**
([`04`](04-effects.md)). User code performs no file IO and observes no clock. The decisive line is
"who reads it": if sim code could read a setting, a replay would diverge between two players with
different config — so settings are structurally kept out of the sim.

## 1. Saves — a snapshot, command-driven

`engine.save` surface:

| Command | Outcome signal | Effect |
|---|---|---|
| `Save{slot}` | `Saved{slot, result: Result[SaveInfo, IoError]}` | serialize the committed version → write |
| `Restore{slot}` | `Restored{slot, result: Result[Unit, LoadError]}` | read + migrate + **swap the world at the next tick boundary** |
| `DeleteSave{slot}` | `Deleted{slot, result: Result[Unit, IoError]}` | remove a slot |

```funpack
behavior on_persist_result on Menu {
  fn step(self: Menu, saved: [Saved]) -> Menu {
    return fold(saved, self, fn(m, r) {
      return match r.result {                  // Result[…, IoError] — both arms forced
        Result::Ok(_)  => m with { status: Option::Some("saved") }
        Result::Err(_) => m with { status: Option::Some("save failed") }
      }
    })
  }
}
```

- **`Restore`, not `Load`** — `Load`/`Unload` are level streaming ([`17`](17-levels.md)); restoring
  replaces the *world*, applied at a **tick boundary** (the hot-reload swap seam, [`09`](09-runtime.md)).
- **Slots are dynamic `String` keys** — unlike asset names (a closed compile-time registry), saves are
  created at runtime by the player, so the slot is an honest `String`. The one place a string key is
  correct rather than a smell.
- **Enumeration is a read-only `Saves` resource** (`[SaveInfo]` — slot, label, timestamp, schema
  version, thumbnail); listing the directory is engine IO surfaced as a resource, never user file IO.
- **Migration is not new** — a save carries an **exact-match schema/contract version stamp**, and
  restoring under a changed schema is the **same operation** as hot-reload state migration
  ([`09`](09-runtime.md)): load applies **name-keyed automatic migration** (an additive field defaults,
  a removed field drops, a reorder is a non-event) and **`@migrate` for rename/retype**, else it
  **refuses with a diagnostic**; a removed mod yields *load-with-discard* ([`27`](27-modding.md)).
  `LoadError` enumerates the session-header mismatch cases (`SchemaBreaking`, `ModMissing`,
  `RuntimeMismatch`, `Corrupt`, `NotFound`), each forced into the `match`.
- **Determinism** — the save root is a runtime deploy param, never baked into the artifact. A `Save`
  is an output effect (not re-issued on replay); a `Restore` brings external bytes in, so the restored
  snapshot is content-hash-pinned in the session header, and a recording that includes a mid-session
  restore replays bit-identically.
- **Cloud sync is operator/platform infrastructure** — the engine produces a **serializable versioned
  snapshot** (the save with its schema/contract version stamp) and consumes one back; **conflict
  resolution between two cloud copies is outside engine doctrine** (the operator/platform owns the
  sync policy), the engine's obligation ending at emitting and accepting a versioned snapshot.

## 2. Settings — per-machine, never sim state

```funpack
data Settings { volume: BusGains, binds: Bindings, graphics: GraphicsOpts, access: AccessOpts }
```

Loaded at startup by the runtime from the one per-machine preferences file (separate from saves) and
applied to its three consumers; **no behavior ever reads a setting**:

- **Volume → the engine mixer.** The persisted per-bus master gain is a mixer setting; an in-session
  slider preview may still fold into the projection, but the durable value is engine config.
- **Keybinds → the binding resolver.** The factory `bindings()` ([`23`](23-input.md)) is the default;
  persisted `binds` override it, applied where bindings live — outside the sim, which still sees only
  resolved device-agnostic actions.
- **Graphics/accessibility → the renderer**, visual-only. A reduce-motion option suppressing
  screen-shake is applied **engine-side to the view**; the gameplay shake state is unchanged and
  deterministic.

A settings screen edits an in-session `Settings` value (UI form state in a blackboard); **applying**
emits `ApplySettings{settings}` → `SettingsApplied{result: Result[Unit, IoError]}` (persist to the
prefs file **and** push to the three consumers). The **rebind capture** ("press a key to bind") is
the single place raw device input is read ([`23`](23-input.md)) — an engine/config-layer affordance.
