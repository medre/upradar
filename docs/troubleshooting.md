# Troubleshooting & FAQ

### "Upradar can't be opened because Apple cannot check it for malicious software"

Release builds aren't notarized. Either right-click the app → **Open** → **Open**, or run:

```bash
xattr -dr com.apple.quarantine /Applications/Upradar.app
```

Building from source with `./build.sh` avoids this.

### I don't see the icon in the menu bar

- On MacBooks with a notch, the menu bar may be full and the icon hidden behind the notch.
  Remove some menu bar items or use a menu bar manager.
- Make sure the app is running: `pgrep -l Upradar`.

### I'm not getting notifications

- **System Settings → Notifications → Upradar** → make sure **Allow notifications** is on.
- Check that Focus / Do Not Disturb isn't on.
- You only get notified when a site *changes* state, not on every check.

### "Launch at login" won't stay on

Move the app to `/Applications` first, then toggle it again. You can also check
**System Settings → General → Login Items**.

### A site shows DOWN but it opens fine in my browser

- **`HTTP 403` / `HTTP 429`** — the server or a WAF (Cloudflare, etc.) may be blocking automated
  requests. Allow the User-Agent `Upradar/1.0`, or point Upradar at a health endpoint.
- **`SSL error`** — the certificate may be expired, self-signed or missing an intermediate. Your
  browser may have cached an exception.
- **`DNS failed` / `Connection refused`** on an internal host — make sure your VPN is connected.
- **`Timeout`** — the page takes longer than 10 s. Use a lighter endpoint.

### My site list is empty after an update

Upradar keeps the list in `~/Library/Application Support/Upradar/sites.json`. Check that it
exists:

```bash
cat ~/Library/Application\ Support/Upradar/sites.json
```

If you used the app back when it was called **Pulsebar** or **WebStatus**, the first launch of
Upradar imports that list automatically. Quit and delete the old `Pulsebar.app` / `WebStatus.app`
so you don't run both, and tick **Launch at login** again in Upradar.

### Can I check a non-HTTP service (database, SSH, ping)?

Not currently — only HTTP(S). Expose a small HTTP health endpoint for that service instead.

### How do I reset everything?

```bash
osascript -e 'quit app "Upradar"'
rm -rf ~/Library/Application\ Support/Upradar
defaults delete io.github.medre.upradar
```
