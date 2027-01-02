# RackTray — Homelab & Media Pipeline HUD

A native macOS Tahoe-style menu bar application built with **Swift 6** and **SwiftUI** for monitoring your Proxmox VE homelab, multi-instance Automatic Ripping Machine (ARM) / **Engram** / HandBrake media pipeline, and safe one-way folder backup profiles.

> **[Download Latest Release](https://github.com/LoganTCP/RackTray/releases/latest)** · **[Read the Wiki](https://github.com/LoganTCP/RackTray/wiki)** · **[Roadmap](https://github.com/LoganTCP/RackTray/wiki/Roadmap)** · **[MIT License](LICENSE)**

<p align="center">
  <img src="docs/assets/racktray-hud-preview.png" alt="RackTray macOS Menu Bar HUD Preview" width="480" />
</p>

---

## Features
- **Proxmox VE Multi-Node Status & Controls:** Switch across cluster nodes, monitor live CPU & RAM gauges, watched LXC container status pills (**Jellyfin**, **Nginx**, **Portainer**, customizable + expandable all-container view), and ZFS pool health with active resilver/scrub progress and vdev error reporting. Includes one-click Web GUI access, opt-in **LXC Start / Stop / Restart** (`VM.PowerMgmt`) and **Node Shutdown / Restart** (`Sys.PowerMgmt`) controls, host-scoped self-signed TLS support, and adaptive **Offline** overlays that dim stale telemetry and reset the menu bar badge when unreachable.
- **Multi-Instance ARM, Engram & HandBrake Media Pipeline:** Monitor **multiple ARM rippers**, **multiple [Engram](https://github.com/Jsakkos/engram) instances** (via HTTP API `/api/jobs` + `/titles`, SSH/Docker, or Loguru log file — showing stage, progress, speed, ETA, **current TV episode & remaining episodes count**, plus amber **Review Needed** badges & notifications), and **multiple HandBrake servers/containers** (e.g., dedicated Movies & TV Shows Docker containers on the same SSH host via **SSH / Docker**, **HTTP Endpoint**, or **Log File**) with live video encode & **`abcde` Audio CD** progress, compact multi-instance sub-rows, per-instance Web GUI links, Test Connection buttons, adaptive **Offline** overlays, and native macOS notifications. *(Engram HTTP note: enable **Engram → Settings → Preferences → Network Access → Allow Access From Other Devices on My Network (LAN)** to prevent connection timeouts.)*
- **Multiple One-Way & Scheduled Folder Backup Profiles (`rsync`):** Configure one or more independent one-way `rsync -avh --progress` backup profiles to SSH or mounted SMB targets (strictly **without `--delete`**) with per-profile schedules (hourly/daily/weekly), optional **missed-schedule catch-up on wake / launch**, explicit **`•••` → Clean Up Server Copy…** one-time `--delete --delete-excluded` pass (with confirmation), per-profile **`--exclude` patterns** (plus **macOS Home Defaults**), automatic trouble-file detection with one-click **Exclude & Retry**, stacked **Total + Current File progress bars**, throughput, ETA, cancellation, collapsible log drawer, and quick Finder / already-mounted-aware **Mount & Open SMB Share** shortcuts.
- **Quick Shortcuts Bar (Web & SMB Shares):** Pin up to **10** glass icon tiles at the top of the HUD for both **HTTP(S) web apps** (with automatic favicons, SF Symbols, or custom images) and **SMB network servers** (instant Finder opening for already-mounted shares, silent native Keychain `NetFS` mounting, and per-server predefined share dropdowns with automatic space percent-encoding).
- **Native macOS Drill-Down Settings & Automatic Updates:** Clean category-based macOS Settings window with macOS General-style drill-down navigation (`›` + `‹ Back` breadcrumbs), instant **Settings Search**, per-module show/hide switches, **Updates** section (checks GitHub Releases on start, SHA-256 verified DMG install + relaunch, optional auto-install, and **Help → Check for Updates…**), **About** page, **6 built-in themes + Custom color scheme**, **9 menu bar icons**, Light/Dark/System appearance, and a **First-Time Setup Wizard**.
- **Built-In Desktop Glass Widget (Relative Display Positioning):** Pin a translucent Small, Medium, or Large Tahoe Glass widget directly to your desktop wallpaper (or float above windows) for real-time Proxmox, LXC, ZFS, ARM, Engram, and HandBrake stats—using normalized relative coordinates that adapt automatically between MacBook screens and external 4K monitors.
- **Update-Safe Config & Keychain Storage:** Non-sensitive preferences persist in `~/Library/Application Support/RackTray/config.json` (surviving app updates and reinstalls), while API secrets stay securely in **macOS Keychain**. Includes a built-in **Start at Login** checkbox and **Demo Mode** toggle.

---

## Installation (macOS `.dmg` — Recommended)

RackTray is distributed as a **Universal macOS app** supporting both **Apple Silicon (`arm64`)** and **Intel (`x86_64`)** Macs running **macOS 15 (Sequoia) or later** (with native Liquid Glass styling on macOS 26 Tahoe+).

1. Download the latest **`RackTray-vX.Y.Z-macos-universal.dmg`** from the **[Releases page](https://github.com/LoganTCP/RackTray/releases/latest)**.
2. Double-click the `.dmg` file and **drag `RackTray.app` into `Applications`**.
3. Launch **`RackTray.app`** — a server rack icon will appear in your macOS menu bar (no Dock icon).
   - *First-launch Gatekeeper note:* Because RackTray is ad-hoc signed rather than Apple Developer notarized, macOS may warn you on first launch. Right-click **`RackTray.app`** → **Open**, or click **Open Anyway** under **System Settings → Privacy & Security**.
4. On first launch, the **Setup Wizard** walks you through picking a theme, menu bar icon, and connecting only the modules you use (skipped modules are hidden automatically). You can also open Settings anytime via the **Gear** button or enable **Demo Mode** to preview immediately.

---

## Documentation & Wiki

Check out the **[RackTray Wiki](https://github.com/LoganTCP/RackTray/wiki)** for step-by-step setup guides for every setting and integration:

- **[Getting Started](https://github.com/LoganTCP/RackTray/wiki/Getting-Started)** — First-Time Setup Wizard, Menu Bar indicators, Demo Mode, resizable popover, and Start at Login
- **[Themes & Desktop Widget](https://github.com/LoganTCP/RackTray/wiki/Themes-and-Desktop-Widget)** — 6 theme presets, custom `config.json` color overrides, 9 menu bar icons, Light/Dark/System appearance, and the Desktop Glass Widget
- **[Proxmox VE Setup](https://github.com/LoganTCP/RackTray/wiki/Proxmox-VE-Setup)** — Creating an API Token, `PVEAuditor` permissions, self-signed TLS, LXC pills, and ZFS monitoring
- **[Disc Ripper (ARM) Setup](https://github.com/LoganTCP/RackTray/wiki/Disc-Ripper-ARM-Setup)** — Connecting one or more ARM JSON endpoints or log files
- **[Engram Setup](https://github.com/LoganTCP/RackTray/wiki/Engram-Setup)** — Connecting one or more `Jsakkos/engram` instances via HTTP API, SSH/Docker, or Log File (including LAN Network Access setup)
- **[Separate HandBrake Server](https://github.com/LoganTCP/RackTray/wiki/Separate-HandBrake-Server)** — Monitoring one or more HandBrake servers/Docker containers via SSH/Docker, HTTP, or Log File
- **[One-Way Folder Backup (`rsync`)](https://github.com/LoganTCP/RackTray/wiki/One-Way-Folder-Backup)** — Safe one-way SSH & SMB backups without `--delete`
- **[Notifications & Security](https://github.com/LoganTCP/RackTray/wiki/Notifications-and-Security)** — External `config.json`, Keychain storage, TLS scoping, and macOS Notification Center behavior

---

## Build from Source (For Developers)

No Xcode project is required—RackTray builds and runs cleanly with **Swift Package Manager** using either Xcode or standalone Apple Command Line Tools (`xcode-select --install`).

### Requirements
- macOS 15+
- Swift 6.0+ toolchain

### Run & Test Locally
```bash
git clone https://github.com/LoganTCP/RackTray.git
cd RackTray

# Run directly from the terminal (menu bar only, no Dock icon)
swift run

# Run the unit test suite (Proxmox decoding, ARM/HandBrake parsing, rsync safety, config migration)
swift test
```

### Build a Universal `.app` Bundle & Drag-and-Drop `.dmg`
To compile an optimized Universal (`arm64` + `x86_64`) `RackTray.app` with its custom icon and drag-and-drop `.dmg` installer:

```bash
./scripts/bundle-app.sh 1.7.0
open dist/RackTray-v1.7.0-macos-universal.dmg
```

---

## License

RackTray is released under the **[MIT License](LICENSE)**.

*Built with Swift, SwiftUI, and AI-assisted development using Google Antigravity / Gemini.*
