# RackTray Wiki

Welcome to the **RackTray** documentation! RackTray is a native macOS menu bar HUD for monitoring your Proxmox VE host, Automatic Ripping Machine (ARM) / HandBrake disc pipeline, and safe one-way `rsync` offloads.

## Guides

| Guide | What You'll Configure |
| --- | --- |
| **[Getting Started](Getting-Started.md)** | Installing `RackTray.app`, Gatekeeper first-launch, Demo Mode, menu bar icons, and poll intervals |
| **[Proxmox VE Setup](Proxmox-VE-Setup.md)** | Host URL, node auto-discovery, API Tokens (`PVEAuditor`), self-signed TLS, watched LXCs, and ZFS resilver status |
| **[Disc Ripper (ARM) Setup](Disc-Ripper-ARM-Setup.md)** | Polling ARM's JSON API or log file on a Raspberry Pi or homelab server |
| **[Separate HandBrake Server](Separate-HandBrake-Server.md)** | Connecting a separate HandBrake server (e.g., `jlesage/handbrake` Docker on Proxmox) via SSH/Docker, HTTP, or Log File |
| **[Music / Project Offload](Music-Project-Offload.md)** | Setting up safe one-way `rsync -avh --progress` backups (strictly without `--delete`) to SSH or SMB targets |
| **[Notifications & Security](Notifications-and-Security.md)** | macOS Keychain secret storage, scoped TLS trust, and Notification Center behavior |
| **[Roadmap](Roadmap.md)** | Planned upcoming features (`.dmg` installer, module show/hide toggles, Start at Login checkbox) |

## Quick Architecture Overview

RackTray runs quietly in your macOS menu bar (`LSUIElement = true`) and polls only the services you configure:

- **Proxmox VE** ← HTTPS REST API (`/api2/json/nodes/...`) with `PVEAPIToken`
- **ARM Ripper** ← HTTP JSON (`/json?mode=joblist`) or local/mounted log file
- **HandBrake Server *(optional)*** ← SSH `docker logs` / remote log tail, HTTP endpoint, or mounted log file
- **One-Way Offload** ← Local `/usr/bin/rsync -avh --progress` to SSH or `/Volumes/...` SMB mount (never passes `--delete`)
