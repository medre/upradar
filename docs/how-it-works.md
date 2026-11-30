# How it works

## Checks

For each site, Upradar sends an HTTP `GET` request:

- **Timeout:** 10 s per request (15 s total, including redirects)
- **Redirects:** followed automatically
- **Caching:** disabled (ephemeral session, `reloadIgnoringLocalAndRemoteCacheData`)
- **User-Agent:** `Upradar/1.0 (macOS uptime monitor)` — useful if you want to filter these
  requests out of your access logs or analytics

The result is classified as:

| Outcome | Status |
|---------|--------|
| HTTP 200–399 | **UP** — shows code and response time |
| HTTP 400–599 | **DOWN** — `HTTP <code>` |
| Request timed out | **DOWN** — `Timeout` |
| Host not found | **DOWN** — `DNS failed` |
| Port closed / refused | **DOWN** — `Connection refused` |
| TLS/certificate problem | **DOWN** — `SSL error` |
| Mac is offline | **DOWN** — `No internet` |
| Malformed URL | **DOWN** — `Invalid URL` |

Response time is measured from sending the request to receiving the response headers. The body
is not downloaded, so a large or endless response costs nothing.

Only `http://` and `https://` URLs are checked or opened; any other scheme in `sites.json` is
reported as `Invalid URL`.

> **Note:** an expired or invalid certificate counts as DOWN — that's deliberate, because your
> visitors would see an error too.

## Scheduling

A repeating timer fires at the chosen interval and checks **all sites in parallel** (a Swift
`TaskGroup`). If a previous round is still running, the new tick is skipped, so slow sites can't
pile up requests. Adding a site, or changing its URL, triggers an immediate check of just that
site.

## Notifications

A notification is sent only on a **state transition**:

- anything → DOWN: "is DOWN"
- DOWN → UP: "is back UP"

Notifications show only the site's host (and port), never the full URL, so credentials or tokens
in a URL do not appear on the lock screen.

The first check after launch counts as a transition from "unknown", so a site that is already
down at startup notifies once; a site that is up at startup does not.

## Storage

- Sites: `~/Library/Application Support/Upradar/sites.json`, written atomically on every change.
- Check interval: `UserDefaults` (`io.github.medre.upradar`, key `interval`).
- Upradar was previously called **Pulsebar**, and before that **WebStatus**. On first launch it
  copies sites and settings from the newest of those that has data —
  `~/Library/Application Support/Pulsebar/sites.json` and the `io.github.medre.pulsebar` defaults,
  or `~/Library/Application Support/WebStatus/sites.json` and the `com.local.webstatus` defaults.
  The old files are left in place.

Status history is not stored — it is rebuilt from the next check after launch.

## Architecture

Everything is in [`Sources/Upradar.swift`](../Sources/Upradar.swift):

| Type | Role |
|------|------|
| `Site` | A monitored site (`id`, `name`, `url`), `Codable` for storage |
| `Status` / `SiteState` | Latest result per site (UP/DOWN/unknown, last checked, in-progress flag) |
| `Monitor` | `@MainActor ObservableObject`: holds sites and states, runs the timer, performs checks, sends notifications, persists data |
| `ContentView` | The menu bar panel: list, add form, interval, launch-at-login, quit |
| `SiteRow` | One row, with inline edit mode and hover/context actions |
| `AppDelegate` | Lets notifications show as banners even though the app is menu bar only |
| `UpradarApp` | Entry point: a SwiftUI `MenuBarExtra` with `.window` style |

Frameworks used: SwiftUI, AppKit, Foundation (`URLSession`), UserNotifications,
ServiceManagement (`SMAppService` for launch at login). Nothing else.

## Privacy

Upradar only contacts the URLs you add. It sends no analytics and makes no other network
requests.
