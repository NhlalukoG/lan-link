# LanLink

Same-WiFi access to a Linux machine from Android. The daemon and both clients live in this repo. The file root defaults to `~`.

The Linux side runs a TLS daemon on `:8743`. The phone logs in with the real Linux username and password, then browses `~`, edits text, transfers files, and opens a PTY. This is a LAN tool. Do not publish the port to the internet.

## Stack

| Piece | What it is |
|---|---|
| Daemon | Python 3 stdlib. TLS, PAM, path jail under `~`, streamed file I/O, WSS PTY |
| Discovery | UDP beacon `:8744`, probe replies, optional Avahi `_lanlink._tcp` |
| Linux GUI | Flutter. Starts the daemon, shows sessions, tray on/off |
| Android | Same Flutter tree. Session token, Downloads via MediaStore, LAN APK updates |
| Install | `.deb` → `/opt/lan-link`, user systemd unit, desktop entry |

Auth is the local account. After login the phone keeps a bearer token. The cert is pinned on first trust. Secrets under `~/.ssh`, `~/.aws`, `.env*`, key files, and similar stay denied.

No password, token, cert, or machine path is baked into the source. Runtime state lives in `~/.config/lan-link/`.

## Layout

```
lan-link              CLI: serve / setup / status / publish-apk
daemon/               Python server
app/                  Flutter Linux + Android
systemd/              user unit template
packaging/            .deb builder, desktop file, icons
```

## Install the .deb

```bash
./packaging/build-deb.sh
sudo dpkg -i dist/lan-link_*_amd64.deb
```

Then:

```bash
lan-link setup
lan-link-gui
```

`setup` writes `~/.config/lan-link/`, a local cert, and the user unit. If UFW or firewalld is up, it asks for admin and allows TCP `8743`. The served tree is the current user's home unless `LANLINK_HOME` is set.

`flutter` must be on `PATH`, or set `FLUTTER_ROOT`.

## Tray

The Linux GUI puts an icon in the top bar. Hover for the tooltip (`LanLink is on` / `off`). Open the menu and use **Turn on** / **Turn off**. Closing the window hides it; Quit from the tray exits.

GNOME needs the AppIndicator extension. Ubuntu ships it enabled.

## From the repo, without the .deb

Linux desktop build needs `clang`, `cmake`, `ninja-build`, `libgtk-3-dev`, `libx11-dev`, `libxi-dev`.

```bash
./lan-link setup --dry-run
./lan-link setup
./lan-link serve

cd app
flutter run -d linux
```

Default URL: `https://<lan-ip>:8743`

## Android

```bash
cd app
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

The app probes the last host and LAN discovery. Confirm the cert fingerprint if it is new, then log in. Downloads go to the public Downloads folder, so the system file browser can open them.

## Android updates

```bash
cd app && flutter build apk --debug
../lan-link publish-apk build/app/outputs/flutter-apk/app-debug.apk --notes "What changed"
```

`GET /api/updates/latest` is unauthenticated on the LAN so a phone can pull a newer APK after it finds the host. The client caches the APK and shows a progress bar before the installer.

## Tests

```bash
PYTHONPATH=daemon python3 -m unittest discover -s daemon/tests -v
cd app && flutter test
```

## License

MIT. Bundled Inter and JetBrains Mono stay under the SIL Open Font License. See `LICENSE` and `NOTICE`.
