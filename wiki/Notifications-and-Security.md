# Notifications & Security

## How Secrets & Settings Are Stored

RackTray separates sensitive credentials from general preferences:

| Data | Storage Location |
| --- | --- |
| Proxmox API Token Secret | **macOS Keychain** (`kSecClassGenericPassword`, service `com.racktray.hud`) |
| Optional ARM API Key | **macOS Keychain** |
| Optional HandBrake API Key | **macOS Keychain** |
| Host URLs, Node Name, Token ID, LXC watch list, SSH paths, poll interval, toggles | **`UserDefaults`** (`com.racktray.hud.settings.v1`) |

Secrets are never written to `UserDefaults`, logs, or project files.

## Self-Signed TLS Certificates

When **Allow self-signed TLS certificates** is enabled for Proxmox (or ARM / HandBrake HTTP endpoints), RackTray uses a dedicated `URLSessionDelegate` (`SelfSignedTLSDelegate`) scoped **strictly to the configured hostname**. TLS certificate validation is never disabled globally.

## Native macOS Notifications

RackTray fires native macOS notifications for:
- ARM disc rip completions
- Separate HandBrake encode completions
- One-way `rsync` offload completions

### Bundled `RackTray.app` vs. `swift run`
- **When running `RackTray.app` *(recommended)*:** Uses Apple's native **`UNUserNotificationCenter`** with full app identity (`com.racktray.hud`). You can customize banner style, sound, and Do Not Disturb behavior under **System Settings → Notifications → RackTray**.
- **When running directly via `swift run` (developer mode):** Because `UNUserNotificationCenter` requires an `.app` bundle proxy, RackTray automatically falls back to macOS native AppleScript notifications (`osascript` with `"Glass"` sound) so alerts still appear without crashing.

### Troubleshooting Missing Notifications
1. Open RackTray → **Settings** → click **Test Notification**.
2. If no banner appears when running `RackTray.app`, open **System Settings → Notifications → RackTray** and ensure **Allow Notifications** is toggled **ON** and alert style is set to **Banners** or **Alerts**.
3. Check that macOS **Focus / Do Not Disturb** isn't silencing banners.

---
← [Music / Project Offload](Music-Project-Offload.md) · Next: [Roadmap](Roadmap.md) →
