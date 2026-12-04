# Music / Project Offload (`rsync`)

RackTray includes a one-click **Music / Project Offload** action that backs up a local folder on your Mac to a remote **SSH** server or **Mounted SMB** share using `rsync -avh --progress`.

> **Strict One-Way Safety Guarantee:** RackTray **never** passes `--delete`, `--del`, or `--remove-source-files`. Existing files on your remote destination are always preserved—even if you later delete local copies on your Mac to free up space.

## Setting Up Offload

Open RackTray → **Settings** → **Music / Project Offload**:

### 1. Local Source Folder
- Click **Choose…** to pick any local folder (e.g., `~/Music/Projects` or `~/Movies/Exports`), or type a path manually.
- RackTray preserves trailing-slash semantics (`<source>/`) so the *contents* of your source folder sync cleanly into the destination folder.

### 2. Choose Target Type

#### Option A: SSH Target
Ideal for syncing directly to a Proxmox host, TrueNAS, Unraid, or Linux NAS over SSH:
- **SSH Destination:** `user@host:/remote/path/` *(e.g., `logan@nas.local:/mnt/tank/music/`)*
- **SSH Port:** `22` *(or custom port)*
- **SSH Key *(optional)*:** Path to your private key (e.g., `~/.ssh/id_ed25519`). Make sure passwordless SSH key login works from your Mac (`ssh-copy-id`) since transfers run non-interactively.

#### Option B: Mounted SMB Target
Ideal for macOS Finder-mounted SMB/AFP/NFS volumes:
- Mount your share in Finder (`⌘K` → `smb://nas.local/Media`).
- **Mounted SMB Destination Folder:** Click **Choose…** and pick the folder under `/Volumes/...` (e.g., `/Volumes/Media/Music/`).
- Before starting, RackTray verifies that the `/Volumes/<Share>` mount exists so it will never accidentally write into an empty local `/Volumes` directory if the share isn't mounted.

### 3. Verify the Command Preview
Check the **COMMAND PREVIEW (STRICT ONE-WAY)** box at the bottom of the Offload settings card—it shows the exact `rsync -avh --progress ...` command RackTray will execute.

Click **Save Settings**.

## Running & Monitoring Transfers

1. On the HUD Dashboard, click **Offload** to begin transferring.
2. While running, RackTray streams live `openrsync` progress right inside the popover:
   - Current file name being copied
   - Per-file progress bar & bytes transferred
   - Instantaneous transfer speed (e.g., `48.20MB/s`) and ETA
   - Running count of files transferred
   - Click **Log** to toggle a collapsible live output drawer of recent `rsync` lines
3. Click **Stop** anytime to safely cancel (`SIGTERM`) an in-progress transfer.
4. When finished, RackTray shows the transfer summary + timestamp and (if enabled) fires a native macOS completion notification.

---
← [Separate HandBrake Server](Separate-HandBrake-Server.md) · Next: [Notifications & Security](Notifications-and-Security.md) →
