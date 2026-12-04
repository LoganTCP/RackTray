# Separate HandBrake Server

If your media pipeline splits ripping and encoding across two machines—for example, **ARM on a Raspberry Pi** and **HandBrake in a Docker container (like `jlesage/handbrake`) on Proxmox**—RackTray can monitor both independently side-by-side.

> If ARM and HandBrake run on the **same** server, simply leave **Use separate HandBrake server** turned **OFF**.

## Enabling Split Mode

1. Open RackTray → **Settings** → **Disc Ripper**.
2. Toggle **Use separate HandBrake server (e.g. Docker on Proxmox)** **ON**.
3. Choose one of the three connection methods below.

---

## Method 1: SSH / Docker *(Recommended for Proxmox Docker Containers)*

RackTray connects non-interactively over SSH (`ssh -o BatchMode=yes -o ConnectTimeout=5`) to read `docker logs --tail 250 <container>` (or tail a specific log file on the server), requiring zero extra web services on your host.

### 1. Set up passwordless SSH from your Mac
If you don't already have an SSH key:
```bash
ssh-keygen -t ed25519 -C "racktray-mac"
```
Press **Enter** through the prompts (leave passphrase empty so background polling works unattended).

Copy your public key to the VM or LXC running Docker:
```bash
ssh-copy-id -i ~/.ssh/id_ed25519.pub user@192.168.1.20
```

### 2. Verify non-interactive SSH + Docker access
1. Find your exact container name and save the host fingerprint to `~/.ssh/known_hosts`:
   ```bash
   ssh -i ~/.ssh/id_ed25519 user@192.168.1.20 "docker ps --format '{{.Names}}'"
   ```
   - If you see a Docker socket permission error and aren't connecting as `root`, add your user to the `docker` group on the Docker host:
     ```bash
     sudo usermod -aG docker $USER
     ```
2. Verify RackTray's exact non-interactive command works without prompting for a password (replace `handbrake` with your container name):
   ```bash
   ssh -o BatchMode=yes -o ConnectTimeout=5 -i ~/.ssh/id_ed25519 user@192.168.1.20 "docker logs --tail 250 'handbrake' 2>&1"
   ```

### 3. Configure in RackTray Settings
- **HandBrake Source:** `SSH / Docker`
- **Docker Host SSH:** `user@192.168.1.20`
- **SSH Port:** `22` *(or your custom SSH port)*
- **SSH Key:** `~/.ssh/id_ed25519` *(required if your key isn't loaded in the default SSH agent)*
- **Docker Container Name:** `handbrake` *(exact name from `docker ps`)*
- **Remote Log Path *(optional)*:** Leave **blank** to read `docker logs`, or enter a path like `/srv/handbrake/config/log/hb/conversion.log` to tail that file instead (useful if you don't want to grant the SSH user Docker group access).
- Click **Test HandBrake** → **Save Settings**.

### Built-in `jlesage/handbrake` Support
RackTray natively parses `jlesage/handbrake` log entries including:
- `[autovideoconverter] Starting conversion of '/watch/Movie.mkv'` *(extracts title & resets previous completed job state)*
- `Encoding: task 1 of 1, 64.25 % (142.3 fps, avg 138.1 fps, ETA 00h08m12s)`
- `[autovideoconverter] Conversion ended successfully.` *(triggers a native "RackTray — Encode Complete" notification)*

---

## Method 2: HTTP Endpoint

RackTray's **HTTP Endpoint** mode accepts **either JSON or plain-text HandBrake log output**. Because `jlesage/handbrake` serves a noVNC UI on port `5800` rather than a log API, you can expose your logs with either:

- **Option A — Static Nginx Container (serves `conversion.log`):**
  ```bash
  docker run -d --name handbrake-status --restart unless-stopped \
    -p 8099:80 \
    -v /srv/handbrake/config/log/hb:/usr/share/nginx/html:ro \
    nginx:alpine
  ```
  Then set **HandBrake Status Endpoint URL** to `http://192.168.1.20:8099/conversion.log`.

- **Option B — Tiny Python Server (reads `docker logs` on demand, supports `X-API-Key`):**
  Serve `docker logs --tail 250 handbrake` as `text/plain` on port `8099`, optionally checking the `X-API-Key` header (entered under **Optional API Key** in RackTray Settings, stored in Keychain).

---

## Method 3: Log File (Local or Mounted SMB)

If your Docker host shares HandBrake's `/config` directory over SMB/NFS:
1. Mount the share in Finder (e.g., `/Volumes/Docker/handbrake/log/hb/conversion.log`).
2. Select **Log File** in RackTray Settings → click **Browse…** → choose `conversion.log`.
3. Click **Test HandBrake** → **Save Settings**.

---
← [Disc Ripper (ARM) Setup](Disc-Ripper-ARM-Setup.md) · Next: [Music / Project Offload](Music-Project-Offload.md) →
