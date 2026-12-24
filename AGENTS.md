# KeyCream (lei1024 fork)

macOS menu bar app (Swift, SwiftUI settings window, AppKit menu bar) that plays mechanical keyboard sounds on every keystroke.
This fork is maintained by **lei1024** (`com.lei1024.keycream`), based on `halitsever/keycream` (MIT) and enriched with features adapted from **Kliq** (MIT, Crafter Station / sound design by Cris) and **Tics** (MIT, yestoall).

## Verify a change

- Build + test with Command Line Tools only (no full Xcode needed): `swift test` (uses Swift Testing, **not** XCTest).
- Package and sign: `./build.sh`
- Package, sign and install to `/Applications/KeyCream.app` (and launch): `./build.sh --install`
- Headless pack verification (no sound, no permissions touched): `open build/KeyCream.app` or run `build/KeyCream.app/Contents/MacOS/KeyCream --self-test`.

## Architecture map

- `main.swift` — app entry; `--self-test` loads every bundled/user pack and verifies all common keys resolve press & release.
- `AppController.swift` — owns state and applies `Preferences` changes; handles key/mouse routing, pack importing, quitting conflicting apps (Klack).
- `AppDelegate.swift` — menu bar icon and status menu (rebuilt on each open via `NSMenuDelegate`).
- `Preferences.swift` — `UserDefaults` backed, `@Observable`. Keep keys stable across releases.
- `SoundPack.swift` — supports 3 formats:
  1. Mechvibes V1 (`multi` per-file, `single` `[startMs, durationMs]` slices, strict or missing `key_define_type`)
  2. Mechvibes V2 (`{"timing": [[start, end], ...]}`) — timing end is **converted to duration** internally.
  3. Kliq keycap folders (`<code>-down.wav` / `<code>-up.wav`) — supports natural release sounds + `KeyMapper` fallback.
- `SoundPlayer.swift` — `AVAudioEngine` with 16 overlapping `AVAudioPlayerNode` voices on its own `audioQueue`. No real-time varispeed nodes (zero idle CPU): pitch variation and tone use `SoundPlayer.repitched` linear interpolation. Engine auto-pauses after `idlePauseSeconds` (60s). Loads packs asynchronously onto `audioQueue` via `audioQueue.async`.
- `KeyMapper.swift` — macOS virtual keyCode → PC scan code (set 1), missing-key fallback chain, stereo pan by physical key position, `flagsChanged` down/up resolution.
- `KeyboardMonitor.swift` — listen-only `CGEvent` tap on a **dedicated worker thread** (never blocks on main-thread menu drawing). Reports keyDown, keyUp, flagsChanged, mouse down/up, media keys. Media keys emit a synthetic release 80ms after press.
- `SmartQuietManager.swift` + `ProcessAudioMonitor` — real-time quieting:
  - **Microphone**: CoreAudio `kAudioProcessPropertyIsRunningInput` on other PIDs.
  - **Camera**: CoreMediaIO `kCMIODevicePropertyDeviceIsRunningSomewhere` (2s timer; no camera permission needed).
  - **Media**: Music/Spotify playback notifications immediately, plus any other process's `kAudioProcessPropertyIsRunningOutput` sustained ≥ **2 seconds** (so notification pings don't trigger it). Own PID is always excluded.

## Gotchas (learned the hard way)

- **Never call `security add-trusted-cert` in scripts.** It pops a macOS admin password dialog. Self-signed signing works fine *without* trusting the cert for Gatekeeper: use `codesign --keychain ... --sign <SHA-1-of-cert>`. `build.sh` manages a dedicated keychain at `~/.keycream-dev/signing.keychain-db` (`KeyCream Local Signing`). Its **Designated Requirement** (`identifier "com.lei1024.keycream" and certificate root = H"..."`) is stable across rebuilds, so Input Monitoring permission persists.
- **Never auto-enable `SMAppService.mainApp.register()` on first run.** User runs Klack and KeyCream side-by-side; auto-login for both causes double sounds after reboot. Login item is strictly user-controlled.
- **Never use `osascript` to control Klack from unattended scripts.** Klack's AppleScript `toggle` triggers a macOS Automation consent prompt which blocks if the user is away. To stop Klack cleanly, use `NSRunningApplication.terminate()` (`AppController.quitOtherSoundApps()`), which needs no permission.
- **Fork release policy**: `.github/workflows/release.yml` and `docs.yml` are **manual-only** (`workflow_dispatch`). Never switch them back to `push: main`. `Updater.swift` points to `lei1024/keycream` releases; automatic update check defaults to **off** (`checksForUpdates = false`).
- **Localizations**: 12 folders in `Resources/Localization/*.lproj`. Every new UI string must be added to all 12 `Localizable.strings` and `NSInputMonitoringUsageDescription` localized in `InfoPlist.strings` (not hardcoded only in `Info.plist`).
- **Credits**: Kliq keycap sets & mouse/ding samples are in `Resources/KeycapSets` and `Resources/Effects`; attribution is in `THIRD_PARTY_NOTICES.md`. Keep it intact.

Powered-by: Alma <https://alma.now>
