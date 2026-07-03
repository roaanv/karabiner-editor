# KarabinerEditor Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A SwiftUI macOS app (HoldTap-style virtual keyboard) that edits Karabiner-Elements configuration: per-key Tap/Hold actions, layers 0–5, app launching — writing namespaced rules into `karabiner.json` without ever touching hand-written rules.

**Architecture:** Three layers — SwiftUI presentation (@Observable MVVM) → pure domain (`KeyMapping` model + deterministic `KarabinerRuleGenerator`) → data access (`KarabinerConfigStore` JSON-tree round-trip, sidecar source-of-truth, mandatory backups). Spec: `docs/superpowers/specs/2026-07-03-karabiner-editor-design.md`.

**Tech Stack:** Swift 6, SwiftUI, Swift Testing (`@Test`/`#expect`), xcodegen, zero third-party dependencies.

## Global Constraints

- Minimum target: **macOS 15**; Swift 6 language mode.
- App name **KarabinerEditor**, bundle id `io.0112.karabinereditor`; repo stays `karabiner-editor`.
- xcodegen only — `.xcodeproj` is git-ignored, `project.yml` is committed.
- App Sandbox **disabled** (needs `~/.config/karabiner` direct access).
- Zero third-party dependencies. Tests use Swift Testing, not XCTest.
- All file paths are injected (init parameters); only `KarabinerEditorApp` composes real paths. Tests always run against temp directories, **never** `~/.config/karabiner`.
- Backup before every `karabiner.json` write is a hard precondition; backups are never deleted or pruned by any code path.
- Never write a `karabiner.json` we failed to parse (read-only mode instead).
- Managed rule description prefix is exactly `karabiner-editor:`; layer variable name is exactly `karabiner_editor_layer`.
- Commit after every task (conventional commits); update `changelog.md` in the same commit when behavior changes.

## File Structure

```
project.yml                                  # xcodegen: KarabinerEditor app + KarabinerEditorTests bundle
Makefile                                     # setup / build / run / test / deploy
changelog.md
KarabinerEditor/
  KarabinerEditorApp.swift                          # @main, composes real paths → AppModel
  Domain/
    KeyAction.swift                          # KeyAction, Modifier, KeyCode
    KeyMapping.swift                         # KeyMapping, MappingSet, validation
    KarabinerRuleGenerator.swift             # MappingSet → managed-rule JSON tree
  Data/
    KarabinerConfigStore.swift               # read/replace-managed-rule/write karabiner.json
    BackupService.swift
    MappingSidecarStore.swift                # ~/.config/karabiner-editor/mappings.json
    ApplyPipeline.swift                      # backup → re-read → replace → write → sidecar
  UI/
    AppModel.swift                           # @Observable root: load state, dirty, apply/revert
    KeyboardLayout.swift                     # static ANSI US Mac laptop layout table
    KeyboardView.swift                       # KeyboardView + KeyCapView
    ActionEditorPanel.swift                  # Tap|Hold phases, 5 action pickers
    ForeignRulesSidebar.swift
    ContentView.swift                        # toolbar, layout, onboarding/read-only states
KarabinerEditorTests/
  DomainTests.swift
  RuleGeneratorTests.swift
  ConfigStoreTests.swift
  SidecarAndBackupTests.swift
  ApplyPipelineTests.swift
  AppModelTests.swift
  Fixtures/karabiner-foreign.json            # realistic config with hand-written rules
```

---

### Task 1: Project scaffold

**Files:**
- Create: `project.yml`, `Makefile`, `changelog.md`, `.gitignore`, `KarabinerEditor/KarabinerEditorApp.swift`, `KarabinerEditor/UI/ContentView.swift` (placeholder text view), `KarabinerEditorTests/DomainTests.swift` (one trivially passing test)

**Interfaces:**
- Consumes: nothing.
- Produces: a building app + running test bundle every later task extends.

- [ ] **Step 1: Write `project.yml`**

```yaml
name: KarabinerEditor
options:
  bundleIdPrefix: io.0112
  deploymentTarget:
    macOS: "15.0"
settings:
  SWIFT_VERSION: "6.0"
targets:
  KarabinerEditor:
    type: application
    platform: macOS
    sources: [KarabinerEditor]
    settings:
      PRODUCT_BUNDLE_IDENTIFIER: io.0112.karabinereditor
      ENABLE_APP_SANDBOX: NO
      CODE_SIGN_IDENTITY: "-"
      GENERATE_INFOPLIST_FILE: YES
  KarabinerEditorTests:
    type: bundle.unit-test
    platform: macOS
    sources: [KarabinerEditorTests]
    dependencies:
      - target: KarabinerEditor
schemes:
  KarabinerEditor:
    build:
      targets: {KarabinerEditor: all}
    test:
      targets: [KarabinerEditorTests]
```

- [ ] **Step 2: Write `Makefile`** (tabs, not spaces)

```make
DERIVED := .build
APP := $(DERIVED)/Build/Products/Debug/KarabinerEditor.app

setup:
	xcodegen generate

build: setup
	xcodebuild -scheme KarabinerEditor -configuration Debug -derivedDataPath $(DERIVED) build

run: build
	open $(APP)

test: setup
	xcodebuild -scheme KarabinerEditor -destination 'platform=macOS' -derivedDataPath $(DERIVED) test

deploy: setup
	xcodebuild -scheme KarabinerEditor -configuration Release -derivedDataPath $(DERIVED) build
	ditto $(DERIVED)/Build/Products/Release/KarabinerEditor.app /Applications/KarabinerEditor.app

.PHONY: setup build run test deploy
```

- [ ] **Step 3: Write `.gitignore`** (`*.xcodeproj`, `.build/`, `.DS_Store`), `changelog.md` (Keep-a-Changelog header + `## [Unreleased] - Added: project scaffold`), `KarabinerEditorApp.swift` (`@main struct KarabinerEditorApp: App` with `WindowGroup { ContentView() }`), placeholder `ContentView`, and `DomainTests.swift` containing `@Test func scaffoldSanity() { #expect(1 + 1 == 2) }`.

- [ ] **Step 4: Verify**

Run: `make build` → succeeds. Run: `make test` → 1 test passes.

- [ ] **Step 5: Commit**

```bash
git add -A && git commit -m "feat: scaffold KarabinerEditor app (xcodegen, Makefile, test bundle)"
```

---

### Task 2: Domain model

**Files:**
- Create: `KarabinerEditor/Domain/KeyAction.swift`, `KarabinerEditor/Domain/KeyMapping.swift`
- Test: `KarabinerEditorTests/DomainTests.swift`

**Interfaces:**
- Produces (used by every later task):

```swift
typealias KeyCode = String   // Karabiner key_code, e.g. "spacebar", "a"

enum Modifier: String, Codable, CaseIterable, Sendable {
    case shift = "left_shift", control = "left_control"
    case option = "left_option", command = "left_command"
}

enum KeyAction: Equatable, Codable, Sendable {
    case key(KeyCode)
    case modifier([Modifier])
    case layer(Int)
    case shortcut(KeyCode, [Modifier])
    case application(bundleID: String, name: String)
}

struct KeyMapping: Equatable, Codable, Sendable {
    var layer: Int
    var keyCode: KeyCode
    var tap: KeyAction?
    var hold: KeyAction?
}

struct MappingSet: Equatable, Codable, Sendable {
    var version: Int = 1
    var mappings: [KeyMapping] = []

    enum ValidationError: Error, Equatable {
        case duplicateMapping(layer: Int, keyCode: KeyCode)
        case layerActionNotHold(keyCode: KeyCode)
        case layerActionOutsideBase(keyCode: KeyCode)
        case layerOutOfRange(Int)
    }
    func validate() throws
    mutating func upsert(_ mapping: KeyMapping)      // replaces same (layer,keyCode)
    mutating func remove(layer: Int, keyCode: KeyCode)
    func mapping(layer: Int, keyCode: KeyCode) -> KeyMapping?
    var contentHash: String { get }                   // stable SHA256 hex prefix (16 chars) of canonical JSON
}
```

- [ ] **Step 1: Write failing tests** — Codable round-trip of every `KeyAction` case; `validate()` throws `.duplicateMapping` for two mappings on same (layer,key); throws `.layerActionNotHold` when `tap = .layer(1)`; throws `.layerActionOutsideBase` when a layer-1 key holds `.layer(2)`; throws `.layerOutOfRange` for `.layer(0)` and `.layer(6)`; `upsert` replaces; `contentHash` is stable across runs and changes when a mapping changes.
- [ ] **Step 2: Run** `make test` → new tests FAIL (types undefined).
- [ ] **Step 3: Implement** the types above. `contentHash`: encode with `JSONEncoder` using `.sortedKeys`, SHA256 via `CryptoKit`, first 16 hex chars.
- [ ] **Step 4: Run** `make test` → PASS.
- [ ] **Step 5: Commit** `feat: domain model for key mappings`

---

### Task 3: Keyboard layout data

**Files:**
- Create: `KarabinerEditor/UI/KeyboardLayout.swift`
- Test: `KarabinerEditorTests/DomainTests.swift` (append)

**Interfaces:**
- Produces:

```swift
struct LayoutKey: Identifiable, Sendable {
    var id: KeyCode { keyCode }
    let keyCode: KeyCode      // e.g. "escape", "f1", "a", "spacebar", "left_arrow"
    let legend: String        // "esc", "F1", "A", "space", "←"
    let widthUnits: Double    // 1.0 = letter key
}

enum KeyboardLayout {
    static let ansiUSMacLaptop: [[LayoutKey]]   // 6 rows + arrow cluster row
}
```

- [ ] **Step 1: Write failing tests** — all `keyCode`s unique across the layout; every row's `widthUnits` sum equals the first letter row's sum (±0.01); layout contains `"spacebar"`, `"escape"`, all of a–z, digits 0–9, `left_arrow/right_arrow/up_arrow/down_arrow`, and modifiers `left_shift/left_control/left_option/left_command/right_command/right_option/fn`.
- [ ] **Step 2: Run** → FAIL. **Step 3:** implement the static table (esc+F1–F12 row; `grave_accent_and_tilde`+1–0+`hyphen`+`equal_sign`+`delete_or_backspace`; `tab`+QWERTY+brackets+`backslash`; `caps_lock`+home row+`quote`+`return_or_enter`; `left_shift`+ZXCV row+`right_shift`; `fn`+`left_control`+`left_option`+`left_command`+`spacebar`(5.0 units)+`right_command`+`right_option`+arrows). Pad row edges with wider modifier widths so sums match. **Step 4:** `make test` → PASS. **Step 5: Commit** `feat: ANSI US Mac laptop layout table`

---

### Task 4: Karabiner rule generator

**Files:**
- Create: `KarabinerEditor/Domain/KarabinerRuleGenerator.swift`
- Test: `KarabinerEditorTests/RuleGeneratorTests.swift`

**Interfaces:**
- Consumes: `MappingSet`, `KeyAction`.
- Produces:

```swift
enum KarabinerRuleGenerator {
    static let descriptionPrefix = "karabiner-editor:"
    static let layerVariable = "karabiner_editor_layer"
    /// Returns the complete managed rule as a JSON tree:
    /// ["description": "karabiner-editor: managed mappings (edit with KarabinerEditor, not by hand) [<hash>]",
    ///  "manipulators": [[String: Any], ...]]
    static func managedRule(for set: MappingSet) -> [String: Any]
    static func isManagedRule(_ rule: [String: Any]) -> Bool   // description hasPrefix "karabiner-editor:"
}
```

- [ ] **Step 1: Write failing tests.** Assert against the JSON tree (cast with `as?`). Idioms (from spec §Karabiner translation), each its own `@Test`:
  1. **Tap-only key:** `{layer:0, a, tap:.key("escape")}` → one manipulator: `type=basic`, `from.key_code=a`, `from.modifiers.optional=["any"]`, `to=[{key_code: escape}]`, no conditions.
  2. **Tap+hold modifier (home-row shift):** `{layer:0, a, tap:.key("a"), hold:.modifier([.shift])}` → `to_if_alone=[{key_code:a}]`, `to_if_held_down=[{key_code:left_shift}]`, no `parameters` key emitted.
  3. **Layer trigger:** `{layer:0, spacebar, tap:.key("spacebar"), hold:.layer(1)}` → `to=[{set_variable:{name:karabiner_editor_layer,value:1}}]`, `to_after_key_up=[{set_variable:{name:karabiner_editor_layer,value:0}}]`, `to_if_alone=[{key_code:spacebar}]`, `conditions=[{type:variable_if,name:karabiner_editor_layer,value:0}]`. When `tap` is nil the `to_if_alone` defaults to the key itself.
  4. **Layer key:** `{layer:1, i, tap:.key("up_arrow")}` → `conditions=[{variable_if, value:1}]`, `to=[{key_code:up_arrow}]`.
  5. **Shortcut:** `.shortcut("b", [.control])` → `to=[{key_code:b, modifiers:[left_control]}]`.
  6. **Application:** `.application(bundleID:"com.apple.Safari", name:"Safari")` → `to=[{shell_command:"open -b 'com.apple.Safari'"}]`.
  7. **Ordering:** a set containing layer-2 key, layer-1 key, base tap-only, and a layer trigger → manipulator order is layer 2, layer 1, base non-trigger, trigger last.
  8. **Description:** starts with `karabiner-editor:`, ends with `[<set.contentHash>]`; `isManagedRule` true for it, false for `["description": "space+hjkl → arrow keys"]`.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.** Pure function; build `[String: Any]` trees; hold-`.modifier` emits one `{key_code:...}` per modifier in `to_if_held_down`; a mapping with both tap and hold where hold is `.layer(n)` uses the layer-trigger idiom (tap goes to `to_if_alone`). **Step 4:** PASS. **Step 5: Commit** `feat: deterministic Karabiner rule generation`

---

### Task 5: Config store (round-trip preservation)

**Files:**
- Create: `KarabinerEditor/Data/KarabinerConfigStore.swift`, `KarabinerEditorTests/Fixtures/karabiner-foreign.json`
- Test: `KarabinerEditorTests/ConfigStoreTests.swift`

**Interfaces:**
- Produces:

```swift
struct ForeignRule: Equatable, Identifiable, Sendable {
    var id: Int              // index within rules array
    var description: String
}

enum ConfigStoreError: Error { case missing, unparseable, noProfiles }

final class KarabinerConfigStore {
    init(configURL: URL)
    /// Parses the file. Throws ConfigStoreError. Returns foreign rules of the selected profile.
    func load() throws -> [ForeignRule]
    /// Re-reads the file, replaces/inserts the managed rule at index 0 of the selected
    /// profile's complex_modifications.rules (creating that container if absent),
    /// preserving everything else node-for-node, and writes atomically
    /// (pretty-printed, sorted keys). Throws on any failure.
    func write(managedRule: [String: Any]) throws
    /// The managed rule currently in the file, if any (for drift check).
    func currentManagedRuleDescription() throws -> String?
}
```

Selected profile = first with `"selected": true`, else profile 0; no profiles → `.noProfiles`.

- [ ] **Step 1: Create fixture** `karabiner-foreign.json`: two profiles (second `"selected": true`); selected profile has `complex_modifications.rules` = 3 foreign rules (give one an exotic manipulator with `to_delayed_action` and a top-level unknown key `"x_custom": {"a": [1,2]}`) plus `virtual_hid_keyboard`, `devices`, `fn_function_keys` sections.
- [ ] **Step 2: Write failing tests** (each copies the fixture to a temp dir):
  - `load()` returns the 3 foreign descriptions in order; managed rules (add one to fixture copy) are excluded from `ForeignRule`s.
  - `write(managedRule:)` then re-parse with `JSONSerialization`: managed rule is at index 0; the 3 foreign rules follow in original order; the exotic manipulator subtree and `x_custom` are structurally equal to the original (compare `NSDictionary`); the *unselected* profile is untouched.
  - Calling `write` twice replaces (not duplicates) the managed rule.
  - `write` when `complex_modifications` is absent creates `{"rules": [managed]}` without disturbing sibling keys.
  - `load()` on garbage bytes throws `.unparseable`; on missing file `.missing`; `write` after a failed parse throws (never writes).
  - Atomicity: after `write`, no `*.tmp` files remain in the directory.
- [ ] **Step 3: Run** → FAIL. **Step 4: Implement** with `JSONSerialization` (options `[.sortedKeys, .prettyPrinted]`), temp-file + `FileManager.replaceItemAt` for atomic write, `KarabinerRuleGenerator.isManagedRule` for matching. **Step 5:** PASS. **Step 6: Commit** `feat: karabiner.json store with foreign-rule preservation`

---

### Task 6: Backup service and sidecar store

**Files:**
- Create: `KarabinerEditor/Data/BackupService.swift`, `KarabinerEditor/Data/MappingSidecarStore.swift`
- Test: `KarabinerEditorTests/SidecarAndBackupTests.swift`

**Interfaces:**

```swift
final class BackupService {
    init(sourceURL: URL, backupDirectoryURL: URL)
    /// Copies source to backupDirectory/karabiner-<yyyyMMdd-HHmmss>Z.json. Creates dir.
    /// Throws if the copy fails. NEVER deletes anything.
    @discardableResult func backUp() throws -> URL
}

final class MappingSidecarStore {
    init(sidecarURL: URL)   // real path: ~/.config/karabiner-editor/mappings.json
    func load() throws -> MappingSet          // missing file → empty MappingSet()
    func save(_ set: MappingSet) throws       // pretty JSON, creates parent dir
}
```

- [ ] **Step 1: Write failing tests** — backup creates a timestamped copy with identical bytes; two backups in the same second get distinct names (append `-1` suffix on collision); backup of a missing source throws; sidecar save→load round-trips a non-trivial `MappingSet`; load of missing file returns empty set; save creates the parent directory.
- [ ] **Step 2:** FAIL → **Step 3:** implement → **Step 4:** PASS. **Step 5: Commit** `feat: config backups and mapping sidecar store`

---

### Task 7: Apply pipeline

**Files:**
- Create: `KarabinerEditor/Data/ApplyPipeline.swift`
- Test: `KarabinerEditorTests/ApplyPipelineTests.swift`

**Interfaces:**
- Consumes: everything from Tasks 4–6.
- Produces:

```swift
struct LoadedState: Sendable {
    var mappings: MappingSet
    var foreignRules: [ForeignRule]
    var drifted: Bool        // managed rule in file ≠ generator output for sidecar set
    var readOnly: Bool       // config unparseable
    var configMissing: Bool  // Karabiner not installed / no config
}

final class ApplyPipeline {
    init(configStore: KarabinerConfigStore, sidecar: MappingSidecarStore, backup: BackupService)
    func loadState() -> LoadedState                 // never throws; folds errors into flags
    /// validate → backUp → configStore.write(generated rule) → sidecar.save.
    /// Sidecar is saved ONLY after the config write succeeds. Any throw aborts the rest.
    func apply(_ set: MappingSet) throws
}
```

- [ ] **Step 1: Write failing tests** (temp-dir fixtures): `apply` writes managed rule + sidecar and leaves exactly one new backup file; a `BackupService` pointed at an unwritable directory (chmod 0o500) makes `apply` throw and `karabiner.json` + sidecar bytes unchanged; invalid `MappingSet` (duplicate) throws before any backup exists; `loadState` reports `drifted=true` when the file's managed-rule description hash ≠ current sidecar hash, `readOnly=true` for garbage config, `configMissing=true` when the file is absent; a fresh valid config + empty sidecar → all flags false.
- [ ] **Step 2:** FAIL → **Step 3:** implement → **Step 4:** PASS. **Step 5: Commit** `feat: apply pipeline (backup → write → sidecar)`

---

### Task 8: AppModel (root view model)

**Files:**
- Create: `KarabinerEditor/UI/AppModel.swift`
- Test: `KarabinerEditorTests/AppModelTests.swift`

**Interfaces:**
- Consumes: `ApplyPipeline`, domain types, `KeyboardLayout`.
- Produces (what all views bind to):

```swift
@Observable final class AppModel {
    init(pipeline: ApplyPipeline)

    // state
    private(set) var mappings: MappingSet
    private(set) var savedMappings: MappingSet
    private(set) var foreignRules: [ForeignRule]
    private(set) var readOnly: Bool
    private(set) var configMissing: Bool
    private(set) var drifted: Bool
    var selectedLayer: Int              // 0...5
    var selectedKey: KeyCode?
    var lastError: String?              // alert binding
    var lastAppliedAt: Date?
    var isDirty: Bool { mappings != savedMappings }

    // derived for views
    func mapping(for key: KeyCode) -> KeyMapping?    // on selectedLayer
    func badge(for key: KeyCode) -> (tap: String?, hold: String?)  // short glyph/label

    // intents
    func loadOnLaunch()
    func setAction(_ action: KeyAction?, phase: Phase, forKey key: KeyCode)  // Phase = .tap | .hold; upserts/cleans empty mappings
    func apply()          // pipeline.apply; on success savedMappings = mappings, lastAppliedAt = now, drifted = false; on error → lastError
    func revert()         // mappings = savedMappings
    func regenerateFromSidecar()  // = apply() of savedMappings, clears drift
}
```

- [ ] **Step 1: Write failing tests** (pipeline built over temp dirs, as in Task 7): `setAction` creates a mapping and `isDirty` flips true; setting both phases to nil removes the mapping entirely; `apply` success clears dirty and sets `lastAppliedAt`; `apply` with duplicate mapping sets `lastError` and stays dirty; `revert` restores; `badge(for:)` returns "⇧" for a `.modifier([.shift])` hold, "L1" for `.layer(1)`, the app name for `.application`, and the legend/key for `.key`; layer selection changes which `mapping(for:)` resolves.
- [ ] **Step 2:** FAIL → **Step 3:** implement (pure Swift, no SwiftUI imports beyond Observation) → **Step 4:** PASS. **Step 5: Commit** `feat: AppModel with edit/dirty/apply semantics`

---

### Task 9: Keyboard view

**Files:**
- Create: `KarabinerEditor/UI/KeyboardView.swift`
- Modify: `KarabinerEditor/UI/ContentView.swift` (embed keyboard + layer picker; keep placeholder editor area)

**Interfaces:**
- Consumes: `AppModel`, `KeyboardLayout.ansiUSMacLaptop`.
- Produces: `struct KeyboardView: View { let model: AppModel }`, `struct KeyCapView: View`.

- [ ] **Step 1: Implement** `KeyCapView`: rounded-rect keycap sized by `widthUnits` (base unit ~52pt via `GeometryReader`/fixed constant), center legend, small top-trailing hold badge and bottom-trailing tap badge from `model.badge(for:)`, accent-tinted when mapped on the visible layer, border highlight when `model.selectedKey == keyCode`, `onTapGesture { model.selectedKey = keyCode }`. `KeyboardView`: `VStack` of `HStack` rows from the layout table. Toolbar in `ContentView`: `Picker("Layer", selection: $model.selectedLayer)` segmented 0–5, Apply button (`disabled(!model.isDirty || model.readOnly)`, shows dot when dirty, `.keyboardShortcut("s")`), Revert button.
- [ ] **Step 2: Verify** `make test` still green (AppModel tests unaffected), `make run` → keyboard renders, clicking keys updates selection, layer picker switches.
- [ ] **Step 3: Commit** `feat: virtual keyboard view with badges and layer picker`

---

### Task 10: Action editor panel

**Files:**
- Create: `KarabinerEditor/UI/ActionEditorPanel.swift`
- Modify: `KarabinerEditor/UI/ContentView.swift` (show panel when `selectedKey != nil`)
- Test: `KarabinerEditorTests/AppModelTests.swift` (append)

**Interfaces:**
- Consumes: `AppModel.setAction(_:phase:forKey:)`, `KeyboardLayout` (key list for pickers).
- Produces: `struct ActionEditorPanel: View { let model: AppModel; let keyCode: KeyCode }`.

- [ ] **Step 1: Write failing AppModel tests** for editor-supporting helpers: `availableLayerTargets(forKey:phase:)` returns `[1...5]` only when `phase == .hold && selectedLayer == 0`, else `[]`; `installedApplications()` provider is injectable (protocol `AppCatalog { func apps() -> [(bundleID: String, name: String)] }`) with a stub returning a fixed list.
- [ ] **Step 2:** FAIL → implement helpers → PASS.
- [ ] **Step 3: Implement the panel.** Header: key legend + "Tap | Hold" `Picker(.segmented)`. Action-type tabs (`Picker`): None, Key, Modifier, Layer, Shortcut, Application — Layer tab hidden when `availableLayerTargets` is empty. Content per tab: Key/Shortcut → searchable `List` of layout key codes (+ modifier `Toggle`s ⇧⌃⌥⌘ for Shortcut); Modifier → the four toggles; Layer → buttons 1–5; Application → `List` from `AppCatalog` (real implementation enumerates `/Applications/*.app` via `Bundle(url:)` bundle ids) + "Other…" `NSOpenPanel` fallback; every tab has a Clear button calling `setAction(nil, ...)`. Selection calls `setAction` immediately (in-memory; Apply persists).
- [ ] **Step 4: Verify** `make test` green; `make run` → recreate all three HoldTap tutorials in the UI (hold A=Shift; Space→Layer1 with IJKL arrows; layer-1 S launches Safari) and confirm badges render. Do not Apply yet.
- [ ] **Step 5: Commit** `feat: tap/hold action editor with five action types`

---

### Task 11: Sidebar, onboarding/read-only states, real-path wiring

**Files:**
- Create: `KarabinerEditor/UI/ForeignRulesSidebar.swift`
- Modify: `KarabinerEditor/UI/ContentView.swift`, `KarabinerEditor/KarabinerEditorApp.swift`

**Interfaces:**
- Consumes: `AppModel.foreignRules/readOnly/configMissing/drifted/lastAppliedAt`.

- [ ] **Step 1: Implement sidebar** (`NavigationSplitView` sidebar or trailing inspector): section "Hand-written Karabiner rules (read-only)" listing `foreignRules` descriptions; section "Status": config path, last applied, "Open backups folder" button (`NSWorkspace.shared.open`).
- [ ] **Step 2: Implement states in ContentView:** `configMissing` → onboarding screen with link to https://karabiner-elements.pqrs.org/ and a Retry button (`loadOnLaunch`); `readOnly` → banner "Config could not be parsed — read-only mode", editor disabled; `drifted` → banner with "Regenerate from KarabinerEditor's mappings" button (`regenerateFromSidecar`); `lastError` → `.alert`.
- [ ] **Step 3: Wire real paths in `KarabinerEditorApp`:** config `~/.config/karabiner/karabiner.json`, backups `~/.config/karabiner/karabiner-editor-backups/`, sidecar `~/.config/karabiner-editor/mappings.json` (expand with `FileManager.default.homeDirectoryForCurrentUser`); call `model.loadOnLaunch()` in `.task`.
- [ ] **Step 4: Verify** `make test` green. `make run` on this machine: the 5 hand-written rules appear in the sidebar; no writes happen.
- [ ] **Step 5: Commit** `feat: foreign-rules sidebar, onboarding and read-only states`

---

### Task 12: End-to-end verification, docs, changelog

**Files:**
- Modify: `README.md`, `changelog.md`

- [ ] **Step 1: Full suite** `make test` → all green.
- [ ] **Step 2: Live end-to-end on this machine** (the only step that touches the real config): confirm a fresh timestamped backup exists in `~/.config/karabiner/karabiner-editor-backups/` after Apply; configure hold-F=⌘ on layer 0, Apply; verify in `karabiner.json` that the managed rule sits at rules[0] and the 5 hand-written rules are byte-identical below it (`jq` diff of the foreign subtrees); verify the mapping works in a text field; verify Karabiner-EventViewer shows the remap; then clear the mapping in the app, Apply, and confirm the managed rule is empty/removed and foreign rules still intact.
- [ ] **Step 3: README** — what the app is, screenshot placeholder, how mappings translate to Karabiner rules, the precedence note (managed rule sits above hand-written rules), `make` targets, backup location. **changelog.md** — v0.1.0 entry.
- [ ] **Step 4: Commit** `docs: README, changelog for v0.1.0` and post results to WS-186.

---

## Self-review notes

- Spec coverage: coexistence/namespacing (T4, T5), backups-as-precondition (T6, T7), sidecar source of truth + drift (T6–T8, T11), five action types (T4, T10), layers via single int variable (T4), ordering/precedence (T4, T5), ANSI layout (T3, T9), read-only/onboarding states (T7, T11), Makefile/xcodegen/changelog (T1, T12), live Karabiner verification (T12). Window actions, per-device, timing tuning: intentionally absent (spec v2).
- Type names cross-checked: `MappingSet.contentHash` (T2) is what T4's description test and T7's drift flag consume; `Phase` enum introduced in T8 and used in T10; `ForeignRule` (T5) consumed in T7/T8/T11.
