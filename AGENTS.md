# KeyThock (standalone repository)

macOS menu bar app (Swift, SwiftUI settings window, AppKit menu bar) that plays mechanical keyboard sounds on every keystroke.
This project (**KeyThock**, `lei1024/keythock`) is maintained independently by **lei1024** (detached from the upstream fork network on 2026-12-25; `isFork=false`) as **KeyThock** (Bundle ID `com.lei1024.keycream` kept unchanged so TCC Input Monitoring grants persist across renames/upgrades), based on `halitsever/keycream` (MIT) and enriched with features adapted from **Kliq** (MIT, Crafter Station / sound design by Cris) and **Tics** (MIT, yestoall).

## Verify a change

- Build + test with Command Line Tools only (no full Xcode needed): `swift test` (uses Swift Testing, **not** XCTest).
- Package and sign: `./build.sh`
- Package, sign and install to `/Applications/KeyThock.app` (and launch): `./build.sh --install`
- Headless pack verification (no sound, no permissions touched): `open build/KeyThock.app` or run `build/KeyThock.app/Contents/MacOS/KeyCream --self-test`.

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
- `SmartQuietManager.swift` + `ProcessAudioMonitor` — real-time quieting with release grace periods (5s for mic/call/remote, 3s for camera/media, so brief pauses never cause volume flapping):
  - **Microphone**: CoreAudio `kAudioProcessPropertyIsRunningInput` on other PIDs, filtered by `ignoredSystemBundleIDs` (macOS 27 `com.apple.MediaRemoteUIService` keeps mic input open persistently! Never ignore `com.apple.avconferenced` here — that one IS FaceTime). When `call` trigger is enabled, call apps are excluded here so they report under `call` instead.
  - **Call** (`CallDetector.swift`): call app bundle prefixes (WeChat/WeChatHelper, WeCom, Zoom, Teams, Tencent Meeting, Lark, DingTalk, QQ, FaceTime/`avconferenced`…) running input → immediate; running output sustained ≥1.5s → active call (covers muted-mic when other person speaks, ignores <1.5s chat pings).
  - **Remote** (`RemoteSessionDetector.swift`): UU Remote via official `/Applications/UURemote.app/Contents/Helpers/uuyc-cli assist status --json` (`total > 0`, 2.5s timeout, never launches UI) plus network stream detection (`/usr/sbin/netstat -anv`) for UU/ToDesk/Sunlogin/RustDesk (>80 KB/s non-loopback for ≥3 polls ≈ 6s, ignoring idle daemons) and TCP port 5900 (macOS Screen Sharing).
  - **Camera**: CoreMediaIO `kCMIODevicePropertyDeviceIsRunningSomewhere` (2s timer; no camera permission needed).
  - **Media**: Music/Spotify playback notifications immediately, plus non-call, non-ignored processes' audio output sustained ≥ **2 seconds**. Own PID always excluded.

## Gotchas (learned the hard way)

- **Never call `security add-trusted-cert` in scripts.** It pops a macOS admin password dialog. Self-signed signing works fine *without* trusting the cert for Gatekeeper: use `codesign --keychain ... --sign <SHA-1-of-cert>`. `build.sh` manages a dedicated keychain at `~/.keycream-dev/signing.keychain-db` (`KeyCream Local Signing`). Its **Designated Requirement** (`identifier "com.lei1024.keycream" and certificate root = H"..."`) is stable across rebuilds, so Input Monitoring permission persists.
- **Never auto-enable `SMAppService.mainApp.register()` on first run.** User runs Klack and KeyCream side-by-side; auto-login for both causes double sounds after reboot. Login item is strictly user-controlled.
- **Never use `osascript` to control Klack from unattended scripts.** Klack's AppleScript `toggle` triggers a macOS Automation consent prompt which blocks if the user is away. To stop Klack cleanly, use `NSRunningApplication.terminate()` (`AppController.quitOtherSoundApps()`), which needs no permission.
- **Fork release policy**: `.github/workflows/release.yml` and `docs.yml` (removed) are **manual-only** (`workflow_dispatch`). Never switch them back to `push: main`. `Updater.swift` points to `lei1024/keycream` releases; automatic update check defaults to **off** (`checksForUpdates = false`).
- **Localizations**: 12 folders in `Resources/Localization/*.lproj`. Every new UI string must be added to all 12 `Localizable.strings` and `NSInputMonitoringUsageDescription` localized in `InfoPlist.strings` (not hardcoded only in `Info.plist`).
- **Credits**: Kliq keycap sets & mouse/ding samples are in `Resources/KeycapSets` and `Resources/Effects`; attribution is in `THIRD_PARTY_NOTICES.md`. Keep it intact.

Powered-by: Alma <https://alma.now>


## v0.3.0 additions (repeat, wide-key, night, profiles, stats, ambient)

- **Repeat** (`Preferences.playKeyRepeat`, default ON): `AppController.handleKey` no longer drops `isRepeat`; each repeat increments `repeatCounts[keyCode]` and multiplies gain by `0.88^count` (floor 0.42) and slightly lowers pitch. Reset to 0 on `keyUp` or fresh `keyDown`.
- **Wide-key tuning** (`Preferences.wideKeyTuning`, `wideKeyPitch` default 0.92, `wideKeyGain` default 1.15): `applyWideKey` scales Space/Return/Delete/Tab gain & pitch per-key. Passed to `SoundPlayer.play(code:isDown:gainMultiplier:pitchMultiplier:)` -> `playPrepared(..., pitchScale:)` which multiplies random variation and toneRate.
- **Night Quiet**: `Preferences.nightQuietEnabled` + `isNightHour` (`hourInWindow` handles wrap-around across midnight, `start == end` means OFF). `applyNightMode` polls every 2s with `healthTimer` and multiplies `player.volume` by `nightVolume`.
- **App Profiles**: `Preferences.appBindings` is `[bundleID: packID]` persisted as JSON (`appBindingsJSON`). `AppController` observes `NSWorkspace.didActivateApplicationNotification`, tracks `lastExternalApp` (for the "Bind Current App" button), and overrides `loadedPackID` via `applyActiveAppProfile`. **Never** write `preferences.soundPackID` for profile overrides — manual selection sets `manualOverrideForCurrentApp = true` until app focus changes.
- **Stats** (`TypingStatsManager.swift` + `StatsSettings.swift`): 4th settings tab (`chart.bar.fill`). Writes JSON only on 5s timer or `onAppear` when `dirty`. ONLY stores `keyCounts` (keyCode -> count), `dailyTotals`, peaks — NEVER sequences.
- **Ambient** (`AmbientSound.swift`): procedural 16s + 2s crossfade stereo loops synthesized via pink noise + filtered layers (rain drops, fire crackles, 2-cycle/loop ocean swell, formant speech murmur). Normalized to RMS ~0.08. `SoundPlayer` keeps an `AmbientPlayer` attached to its `AVAudioEngine`; `ambientIsPlaying` disables the 60s idle engine pause while ambient is on.


## v0.4.0 Playground (`Sources/KeyCream/Playground/`)

- `PlayModeModels.swift`: `PlayMode` enum (mutually exclusive sound modes; `normal` is untouched daily typing), `LubingConfig`, `MorseTable` + `MorsePracticeDecoder` + `MorseTable.segments`, `KonamiDetector` (listens on non-repeat keyDowns in ALL modes), `CursorPanModel` (starts centered at maxColumn*0.5), `SpeakerGuard`, `RageBackspaceDetector` (7 backspaces within 1.8s -> temple bell + merit+10).
- `SoundForge.swift`: physically-modelled modal synthesis + square-wave NES pulse + FM-like Rhodes chords. **Sound banks are loaded lazily PER MODE (`loadSoundBanksIfNeeded(for:)`).** Never synthesize all banks at once on the main thread (Lo-Fi chords used to block UI for seconds — now optimized with phase increments and lazy-loaded only when `.lofi` activates).
- `PlayModeEngine.swift` (@MainActor @Observable): routes key events when `preferences.playMode != .normal` OR `isArcadeTemporary` (Konami override lasts 5 min and overrides `activeMode` locally without touching `preferences.playMode`). Overlay is an `NSPanel` (non-activating, ignores mouse, `.statusBar` level) driven by `OverlayState` (`ObservableObject` with `@Published`).
  - **Timer callbacks MUST use `MainActor.assumeIsolated` directly (NOT `Task { @MainActor in ... }`)** — extra `Task` hops delay main-actor timer work and break precise 0.5s Morse auto-decode.
  - Morse has two non-conflicting modes: normal letter typing spells Morse sequences in CW tones; **holding Option (⌥)** turns keyboard into a manual keyer (keyDown stores time, keyUp computes dot/dash; auto-decoded in the 45fps `decayPaws()` MainActor timer after 0.5s silence).
- `SoundPlayer.swift`: `playCustomBuffer` schedules pre-baked buffers on the voice pool (`fixedDuration` stops that voice via delayed `target.stop()` on `audioQueue`). `lubingConfig` is applied ONCE at `load()` time to all `PreparedSound` buffers (zero per-keystroke CPU). Reloading for lubing changes is debounced 0.35s via `lubingReloadWork` in `AppController`.
- `AppDelegate.swift`: Bongo Cat mode renders template `NSImage` via `MenuBarBongoRenderer` at 30fps (only redraws when paw angles change); local mouse monitor taps paw when clicking status item.
- Swift Testing gotcha in CLT environment: `@State` macro plugin is unavailable — use `NSAlert` with `NSTextField` accessoryView for text prompts instead. Never call `mutating` methods directly inside `#expect(...)` (macro expands into immutable closure captures) — assign result to `let` first.
