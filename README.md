# Karabiner Editor

A native SwiftUI macOS app that makes [Karabiner-Elements](https://karabiner-elements.pqrs.org/)
behave like [HoldTap](https://holdtap.com/): click a key on a virtual keyboard and
assign what it does when **tapped** and when **held** — including activating
**layers** (hold Space → I/J/K/L become arrows) and launching applications.

Karabiner Editor only edits configuration. Karabiner-Elements does all the actual key
remapping, so Karabiner Editor needs no input-monitoring permissions.

## Features (v1)

- Virtual ANSI US Mac laptop keyboard with per-key tap/hold badges
- 6 layers (0–5), switched with the toolbar picker
- Per-key actions: **Key**, **Modifier** (⇧⌃⌥⌘), **Layer**, **Shortcut**
  (key combo), **Application** launch
- Hand-written Karabiner rules are shown read-only in the sidebar and are
  **never modified, reordered, or deleted**
- Timestamped backup of `karabiner.json` before every write
  (`~/.config/karabiner/karabiner-editor-backups/`, never pruned)

## How it works

Your mappings live in `~/.config/karabiner-editor/mappings.json` (the source of
truth). On **Apply** (⌘S), Karabiner Editor generates **one** rule — description
`karabiner-editor: managed mappings … [hash]` — into the selected profile's
`complex_modifications.rules` in `~/.config/karabiner/karabiner.json`.
Karabiner-Elements watches that file and reloads automatically.

| You configure | Karabiner rule generated |
|---|---|
| Tap = another key | `to` |
| Tap + Hold (e.g. hold A = ⇧) | `to_if_alone` + `to_if_held_down` |
| Hold = Layer *n* | `set_variable karabiner_editor_layer=n` on hold, cleared on key-up |
| Key on layer *n* | `variable_if karabiner_editor_layer == n` condition |
| Application | `shell_command: open -b '<bundle-id>'` |

**Precedence:** the managed rule is inserted at the *top* of the rules list, so
a Karabiner Editor mapping wins over a hand-written rule that grabs the same key.

**Safety:** backing up is a hard precondition of every write; writes are atomic;
the app re-reads the file immediately before writing so external edits aren't
clobbered; a file that fails to parse is never written to (the app goes
read-only). Clearing all mappings removes the managed rule entirely, restoring
`karabiner.json` to a structurally identical pre-Karabiner Editor state.

## Building

Requires macOS 15+, Xcode 16+, [xcodegen](https://github.com/yonaskolb/XcodeGen).

```sh
make setup    # generate KarabinerEditor.xcodeproj (not committed)
make build    # debug build
make run      # build and launch
make test     # unit test suite
make deploy   # release build → /Applications/Karabiner Editor.app
```

## Project structure

```
KarabinerEditor/
  Domain/    KeyAction, KeyMapping/MappingSet, KarabinerRuleGenerator (pure)
  Data/      KarabinerConfigStore (JSON-tree round-trip), BackupService,
             MappingSidecarStore, ApplyPipeline, AppCatalog
  UI/        AppModel (@Observable), KeyboardLayout/KeyboardView,
             ActionEditorPanel, ForeignRulesSidebar, ContentView
KarabinerEditorTests/  Swift Testing suites incl. golden generator tests and
                foreign-rule preservation round-trips (all against temp dirs)
```

Design spec: `docs/superpowers/specs/2026-07-03-karabiner-editor-design.md`.
Implementation plan: `plans/2026-07-03-karabiner-editor-implementation-plan.md`.
