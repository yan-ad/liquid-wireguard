#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOCAL_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_ROOT="$(cd "${LOCAL_DIR}/.." && pwd)"

BUILD_DIR="${LOCAL_DIR}/build"
DIST_DIR="${LOCAL_DIR}/dist"
APP_NAME="Liquid WireGuard"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
VERSION="2.0.0"
BUILD_NUMBER="28"

mkdir -p "${BUILD_DIR}" "${DIST_DIR}"

echo "==> [1/4] Building Go 1.27 local tunnel daemon (arm64)..."
(
  cd "${LOCAL_DIR}/daemon"
  GOOS=darwin GOARCH=arm64 go build -trimpath -ldflags="-s -w" -o "${BUILD_DIR}/liquid-wg-daemon" .
)

echo "==> [2/4] Building SwiftUI + Liquid Glass macOS app (arm64)..."
mkdir -p /tmp/clang-module-cache /tmp/swiftpm-cache
TMPDIR=/tmp \
CLANG_MODULE_CACHE_PATH=/tmp/clang-module-cache \
SWIFT_MODULE_CACHE_PATH=/tmp/clang-module-cache \
  swift build \
    --package-path "${LOCAL_DIR}/app" \
    --disable-sandbox \
    --cache-path /tmp/swiftpm-cache \
    -c release

APP_BIN="${LOCAL_DIR}/app/.build/release/LiquidWireGuard"
if [ ! -x "${APP_BIN}" ]; then
  echo "error: expected built binary at ${APP_BIN}" >&2
  exit 1
fi

echo "==> [3/4] Generating AppIcon.icns and assembling ${APP_NAME}.app..."
ICONSET_DIR="${BUILD_DIR}/AppIcon.iconset"
rm -rf "${ICONSET_DIR}" "${APP_BUNDLE}"
mkdir -p "${ICONSET_DIR}"

ASSET_MASTER_ICON="${REPO_ROOT}/Sources/WireGuardApp/UI/macOS/Assets.xcassets/AppIcon.appiconset/WireGuardMacAppIcon.png"
sips -s format png -z 16 16     "${ASSET_MASTER_ICON}" --out "${ICONSET_DIR}/icp4.png" >/dev/null
sips -s format png -z 32 32     "${ASSET_MASTER_ICON}" --out "${ICONSET_DIR}/icp5.png" >/dev/null
sips -s format png -z 64 64     "${ASSET_MASTER_ICON}" --out "${ICONSET_DIR}/icp6.png" >/dev/null
sips -s format png -z 128 128   "${ASSET_MASTER_ICON}" --out "${ICONSET_DIR}/ic07.png" >/dev/null
sips -s format png -z 256 256   "${ASSET_MASTER_ICON}" --out "${ICONSET_DIR}/ic08.png" >/dev/null
sips -s format png -z 512 512   "${ASSET_MASTER_ICON}" --out "${ICONSET_DIR}/ic09.png" >/dev/null
sips -s format png -z 1024 1024 "${ASSET_MASTER_ICON}" --out "${ICONSET_DIR}/ic10.png" >/dev/null

python3 - "${ICONSET_DIR}" "${BUILD_DIR}/AppIcon.icns" <<'PY'
import os, struct, sys

iconset_dir, out_path = sys.argv[1], sys.argv[2]
types = ["icp4", "icp5", "icp6", "ic07", "ic08", "ic09", "ic10"]
chunks = bytearray()
for ostype in types:
    data = open(os.path.join(iconset_dir, f"{ostype}.png"), "rb").read()
    chunks.extend(ostype.encode("ascii"))
    chunks.extend(struct.pack(">I", len(data) + 8))
    chunks.extend(data)
with open(out_path, "wb") as f:
    f.write(b"icns")
    f.write(struct.pack(">I", len(chunks) + 8))
    f.write(chunks)
PY

mkdir -p \
  "${APP_BUNDLE}/Contents/MacOS" \
  "${APP_BUNDLE}/Contents/Helpers" \
  "${APP_BUNDLE}/Contents/Resources"

cp "${APP_BIN}" "${APP_BUNDLE}/Contents/MacOS/LiquidWireGuard"
chmod 755 "${APP_BUNDLE}/Contents/MacOS/LiquidWireGuard"

cp "${BUILD_DIR}/liquid-wg-daemon" "${APP_BUNDLE}/Contents/Helpers/liquid-wg-daemon"
chmod 755 "${APP_BUNDLE}/Contents/Helpers/liquid-wg-daemon"

cp "${BUILD_DIR}/AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"

# Copy adaptive menu bar icons
ASSETS_ROOT="${REPO_ROOT}/Sources/WireGuardApp/UI/macOS/Assets.xcassets"
for name in StatusBarIcon StatusBarIconDimmed StatusBarIconDot1 StatusBarIconDot2 StatusBarIconDot3; do
  imgdir="${ASSETS_ROOT}/${name}.imageset"
  if [ -d "${imgdir}" ]; then
    cp "${imgdir}/${name}@1x.png" "${APP_BUNDLE}/Contents/Resources/${name}.png"
    cp "${imgdir}/${name}@2x.png" "${APP_BUNDLE}/Contents/Resources/${name}@2x.png"
    if [ -f "${imgdir}/${name}@3x.png" ]; then
      cp "${imgdir}/${name}@3x.png" "${APP_BUNDLE}/Contents/Resources/${name}@3x.png"
    fi
  fi
done

# Copy localizations
for lproj in "${REPO_ROOT}/Sources/WireGuardApp/"*.lproj; do
  if [ -d "${lproj}" ]; then
    cp -R "${lproj}" "${APP_BUNDLE}/Contents/Resources/"
  fi
done

cat > "${APP_BUNDLE}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleDisplayName</key>
	<string>Liquid WireGuard</string>
	<key>CFBundleExecutable</key>
	<string>LiquidWireGuard</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundleIdentifier</key>
	<string>com.liquidwireguard.local</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>Liquid WireGuard</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>${VERSION}</string>
	<key>CFBundleVersion</key>
	<string>${BUILD_NUMBER}</string>
	<key>LSApplicationCategoryType</key>
	<string>public.app-category.utilities</string>
	<key>LSMinimumSystemVersion</key>
	<string>27.0</string>
	<key>LSMultipleInstancesProhibited</key>
	<true/>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSHumanReadableCopyright</key>
	<string>Copyright © 2018-2026 WireGuard LLC &amp; Liquid WireGuard Contributors.</string>
	<key>CFBundleDocumentTypes</key>
	<array>
		<dict>
			<key>CFBundleTypeName</key>
			<string>WireGuard Configuration</string>
			<key>CFBundleTypeRole</key>
			<string>Viewer</string>
			<key>LSHandlerRank</key>
			<string>Alternate</string>
			<key>LSItemContentTypes</key>
			<array>
				<string>com.wireguard.config.quick</string>
			</array>
		</dict>
	</array>
	<key>UTImportedTypeDeclarations</key>
	<array>
		<dict>
			<key>UTTypeConformsTo</key>
			<array>
				<string>public.plain-text</string>
			</array>
			<key>UTTypeDescription</key>
			<string>WireGuard Configuration</string>
			<key>UTTypeIdentifier</key>
			<string>com.wireguard.config.quick</string>
			<key>UTTypeTagSpecification</key>
			<dict>
				<key>public.filename-extension</key>
				<array>
					<string>conf</string>
				</array>
			</dict>
		</dict>
	</array>
</dict>
</plist>
EOF

echo "==> [4/4] Ad-hoc signing and verifying bundle..."
codesign --force --deep --sign - "${APP_BUNDLE}"
codesign --verify --deep --strict "${APP_BUNDLE}"

echo "Built: ${APP_BUNDLE}"
echo "App arch:    $(lipo -archs "${APP_BUNDLE}/Contents/MacOS/LiquidWireGuard")"
echo "Daemon arch: $(lipo -archs "${APP_BUNDLE}/Contents/Helpers/liquid-wg-daemon")"
