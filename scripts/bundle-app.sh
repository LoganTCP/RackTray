#!/usr/bin/env bash
set -euo pipefail

# Builds a Universal (Apple Silicon arm64 + Intel x86_64) release of RackTray,
# generates a native macOS AppIcon.icns, packages dist/RackTray.app, and creates
# a polished drag-and-drop macOS .dmg installer with a custom graphic background
# and install arrow, plus a SHA-256 checksum.

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="RackTray"
VERSION="${1:-1.2.0}"
VERSION="${VERSION#v}"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
CONTENTS="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS}/MacOS"
RESOURCES_DIR="${CONTENTS}/Resources"
DMG_NAME="${APP_NAME}-v${VERSION}-macos-universal.dmg"
DMG_PATH="${DIST_DIR}/${DMG_NAME}"

echo "Building ${APP_NAME} v${VERSION} (Universal: arm64 + x86_64, release)..."
cd "${ROOT_DIR}"

SWIFT_BUILD_ARGS=(-c release --arch arm64 --arch x86_64)
EXTRA_SPM_FLAGS="${RACKTRAY_SPM_FLAGS:-${PROXMON_SPM_FLAGS:-}}"
if [[ -n "${EXTRA_SPM_FLAGS}" ]]; then
    # shellcheck disable=SC2206
    SWIFT_BUILD_ARGS+=(${EXTRA_SPM_FLAGS})
fi

swift build "${SWIFT_BUILD_ARGS[@]}"

BIN_PATH="$(swift build "${SWIFT_BUILD_ARGS[@]}" --show-bin-path)/${APP_NAME}"
if [[ ! -f "${BIN_PATH}" ]]; then
    echo "Error: compiled binary not found at ${BIN_PATH}" >&2
    exit 1
fi

rm -rf "${APP_BUNDLE}" "${DMG_PATH}" "${DMG_PATH}.sha256"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"
cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"

# 1. Generate native macOS AppIcon.icns directly using AppKit
swift - "${RESOURCES_DIR}/AppIcon.icns" << 'SWIFT'
import AppKit
import Foundation

let outputPath = CommandLine.arguments[1]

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

    let gradient = NSGradient(
        starting: NSColor(calibratedRed: 0.98, green: 0.48, blue: 0.14, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.31, green: 0.27, blue: 0.85, alpha: 1.0)
    )
    gradient?.draw(in: path, angle: -45)

    let sheenRect = NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height * 0.5)
    NSGraphicsContext.saveGraphicsState()
    path.addClip()
    let sheen = NSGradient(
        starting: NSColor.white.withAlphaComponent(0.28),
        ending: NSColor.white.withAlphaComponent(0.0)
    )
    sheen?.draw(in: sheenRect, angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    NSColor.white.withAlphaComponent(0.28).setStroke()
    path.lineWidth = max(1.0, size * 0.012)
    path.stroke()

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

# 2. Write Info.plist & ad-hoc sign RackTray.app
cat > "${CONTENTS}/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>RackTray</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.racktray.hud</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>RackTray</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsArbitraryLoads</key>
        <true/>
    </dict>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "${APP_BUNDLE}" >/dev/null 2>&1 || true

# 3. Stage drag-and-drop DMG with custom Retina graphic background + arrow
STAGING_DIR="$(mktemp -d /tmp/racktray-dmg-stage.XXXXXX)"
RW_DMG="${STAGING_DIR}/${APP_NAME}-rw.dmg"
MOUNT_POINT=""

cleanup() {
    if [[ -n "${MOUNT_POINT}" && -d "${MOUNT_POINT}" ]]; then
        hdiutil detach "${MOUNT_POINT}" -quiet || hdiutil detach "${MOUNT_POINT}" -force -quiet || true
    fi
    rm -rf "${STAGING_DIR}"
}
trap cleanup EXIT

DMG_CONTENT="${STAGING_DIR}/content"
mkdir -p "${DMG_CONTENT}/.background"
cp -R "${APP_BUNDLE}" "${DMG_CONTENT}/${APP_NAME}.app"
ln -s /Applications "${DMG_CONTENT}/Applications"
cp "${RESOURCES_DIR}/AppIcon.icns" "${DMG_CONTENT}/.VolumeIcon.icns"

# Render 660x460pt @2x (1320x920px) Retina Tahoe-style DMG background with bleed margin & install arrow
swift - "${DMG_CONTENT}/.background/background.png" "${VERSION}" << 'SWIFT'
import AppKit
import Foundation

let outPath = CommandLine.arguments[1]
let version = CommandLine.arguments[2]
let logicalW: CGFloat = 660
// 420pt visible target height + 40pt bottom bleed so Finder never shows a white strip
let visibleH: CGFloat = 420
let logicalH: CGFloat = 460
let scale: CGFloat = 2.0

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(logicalW * scale),
    pixelsHigh: Int(logicalH * scale),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fatalError("Failed to allocate bitmap")
}
rep.size = NSSize(width: logicalW, height: logicalH)

NSGraphicsContext.saveGraphicsState()
guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { fatalError("No context") }
NSGraphicsContext.current = ctx
let cg = ctx.cgContext

// Deep Tahoe dark slate gradient covering full height including bleed
let bgRect = NSRect(x: 0, y: 0, width: logicalW, height: logicalH)
let bgGradient = NSGradient(
    starting: NSColor(calibratedRed: 0.08, green: 0.10, blue: 0.16, alpha: 1.0),
    ending: NSColor(calibratedRed: 0.13, green: 0.16, blue: 0.24, alpha: 1.0)
)
bgGradient?.draw(in: bgRect, angle: -35)

// Coordinates are measured from the top of the image (Finder pins background top-left at (0, 0))
let iconTopY: CGFloat = 212
let iconCenterY: CGFloat = logicalH - iconTopY
let leftCenter = NSPoint(x: 175, y: iconCenterY)
let rightCenter = NSPoint(x: 485, y: iconCenterY)

// Ultra-smooth radial ambient glows with zero hard edges
func drawSoftGlow(center: CGPoint, radius: CGFloat, r: CGFloat, g: CGFloat, b: CGFloat) {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let colors = [
        CGColor(colorSpace: colorSpace, components: [r, g, b, 0.22])!,
        CGColor(colorSpace: colorSpace, components: [r, g, b, 0.07])!,
        CGColor(colorSpace: colorSpace, components: [r, g, b, 0.0])!
    ] as CFArray
    let locations: [CGFloat] = [0.0, 0.45, 1.0]
    if let grad = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations) {
        cg.drawRadialGradient(
            grad,
            startCenter: center,
            startRadius: 0,
            endCenter: center,
            endRadius: radius,
            options: []
        )
    }
}

drawSoftGlow(center: leftCenter, radius: 190, r: 0.98, g: 0.48, b: 0.14)
drawSoftGlow(center: rightCenter, radius: 190, r: 0.35, g: 0.35, b: 0.94)

// Frosted glass drop wells sized generously to frame both icons and their Finder labels
func drawGlassSlot(center: NSPoint) {
    let slotW: CGFloat = 156
    let slotH: CGFloat = 164
    let rect = NSRect(x: center.x - slotW / 2, y: center.y - slotH / 2 - 8, width: slotW, height: slotH)
    let path = NSBezierPath(roundedRect: rect, xRadius: 24, yRadius: 24)
    NSColor.white.withAlphaComponent(0.065).setFill()
    path.fill()
    NSColor.white.withAlphaComponent(0.16).setStroke()
    path.lineWidth = 1.0
    path.stroke()
}

drawGlassSlot(center: leftCenter)
drawGlassSlot(center: rightCenter)

// Gradient install arrow pointing from RackTray.app -> Applications
let arrowStartX: CGFloat = 278
let arrowEndX: CGFloat = 382
let arrowY: CGFloat = iconCenterY + 2
let shaftHalf: CGFloat = 5.5
let headLen: CGFloat = 26
let headHalf: CGFloat = 17

let arrowPath = NSBezierPath()
arrowPath.move(to: NSPoint(x: arrowStartX, y: arrowY - shaftHalf))
arrowPath.line(to: NSPoint(x: arrowEndX - headLen, y: arrowY - shaftHalf))
arrowPath.line(to: NSPoint(x: arrowEndX - headLen, y: arrowY - headHalf))
arrowPath.line(to: NSPoint(x: arrowEndX, y: arrowY))
arrowPath.line(to: NSPoint(x: arrowEndX - headLen, y: arrowY + headHalf))
arrowPath.line(to: NSPoint(x: arrowEndX - headLen, y: arrowY + shaftHalf))
arrowPath.line(to: NSPoint(x: arrowStartX, y: arrowY + shaftHalf))
arrowPath.close()

cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -2), blur: 14, color: NSColor(calibratedRed: 0.98, green: 0.48, blue: 0.14, alpha: 0.45).cgColor)
let arrowGrad = NSGradient(
    starting: NSColor(calibratedRed: 0.99, green: 0.56, blue: 0.22, alpha: 0.95),
    ending: NSColor(calibratedRed: 0.49, green: 0.45, blue: 0.98, alpha: 0.95)
)
arrowGrad?.draw(in: arrowPath, angle: 0)
cg.restoreGState()

NSColor.white.withAlphaComponent(0.35).setStroke()
arrowPath.lineWidth = 0.8
arrowPath.stroke()

// Title, Subtitle, and Version Footer anchored cleanly within the 420pt visible window area
let titleStyle = NSMutableParagraphStyle()
titleStyle.alignment = .center

let titleAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 26, weight: .bold),
    .foregroundColor: NSColor.white.withAlphaComponent(0.96),
    .paragraphStyle: titleStyle
]
let subtitleAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 13.5, weight: .medium),
    .foregroundColor: NSColor.white.withAlphaComponent(0.70),
    .paragraphStyle: titleStyle
]
let footerAttrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.monospacedSystemFont(ofSize: 10.5, weight: .medium),
    .foregroundColor: NSColor.white.withAlphaComponent(0.46),
    .paragraphStyle: titleStyle
]

NSString(string: "Install RackTray").draw(
    in: NSRect(x: 0, y: logicalH - 58, width: logicalW, height: 34),
    withAttributes: titleAttrs
)
NSString(string: "Drag RackTray into Applications to install").draw(
    in: NSRect(x: 0, y: logicalH - 82, width: logicalW, height: 22),
    withAttributes: subtitleAttrs
)
NSString(string: "v\(version) · Universal (Apple Silicon & Intel) · macOS 15+").draw(
    in: NSRect(x: 0, y: logicalH - visibleH + 34, width: logicalW, height: 20),
    withAttributes: footerAttrs
)

NSGraphicsContext.restoreGraphicsState()

guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fatalError("Failed to encode PNG")
}
try pngData.write(to: URL(fileURLWithPath: outPath))
print("Generated DMG background: \(outPath) (\(pngData.count) bytes)")
SWIFT

# Create writable DMG
hdiutil create -volname "${APP_NAME}" \
    -srcfolder "${DMG_CONTENT}" \
    -ov -format UDRW \
    -fs HFS+ \
    "${RW_DMG}" >/dev/null

# Attach writable DMG to configure Finder window layout, background image, and icon positions
ATTACH_OUTPUT="$(hdiutil attach -readwrite -noverify -noautoopen "${RW_DMG}")"
MOUNT_POINT="$(echo "${ATTACH_OUTPUT}" | awk -F'\t' '/\/Volumes\// {print $NF; exit}')"

if [[ -n "${MOUNT_POINT}" && -d "${MOUNT_POINT}" ]]; then
    # Enable custom volume icon flag if SetFile is available
    if command -v SetFile >/dev/null 2>&1; then
        SetFile -a C "${MOUNT_POINT}" 2>/dev/null || true
    fi

    # Apply Finder layout (gracefully continues if Finder AppleEvent automation is unavailable)
    osascript << APPLESCRIPT || echo "Note: Finder layout scripting skipped (headless/sandbox); DMG contents intact."
tell application "Finder"
    tell disk "${APP_NAME}"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        try
            set pathbar visible of container window to false
        end try
        set the bounds of container window to {160, 140, 820, 588}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 108
        set text size of viewOptions to 13
        set background picture of viewOptions to file ".background:background.png"
        set position of item "${APP_NAME}.app" of container window to {175, 212}
        set position of item "Applications" of container window to {485, 212}
        close
        open
        update without registering applications
        delay 2
    end tell
end tell
APPLESCRIPT

    # Mark the mounted HFS+ volume root (CNID 2) to auto-open its Finder window when mounted.
    # Note: `bless --openfolder` is disabled on Apple Silicon, so we set HFS+ volume finderInfo[2] = 2
    # (big-endian kHFSRootFolderID) directly via Darwin setattrlist(2).
    /usr/bin/python3 - "${MOUNT_POINT}" << 'PYEOF' || true
import ctypes, struct, sys

mount_point = sys.argv[1].encode("utf-8")
libc = ctypes.CDLL("/usr/lib/libSystem.B.dylib")

class AttrList(ctypes.Structure):
    _fields_ = [
        ("bitmapcount", ctypes.c_ushort),
        ("reserved", ctypes.c_ushort),
        ("commonattr", ctypes.c_uint32),
        ("volattr", ctypes.c_uint32),
        ("dirattr", ctypes.c_uint32),
        ("fileattr", ctypes.c_uint32),
        ("forkattr", ctypes.c_uint32),
    ]

ATTR_BIT_MAP_COUNT = 5
ATTR_CMN_FNDRINFO = 0x00004000
ATTR_VOL_INFO = 0x80000000

al = AttrList(ATTR_BIT_MAP_COUNT, 0, ATTR_CMN_FNDRINFO, ATTR_VOL_INFO, 0, 0, 0)
buf = ctypes.create_string_buffer(4 + 32)
if libc.getattrlist(mount_point, ctypes.byref(al), buf, ctypes.sizeof(buf), 0) == 0:
    vals = list(struct.unpack(">8I", buf.raw[4:36]))
    vals[2] = 2  # kHFSRootFolderID -> auto-open root window on mount
    updated = struct.pack(">8I", *vals)
    rc = libc.setattrlist(mount_point, ctypes.byref(al), updated, 32, 0)
    if rc == 0:
        print("Set HFS+ volume auto-open folder (finderInfo[2] = 2)")
PYEOF

    sync
    sleep 1
    hdiutil detach "${MOUNT_POINT}" -quiet || hdiutil detach "${MOUNT_POINT}" -force -quiet
    MOUNT_POINT=""
fi

# Convert to compressed read-only DMG
hdiutil convert "${RW_DMG}" -format UDZO -imagekey zlib-level=9 -o "${DMG_PATH}" >/dev/null
(cd "${DIST_DIR}" && shasum -a 256 "${DMG_NAME}" > "${DMG_NAME}.sha256")

echo "Architectures: $(lipo -archs "${MACOS_DIR}/${APP_NAME}")"
echo "Created bundle: ${APP_BUNDLE}"
echo "Created release DMG: ${DMG_PATH}"
cat "${DMG_PATH}.sha256"
