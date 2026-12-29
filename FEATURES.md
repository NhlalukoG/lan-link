# LanLink features

Use this list when cutting a release. Move an item to **Shipped** only after the Android app, Linux app, or daemon actually has it. Keep unreleased work under **Next**.

Current release: **1.2.0**

## Shipped

### Android app
- Discover a Linux machine on the same WiFi, or type `IP:8743`
- Sign in with the real Linux username and password
- Pin the daemon cert on first trust and keep a session token
- Browse `~`, filter the current folder, sort the listing
- Download a file into the public Downloads folder, with progress
- Open a PTY terminal
- Pull a newer APK from the LAN daemon, with cache and progress

### Linux app
- Start and stop the daemon from the GUI
- Tray icon with on/off tooltip, Turn on / Turn off, Open, Quit
- Browse `~` on the local machine
- Host screen: addresses, fingerprint, sessions, revoke, publish APK
- `.deb` install under `/opt/lan-link`, file root defaults to `~`

### LanLink daemon
- TLS on `:8743`, PAM login, session tokens, login rate limit
- Path jail under `~` with a secret-path deny list
- Streamed file read/write and download
- WSS PTY
- UDP beacon `:8744` and optional mDNS `_lanlink._tcp`
- Unauthenticated LAN endpoints for the latest APK manifest and file

## Next

Ship these in later versions. Do not mark them done in a release note until the client and daemon both land.

### Android app
- Add download cancel and resume functionality
- Add a file upload functionality

### Linux app
- Directory banning feature
- Upload to feature

### LanLink
- Remote access where an individual can use their own private server for the CLI and the likes
- Screenshot feature
- Screen view feature
- Screen control

## Release checklist

1. Update this file: move finished items from **Next** to **Shipped**.
2. Bump `app/pubspec.yaml` and `daemon/lanlink/__init__.py`.
3. Add a `CHANGELOG.md` section for the new version.
4. Run daemon tests and `flutter test`.
5. Build `./packaging/build-deb.sh` and `flutter build apk --release`.
6. Tag `vX.Y.Z` and attach:
   - `lan-link_X.Y.Z_amd64.deb`
   - `lan-link-X.Y.Z.apk`
7. Point the product page download buttons at the new asset names.
8. If the daemon or Android update path changed, publish the APK on a test LAN host and confirm the phone sees it.
