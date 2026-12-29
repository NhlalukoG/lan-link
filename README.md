# LanLink

How to connect to a Linux machine from Android on the same WiFi.

LanLink runs a TLS daemon on the Linux machine. The phone discovers that machine, signs in with the real Linux username and password, then browses `~`, transfers files, and opens a terminal. The file root defaults to `~`. This is a LAN tool. Do not publish port `8743` to the internet.

Product page: https://nhlalukog.github.io/lan-link/  
Packages: https://github.com/NhlalukoG/lan-link/releases/latest

## Download v1.2.0

| Package | File |
|---|---|
| Linux amd64 | [`lan-link_1.2.0_amd64.deb`](https://github.com/NhlalukoG/lan-link/releases/download/v1.2.0/lan-link_1.2.0_amd64.deb) |
| Android | [`lan-link-1.2.0.apk`](https://github.com/NhlalukoG/lan-link/releases/download/v1.2.0/lan-link-1.2.0.apk) |

```bash
sudo dpkg -i lan-link_1.2.0_amd64.deb
lan-link setup
lan-link-gui
```

Then install the APK on the phone, join the same WiFi, pick the machine or type `IP:8743`, and sign in.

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
docs/                 product page
systemd/              user unit template
packaging/            .deb builder, desktop file, icons
FEATURES.md           shipped vs next, used when cutting a release
```

## Install from source

```bash
./packaging/build-deb.sh
sudo dpkg -i dist/lan-link_*_amd64.deb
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

## Android from source

```bash
cd app
flutter build apk --release
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

The app probes the last host and LAN discovery. Confirm the cert fingerprint if it is new, then log in. Downloads go to the public Downloads folder, so the system file browser can open them.

## Android updates

```bash
cd app && flutter build apk --release
../lan-link publish-apk build/app/outputs/flutter-apk/app-release.apk --notes "What changed"
```

`GET /api/updates/latest` is unauthenticated on the LAN so a phone can pull a newer APK after it finds the host. The client caches the APK and shows a progress bar before the installer.

## Tests

```bash
PYTHONPATH=daemon python3 -m unittest discover -s daemon/tests -v
cd app && flutter test
```

## Next versions

See [FEATURES.md](FEATURES.md) for the shipped list and the work queued for later releases.

## License

MIT. Bundled Inter and JetBrains Mono stay under the SIL Open Font License. See `LICENSE` and `NOTICE`.
