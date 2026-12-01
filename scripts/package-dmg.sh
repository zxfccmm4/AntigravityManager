#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

SKIP_BUILD=0
for arg in "$@"; do
  case "$arg" in
    --skip-build) SKIP_BUILD=1 ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done

if [ -z "${DEVELOPER_DIR:-}" ]; then
  if [ -d "/Applications/Xcode.app/Contents/Developer" ]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
  else
    XCODE_CANDIDATE="$(ls -d /Applications/Xcode*.app/Contents/Developer 2>/dev/null | head -n 1 || true)"
    if [ -n "$XCODE_CANDIDATE" ]; then
      export DEVELOPER_DIR="$XCODE_CANDIDATE"
    fi
  fi
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT_DIR/App/Info.plist" 2>/dev/null || echo "1.0.0")"
ARCH="$(uname -m)"
APP_NAME="AntigravityManager.app"
VOL_NAME="Antigravity Manager"
DERIVED="$ROOT_DIR/.build_derived"
APP_SRC="$DERIVED/Build/Products/Release-maccatalyst/$APP_NAME"
DIST_DIR="$ROOT_DIR/dist"
DMG_FINAL="$DIST_DIR/AntigravityManager-${VERSION}-${ARCH}.dmg"

if [ "$SKIP_BUILD" -eq 0 ] || [ ! -d "$APP_SRC" ]; then
  echo "==> Building Release Mac Catalyst app..."
  if command -v xcodegen >/dev/null 2>&1; then
    xcodegen generate >/dev/null
  fi
  xcodebuild \
    -project AntigravityManager.xcodeproj \
    -scheme AntigravityManager \
    -configuration Release \
    -destination "platform=macOS,variant=Mac Catalyst,arch=${ARCH}" \
    -derivedDataPath "$DERIVED" \
    build \
    CODE_SIGN_IDENTITY="-" \
    CODE_SIGNING_ALLOWED=YES \
    CODE_SIGNING_REQUIRED=NO >/dev/null
fi

if [ ! -d "$APP_SRC" ]; then
  echo "Error: Release app not found at $APP_SRC" >&2
  exit 1
fi

echo "==> Verifying app signature..."
codesign --verify --deep --strict "$APP_SRC"

WORK_DIR="$(mktemp -d /tmp/antigravity-dmg.XXXXXX)"
STAGE_DIR="$WORK_DIR/stage"
BG_DIR="$STAGE_DIR/.background"
RW_DMG="$WORK_DIR/temp-rw.dmg"
MOUNT_DIR=""

cleanup() {
  if [ -n "$MOUNT_DIR" ] && [ -d "$MOUNT_DIR" ]; then
    hdiutil detach "$MOUNT_DIR" -quiet 2>/dev/null || hdiutil detach "$MOUNT_DIR" -force -quiet 2>/dev/null || true
  fi
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

mkdir -p "$STAGE_DIR" "$BG_DIR" "$DIST_DIR"

echo "==> Rendering Retina DMG background..."
BG_PNG="$BG_DIR/dmg-bg.png"
swift - "$BG_PNG" "$VERSION" "$ROOT_DIR/MacBridge/Resources/BrandMark@2x.png" <<'SWIFT'
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let outPath = CommandLine.arguments[1]
let version = CommandLine.arguments[2]
let brandPath = CommandLine.arguments[3]

let widthPt: CGFloat = 640
let heightPt: CGFloat = 400
let scale: CGFloat = 2.0
let widthPx = Int(widthPt * scale)
let heightPx = Int(heightPt * scale)

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(
    data: nil,
    width: widthPx,
    height: heightPx,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fputs("Failed to create CGContext\n", stderr)
    exit(1)
}

ctx.scaleBy(x: scale, y: scale)
// Flip to top-down coordinates matching Finder window geometry
ctx.translateBy(x: 0, y: heightPt)
ctx.scaleBy(x: 1, y: -1)

NSGraphicsContext.saveGraphicsState()
let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: true)
NSGraphicsContext.current = nsCtx

// 1. Soft Apple light-neutral backdrop gradient
let bgColors = [
    NSColor(calibratedRed: 0.968, green: 0.974, blue: 0.992, alpha: 1.0).cgColor,
    NSColor(calibratedRed: 0.935, green: 0.945, blue: 0.968, alpha: 1.0).cgColor
] as CFArray
if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
    ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: heightPt), options: [])
}

// Subtle top ambient blue/violet radial highlight
let glowColors = [
    NSColor(calibratedRed: 0.25, green: 0.52, blue: 0.98, alpha: 0.09).cgColor,
    NSColor(calibratedRed: 0.25, green: 0.52, blue: 0.98, alpha: 0.0).cgColor
] as CFArray
if let rad = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
    ctx.drawRadialGradient(
        rad,
        startCenter: CGPoint(x: widthPt / 2, y: 20),
        startRadius: 0,
        endCenter: CGPoint(x: widthPt / 2, y: 40),
        endRadius: 340,
        options: []
    )
}

// 2. Top Brand Header (mathematically centered)
let titleAttr: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 20, weight: .semibold),
    .foregroundColor: NSColor(calibratedWhite: 0.11, alpha: 1.0)
]
let titleStr = NSAttributedString(string: "Antigravity Manager", attributes: titleAttr)
let titleSize = titleStr.size()
let logoSize: CGFloat = 28
let headerGap: CGFloat = 9
let headerTotalW = logoSize + headerGap + titleSize.width
let headerStartX = (widthPt - headerTotalW) / 2.0

if let brandImg = NSImage(contentsOfFile: brandPath) {
    brandImg.draw(in: NSRect(x: headerStartX, y: 33, width: logoSize, height: logoSize))
}
titleStr.draw(at: NSPoint(x: headerStartX + logoSize + headerGap, y: 35))

let subAttr: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
    .foregroundColor: NSColor(calibratedWhite: 0.44, alpha: 1.0)
]
let subPara = NSMutableParagraphStyle()
subPara.alignment = .center
var subAttrCentered = subAttr
subAttrCentered[.paragraphStyle] = subPara
let subStr = NSAttributedString(string: "v\(version)  ·  Apple Silicon Native  ·  macOS 26+", attributes: subAttrCentered)
subStr.draw(in: NSRect(x: 0, y: 70, width: widthPt, height: 18))

// 3. Two Subtle Glass Drop-Wells behind icon positions (176, 196) & (464, 196)
func drawIconWell(center: CGPoint) {
    let rect = NSRect(x: center.x - 86, y: center.y - 76, width: 172, height: 168)
    let path = NSBezierPath(roundedRect: rect, xRadius: 24, yRadius: 24)
    NSColor(calibratedWhite: 1.0, alpha: 0.62).setFill()
    path.fill()
    NSColor(calibratedWhite: 0.0, alpha: 0.06).setStroke()
    path.lineWidth = 1.0
    path.stroke()
}
drawIconWell(center: CGPoint(x: 176, y: 196))
drawIconWell(center: CGPoint(x: 464, y: 196))

// 4. Center Directional Arrow Capsule (between 176 and 464, centered at x=320, y=196)
let pillRect = NSRect(x: 292, y: 174, width: 56, height: 44)
let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 22, yRadius: 22)
NSColor(calibratedRed: 0.0, green: 0.48, blue: 1.0, alpha: 0.11).setFill()
pillPath.fill()
NSColor(calibratedRed: 0.0, green: 0.48, blue: 1.0, alpha: 0.22).setStroke()
pillPath.lineWidth = 1.0
pillPath.stroke()

// Crisp arrow vector inside pill
let arrowPath = NSBezierPath()
arrowPath.lineCapStyle = .round
arrowPath.lineJoinStyle = .round
arrowPath.lineWidth = 2.6
arrowPath.move(to: NSPoint(x: 308, y: 196))
arrowPath.line(to: NSPoint(x: 331, y: 196))
arrowPath.move(to: NSPoint(x: 323, y: 188))
arrowPath.line(to: NSPoint(x: 332, y: 196))
arrowPath.line(to: NSPoint(x: 323, y: 204))
NSColor(calibratedRed: 0.0, green: 0.45, blue: 0.96, alpha: 0.92).setStroke()
arrowPath.stroke()

// 5. Bottom Hint Caption
let footPara = NSMutableParagraphStyle()
footPara.alignment = .center
let footAttr: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
    .foregroundColor: NSColor(calibratedWhite: 0.36, alpha: 1.0),
    .paragraphStyle: footPara
]
let footStr = NSAttributedString(string: "将左侧应用拖入右侧 Applications 文件夹即可完成安装", attributes: footAttr)
footStr.draw(in: NSRect(x: 0, y: 344, width: widthPt, height: 22))

NSGraphicsContext.restoreGraphicsState()

guard let cgImg = ctx.makeImage(),
      let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: outPath) as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    fputs("Failed to write PNG\n", stderr)
    exit(1)
}
let props: [CFString: Any] = [
    kCGImagePropertyDPIWidth: 144.0,
    kCGImagePropertyDPIHeight: 144.0
]
CGImageDestinationAddImage(dest, cgImg, props as CFDictionary)
guard CGImageDestinationFinalize(dest) else {
    fputs("Failed to finalize PNG\n", stderr)
    exit(1)
}
SWIFT

echo "==> Staging app bundle and Applications symlink..."
ditto "$APP_SRC" "$STAGE_DIR/$APP_NAME"
ln -s /Applications "$STAGE_DIR/Applications"

echo "==> Creating read-write disk image..."
hdiutil create \
  -srcfolder "$STAGE_DIR" \
  -volname "$VOL_NAME" \
  -fs HFS+ \
  -fsargs "-c c=64,a=16,e=16" \
  -format UDRW \
  -size 40m \
  "$RW_DMG" >/dev/null

echo "==> Mounting image to apply Finder layout and volume icon..."
ATTACH_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG")"
MOUNT_DIR="$(echo "$ATTACH_OUT" | awk -F'\t' '/\/Volumes\// {print $NF; exit}')"

if [ -z "$MOUNT_DIR" ] || [ ! -d "$MOUNT_DIR" ]; then
  echo "Error: Failed to locate mounted volume directory" >&2
  exit 1
fi

chflags hidden "$MOUNT_DIR/.background" || true

# Apply polished Finder window layout (graceful fallback if headless/restricted)
osascript <<APPLESCRIPT || echo "Warning: Finder layout styling skipped"
tell application "Finder"
  tell disk "$VOL_NAME"
    open
    delay 0.8
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {220, 140, 860, 568}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 108
    set text size of viewOptions to 13
    set background picture of viewOptions to file ".background:dmg-bg.png"
    set position of item "$APP_NAME" of container window to {176, 196}
    set position of item "Applications" of container window to {464, 196}
    update without registering applications
    delay 1.2
    close
    open
    delay 0.8
    close
  end tell
end tell
APPLESCRIPT

# Install custom volume icon after Finder layout closes so Finder doesn't reset volume flags
ICON_SRC="$APP_SRC/Contents/Resources/AppIcon.icns"
SETFILE_BIN=""
if [ -x "/Library/Developer/CommandLineTools/usr/bin/SetFile" ]; then
  SETFILE_BIN="/Library/Developer/CommandLineTools/usr/bin/SetFile"
elif command -v SetFile >/dev/null 2>&1; then
  SETFILE_BIN="$(command -v SetFile)"
fi

if [ -f "$ICON_SRC" ]; then
  cp -f "$ICON_SRC" "$MOUNT_DIR/.VolumeIcon.icns"
  if [ -n "$SETFILE_BIN" ]; then
    "$SETFILE_BIN" -a V "$MOUNT_DIR/.VolumeIcon.icns"
    "$SETFILE_BIN" -a C "$MOUNT_DIR"
  else
    chflags hidden "$MOUNT_DIR/.VolumeIcon.icns" || true
  fi
fi

sync
sleep 1

echo "==> Detaching and compressing final UDZO DMG..."
hdiutil detach "$MOUNT_DIR" -quiet || hdiutil detach "$MOUNT_DIR" -force -quiet
MOUNT_DIR=""

rm -f "$DMG_FINAL"
hdiutil convert "$RW_DMG" \
  -format UDZO \
  -imagekey zlib-level=9 \
  -o "$DMG_FINAL" >/dev/null

echo "==> Verifying final DMG integrity..."
hdiutil verify "$DMG_FINAL" >/dev/null

echo "DONE: $DMG_FINAL"
ls -lh "$DMG_FINAL"
shasum -a 256 "$DMG_FINAL"
