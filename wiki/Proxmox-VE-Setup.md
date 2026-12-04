# Proxmox VE Setup

RackTray connects to your Proxmox VE server using a read-only **API Token** over HTTPS.

## Step 1: Gather Your Host URL & Node Name

1. Open your Proxmox VE web UI in a browser (typically `https://<proxmox-ip>:8006`).
2. **Host URL:** Copy the base URL including `:8006` (for example `https://192.168.1.10:8006` or `https://pve.local:8006`).
3. **Node Name *(optional)*:** Note the server name directly under **Datacenter** in the left sidebar (commonly `pve`). You can leave this blank in RackTray to auto-detect your primary online node.

## Step 2: Create an API Token in Proxmox VE

1. In the Proxmox sidebar, click **Datacenter**.
2. Expand **Permissions** → click **API Tokens**.
3. Click **Add** and fill in:
   - **User:** Select your user (e.g., `root@pam` or a dedicated monitoring user).
   - **Token ID:** A short label such as `racktray`.
   - **Privilege Separation:**
     - **Least-Privilege *(recommended)*:** Leave **Privilege Separation** **checked**, then grant the token read-only access in Step 3 below.
     - **Quick LAN Setup:** Uncheck **Privilege Separation** so the token inherits your user's permissions directly.
4. Click **Add** and **immediately copy both values** from the popup *(Proxmox only shows the Secret once)*:
   - **Token ID:** `root@pam!racktray`
   - **Secret:** UUID string like `a1b2c3d4-e5f6-7890-abcd-ef1234567890`

## Step 3: Assign Read-Only Permissions *(if Privilege Separation is checked)*

1. Go to **Datacenter → Permissions**.
2. Click **Add → API Token Permission**.
3. Configure:
   - **Path:** `/`
   - **API Token:** Select `root@pam!racktray`
   - **Role:** `PVEAuditor` *(read-only access to CPU/RAM, LXC containers, and ZFS pool status)*
   - **Propagate:** Checked
4. Click **Add**.

## Step 4: Enter Credentials in RackTray Settings

1. Open RackTray → **Settings** → **Proxmox VE**.
2. Fill in:
   - **Host URL:** `https://192.168.1.10:8006`
   - **Node Name:** `pve` *(or leave blank)*
   - **API Token ID:** `root@pam!racktray`
   - **API Token Secret:** Paste your secret UUID *(stored securely in macOS Keychain)*
   - **Watched LXC Names:** Comma-separated names to pin on the HUD (defaults to `Jellyfin, Nginx, Portainer`). Matching is case-insensitive substring—e.g. `Nginx` matches `nginx-proxy-manager`.
   - **Allow self-signed TLS certificates:** Leave **ON** if you use Proxmox's default self-signed certificate; turn **OFF** if you use a trusted Let's Encrypt / CA certificate. *(When enabled, TLS trust override is strictly scoped to your configured Proxmox host.)*
3. Click **Test Connection** — you should see a green confirmation with your node name, latency in `ms`, LXC count, and ZFS pool count.
4. Click **Save Settings**.

## Using the Proxmox HUD Card

- **CPU & RAM Rings:** Color shifts automatically from cyan/blue → orange (≥ 75%) → red (≥ 90%).
- **LXC Containers:** Shows your watched containers as compact status pills. Click **`X/Y running`** in the corner to expand and inspect every LXC container on the node along with live RAM usage.
- **ZFS Pools:** Displays each pool's health (`ONLINE`, `DEGRADED`, `FAULTED`), capacity bar, and automatically surfaces a highlighted banner with percentage progress whenever a **resilver** or **scrub** is active or if any leaf vdev reports read/write/checksum errors.

## Troubleshooting

- **HTTP 401 / 403 Unauthorized:** Double-check that your **Token ID** includes `user@realm!tokenid` (e.g., `root@pam!racktray`), that you copied the full secret UUID, and that `PVEAuditor` is assigned on `/` with **Propagate** checked if Privilege Separation is enabled.
- **ZFS Pools Missing:** Ensure the node uses ZFS and that the API token has `Sys.Audit` (included in `PVEAuditor`). Non-ZFS nodes gracefully omit the ZFS section.

---
← [Getting Started](Getting-Started.md) · Next: [Disc Ripper (ARM) Setup](Disc-Ripper-ARM-Setup.md) →
