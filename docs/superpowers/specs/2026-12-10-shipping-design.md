# Railpaper: shipping design

## Intent

Turn the train wallpaper, which today runs only on Kunal's Mac from a dev setup, into a free Mac app:
- Anyone can download it from a dedicated website and install it without warnings.
- It should feel the way it does now: the live ride on the desktop, menu-bar controls, the film on the lock screen, and the carriage appearing on the same scene when you unlock.
- Artwork lives on GitHub, so pushing new or replaced worlds reaches everyone without an app release.

## Goals

- **Small download.** About 30–40 MB: the app with one starter world, the carriage and tunnels built in.
- **Rides from first launch.** The other worlds stream in behind it.
- **Art updates by tag.** Tag a new art release on GitHub and every installed app picks it up within a day. A world joins the rotation only when all its files are in and verified.
- **Lock screen built on each Mac.** Each user's lock-screen film is rendered on their own Mac, at their screen's shape, in Apple's Aerial format. It's re-rendered after new art arrives.
- **Signed and notarized.** Signed with Developer ID and notarized, so Gatekeeper opens it cleanly.
- **App updates.** The app updates itself; an update to the code is a signed app release.
- **Optimised.** Low CPU and memory on the desktop, quiet work in the background, and no stutter.
- **Secure.** Nothing downloaded can run code. Downloads are verified against a signed list. No servers of ours to run.

## Non-goals

- The Mac App Store. The lock-screen trick replaces a system Aerial video and reads the screen on unlock, and the sandbox forbids both.
- Payments, accounts, licensing or analytics.
- Windows or Linux.
- Generating art inside the app. Art comes from Kunal's repo only.

## Anti-goals

These would count as failure even if everything technically worked:
- A half-loaded world, a black frame, or a stutter while art downloads or the film renders.
- Downloaded content that can change what the app does. Content is images, and a signed list of images only.
- Hammering GitHub or users' bandwidth, for example by re-downloading unchanged files or polling often.
- Leaving a user's Mac in a bad state:
  - Uninstalling or quitting must be able to put Apple's Aerial back.
  - No leftover login items.

## Constraints

- **macOS version.** macOS 26 (Tahoe) and later. Aerials live per user in `~/Library/Application Support/com.apple.wallpaper/aerials/videos/`, and this is what was tested.
  - Supporting older systems would mean the `/Library` path and sudo.
  - Proposal: support 26+ only, and say so on the site.
- **Distribution.** Outside the App Store means a non-sandboxed app with Developer ID, hardened runtime and notarization.
  - This needs the paid Apple Developer Program ($99/yr).
  - Kunal creates the "Developer ID Application" certificate and stores a notarization password in the keychain. Claude never handles his Apple ID password.
- **Lock-screen video format.** It must match Apple's Aerials exactly:
  - 3840×2160, padded from the screen's shape to 16:9
  - 239.76 fps, with frames repeated
  - HEVC Main10 with B-frames
  - BT.709 primaries and matrix, sRGB transfer, limited range

  Without this, the slow-down on unlock fails ("VideoSampleReadingErrors 4") and the video freezes.
- **Screen Recording permission.** It's needed to read the frozen frame on unlock. Without it, unlocking falls back to a fade.
- **jsDelivr.** It mirrors public GitHub repos, with files up to 20 MB. Tagged URLs never change.

## Approaches considered (art delivery)

1. **Everything inside the app.** A 270 MB download that works offline, but every art change needs an app release. Rejected: art updates are the point.
2. **A tiny app with all art fetched.** The smallest download, but nothing to show on first launch until a world arrives. Rejected for the first-run experience.
3. **A small app with one world built in, and the rest fetched from GitHub through jsDelivr. Picked by Kunal.**

## Design

### The app (`Railpaper.app`, bundle ID `com.railpaper.app`)

One Swift app that replaces the Python server, the Chrome/Playwright renderer, ffmpeg and the shell scripts:
- **Engine.** The web engine (`index.html`, `src/*.js`) is built into the app and loaded in `WKWebView`.
  - It's served through a custom URL scheme handler (`railpaper://`), not a localhost server. There's no open port.
  - Built-in art and downloaded art go through the same handler. Downloaded art takes priority, so replaced files win.
- **Engine changes.**
  - The world list comes from the art manifest, not from probing for files with HEAD requests.
  - The `?render` mode stays for the in-app film recorder.
- **Desktop windows, menu bar and unlock handoff.** These come from `wallpaper/Wallpaper.swift`. The menu gains:
  - "Lock screen: on/off"
  - "Check for new worlds"
  - "Updates…"
  - "Quit and restore Apple's wallpaper"
- **Start at login.** Uses `SMAppService.mainApp`, not hand-written LaunchAgents.
- **First run.** One window explains the three steps:
  1. Pick any Aerial in System Settings > Wallpaper. The window deep-links there and waits until it sees an Aerial chosen in `Index.plist`.
  2. Allow Screen Recording.
  3. Done.

### Art pipeline

- **Art repo.** Art lives in the existing public repo `kunal-png/railpaper` under `assets/`. Separating it later is easy.
- **Manifest.** `assets/manifest.json` lists every world's spec (what `src/worlds.js` holds today) and every shared file, each with its path, byte size and SHA-256.
  - The world specs move from `worlds.js` to the manifest, so a new world needs no code change.
- **Signing.** The manifest is signed with an Ed25519 key that lives only on Kunal's Mac.
  - `manifest.json.sig` sits next to it.
  - The public key is built into the app.
- **Release script.** `scripts/release-art.sh <tag>`:
  1. Hashes the files.
  2. Writes and signs the manifest.
  3. Commits and tags `art-vN`, then pushes (only when Kunal runs it).
- **Where the app looks.** It reads a small signed pointer, `art-latest.json` (plus `art-latest.json.sig`), on the `main` branch: `https://cdn.jsdelivr.net/gh/kunal-png/railpaper@main/art-latest.json`.
  - The pointer names the current art tag and a version number that only ever goes up.
  - jsDelivr caches branches for up to about 12 hours, which is fine for a daily check.
  - The manifest and its files are fetched from the tag URL (`@art-vN/...`), which never changes.
- **No downgrades.** The app rejects any pointer or manifest whose version is lower than the one it already has. That way an old, validly signed manifest can't be replayed.
- **Downloading** (`URLSession`, background-friendly):
  - The app checks once a day, and when asked from the menu.
  - Only files whose hash changed are fetched, one at a time, resumable.
  - Each file is limited to its listed size. Anything bigger, or with the wrong hash, is thrown away and retried later, with backoff.
  - Files go to `~/Library/Application Support/Railpaper/art/<tag>/` and are checked to decode as PNG before use.
  - A world becomes available to the engine only when all its files are present and verified.
  - Old tags are deleted once the new one is complete.
- **Bundled starter world.** One world, plus the carriage, the tunnel interiors and the stations, verified against the manifest the app was built with.
- **Security rules.**
  - HTTPS only, to `cdn.jsdelivr.net` only.
  - Signature first: an unsigned or wrongly signed manifest is ignored.
  - Paths are relative names checked against a strict pattern (`[a-z0-9-]+/[a-z0-9-]+\.png`), so a path can never escape the art folder.
  - No downloaded JS, HTML or JSON is ever executed. The manifest is data only: specs are numbers, colours and slugs.
  - The engine code is always the one inside the signed app.

### Lock-screen film, made on the user's Mac

- **Recorder.** An off-screen `WKWebView` runs the engine in `?render` mode at the main screen's size at 2x, stepping frames exactly.
  - The lock screen uses one Aerial for all displays, so the film is made for the main display. Other displays get the live ride and the fade on unlock.
  - Frames are captured with `takeSnapshot`, or better, read from the page's canvas as an image.
  - They go straight into `AVAssetWriter` with the Apple format above, in a single pass, using VideoToolbox HEVC with B-frames.
  - The 16:9 padding and the frame repetition happen in the writer, not as a second encode.
- **Second output.** The same pass writes the desktop copy (60 fps) plus the state log (`ride.json`) and the per-frame thumbnails (`ride.thumbs`) for the unlock handoff.
- **When it runs.**
  - After first setup, after art updates, and when the screen shape changes.
  - Only on power or above 50% battery, at low priority, paused while the user is active if it would stutter the desktop.
  - It takes about 20 minutes on this Mac.
- **Install.** Same as `install-lockscreen.sh` today:
  1. Find the chosen Aerial asset in `Index.plist`.
  2. Back up Apple's file once.
  3. Swap ours in.
  4. Restart `WallpaperAgent` and `WallpaperAerialsExtension`.
- **Restore.** Puts Apple's file back: from the menu, when you turn the lock screen off, and from the uninstall guidance on the site.

### App updates

- **Sparkle** (the standard for Mac apps outside the App Store). Its update feed is a file on the website, and updates are signed with Sparkle's own key on top of Developer ID.
- **Release script.** `scripts/release-app.sh`:
  1. Builds a universal binary (arm64 + x86_64).
  2. Signs with hardened runtime and notarizes.
  3. Staples the result.
  4. Makes the DMG.
  5. Updates the Sparkle feed.

### Optimised

These already exist: the off-thread image preparation worker, lazy loading of two worlds, and motion blur matched to frame time. Added:
- **Pause when hidden.** The desktop page stops rendering when the screen sleeps, when it's locked (the window is hidden anyway), and when a full-screen app covers the desktop. It does this with occlusion notifications and `train.sleep()`.
- **Battery.** Optionally cap at 30 fps on battery, as a menu toggle (on by default).
- **Memory.** Budget about 1 GB for the web content process, as measured today. Free the unlock film player as soon as the handoff is done (this already happens).

### Website (later, not part of this build)

A single static page on GitHub Pages (`kunal-png.github.io/railpaper`). Until then, the Sparkle feed (`appcast.xml`) and DMGs are published as GitHub Releases of `kunal-png/railpaper`. The page will have:
- the ride as a hero video
- a download button
- the macOS 26+ requirement
- the three setup steps
- the Sparkle feed
- uninstall steps
- a note that the lock-screen trick is unofficial



## Decisions

- Kunal is on the paid Apple Developer Program.
- The app is called **Railpaper**. The bundle ID `com.railpaper.app` is a proposal.
- The first art release has the six v2 worlds plus Christmas Eve:
  - amber-dunes (the built-in starter world)
  - alpine-meadows
  - moonlit-pines
  - spirit-meadow
  - drowned-city
  - lunar-line
  - christmas-eve
- The repo becomes `kunal-png/railpaper`, by renaming `kunal-png/otherworldz` (GitHub redirects the old name).

## Clean-up for shipping

- **Remove from the shipped app:**
  - the old v1 worlds that aren't up to the v2 brief (the manifest decides what ships)
  - the retired glass layers (`glass.png`, `condensation-heavy.png`)
  - the screen saver bundle, which the Aerial approach replaced
  - `scripts/serve.py` and the LaunchAgents
  - the Chrome renderer
- **Dev workflow.** Keep it (`npm start`, `render-lockscreen.mjs`) for working on the engine and art.
- **Migration on this Mac.** Remove the LaunchAgents and the old binary in `~/Library/Application Support/Otherworldz/`, and keep the Aerial backup.
- **Secrets.** The Gemini key stays out of the repo (it's in `.context/`, which is gitignored). Rotate the pasted key.

## Builder notes

- Keep the engine a plain ES-module page so the dev loop (a browser and localhost) still works. The app only changes how files are served.
- The recorder must reproduce today's `render-lockscreen.mjs` behaviour exactly:
  - start and end deep in a tunnel
  - a 1.5 s crossfade at the loop point
  - the state log indexed by the final film's frames
- Test the unlock handoff on a real lock and unlock before every release, since there's no way to simulate the presentation-mode change.
- Builder's calls are marked "Proposal" above. Everything else was decided in conversation.

## Change at launch (2026-12-11)

jsDelivr doesn't serve GitHub repos over 50 MB, and the art is 142 MB. The art now ships with the website on Cloudflare Pages, at `https://railpaper.pages.dev/art/`. It keeps the same layout (`@main/art-latest.json`, `@art-vN/assets/...`), so signing, verification and the checks don't change. The app's only allowed host is now `railpaper.pages.dev`.
