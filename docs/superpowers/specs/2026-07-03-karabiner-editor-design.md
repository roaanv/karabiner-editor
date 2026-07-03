# KarabinerEditor — Design Spec

**Date:** 2026-07-03
**Issue:** WS-186 "Build Karabiner UI"
**Status:** Awaiting user approval

## Purpose

A native SwiftUI macOS app that makes Karabiner-Elements behave like
[HoldTap](https://holdtap.com/): the user sees a virtual keyboard, clicks a key,
and assigns what that key does when **tapped** and when **held** — including
activating **layers** (hold Space → I/J/K/L become arrows) and launching
applications. The app edits the Karabiner-Elements configuration
(`~/.config/karabiner/karabiner.json`); Karabiner-Elements itself does all the
event processing, so KarabinerEditor needs no input-monitoring permissions.

## Decisions locked with the user (WS-186 comments)

1. **Coexistence (1a):** the app manages only rules it created inside the
   user's existing profile. Hand-written rules are never modified, reordered
   relative to each other, or deleted; they are shown read-only in the UI.
2. **v1 action scope (2a):** Key, Modifier, Layer, Shortcut (key-combo output),
   Application launch. Window management deferred to v2.
3. **Keyboard layout (3a):** ANSI US Mac laptop layout only.
4. **Minimum target (4, interpreted as 4a):** macOS 15+. (User replied "4. 4",
   read as the recommended option a; flag raised in the issue thread.)

Defaults accepted with no objection: standard windowed app; 6 layers (0–5);
mappings apply to all keyboards/devices; Karabiner default hold/tap timing;
timestamped backup before every config write; xcodegen + Makefile.

## Architecture

Three layers, dependency-inverted (presentation → domain → data access):

| Layer | Components | Responsibility |
|---|---|---|
| Presentation (SwiftUI) | `KeyboardView`, `KeyCapView`, `LayerPicker`, `ActionEditorPanel`, `ForeignRulesSidebar`, `MappingEditorViewModel` (@Observable) | Render keyboard/editor, hold in-memory edits, dirty state |
| Domain | `KeyMapping`, `KeyAction`, `MappingSet`, `KarabinerRuleGenerator` | Pure model of "what each key does per layer" and its deterministic translation to Karabiner manipulators |
| Data access | `KarabinerConfigStore`, `MappingSidecarStore`, `BackupService`, `KeyboardLayout` (static data) | Read/write `karabiner.json` preserving foreign content; persist app source of truth; backups |

### Domain model

```swift
enum KeyAction: Equatable, Codable {
    case key(KeyCode)                        // single key output
    case modifier([Modifier])                // e.g. hold A = Shift (one or more)
    case layer(Int)                          // activate layer 1...5 while held
    case shortcut(KeyCode, [Modifier])       // output a key combo
    case application(bundleID: String, name: String)
}

struct KeyMapping: Equatable, Codable {
    var layer: Int          // 0...5
    var keyCode: KeyCode    // Karabiner key_code string, e.g. "spacebar"
    var tap: KeyAction?     // nil = pass-through
    var hold: KeyAction?    // nil = pass-through
}

struct MappingSet: Codable {  // schema version + [KeyMapping]
    var version: Int
    var mappings: [KeyMapping]
}
```

Validation invariants (enforced in domain, surfaced in UI):
- `layer(n)` is only valid as a **hold** action, n ∈ 1...5, and only on layer 0
  in v1 (no layer chaining).
- At most one mapping per (layer, keyCode).
- A layer > 0 mapping is reachable only if some layer-0 key holds to it; the UI
  shows an "unreachable layer" hint but does not block saving.

### Source of truth: sidecar file

`~/.config/karabiner-editor/mappings.json` (a `MappingSet`) is the app's source of
truth. `karabiner.json` receives a **generated block** derived from it on every
Apply. Rationale: the app never needs to reverse-engineer arbitrary
manipulators; parsing hand-written rules back into UI state is exactly the
fragile path we ruled out with decision 1a.

Drift handling: the generated block carries the sidecar's content hash in its
rule description suffix. On launch, if the block in `karabiner.json` doesn't
match what the current sidecar generates, show a non-blocking notice with one
action: "Regenerate from KarabinerEditor's mappings" (hand-editing the generated block
is documented as unsupported).

### Karabiner translation (`KarabinerRuleGenerator`)

All generated manipulators live in **one rule** whose description is
`karabiner-editor: managed mappings (edit with KarabinerEditor, not by hand) [hash]`. One
rule keeps manipulator ordering fully under our control and makes
find-and-replace trivial and safe.

Idioms (all `"type": "basic"`, `from.modifiers.optional: ["any"]`):

- **Tap only:** `from: key` → `to: [action events]`.
- **Tap + hold (non-layer):** `to_if_alone: [tap events]`,
  `to_if_held_down: [hold events]`. Karabiner default thresholds; no
  `parameters` emitted in v1.
- **Hold = layer n (single shared int variable `karabiner_editor_layer`):**
  `to: [set_variable karabiner_editor_layer = n]`,
  `to_after_key_up: [set_variable karabiner_editor_layer = 0]`,
  `to_if_alone: [tap events, default = the key itself]`,
  guarded by `variable_if karabiner_editor_layer == 0`. One int variable means two
  layers can never be active simultaneously.
- **Key on layer n > 0:** `conditions: [variable_if karabiner_editor_layer == n]` →
  `to: [action events]`.
- **Action events:** key → `{key_code}`; modifier → one `{key_code}` per
  modifier (e.g. `left_shift`); shortcut → `{key_code, modifiers: [...]}`;
  application → `{shell_command: "open -b '<bundle-id>'"}`.

**Manipulator ordering** (first-match-wins in Karabiner): layer-conditioned
manipulators first (layers 5 → 1), then layer-0 manipulators, layer triggers
last within layer 0.

**Rule placement:** the managed rule is inserted at the **top** of
`complex_modifications.rules`, so KarabinerEditor mappings take precedence over
hand-written rules that grab the same key (e.g. the existing
"space+hjkl → arrow keys" rule vs a new Space layer trigger). This precedence
is documented in the README. Foreign rules keep their existing relative order
below it. (v2: surface per-key conflict badges.)

### `karabiner.json` read/write (`KarabinerConfigStore`)

- Parse to a generic JSON tree (`JSONSerialization`), **never** typed structs
  for the whole file — unknown/foreign content must round-trip node-for-node.
- Writes: re-read the file immediately before writing (so external edits made
  while the app is open are not clobbered), replace only the managed rule
  (matched by the `karabiner-editor:` description prefix) in the selected profile,
  serialize pretty-printed with sorted keys (mirrors Karabiner's own output),
  write atomically (temp file + rename). Karabiner watches the file and
  reloads automatically — no signal needed.
- Profile: the profile with `"selected": true`; if none is marked selected,
  fall back to the first profile.
- **Backups:** before every write, copy the current file to
  `~/.config/karabiner/karabiner-editor-backups/karabiner-<UTC timestamp>.json`.
  Backups are never pruned by the app.
- **Never write over a file we could not parse.** Parse failure → app enters
  read-only state with an explanatory alert.
- Karabiner not installed / config missing → onboarding screen with a link to
  the Karabiner-Elements install page; no file is created on the user's behalf.

## UI

Single window, HoldTap-like:

- **Toolbar:** segmented layer picker (0–5), Apply button with dirty indicator
  (⌘S), Revert, sidebar toggle.
- **Center:** `KeyboardView` — ANSI US Mac laptop layout (esc/function row,
  number row, three letter rows, bottom modifier row with wide Space, inverted-T
  arrow cluster) rendered from a static `KeyboardLayout` table of
  (key_code, legend, width-units) rows. Keycaps show badges: tap assignment
  (bottom), hold assignment (top), app icons via
  `NSWorkspace.shared.icon(forBundleIdentifier:)`, layer glyphs, modifier
  symbols (⇧⌃⌥⌘). Selected key highlighted; keys mapped on the visible layer
  tinted.
- **Bottom panel (when a key is selected):** `ActionEditorPanel` — Tap | Hold
  segmented phases; per phase, action-type tabs **Key, Modifier, Layer,
  Shortcut, Application** plus "None (default)":
  - Key: searchable key list (letters, digits, arrows, media, etc.).
  - Modifier: toggle group ⇧ ⌃ ⌥ ⌘ (left-side variants in v1).
  - Layer: buttons 1–5 (hold phase, layer 0 only).
  - Shortcut: key list + modifier toggles.
  - Application: picker listing `/Applications` (+ NSOpenPanel fallback);
    stores bundle id + display name.
  - Clear-mapping button per phase.
- **Sidebar:** read-only list of hand-written Karabiner rules (description
  only), config path, last-applied time, backup folder link.

Edits accumulate in memory; **Apply** = backup → regenerate → write
`karabiner.json`, then the sidecar. Revert reloads the sidecar. Mappings are live in Karabiner
seconds after Apply (its file watcher reloads).

## Error handling

- Config unreadable/unparseable → read-only mode + alert (no writes possible).
- Write failure → alert with underlying error; sidecar not updated unless the
  `karabiner.json` write succeeded (sidecar written after, same-run).
- Backup failure → **abort the write** (backup is a precondition).
- Missing app for a stored bundle id → badge shows generic icon + warning tint.

## Testing (Swift Testing)

- `KarabinerRuleGenerator`: golden-fixture tests for each idiom (tap-only,
  tap+hold modifier, layer trigger, layer key, shortcut, app launch) and for
  full-set ordering.
- `KarabinerConfigStore`: round-trip test proving foreign rules/fields are
  preserved node-for-node when the managed rule is inserted, replaced, and when
  the managed rule is absent; parse-failure → read-only; backup-before-write.
- `MappingSidecarStore`: encode/decode, schema version, drift hash.
- Domain validation invariants.
- UI: view-model unit tests (selection, dirty state, apply pipeline with
  stubbed stores). No snapshot tests in v1.

## Project conventions

- Repo: this repo (`karabiner-editor`). App name **KarabinerEditor**, bundle id
  `io.0112.karabinereditor`.
- xcodegen `project.yml` (`.xcodeproj` not committed), Makefile with `setup`
  (xcodegen), `build`, `run`, `test`, `deploy` (copy Release build to
  `/Applications`) targets, `changelog.md`.
- macOS 15+, Swift 6, @Observable MVVM, app sandbox **disabled** (direct access
  to `~/.config/karabiner` is required; the app is a local tool, not App
  Store-bound).

## Out of scope (v1)

Window-management actions; per-device mappings; ISO/JIS/full-size layouts;
hold/tap timing tuning UI; importing hand-written rules; conflict detection
badges; layer chaining; right-hand modifier variants; live file watching while
the app is open (drift is checked on launch and on Apply instead).
