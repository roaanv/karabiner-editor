# Changelog

All notable changes to Karabiner Editor are documented in this file.
Format follows [Keep a Changelog](https://keepachangelog.com/); versions follow semver.

## [Unreleased]

### Added
- App icon: the Karabiner-Elements keyboard/carabiner artwork with a white
  pencil badge in the corner to signal Karabiner Editor's role as the config editor.
  Wired into the Xcode project via `KarabinerEditor/Assets.xcassets/AppIcon.appiconset`
  and `ASSETCATALOG_COMPILER_APPICON_NAME` in `project.yml`.

## [0.1.5] - 2026-07-04

### Fixed
- Layer triggers on modifier keys (⌘⌥⌃⇧, fn) no longer break the key's normal
  modifier function. The key posts its modifier immediately — quick chords
  like ⌘A and ⌘← work untouched — and only holding it alone past Karabiner's
  held-down threshold (default 500 ms) switches into the layer until release.
  Non-modifier triggers (e.g. Space) keep the immediate classic behavior, and
  a modifier trigger with an explicit Tap action opts back into the classic
  idiom. Updating shows the drift banner once; Regenerate writes the new rule.

## [0.1.4] - 2026-07-03

### Fixed
- The Layer action type is always listed in the editor (between Modifier and
  Shortcut). When it doesn't apply — tap phase, or a non-zero layer selected —
  the pane explains why and offers one-click "Switch to Hold" / "Go to
  Layer 0" navigation instead of hiding the feature entirely.
- Clicking the "Default" row no longer clears the phase's action instantly.
  Rows only switch panes; clearing is now an explicit "Clear this action"
  button in the Default pane, preventing accidental loss of mappings while
  browsing.

## [0.1.3] - 2026-07-03

### Added
- Backups browser (toolbar clock icon): lists every timestamped backup, newest
  first, and restores a selected version. Restoring backs up the current
  config first and re-derives Karabiner Editor's mappings from the restored file
  (works even when the current config is unparseable).
- Combo mappings: a "When pressed with" ⇧⌃⌥⌘ selector on the editor maps a
  key combination instead of the bare key (e.g. ⌘' → ⌃B); the bare key keeps
  its normal behavior. Keycaps show the combo modifiers in orange.

### Changed
- The editor keeps its phase and action-type selection when a different key
  is selected, so several keys can be mapped in a row without re-picking
  "Key" each time.

### Fixed
- Drift detection now compares the manipulators Karabiner executes instead of
  the description hash, so schema/encoding changes in app updates can no
  longer show a false "edited outside the app?" banner.
- Canonical sidecar encoding omits empty fields, keeping hashes and sidecar
  bytes stable across upgrades.

## [0.1.2] - 2026-07-03

### Added
- Refresh toolbar button (⌘R) that reloads `karabiner.json` and Karabiner Editor's
  mappings from disk, for picking up edits made in other tools. Asks for
  confirmation first when there are unapplied changes.

### Changed
- The editor panel is now laid out HoldTap-style in three columns: large
  Tap/Hold cards on the left (with the current assignment shown on each card),
  a vertical action-type list in the middle, and the picker on the right.
- "None" action type renamed to "Default"; choosing it clears the phase's
  remap (the key reverts to its normal behavior).

## [0.1.1] - 2026-07-03

### Fixed
- The editor's Key/Shortcut picker no longer overflows the window: it is now a
  compact keyboard-shaped mini picker (same layout as the main keyboard at half
  scale), with search highlighting matching keys instead of filtering them out.
- Window enforces a minimum size (1150×720) and opens at 1220×800 by default,
  so keycaps can never clip off-screen.

## [0.1.0] - 2026-07-03

### Added
- Virtual ANSI US Mac laptop keyboard UI with per-key tap/hold badges and
  layer tabs 0–5 (HoldTap-style).
- Per-key actions: Key, Modifier, Layer, Shortcut, Application launch,
  configured separately for tap and hold.
- Deterministic Karabiner rule generation: one namespaced managed rule
  (`karabiner-editor: …`) inserted at the top of the selected profile's
  `complex_modifications.rules`; layers via a single `karabiner_editor_layer`
  variable.
- Hand-written Karabiner rules preserved node-for-node and listed read-only
  in the sidebar.
- Sidecar source of truth at `~/.config/karabiner-editor/mappings.json` with drift
  detection and one-click regeneration.
- Timestamped, never-pruned backups to `~/.config/karabiner/karabiner-editor-backups/`
  as a hard precondition of every write; atomic writes; read-only mode for
  unparseable configs; onboarding screen when Karabiner-Elements is missing.
- Clearing all mappings removes the managed rule entirely.
- Project scaffold: xcodegen project, Makefile (setup/build/run/test/deploy),
  Swift Testing suite (65 tests, all file I/O against temp dirs).
