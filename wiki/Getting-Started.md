# Getting Started

This guide covers installing `RackTray.app`, opening it for the first time, and navigating the HUD.

## 1. Install `RackTray.app`

1. Grab the latest Universal release (`RackTray-vX.Y.Z-macos-universal.zip`) from **[Releases](https://github.com/LoganTCP/RackTray/releases/latest)**.
2. Double-click the `.zip` to extract **`RackTray.app`**.
3. Drag **`RackTray.app`** into **`/Applications`**.
4. Open **`RackTray.app`** from Applications or Spotlight.

### Handling macOS Gatekeeper on First Launch
Because RackTray is ad-hoc signed rather than Apple Developer notarized, macOS may display an *"Apple could not verify RackTray"* alert on the first launch:
- **Option A:** Right-click (or Control-click) **`RackTray.app`** → click **Open** → confirm **Open**.
- **Option B:** Open **System Settings → Privacy & Security**, scroll to the Security section, and click **Open Anyway** next to RackTray.

## 2. Menu Bar Icon & Status Indicators

RackTray runs strictly in your menu bar without cluttering the Dock. Its icon dynamically reflects what your homelab is doing:

| Menu Bar Icon | Meaning |
| --- | --- |
| `server.rack` | Normal idle / healthy monitoring state |
| `opticaldisc.fill` + `%` | Active ARM disc rip/transcode in progress |
| `film.fill` + `%` | Active separate HandBrake encode in progress |
| `arrow.triangle.2.circlepath.circle.fill` + `%` | Active one-way `rsync` offload transfer in progress |
| `exclamationmark.triangle.fill` | ZFS pool alert (`DEGRADED`, `FAULTED`, active resilver, or I/O errors) |

## 3. Preview Immediately with Demo Mode

Want to see what every widget looks like before typing in server credentials?
1. Click the RackTray menu bar icon and click the **Gear** button (top-right).
2. Scroll to **General** and toggle **Demo Mode** **ON**.
3. Switch back to the Dashboard (`<` button) to preview sample CPU/RAM gauges, LXC container badges, a ZFS pool resilver banner, and active rip/encode progress.
   - *Tip:* Toggling **Use separate HandBrake server** while in Demo Mode previews the split ARM + HandBrake pipeline!

## 4. General Settings

- **Poll Interval:** Choose how often RackTray refreshes Proxmox, ARM, and HandBrake (`5s`, `10s`, `30s`, or `60s`). `10s` is a great default balance between responsiveness and low overhead.
- **Save Settings:** Always click **Save Settings** at the bottom of the Settings view after making changes—this writes non-sensitive preferences to `UserDefaults` and secrets to your **macOS Keychain**.
- **Quit RackTray:** Use the **Quit RackTray** button at the bottom-left of Settings.

## 5. Start Automatically at Login

1. Open **System Settings → General → Login Items & Extensions**.
2. Click **+** under **Open at Login**.
3. Select **`/Applications/RackTray.app`**.

*(A built-in Start at Login checkbox inside Settings is planned on the [Roadmap](Roadmap.md).)*

---
← [Wiki Home](Home.md) · Next: [Proxmox VE Setup](Proxmox-VE-Setup.md) →
