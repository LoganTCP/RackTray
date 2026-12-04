# RackTray Roadmap

Planned features and packaging improvements for upcoming releases:

## Packaging & Distribution
- [ ] **Drag-and-Drop `.dmg` Installer:** Replace `.zip` release downloads with a polished macOS `.dmg` disk image featuring a custom graphic background, an installation arrow pointing from `RackTray.app` to the `/Applications` shortcut, and clean Finder window layout.

## Customization & UX
- [ ] **Per-Module Show/Hide Toggles:** Add toggles in Settings so users can hide any HUD modules they don't use (e.g., show only Proxmox VE, hide ARM/HandBrake, or hide One-Way Offload) for an even cleaner popover.
- [ ] **Built-In "Start at Login" Checkbox:** Add a native **Start at Login** toggle directly in Settings backed by macOS `ServiceManagement` (`SMAppService.mainApp`), eliminating the need to manually add `RackTray.app` in System Settings → Login Items.

---
← [Wiki Home](Home.md)
