# Usage guide

## The menu bar icon

| Icon | Meaning |
|------|---------|
| Upradar pulse mark | Every site is UP (or no sites added yet) |
| ⚠ warning triangle | At least one site is DOWN |
| ◌ dashed circle | Some sites haven't been checked yet |

Click the icon to open the panel. The header shows a summary such as `6/7 up`.

## Adding a site

At the bottom of the panel:

- **Name** — optional. If left empty, the host name is used (e.g. `api.example.com`).
- **URL** — the address to check. If you omit the scheme, `https://` is added.
  You can include a path, e.g. `https://api.example.com/health`.

Press **Return** or click **+**. The new site is checked right away.

> **Tip:** point Upradar at a dedicated health endpoint (`/health`, `/status`, `/up`) rather than
> a heavy home page. It's faster and better reflects whether the app itself is working.

## Reading a row

Each row shows:

- a **colored dot** — green (UP), red (DOWN), gray (not checked yet); a small spinner while checking
- the **name** and **URL**
- on the right: **status code and response time** (e.g. `200 · 142 ms`) or the **failure reason**,
  plus **how long ago** it was checked

Hover over a row to see the full status as a tooltip.

## Ordering

Sites are grouped **DOWN → not checked → UP**. Within each group they keep the order you added
them. When a site changes state it moves to the matching group automatically.

## Response headers

Click the ⓘ **details** button at the right of a row (or right-click → **Show Response Headers**)
to expand the headers from that site's most recent response. They refresh on every check, and the
copy button puts all of them on the clipboard. Click ⓘ again to collapse.

- Headers come from the final response, after any redirects.
- A failing site that still answered (for example `HTTP 502`) shows its headers too; a timeout or
  DNS failure has none.
- Headers are kept in memory only — they are never written to disk and are gone when you quit.

## Editing and removing

Hover over a row to reveal its other buttons:

- ✏️ **Edit** — change the name and/or URL in place. **Return** or **Save** applies; **Cancel**
  discards. Changing the URL triggers an immediate re-check.
- 🧭 **Open** — opens the URL in your default browser.
- 🗑 **Remove** — deletes the site.

The same actions (plus **Check Now** for a single site) are available from the **right-click** menu.

## Check interval

Use the **Every** menu to choose 30 s, 1 min, 5 min or 15 min. All sites are checked in parallel
on each tick. **Check now** runs an immediate check of every site.

## About

Click **About** at the bottom of the panel (or the app icon in the header) to see the version,
a short description and links to the GitHub repository, issue tracker and license. **Done**, or a
click outside the card, closes it.

## Updates

Upradar asks GitHub for the latest release when it starts and twice a day after that.

- When a newer version exists you get one notification for it (clicking it opens the release
  page), and an **Update x.y.z** badge appears in the panel header.
- **About → Check for Updates** checks immediately and shows the result: up to date, a new
  version with the steps to install it, or the reason the check failed.
- Untick **About → Check automatically** to stop the background checks. The manual button keeps
  working.

Upradar never downloads or installs anything by itself. See
[Update to a newer version](building.md#update-to-a-newer-version) for the steps.

## Notifications

On first launch macOS asks for permission to show notifications — allow it. You'll receive:

- 🔴 **"<name> is DOWN"** with the reason, when a site goes from UP/unknown to DOWN
- 🟢 **"<name> is back UP"**, when a DOWN site recovers

You will not get repeated notifications while a site stays down.
Manage them in **System Settings → Notifications → Upradar**.

## Launch at login

Tick **Launch at login** in the panel. For this to work reliably, the app should live in
`/Applications`. You can also manage it in **System Settings → General → Login Items**.

## Backing up or moving your list

Your sites are stored in:

```
~/Library/Application Support/Upradar/sites.json
```

Copy this file to back up or move your list to another Mac. You can also edit it by hand —
**quit Upradar first**, otherwise your edits will be overwritten. Format:

```json
[
  {
    "id" : "6F1C2B0E-6B4C-4A55-9E0B-1F2D3C4B5A69",
    "name" : "Production API",
    "url" : "https://api.example.com/health"
  }
]
```

`id` must be a unique UUID (generate one with `uuidgen`).

## Quitting

Click **Quit** in the panel.
