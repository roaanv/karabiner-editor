# Changelog

All notable changes to KaraRope are documented in this file.
Format follows [Keep a Changelog](https://keepachangelog.com/); versions follow semver.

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
  (`kara-rope: …`) inserted at the top of the selected profile's
  `complex_modifications.rules`; layers via a single `kara_rope_layer`
  variable.
- Hand-written Karabiner rules preserved node-for-node and listed read-only
  in the sidebar.
- Sidecar source of truth at `~/.config/kara-rope/mappings.json` with drift
  detection and one-click regeneration.
- Timestamped, never-pruned backups to `~/.config/karabiner/kara-rope-backups/`
  as a hard precondition of every write; atomic writes; read-only mode for
  unparseable configs; onboarding screen when Karabiner-Elements is missing.
- Clearing all mappings removes the managed rule entirely.
- Project scaffold: xcodegen project, Makefile (setup/build/run/test/deploy),
  Swift Testing suite (65 tests, all file I/O against temp dirs).
