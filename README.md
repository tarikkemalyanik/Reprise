# Reprise

*Record once. Replay forever.* A free **macro recorder for macOS**. Record any sequence of mouse clicks, drags, scrolls and keystrokes, then replay it on demand. Lives in the Dock and the menu bar.

macOS doesn't ship a built-in macro recorder — Reprise is one. No subscription, no account, no telemetry, no nag.

Build it with `./build.sh` (see [Development](#development)), or download the DMG that GitHub Actions builds on every push (see [Installing a CI build](#installing-a-ci-build)). The app walks you through permissions on first launch.

## Features

**Recording & playback**
- 🎬 **Floating recording HUD** — Liquid Glass on macOS 26: live timer, event track, click/key/scroll/drag counts, Discard and Stop.
- ⏳ **Pre-record countdown** — a floating "3 · 2 · 1" so you can switch to the right window.
- 🔁 **Per-macro repeat and speed** — 1×, N× or ∞ continuous; 0.25× to 8×.
- 🔗 **Macro chains** — when one macro finishes, play another automatically.
- 🪟 **Follows moved windows** — every click remembers which window it hit; if that window has moved since recording, the click (and the pointer path leading to it) moves with it. Context menus follow the window that opened them; the menu bar and Dock stay put. Toggle in **Settings → Default playback**.
- 🖥 **Display-setup check** — each recording stores the monitor layout; cards show ⚠︎ and playback says so when your displays differ.
- 🎯 **Click ripples** — a brief ring flashes wherever playback clicks, so a misfire is obvious (fades only, with Reduce Motion).
- 🛡️ **Safe playback** — any real mouse or keyboard input stops the macro; held keys and buttons are always released; Reprise hides its own windows before synthetic input.

**Shortcuts**
- ⌨️ **Any shortcut, any macro** — assign combos such as ⌃⌥1 or ⌘⇧K (or a bare F-key) to play a macro from any app.
- ⚡ **Quick Run** — **⌘K** opens a Spotlight-style palette with fuzzy macro search and commands.

**Library**
- ⭐ **Favorites, tags and filters** — All / Favorites / Recent / Most Played / Has Hotkey / per tag, plus search.
- 🎨 **Custom icons and accents**, play statistics, notes.
- 📊 **Live progress everywhere** — playing card, menu-bar item, Dock badge and the Activity Center stay in sync.

**Editing**
- 📝 **Readable steps** — the editor shows a macro as actions such as *Click in Safari*, *Type “hello”*, *Press ⌘C*, *Drag*, *Scroll down 12 lines* and *Wait 1.5 s* (typed text follows your keyboard layout). Pointer travel is its own *Move pointer* step. Hover any step — waits included — and click 🗑 to delete it (deleting a wait removes the pause), or use **Remove pointer moves** to drop all travel so playback jumps straight to each click. Select a step to highlight it on the timeline; shift or trim it like events. Everything is undoable. Switch to **Events** for the raw list.
- 🧹 **Tidy up** — one click thins redundant mouse moves (keeping the exact point each click lands on) and shortens long pauses, e.g. anything over 2 s down to 0.5 s; never while a button is held. Undoable.
- 🗺 **Click map** — each card shows a thumbnail of the displays with where the macro clicks and drags.
- 🎛 **Macro editor** — color-coded timeline, drag-to-select, per-event inspector, time stretch, trim, shift, insert wait, full undo/redo.

**Files**
- 📤 **Export** as a self-running `.command` script, `.reprise` JSON, or hand-editable text.
- 📥 **Import** `.reprise`, text macros and Windows `.rec` macros — by double-click, drag and drop, File → Import or the command line.

**Native**
- 🙂 **"Loop" mascot**, adaptive light and dark appearance, Reduce Motion support.
- 🔒 Carbon hotkeys + `CGEventTap` — no Electron, no kernel extensions.

## Installing a CI build

Every push to GitHub builds Reprise on a macOS 26 runner (`.github/workflows/build.yml`), runs the tests and packages `Reprise-<version>.dmg`. Download it from the **Actions** tab (open the run → **Artifacts**), or from **Releases** for tagged versions (`git tag v2.0.0 && git push --tags`). You can also package a local build with `scripts/make_dmg.sh`.

CI builds are ad-hoc signed — there is no Apple Developer ID in the workflow yet — so macOS blocks the first launch:

1. Open the DMG and drag **Reprise** into **Applications**.
2. Open Reprise once; macOS refuses it.
3. Go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway** next to the Reprise message.

Alternatively run `xattr -dr com.apple.quarantine /Applications/Reprise.app` in Terminal. An ad-hoc signature changes with every build, so macOS may ask for Accessibility and Input Monitoring again after each update. Signing with a Developer ID and notarizing (`notarize.sh`) removes both issues.

## First launch

The welcome wizard handles this. If you skipped it, macOS asks for two permissions under **System Settings → Privacy & Security**:

1. **Accessibility** — to *post* synthetic events during playback.
2. **Input Monitoring** — to *observe* events during recording and stop playback when you use the mouse or keyboard.

The popover and main window detect when either is missing and show an "Open Settings" banner.

## Usage

Click the Dock icon (or menu-bar icon) to open the library:

1. Press **Record** in the header (or **F6**, or **⌘R**). A 3-second countdown appears, then a floating HUD takes over.
2. Run through whatever sequence you want to capture.
3. Press **F6** again or click **Stop** in the HUD. The macro auto-saves into the library.
4. Hit any card's **▶ Play** button (or press **F8**) to replay it.
5. Click **✎ Edit** on a card for the timeline editor — scrub, trim, time-stretch, insert waits, edit individual events.

Each card has small chips for hotkey, loop count, favorite ★, and a **⋯** menu for Rename, Tag, Duplicate, Export, Delete. Cmd-click cards to multi-select for bulk operations. Drag a card onto another to reorder.

Selecting a saved macro during recording saves the capture first. Editor changes support **⌘Z** / **⇧⌘Z** for undo and redo; loading another macro or starting a recording clears the previous macro's edit history.

## Hotkeys

| Action | Default | Notes |
| --- | --- | --- |
| Record / Stop recording | **F6** | toggle |
| Stop everything | **F7** | aborts recording or playback |
| Play current macro | **F8** | uses the macro's own loop count |
| Quick Run | **⌘K** | fuzzy macro and command palette |
| Search library | **⌘F** | focuses the library search field |
| New recording | **⌘R** | from menu / popover |
| Play | **⌘P** | menu shortcut |
| Stop | **⌘.** | menu shortcut |
| Import macro | **⌘O** | from a `.reprise` file |
| Export current | **⌘E** | as a `.command` script |
| Settings | **⌘,** | |
| Library window | **⌘0** | bring to front |

Configurable in **Preferences → Hotkeys**. Any saved macro can also have its own shortcut assigned via the card's "⋯ → Assign Hotkey" — that shortcut will play that specific macro from any app.

Shortcuts can be any key combination: click the shortcut field and press, for example, **⌃⌥1**, **⌘⇧K** or **F5**. Letters, digits and symbols need ⌘ or ⌃ (⌥ and ⇧ can be added): a bare key would be blocked in every app, and since macOS 15 the system refuses shortcuts whose only modifiers are ⌥ or ⌥⇧. F1–F20 also work on their own — on a MacBook hold **fn** with them, or turn on **System Settings → Keyboard → Keyboard Shortcuts → Function Keys → Use F1, F2, etc. keys as standard function keys**. If a shortcut is pressed while Accessibility or Input Monitoring is missing, Reprise beeps and opens its window to show what needs granting. If a shortcut does nothing, open **Settings → Hotkeys → Test Shortcuts…**: it shows the active hotkey engine, the permissions, every shortcut's raw key code, what macOS reports for each key press, and which shortcuts fire — with **Copy Report** for bug reports. A chord already used by another Reprise action, another macro, or (best effort) another app is refused with an explanation. Esc cancels capture. Existing F-key assignments keep working unchanged.

Control shortcut keystrokes are excluded from recordings as exact chords: with ⌃⌥K assigned, ⌃⌥K is left out but a plain K typed during the recording is kept. Ordinary input is still recorded while a control hotkey is held. A shortcut typed by a macro during its own playback never triggers another Reprise action. During playback, moving the mouse, clicking, scrolling, or pressing a key stops the macro and any remaining loops or chain. The macro's own generated input does not stop it, and releasing the shortcut or click that launched playback is ignored. This also applies to exported `.command` scripts. Playback requires Input Monitoring so this stop behavior remains available.

## File format

`.reprise` is plain JSON, importable via Finder double-click, drag-onto-dock, or **File → Import**:

```json
{
  "version": 3,
  "name": "Slack daily standup",
  "createdAt": 766094400,
  "modifiedAt": 766094412,
  "loops": 1,
  "speed": 1.0,
  "icon": "wave.3.right",
  "tags": ["work", "morning"],
  "favorite": false,
  "hotkey": { "keyCode": 97, "name": "F6" },
  "playCount": 12,
  "lastPlayedAt": 766094412,
  "totalRunTime": 134.7,
  "notes": "",
  "chainTo": null,
  "events": [
    { "kind": 5, "time": 0.012, "x": 412.0, "y": 188.0, "keyCode": 0,
      "flags": 256, "mouseButton": 0, "clickCount": 0,
      "scrollDeltaY": 0, "scrollDeltaX": 0 }
  ]
}
```

The library lives at `~/Library/Application Support/Reprise/library.json`.

## Importing & converting

Reprise reads three macro formats — drag any onto the window, double-click in Finder, use **File → Import**, or the command line:

- **`.reprise`** — native (full metadata).
- **`.rec`** — macros from Windows recorders that save a raw Win32 journal. Reprise decodes the `EVENTMSG` records and translates Windows virtual-key codes to macOS keycodes automatically. Mouse moves/clicks and standard keystrokes convert reliably; mouse-wheel and non-US layouts are best-effort. The importer reports how many records it parsed vs. skipped.
- **`.txt` / `.trm`** — a simple, hand-editable plain-text format ("TRM"). Export any macro to it via the card menu → **Export → As Text…** or **File → Export as Text…** (⇧⌘E), edit it in any editor, and re-import.

### Text macro format (TRM)

One event per line, leading verb, whitespace-separated. `#` comments and blank lines ignored. `@<seconds>` is an absolute timestamp; `WAIT ms` inserts a delay.

```
REPRISE 1
# move, click, type a Cmd+Space, scroll
@0.000  MOVE 640 400
@0.100  DOWN 640 400 L
@0.160  UP 640 400 L
@0.300  FLAGS CMD 0x100000
@0.310  KEYDOWN SPACE +CMD
@0.380  KEYUP SPACE +CMD
@0.390  FLAGS CMD 0x0
@0.500  KEYDOWN A
@0.530  KEYUP A
@0.700  SCROLL -3 0
```

Verbs: `MOVE x y`, `DRAG x y BTN`, `DOWN/UP x y BTN [clicks=N]` (BTN = `L`/`R`/`M`, or a numeric extra-button ID such as `4`), `SCROLL dy [dx]`, `KEYDOWN/KEYUP <key> [+MODS]`, `FLAGS <key> <maskhex>`, `WAIT ms`. Keys are symbolic names (`A`, `SPACE`, `F1`, `LEFT`, `CMD`…) or `#<keycode>` for anything unnamed.

Mouse and scroll events also accept `+MODS`, such as `DOWN 640 400 L +CMD` or `SCROLL -3 +SHIFT`. Text export preserves these modifiers and extra mouse buttons. Both Unix and Windows line endings are supported.

### Command-line converter

```bash
# Convert a Windows .rec file to a Reprise macro (or to text):
Reprise.app/Contents/MacOS/Reprise --convert macro.rec macro.reprise
Reprise.app/Contents/MacOS/Reprise --convert macro.rec macro.txt
```

The output format is chosen by the output file's extension (`.reprise`/`.json` or `.txt`/`.trm`).

## Development

Build with `./build.sh` — it compiles the SwiftPM package, assembles `Reprise.app`, stamps the build number from git, and ad-hoc signs so Accessibility approval sticks across rebuilds. Sources live in `Sources/Reprise/`.

Run `swift test` for regression coverage of text conversion and editor undo/redo. These tests use in-memory events without recording input, posting synthetic events, or accessing the saved library. If a synced workspace adds Finder metadata that prevents test-bundle signing, use a scratch directory outside it: `swift test --scratch-path /tmp/Reprise-tests`.

Requires the macOS 26 SDK (Xcode 26+) to compile the Liquid Glass layer; the app itself runs on macOS 14 or newer, with standard vibrancy on macOS 14–15. The app must **not** be sandboxed — `CGEventTap` recording and `CGEvent` posting require it off.

## Architecture

| File | Responsibility |
| --- | --- |
| `main.swift` | Entry point + CLI playback dispatch |
| `AppDelegate.swift` | Activation policy, top-of-screen menu, window lifecycle |
| `MainWindowController.swift` | Dockable library window |
| `MenuBarController.swift` | Status item, popover, library glue, hotkey registration |
| `MacroLibrary.swift` | Persistent library + filters + statistics |
| `Recorder.swift` | Live capture via `CGEvent.tapCreate(.cgSessionEventTap)` |
| `Player.swift` | Playback via `CGEvent.post`, loops + speed |
| `HotkeyManager.swift` | Global hotkeys: an event tap that matches exact key codes (with Accessibility), Carbon `RegisterEventHotKey` otherwise |
| `HotkeyBinding.swift` | Shortcut chords (key + modifiers), labels and validation |
| `WindowAnchoring.swift` | Window anchors, display layouts, following moved windows during playback |
| `MacroCleanup.swift` | Tidy up: thin mouse moves, shorten pauses |
| `MacroSteps.swift` / `StepListView.swift` | Grouping raw events into readable steps, and the steps list |
| `ClickMapView.swift` | Card thumbnail of clicks and drags |
| `PlaybackClickOverlay.swift` | Click ripples over the screen during playback |
| `ShortcutRecorder.swift` | Click-to-record shortcut field |
| `HotkeyDiagnostics.swift` | Shortcut Test window |
| `StatusToast.swift` | Status banner while Reprise's windows are hidden |
| `RecordingHUD.swift` | Floating HUD shown during recording |
| `CountdownOverlay.swift` | Pre-record 3-2-1 overlay |
| `WelcomeWindow.swift` | Onboarding wizard |
| `MacroEditor.swift` | Timeline + table + inspector editor |
| `PopoverContentView.swift` | Library UI (popover & main window) |
| `ActivityCenterView.swift` | Live recording/countdown/playback progress surface |
| `QuickRunPalette.swift` | ⌘K fuzzy macro and command launcher |
| `SoundController.swift` | Optional audio feedback |
| `VisualEffects.swift` | Materials, hover styles, "Loop" mascot brand mark, wordmark, key-cap chip |
| `AppState.swift` | UserDefaults-backed settings + permission watcher |
| `RecordedEvent.swift` | Codable event model |

## Known limits

- **Window-relative, not element-aware.** Clicks follow a moved window, but they keep their offset from the window's top-left corner, so resizing a window (or a layout change inside it) can still misfire. Macros recorded before this feature, and imported ones, use plain screen coordinates.
- **Hardened input paths.** A few apps (some banking apps, secure password fields) reject synthesized input. That's by design at the OS layer.
- **Reserved shortcuts.** Chords that are enabled macOS keyboard shortcuts (⌘Space, “Move focus to next window”, …) are refused with a hint; turn the macOS shortcut off in **System Settings → Keyboard → Keyboard Shortcuts** to use the chord in Reprise. Without Accessibility permission Reprise falls back to Carbon hotkeys, which may not see some ISO-keyboard keys (such as the one left of 1).

## License

[MIT](LICENSE) — © 2026 tarikkemalyanik. Based on earlier work by Aarav Bhargava; the original copyright notice is kept in [LICENSE](LICENSE).
