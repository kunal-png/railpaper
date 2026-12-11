# Railpaper Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship the train wallpaper as Railpaper.app, a free, signed and notarized Mac app. It has one built-in world, streams the rest of the art from GitHub, and makes its own lock-screen film.

**Architecture:**
- A SwiftPM executable (`app/`) is assembled into a `.app` by `scripts/build-app.sh`.
- The existing web engine is bundled and served through a `WKURLSchemeHandler` (`railpaper://`).
- Art comes from a signed manifest on jsDelivr into Application Support.
- The lock-screen film is recorded in-app: an off-screen WKWebView in render mode feeds AVAssetWriter.

**Tech Stack:** Swift 6.2 (Command Line Tools, no Xcode), AppKit, WebKit, AVFoundation, CoreImage, CryptoKit (Ed25519), ScreenCaptureKit, ServiceManagement, Sparkle 2 (SwiftPM). Node 20+ for the art release tool.

**Spec:** `docs/superpowers/specs/2026-12-10-shipping-design.md`

## Global Constraints

- **Platform:** macOS 26+ only (`LSMinimumSystemVersion` 26.0), universal binary (arm64 + x86_64).
- **Name:** Railpaper. Bundle ID `com.railpaper.app`. Support folder `~/Library/Application Support/Railpaper/`.
- **Network:** HTTPS to `cdn.jsdelivr.net` only (art), plus the Sparkle feed (GitHub Releases).
- **Download rules:** manifest paths must match `^[a-z0-9-]+(/[a-z0-9-]+)*\.png$`. Every file must match the size and SHA-256 listed in the signed manifest. Downloaded content is never executed.
- **Lock-screen video:**
  - 3840×2160, padded from the screen's shape to 16:9
  - 239.76 fps (`timescale 239760`, frame duration 1001, each 60 fps frame repeated 4×)
  - HEVC Main10 with B-frames (frame reordering)
  - BT.709 primaries and matrix, sRGB transfer (`AVVideoTransferFunction_IEC_sRGB`), limited range
- **Desktop film:** the screen's size at 2x, 60 fps HEVC. The state log and the 32×18 thumbnails are indexed by final-film frame. The loop is a 1.5 s tail→head crossfade.
- **Art versions:** the pointer and the manifest carry an integer `version` that only goes up. The app rejects anything lower than what it already has.

## Review Focus

1. **Offline or blocked CDN on first launch.** The app must ride the built-in world and retry later quietly. Test: ArtStore with a failing fetcher ends at `.idle(error:)` with the built-in art still active.
2. **A download interrupted mid-world.** A world must never appear half-loaded. Test: a world is not in `availableWorlds` until every file has verified.
3. **Tampered or replayed art.** A bad signature, a lower version, a wrong hash, an oversize file or a path with `..` are all rejected. Tests are in Task 2.
4. **No Aerial chosen, or Apple re-downloads its video.** The lock-screen install reports "pick an Aerial" instead of failing, and re-installs our film when the file is replaced. Test: AerialStore with no Aerial in the fixture `Index.plist` returns `.noAerialChosen`.
5. **The screen shape changes** (new display, or a resolution change). The film is re-rendered. Until it's ready, unlocking uses the fade. Test: `Ride.load` with a mismatched `ride.json` size returns nil.

---

### Task 1: Art manifest and signing tool

**Files:**
- Create: `scripts/release-art.mjs`, `scripts/art-key.mjs`
- Test: `scripts/release-art.test.mjs`

**Interfaces:**
- **Produces:**
  - `assets/manifest.json`: `{ version: int, tag: string, worlds: [{slug, spec, files: [{path, size, sha256}]}], shared: [{path, size, sha256}] }`
  - `assets/manifest.json.sig`: a base64 Ed25519 signature of the exact bytes
  - `art-latest.json`: `{ version, tag }`, plus `art-latest.json.sig`
- `scripts/art-key.mjs`: generates a raw Ed25519 keypair. The private key goes to `~/.railpaper/art-key.pem` (mode 600). It prints the base64 raw public key for the app.
- **Release script:** `node scripts/release-art.mjs --tag art-v1 --version 1 --worlds amber-dunes,alpine-meadows,...`
  - Takes the specs from `src/worlds.js` and the files that exist under `assets/`.
  - Shared files are those listed in `SHARED`, minus the retired `glass.png` and `condensation-heavy.png`.
  - It does not git push.

- [ ] Test: build a manifest from a temp dir with two PNGs. Assert the hashes match `crypto.createHash('sha256')` and the signature verifies with the public key. Assert that a path containing `..` or a non-PNG throws.
- [ ] Implement, run `node --test scripts/`, then commit.

### Task 2: App skeleton, scheme handler and ArtStore

**Files:**
- Create: `app/Package.swift`, `app/Sources/Railpaper/*.swift`, `app/Tests/RailpaperTests/*.swift`

**Interfaces:**
- `SchemeHandler`: `WKURLSchemeHandler`. It serves `railpaper://app/<path>` from the bundled `Resources/web/`, and `railpaper://app/assets/<path>` from `ArtStore.url(for:)`. Paths are checked against the pattern; anything else returns 404. MIME type comes from the extension.
- `ArtStore`:
  - `init(support: URL, bundled: URL, publicKey: Curve25519.Signing.PublicKey, fetch: (URL) async throws -> Data)`
  - `func refresh() async`
  - `func url(for path: String) -> URL?`
  - `var availableWorlds: [String]`
  - `var manifestJSON: Data`
  - It posts `ArtStore.didChange`.
- **Verification:** `ArtStore.verify(data: Data, sig: Data) throws -> Manifest`.

- [ ] Tests: a good manifest is accepted; a bad signature, a lower version, a wrong hash, an oversize file and a bad path are each rejected; a world appears in `availableWorlds` only once it's complete; when the fetch fails, the built-in art is still served.
- [ ] Implement, run `swift test`, then commit.

### Task 3: Engine reads the manifest

**Files:**
- Modify: `src/main.js` (`loadAll`, world list), `src/worlds.js` (stays the dev fallback)

**Interfaces:**
- If `assets/manifest.json` exists, the world list and specs come from it, and only worlds listed in `window.__railpaper?.worlds` (when that's set) are used.
- `train.addWorlds(slugs: string[])` adds newly downloaded worlds while running.
- `train.sleep(on: bool)` stops and starts the frame loop.
- `train.fpsCap(n: number|0)`.

- [ ] Playwright check: with a manifest listing two worlds, `__train.A.worlds.length === 2`. After `train.sleep(true)`, `S.time` doesn't advance.
- [ ] Commit.

### Task 4: Desktop, menu, login item and onboarding

**Files:**
- Create: `app/Sources/Railpaper/Desktop.swift` (from `wallpaper/Wallpaper.swift`: windows, cover stills, unlock handoff, `Ride`), `Menu.swift`, `Onboarding.swift`, `AppDelegate.swift`

**Behaviour:**
- Pages load `railpaper://app/index.html?wallpaper`.
- The page sleeps when the screen sleeps or is locked, or when the desktop is fully occluded (`NSWindow.occlusionState`).
- On battery, there's a 30 fps cap (menu toggle, on by default).
- Start at login uses `SMAppService.mainApp.register()`.
- The menu adds:
  - "Lock screen" (on/off)
  - "Check for new worlds"
  - "Check for updates…"
  - "Restore Apple's wallpaper and quit"
- **Onboarding window** on first run, and whenever no Aerial is chosen:
  1. Pick an Aerial, using the button `x-apple.systempreferences:com.apple.Wallpaper-Settings.extension`. It polls `Index.plist` every 2 s.
  2. Allow Screen Recording, using `CGRequestScreenCaptureAccess`.
  3. Done.

- [ ] Run it, and check by screenshot that the ride is on the desktop and the menu works.
- [ ] Commit.

### Task 5: In-app film recorder and Aerial install

**Files:**
- Create: `app/Sources/Railpaper/Recorder.swift`, `Aerial.swift`
- Test: `app/Tests/RailpaperTests/AerialTests.swift`

**Interfaces:**
- **`Recorder.record(size: CGSize, scale: 2, legs: 2, cruise: 35, progress: (Double) -> Void) async throws -> FilmFiles`**
  - It uses an off-screen WKWebView on `railpaper://app/index.html?wallpaper&render`.
  - Frames are stepped through `__frame(1/60)`. The journey logic is the same as `render-lockscreen.mjs`.
  - Each frame is captured with `takeSnapshot`. Its state comes back as JSON.
  - It writes, in Support:
    - `ride.mov` (desktop)
    - `aerial.mov` (Apple format)
    - `ride.json`
    - `ride.thumbs`
  - The first 90 frames are kept as JPEG data, for the closing crossfade.
- **`Aerial`:**
  - `chosenAssetURL() -> Result<URL, AerialError>` (`.noAerialChosen`, `.notDownloaded`)
  - `install(_ film: URL) throws`: backs up Apple's file once, copies ours, then runs `killall WallpaperAgent WallpaperAerialsExtension`
  - `restore() throws`
  - A file watcher re-installs our film if Apple replaces the file.

- [ ] Tests (Aerial): use a fixture `Index.plist` and a temp folder to check finding the chosen asset, the backup happening once, restore, and `.noAerialChosen`.
- [ ] Recorder check:
  - `ffprobe` on `aerial.mov` shows 3840×2160, `5994/25` fps, B-frames, `iec61966-2-1`.
  - `ride.json` frames equal the `ride.mov` frame count.
  - The thumbnail match on the desktop picture is above 0.99.
- [ ] Commit.

### Task 6: Build, sign, notarize and release

**Files:**
- Create: `scripts/build-app.sh`, `scripts/release-app.sh`, `app/Info.plist`, `app/Railpaper.entitlements`, `app/AppIcon.icns` (icon art from ChatGPT)
- Remove from the shipped app (repo dev tools stay): the screen saver, `serve.py`, and the LaunchAgent installers. They're replaced by a migration step that removes the old Otherworldz LaunchAgents on first launch.

**What it does:**
- `build-app.sh` runs `swift build -c release --arch arm64 --arch x86_64`. It assembles `build/Railpaper.app`:
  - `Resources/web` (`index.html` and `src/`)
  - `Resources/art` (the built-in world, the cabin, and the shared art)
  - `Sparkle.framework`
- `release-app.sh` signs inside-out with Developer ID, hardened runtime and a timestamp. It then:
  - submits with `notarytool submit --keychain-profile railpaper --wait`
  - staples
  - builds the DMG with `hdiutil`, then signs and notarizes it
  - writes the Sparkle `appcast.xml` with `sign_update`

- [ ] Check: `spctl -a -vvv build/Railpaper.app` says "Notarized Developer ID". The DMG opens on a clean user account.
- [ ] Commit.
