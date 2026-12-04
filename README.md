# RackTray — Homelab & Media Ripper HUD

A native macOS Tahoe-style menu bar application built with **Swift 6** and **SwiftUI** for monitoring your Proxmox VE homelab, Automatic Ripping Machine (ARM) / HandBrake media pipeline, and safe one-way `rsync` backups.

> **[Download Latest Release](https://github.com/LoganTCP/RackTray/releases/latest)** · **[Read the Wiki](https://github.com/LoganTCP/RackTray/wiki)** · **[Roadmap](https://github.com/LoganTCP/RackTray/wiki/Roadmap)** · **[MIT License](LICENSE)**

---

## Features
- **Proxmox VE Node Status:** Live CPU & RAM gauges, watched LXC container status pills (**Jellyfin**, **Nginx**, **Portainer**, customizable + expandable all-container view), and ZFS pool health with active resilver/scrub progress and vdev error reporting. Supports host-scoped self-signed TLS certificates.
- **ARM & Separate HandBrake Monitoring:** Monitor a combined ARM/HandBrake host **or** split your pipeline—for example, ARM on a Raspberry Pi plus a dedicated HandBrake Docker container (`jlesage/handbrake`) on Proxmox via **SSH / Docker**, **HTTP Endpoint**, or **Log File**—with independent native macOS completion notifications.
- **Safe One-Way Music / Project Offload (`rsync`):** One-click `rsync -avh --progress` backup to an SSH or mounted SMB target (strictly **without `--delete`**) with live per-file progress, throughput, ETA, cancellation, and a collapsible log drawer.
- **Secure Storage & Demo Mode:** Stores API secrets in **macOS Keychain** (`Security.framework`) and preferences in `UserDefaults`. Includes a built-in **Demo Mode** toggle so you can preview the HUD before connecting your servers.

---

## Installation (macOS `.app` — Recommended)

RackTray is distributed as a **Universal macOS app** supporting both **Apple Silicon (`arm64`)** and **Intel (`x86_64`)** Macs running **macOS 15 (Sequoia) or later** (with native Liquid Glass styling on macOS 26 Tahoe+).

1. Download the latest **`RackTray-vX.Y.Z-macos-universal.zip`** from the **[Releases page](https://github.com/LoganTCP/RackTray/releases/latest)**.
2. Double-click the downloaded `.zip` file to extract **`RackTray.app`**.
3. Drag **`RackTray.app`** into your **`/Applications`** folder.
4. Launch **`RackTray.app`** — a server rack icon will appear in your macOS menu bar (no Dock icon).
   - *First-launch Gatekeeper note:* Because RackTray is ad-hoc signed rather than Apple Developer notarized, macOS may warn you on first launch. Right-click **`RackTray.app`** → **Open**, or click **Open Anyway** under **System Settings → Privacy & Security**.
5. Click the menu bar icon → hit the **Gear** button to enter your server details (or flip **Demo Mode** on to explore the UI immediately).

> Want RackTray to launch automatically? Add `RackTray.app` under **System Settings → General → Login Items & Extensions → Open at Login**.

---

## Documentation & Wiki

Check out the **[RackTray Wiki](https://github.com/LoganTCP/RackTray/wiki)** for step-by-step setup guides for every setting and integration:

- **[Getting Started](https://github.com/LoganTCP/RackTray/wiki/Getting-Started)** — First launch, Menu Bar indicators, Demo Mode, and Login Items
- **[Proxmox VE Setup](https://github.com/LoganTCP/RackTray/wiki/Proxmox-VE-Setup)** — Creating an API Token, `PVEAuditor` permissions, self-signed TLS, LXC pills, and ZFS monitoring
- **[Disc Ripper (ARM) Setup](https://github.com/LoganTCP/RackTray/wiki/Disc-Ripper-ARM-Setup)** — Connecting ARM JSON endpoints or log files
- **[Separate HandBrake Server](https://github.com/LoganTCP/RackTray/wiki/Separate-HandBrake-Server)** — Monitoring a dedicated Docker/Proxmox HandBrake server via SSH/Docker, HTTP, or Log File
- **[Music / Project Offload (`rsync`)](https://github.com/LoganTCP/RackTray/wiki/Music-Project-Offload)** — Safe one-way SSH & SMB backups without `--delete`
- **[Notifications & Security](https://github.com/LoganTCP/RackTray/wiki/Notifications-and-Security)** — Keychain storage, TLS scoping, and macOS Notification Center behavior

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

# Run the unit test suite (Proxmox decoding, ARM/HandBrake parsing, rsync safety)
swift test
```

### Build a Universal `.app` Bundle & Release Archive
To compile an optimized Universal (`arm64` + `x86_64`) `RackTray.app` with its custom icon, `Info.plist`, and release `.zip` + `.sha256`:

```bash
./scripts/bundle-app.sh 1.1.1
open dist/RackTray.app
```

---

## Roadmap

Planned improvements tracked on the **[Roadmap Wiki page](https://github.com/LoganTCP/RackTray/wiki/Roadmap)**:
- **Drag-and-drop `.dmg` installer** with a custom graphic background and install arrow (replacing `.zip` downloads)
- **Per-module visibility toggles** in Settings to show/hide Proxmox VE, ARM Ripper, HandBrake Server, or Offload individually
- **Built-in "Start at Login" checkbox** in Settings (`SMAppService.mainApp`)

---

## License

RackTray is released under the **[MIT License](LICENSE)**.
