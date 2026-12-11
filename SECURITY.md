# Security

Please report security problems privately: open the **Security** tab of this repo and choose **Report a vulnerability**. Don't open a public issue.

## How Railpaper protects you

- **The app** is signed with a Developer ID and notarized by Apple. Only download it from this repo's [Releases](https://github.com/kunal-png/railpaper/releases) or from https://railpaper.pages.dev.
- **Updates** come through Sparkle. Each one must carry a valid EdDSA signature from a key that never leaves the maintainer's keychain, and macOS checks it is signed by the same developer.
- **Worlds** download from `railpaper.pages.dev` over HTTPS only, with redirects blocked. Each release's file list is signed with Ed25519, and the app refuses older releases. Every file must match its listed path, size and SHA-256 hash, and be a valid PNG.
- **On your Mac**, Railpaper runs its engine from inside the app (no local server), under a strict content policy. Screen Recording is used only to look at the wallpaper window when you unlock.
