<p align="center"><img src="docs/images/icon.png" width="128" alt="Upradar app icon"></p>

# Upradar

**A tiny, native macOS menu bar app that tells you whether your websites are up or down.**

Upradar sits in your menu bar, checks a list of URLs on a schedule, and notifies you the moment
one goes down — and again when it comes back. No account, no server, no telemetry, no
dependencies. One Swift file.

[![Build](https://github.com/medre/upradar/actions/workflows/build.yml/badge.svg)](https://github.com/medre/upradar/actions/workflows/build.yml)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-blue)
![Swift](https://img.shields.io/badge/Swift-5.9%2B-orange)
![License: MIT](https://img.shields.io/badge/License-MIT-green)

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/panel-dark.png">
    <img src="docs/images/panel-light.png" width="432" alt="Upradar panel listing six sites: two down (HTTP 502, Timeout) sorted to the top, four up with status code and response time">
  </picture>
</p>

---

## Features

- **Menu bar status at a glance** — the Upradar pulse when all is well · ⚠ something is down · ◌ checking
- **Per-site details** — HTTP status code, response time, and when it was last checked
- **Response headers on demand** — click ⓘ on a site to see the headers from its latest response
- **Clear failure reasons** — `HTTP 502`, `Timeout`, `DNS failed`, `SSL error`, `Connection refused`, …
- **Down sites listed first**, so problems are never buried
- **Notifications** when a site goes down and when it recovers
- **Add, edit, remove** sites right from the menu bar panel
- **Configurable interval** — every 30 s, 1 min, 5 min or 15 min
- **Launch at login**
- **Update check** — tells you when a new release is published, with steps to update
- **Plain `http://` supported** — handy for internal, staging or LAN services
- **Your data is a plain JSON file** you can back up, version or edit by hand

## Requirements

- macOS 13 Ventura or later (Apple Silicon or Intel)
- To build from source: Xcode **or** the Command Line Tools (`xcode-select --install`)

## Install

### Option A — Download a release

1. Grab `Upradar.zip` from the [Releases](https://github.com/medre/upradar/releases) page.
2. Unzip it and move `Upradar.app` to `/Applications`.
3. The app is not notarized by Apple, so the first launch needs one extra step:
   - Right-click `Upradar.app` → **Open** → **Open**, **or**
   - run `xattr -dr com.apple.quarantine /Applications/Upradar.app`

### Option B — Build from source (recommended)

```bash
git clone https://github.com/medre/upradar.git
cd upradar
./build.sh
mv Upradar.app /Applications/ && open /Applications/Upradar.app
```

Building it yourself avoids the Gatekeeper prompt entirely. See [docs/building.md](docs/building.md)
for universal builds and updating.

## Updating

Upradar checks GitHub for a new release at launch and twice a day, and notifies you once per
version. You can also open **About → Check for Updates** at any time.

- **Installed from a release:** download the new `Upradar.zip` from
  [Releases](https://github.com/medre/upradar/releases/latest), quit Upradar, replace the copy
  in `/Applications`, and open it again.
- **Built from source:** `git pull && ./build.sh`, then replace the copy in `/Applications`.

Your sites and settings are kept either way. Full steps: [docs/building.md](docs/building.md#update-to-a-newer-version).

The check is a single request to `api.github.com` that sends nothing but the app's name and
version. Untick **About → Check automatically** to turn it off.

## Quick start

1. Click the Upradar pulse icon in the menu bar.
2. Type a name (optional) and a URL — `example.com` is fine, `https://` is added for you.
3. Press **Return** or **+**. The site is checked immediately.
4. Allow notifications when macOS asks, so you hear about outages.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/empty-dark.png">
    <img src="docs/images/empty-light.png" width="432" alt="Upradar panel on first launch, with no sites yet and the Name and URL fields ready">
  </picture>
</p>

Full guide: [docs/usage.md](docs/usage.md)

## How "up" is decided

A site is **UP** when a `GET` request returns an HTTP status in the **200–399** range within
**10 seconds** (redirects are followed). Anything else — 4xx/5xx, timeout, DNS failure, TLS error,
refused connection — is **DOWN**. Details in [docs/how-it-works.md](docs/how-it-works.md).

## Where your data lives

| What | Location |
|------|----------|
| Monitored sites | `~/Library/Application Support/Upradar/sites.json` |
| Check interval | `UserDefaults` domain `io.github.medre.upradar` |

The sites file sits outside the app bundle, so updating or reinstalling Upradar never touches it.

## Documentation

- [Usage guide](docs/usage.md)
- [Building & updating](docs/building.md)
- [How it works](docs/how-it-works.md)
- [Troubleshooting & FAQ](docs/troubleshooting.md)

## Contributing

Issues and pull requests are welcome. The whole app is
[`Sources/Upradar.swift`](Sources/Upradar.swift) — run `./build.sh` to test your change.
Please keep it dependency-free and small.

## License

[MIT](LICENSE) © 2026 medre
