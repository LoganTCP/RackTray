# Proxmon — Homelab & Media Ripper HUD

A native macOS menu bar application built with **Swift 6** and **SwiftUI** via **Swift Package Manager** (no Xcode project required).

## Features
- **Proxmox VE Node Status:** Connects via API Token (`PVEAPIToken`) with optional host-scoped self-signed TLS certificate support. Displays live CPU/RAM rings, watched LXC container pills (**Jellyfin**, **Nginx**, **Portainer**, customizable) plus expandable all-container view, and ZFS pool health with active resilver/scrub progress and vdev error indicators.
- **Disc Ripper & Separate HandBrake Server Monitor:** Polls an Automatic Ripping Machine (ARM) JSON endpoint (`/json?mode=joblist`) or log file, plus an optional **separate HandBrake server** (e.g. `jlesage/handbrake` Docker container on Proxmox) via **SSH / Docker logs**, **HTTP endpoint**, or **mounted log file**. Fires independent native macOS notifications when rips and encodes complete.
- **One-Way Music/Project Offload (`rsync`):** Runs `rsync -avh --progress` (strictly **without `--delete`**) to a configurable SSH or mounted SMB destination, streaming live per-file progress, throughput, ETA, and an optional collapsible log drawer.
- **Secure Settings:** Stores API token secrets in **macOS Keychain** (`Security.framework`) and non-sensitive configuration in `UserDefaults`. Includes a built-in **Demo Mode** toggle to preview the HUD immediately.

## Quick Start

```bash
# Run directly from the terminal (menu bar only, no Dock icon)
swift run

# Run the unit test suite (Proxmox decoding, ARM/HandBrake parsing, rsync no-delete safety)
swift test
```

## Optional: Package as `Proxmon.app`

When launched via bare `swift run`, Proxmon safely delivers native notifications through a macOS AppleScript fallback (because `UNUserNotificationCenter` requires an `.app` bundle proxy). To create a standalone `Proxmon.app` with an icon, full `UNUserNotificationCenter` identity, and Login Item support:

```bash
./scripts/bundle-app.sh
open dist/Proxmon.app
# Optional: install to Applications
cp -R dist/Proxmon.app /Applications/
```

## Proxmox API Token Permissions

Create a read-only API token in Proxmox VE (`Datacenter → Permissions → API Tokens`) with `PVEAuditor` (or `Sys.Audit` + `VM.Audit` + `Datastore.Audit`) on `/`, then enter:
- **Host URL:** `https://<proxmox-ip>:8006`
- **API Token ID:** `user@pam!tokenid`
- **API Token Secret:** `<uuid-secret>` (stored in macOS Keychain)
