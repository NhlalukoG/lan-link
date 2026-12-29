# Project: LanLink

> **Agent rule:** Source of truth for the LAN Linux + Android remote-access app.
> Do not fold this into Host Panel, Home admin, or WorkspaceApp.

Last updated: 2026-12-29

| | |
|---|---|
| **Status** | 1.2.0 — public repo, packages, product page |
| **Path** | repo root |
| **Linux** | Flutter GUI + Python daemon on `:8743` |
| **Android** | Flutter client `dev.nhlaluko.lan_link` |
| **Auth** | Linux account via PAM; session token after login |
| **Root** | `~` |

## Purpose

Access this Linux machine from a phone on the same WiFi: browse and edit `~`,
transfer files, and open a terminal.

## Stack

| Layer | Choice |
|-------|--------|
| Linux GUI + Android | Flutter 3.x |
| Daemon | Python 3 stdlib, TLS, PAM, PTY |
| Discovery | mDNS `_lanlink._tcp` plus UDP beacon `:8744` |
| Linux package | `.deb` under `/opt/lan-link` |

## Run

```bash
./packaging/build-deb.sh
./lan-link setup --dry-run
./lan-link serve
cd app && flutter run -d linux
cd app && flutter build apk --debug
```

## Open / work items

| ID | Item | Status |
|----|------|--------|
| LL1 | Daemon: TLS, PAM, files, transfer, PTY | Done |
| LL2 | Setup / firewall allowlist | Done |
| LL3 | Flutter files, editor, terminal | Done |
| LL4 | Linux GUI daemon control | Done |
| LL5 | Android connect + session | Done |
| LL6 | Download progress, folder filter/sort, Downloads save | Done |
| LL7 | LAN discovery probe + APK update endpoint/cache | Done |
| LL8 | Top-bar tray on/off | Done |
| LL9 | Installable `.deb`, root defaults to `~` | Done |
| LL10 | Public repo, GitHub release packages, product page | Done |

## Agent rule

Update this file when LanLink status, APIs, or run commands change.
