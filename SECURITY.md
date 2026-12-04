# Security Policy

## Supported Versions

Security fixes are provided for the latest minor release of **RackTray**:

| Version | Supported |
| --- | --- |
| `1.2.x` | :white_check_mark: |
| `< 1.2.0` | :x: |

## Reporting a Vulnerability

Please **do not** open a public GitHub issue for security vulnerabilities.

Instead, report potential vulnerabilities privately through GitHub's **[Private Vulnerability Reporting](https://github.com/LoganTCP/RackTray/security/advisories/new)** form on this repository's **Security** tab.

When reporting, please include:
- A clear description of the issue and potential impact
- Steps to reproduce or a proof-of-concept
- Affected macOS version and RackTray release version

You can expect an initial acknowledgement within a few days, and once a fix is verified, a new release and advisory will be published.

## RackTray Security Design Notes

- **Credential Isolation:** Proxmox API token secrets and optional ARM/HandBrake API keys are stored exclusively in **macOS Keychain** (`com.racktray.hud`) and are never written to `~/Library/Application Support/RackTray/config.json`.
- **Host-Scoped TLS:** Optional self-signed TLS certificate trust is scoped strictly to the configured server hostname via `SelfSignedTLSDelegate`.
- **One-Way Backup Safety:** `RsyncCommandBuilder` enforces `rsync -avh --progress` and defensively strips any `--delete*` or `--remove-source-files` arguments.
