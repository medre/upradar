# Building & updating

Upradar is a single Swift file compiled with `swiftc` — no Xcode project, no Swift Package
Manager, no third-party dependencies.

## Prerequisites

Either Xcode or just the Command Line Tools:

```bash
xcode-select --install
```

## Build

```bash
./build.sh
```

This produces `Upradar.app` in the repo folder, built for your Mac's architecture and ad-hoc
code-signed (enough to run locally).

### Universal binary (Apple Silicon + Intel)

```bash
UNIVERSAL=1 ./build.sh
```

## Install

```bash
mv Upradar.app /Applications/
open /Applications/Upradar.app
```

## Update to a newer version

Upradar tells you when a new release is out (see [Updates](usage.md#updates)); it does not
install it for you.

**If you installed from a release:**

1. Download the new `Upradar.zip` from the [Releases](https://github.com/medre/upradar/releases/latest) page and unzip it.
2. Quit Upradar (panel → **Quit**).
3. Replace `Upradar.app` in `/Applications` with the new one.
4. Open it. As with the first install, an un-notarized download needs **right-click → Open** once,
   or `xattr -dr com.apple.quarantine /Applications/Upradar.app`.

**If you build from source:**

```bash
git pull
./build.sh
osascript -e 'quit app "Upradar"'
rm -rf /Applications/Upradar.app
mv Upradar.app /Applications/ && open /Applications/Upradar.app
```

Your sites are stored outside the app bundle, so they survive updates either way. macOS may ask
you to re-enable **Launch at login** after replacing the app.

## What `build.sh` does

1. Compiles `Sources/Upradar.swift` with `swiftc -O -parse-as-library`, targeting macOS 13.
2. Assembles a minimal `.app` bundle: `Contents/MacOS/Upradar` + `Contents/Info.plist` +
   the app icon (`Resources/AppIcon.icns`, regenerated with `scripts/make-icon.sh` if you change the design).
3. Ad-hoc signs the bundle with `codesign --sign -`.

## Info.plist highlights

| Key | Value | Why |
|-----|-------|-----|
| `LSUIElement` | `true` | Menu bar only — no Dock icon, no app menu |
| `LSMinimumSystemVersion` | `13.0` | `MenuBarExtra` and `SMAppService` need macOS 13 |
| `NSAppTransportSecurity` → `NSAllowsArbitraryLoads` | `true` | Allows checking plain `http://` URLs |
| `CFBundleIdentifier` | `io.github.medre.upradar` | Used for preferences and notification settings |

## Continuous integration

`.github/workflows/build.yml` builds a universal app on every push and pull request and uploads it
as a workflow artifact. Pushing a tag like `v1.3.0` also attaches `Upradar.zip` to a GitHub
Release.

## Distributing a signed build (optional)

The release build is only ad-hoc signed, so Gatekeeper asks users to confirm on first launch. To
remove that prompt you need an Apple Developer ID: sign with
`codesign --options runtime --sign "Developer ID Application: …"` and notarize with
`xcrun notarytool submit … --wait` followed by `xcrun stapler staple Upradar.app`.
