#!/usr/bin/env bash
set -euo pipefail

# Builds Proxmon in release mode, generates a native macOS AppIcon.icns,
# and packages everything into dist/Proxmon.app ready for /Applications or Login Items.

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Proxmon"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
CONTENTS="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS}/MacOS"
RESOURCES_DIR="${CONTENTS}/Resources"

echo "Building ${APP_NAME} (release)..."
cd "${ROOT_DIR}"

SWIFT_BUILD_ARGS=(-c release)
if [[ -n "${PROXMON_SPM_FLAGS:-}" ]]; then
    # shellcheck disable=SC2206
    SWIFT_BUILD_ARGS+=(${PROXMON_SPM_FLAGS})
fi

swift build "${SWIFT_BUILD_ARGS[@]}"

BIN_PATH="$(swift build "${SWIFT_BUILD_ARGS[@]}" --show-bin-path)/${APP_NAME}"
if [[ ! -f "${BIN_PATH}" ]]; then
    echo "Error: compiled binary not found at ${BIN_PATH}" >&2
    exit 1
fi

rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"
cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"

# Generate native macOS AppIcon.icns directly using AppKit (zero external tool dependencies)
swift - "${RESOURCES_DIR}/AppIcon.icns" << 'SWIFT'
import AppKit
import Foundation

let outputPath = CommandLine.arguments[1]

// Standard macOS ICNS PNG-backed icon type codes
let entries: [(ostype: String, px: Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("ic11", 32),
    ("ic12", 64),
    ("ic07", 128),
    ("ic13", 256),
    ("ic08", 256),
    ("ic14", 512),
    ("ic09", 512),
    ("ic10", 1024)
]

func renderIcon(size: CGFloat) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: Int(size),
        pixelsHigh: Int(size),
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }
    rep.size = NSSize(width: size, height: size)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let inset = size * 0.08
    let rect = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let radius = rect.width * 0.225
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

    // Orange-to-indigo Tahoe gradient matching the Proxmon HUD badge
    let gradient = NSGradient(
        starting: NSColor(calibratedRed: 0.98, green: 0.48, blue: 0.14, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.31, green: 0.27, blue: 0.85, alpha: 1.0)
    )
    gradient?.draw(in: path, angle: -45)

    // Subtle top glass sheen
    let sheenRect = NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height * 0.5)
    NSGraphicsContext.saveGraphicsState()
    path.addClip()
    let sheen = NSGradient(
        starting: NSColor.white.withAlphaComponent(0.28),
        ending: NSColor.white.withAlphaComponent(0.0)
    )
    sheen?.draw(in: sheenRect, angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // Crisp inner hairline rim
    NSColor.white.withAlphaComponent(0.28).setStroke()
    path.lineWidth = max(1.0, size * 0.012)
    path.stroke()

    // White SF Symbol: server.rack
    let config = NSImage.SymbolConfiguration(pointSize: size * 0.42, weight: .semibold)
    if let symbol = NSImage(systemSymbolName: "server.rack", accessibilityDescription: nil)?
        .withSymbolConfiguration(config) {
        let tinted = NSImage(size: symbol.size)
        tinted.lockFocus()
        NSColor.white.set()
        let symRect = NSRect(origin: .zero, size: symbol.size)
        symbol.draw(in: symRect)
        symRect.fill(using: .sourceAtop)
        tinted.unlockFocus()

        let drawRect = NSRect(
            x: (size - symbol.size.width) / 2.0,
            y: (size - symbol.size.height) / 2.0,
            width: symbol.size.width,
            height: symbol.size.height
        )
        tinted.draw(in: drawRect)
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

func appendUInt32BE(_ data: inout Data, _ value: UInt32) {
    var big = value.bigEndian
    withUnsafeBytes(of: &big) { data.append(contentsOf: $0) }
}

var body = Data()
var cache: [Int: Data] = [:]

for entry in entries {
    let png = cache[entry.px] ?? renderIcon(size: CGFloat(entry.px))
    if let png {
        cache[entry.px] = png
        body.append(entry.ostype.data(using: .ascii)!)
        appendUInt32BE(&body, UInt32(8 + png.count))
        body.append(png)
    }
}

var icns = Data("icns".utf8)
appendUInt32BE(&icns, UInt32(8 + body.count))
icns.append(body)

try icns.write(to: URL(fileURLWithPath: outputPath))
print("Generated \(outputPath) (\(icns.count) bytes)")
SWIFT

cat > "${CONTENTS}/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>Proxmon</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.proxmon.hud</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Proxmon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

# Ad-hoc sign so Keychain access and UNUserNotificationCenter stay consistent
codesign --force --deep --sign - "${APP_BUNDLE}" >/dev/null 2>&1 || true

echo "Created ${APP_BUNDLE}"
echo "Launch with: open \"${APP_BUNDLE}\""
echo "Or install to Applications: cp -R \"${APP_BUNDLE}\" /Applications/"
