# Disc Ripper (ARM) Setup

RackTray monitors **Automatic Ripping Machine (ARM)** or a combined ARM/HandBrake host using either an **HTTP JSON Endpoint** or a **Log File**, and sends a native macOS notification when a disc finishes.

> **Running HandBrake on a separate server?** (For example, ARM on a Raspberry Pi and HandBrake in Docker on Proxmox.) Set up ARM here first, then see **[Separate HandBrake Server](Separate-HandBrake-Server.md)**.

## Option 1: ARM JSON Endpoint *(Recommended)*

ARM exposes an active job list JSON endpoint out of the box on its web UI port (default `8080`).

1. Verify your ARM endpoint from your Mac's Terminal:
   ```bash
   curl "http://<arm-host-ip>:8080/json?mode=joblist"
   ```
   You should receive a JSON response (e.g. `{"success": true, "results": {...}}`).
2. In RackTray → **Settings** → **Disc Ripper / ARM Ripper**:
   - Select **ARM Endpoint**.
   - **ARM JSON Endpoint URL:** `http://<arm-host-ip>:8080/json?mode=joblist`
   - **Optional API Key:** Only needed if you put ARM behind an authenticating reverse proxy (sent as both `Authorization: Bearer <key>` and `X-API-Key: <key>`, stored in macOS Keychain).
   - **Allow self-signed TLS:** Toggle **ON** if you reach ARM over HTTPS with a self-signed certificate.
   - **Notify on ARM disc rip completion:** Toggle **ON** to receive macOS notifications when a job finishes.
3. Click **Save Settings**.

### Supported JSON Fields
RackTray flexibly parses ARM dictionary-style (`results: { "0": {...} }`), array-style (`results: [...]` or `jobs: [...]`), and single-object JSON payloads, extracting:
- `title` / `title_auto` / `label` / `name`
- `disctype` / `video_type` (`DVD`, `BLU-RAY`, `CD`)
- `status` & `stage` (`identifying`, `ripping`, `transcoding`, `waiting`, `completed`, `failed`)
- `progress` / `progress_round` / `percent`
- `fps` and `eta` / `time_remaining`

## Option 2: Local or Mounted Log File

If you prefer not to use ARM's HTTP API—or if you run standalone MakeMKV / HandBrakeCLI writing to a shared SMB/NFS folder:

1. Mount the share on your Mac (e.g., `/Volumes/ARM/logs/`).
2. In RackTray → **Settings** → **Disc Ripper / ARM Ripper**:
   - Select **Log File**.
   - Click **Browse…** to select the active ARM or HandBrake log file (e.g. `/Volumes/ARM/logs/arm.log`).
3. Click **Save Settings**.

RackTray reads only the last 64 KB tail of the log on each poll for minimal CPU/network overhead, parsing MakeMKV `PRGV:` rip percentages, HandBrake `Encoding: task ... % (... fps, ETA ...)`, and completion markers (`Encode done!`, `Ripping complete`, `ARM processing complete`).

## Completion Alerts

RackTray tracks job state transitions across polls and fires a macOS notification once when:
- An active job transitions to `completed`, **or**
- An active job finishes and leaves ARM's active `joblist`.

Click **Test Notification** in Settings anytime to verify alerts are working.

---
← [Proxmox VE Setup](Proxmox-VE-Setup.md) · Next: [Separate HandBrake Server](Separate-HandBrake-Server.md) →
