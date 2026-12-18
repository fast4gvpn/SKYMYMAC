#!/bin/bash
set -e

echo "⚡ Building SkyMyMac (Release)..."
swift build -c release --disable-sandbox

BINARY=".build/release/SkyMyMac"
if [ ! -f "$BINARY" ]; then
    echo "❌ Build failed: binary not found."
    exit 1
fi

APP_NAME="SkyMyMac"
BUILD_DIR="build"
APP_DIR="${BUILD_DIR}/${APP_NAME}.app"
CONTENTS="${APP_DIR}/Contents"
MACOS="${CONTENTS}/MacOS"
RESOURCES="${CONTENTS}/Resources"

rm -rf "${BUILD_DIR}"
mkdir -p "${MACOS}" "${RESOURCES}"
cp "$BINARY" "${MACOS}/"

if [ -d "Resources" ]; then
    cp -R Resources/* "${RESOURCES}/"
    chmod +x "${RESOURCES}/smc" "${RESOURCES}/skymac-power" "${RESOURCES}/install-helper.sh" "${RESOURCES}/ntfs/ntfs-3g" "${RESOURCES}/ntfs/ntfs-3g-macfuse" "${RESOURCES}/ntfs/ntfsfix" "${RESOURCES}/ntfs/ntfsfix-macfuse" 2>/dev/null || true
fi

if [ -f "Sources/SkyMediaRemote/sky_mr.m" ]; then
    clang -shared -fobjc-arc -arch arm64 \
        -framework Foundation -framework ImageIO -framework CoreGraphics \
        Sources/SkyMediaRemote/sky_mr.m -o "${RESOURCES}/libSkyMediaRemote.dylib"
fi

cat > "${CONTENTS}/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN"
  "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>SkyMyMac</string>
    <key>CFBundleIdentifier</key>
    <string>com.opensource.skymymac</string>
    <key>CFBundleName</key>
    <string>SkyMyMac</string>
    <key>CFBundleDisplayName</key>
    <string>SkyMyMac</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleVersion</key>
    <string>2.3.0</string>
    <key>CFBundleShortVersionString</key>
    <string>2.3.0</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSScreenCaptureUsageDescription</key>
    <string>SkyMyMac cần quyền ghi màn hình để chụp ảnh màn hình và hiển thị xem trước cửa sổ.</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>SkyMyMac sử dụng AppleEvents để điều khiển ứng dụng, lấy thư mục Finder cho MouseBoost và cài đặt trợ năng.</string>
    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>SkyMyMac cần truy cập Bluetooth để hiển thị pin và khoá chế độ chống ồn cho AirPods khi kết nối.</string>
    <key>NSCalendarsUsageDescription</key>
    <string>SkyMyMac dùng quyền Lịch để đếm ngược cuộc họp sắp tới ngay trên Tai Thỏ SkyIsland.</string>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>SkyMyMac dùng quyền Lịch để đếm ngược cuộc họp sắp tới ngay trên Tai Thỏ SkyIsland.</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>SkyMyMac dùng Micro để lắng nghe giọng nói điều khiển máy và hỏi đáp với trợ lý SkyAI.</string>
    <key>NSSpeechRecognitionUsageDescription</key>
    <string>SkyMyMac chuyển giọng nói Tiếng Việt/Anh thành lệnh điều khiển máy và câu hỏi SkyAI.</string>
    <key>NSCameraUsageDescription</key>
    <string>SkyMyMac mở Camera cho tính năng Gương soi nhanh (Notch Mirror) trên Tai Thỏ SkyIsland.</string>
    <key>NSLocalNetworkUsageDescription</key>
    <string>SkyMyMac dùng mạng cục bộ (Wi-Fi/LAN) cho tính năng SkyLink &amp; Web Drop đồng bộ Clipboard và gửi tệp giữa Mac, Windows và điện thoại.</string>
    <key>NSServices</key>
    <array>
        <dict>
            <key>NSMenuItem</key>
            <dict>
                <key>default</key>
                <string>SkyMyMac: Menu Chuột Phải (MouseBoost)</string>
            </dict>
            <key>NSMessage</key>
            <string>openMouseBoostMenuService</string>
            <key>NSRequiredContext</key>
            <dict>
                <key>NSApplicationIdentifier</key>
                <string>com.apple.finder</string>
            </dict>
            <key>NSSendFileTypes</key>
            <array>
                <string>public.item</string>
            </array>
        </dict>
        <dict>
            <key>NSMenuItem</key>
            <dict>
                <key>default</key>
                <string>SkyMyMac: Đưa vào Khay Kéo-Thả (Drop Shelf)</string>
            </dict>
            <key>NSMessage</key>
            <string>sendToDropShelfService</string>
            <key>NSSendFileTypes</key>
            <array>
                <string>public.item</string>
            </array>
        </dict>
        <dict>
            <key>NSMenuItem</key>
            <dict>
                <key>default</key>
                <string>SkyMyMac: Mở Terminal tại đây</string>
            </dict>
            <key>NSMessage</key>
            <string>openTerminalHereService</string>
            <key>NSSendFileTypes</key>
            <array>
                <string>public.folder</string>
                <string>public.item</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST

# Strip debug/local build path symbols so release binary stays compact & free of host machine paths
strip -S -x "${MACOS}/${APP_NAME}" 2>/dev/null || true
find "${APP_DIR}" -name ".DS_Store" -delete 2>/dev/null || true
xattr -cr "${APP_DIR}" 2>/dev/null || true

SIGN_IDENTITY="${SKYMAC_SIGN_IDENTITY:-SkyMac Self-Signed}"
SIGN_ARG="-"
if [ "${SKYMAC_CLEAN_RELEASE:-0}" = "1" ]; then
    echo "🔏 Code signing clean distributable release (ad-hoc)..."
    SIGN_ARG="-"
elif security find-identity -p codesigning 2>/dev/null | grep -qF "${SIGN_IDENTITY}"; then
    echo "🔏 Code signing with fixed identity (${SIGN_IDENTITY})..."
    SIGN_ARG="${SIGN_IDENTITY}"
else
    echo "🔏 Code signing (ad-hoc)..."
    SIGN_ARG="-"
fi

# Sign nested Mach-O binaries inside-out before signing the outer .app bundle
for nested in \
    "${RESOURCES}/libSkyMediaRemote.dylib" \
    "${RESOURCES}/smc" \
    "${RESOURCES}/ntfs/ntfs-3g" \
    "${RESOURCES}/ntfs/ntfs-3g-macfuse" \
    "${RESOURCES}/ntfs/ntfsfix" \
    "${RESOURCES}/ntfs/ntfsfix-macfuse"; do
    if [ -f "$nested" ] && [ ! -L "$nested" ]; then
        codesign --force --sign "${SIGN_ARG}" "$nested"
    fi
done

codesign --force --deep --sign "${SIGN_ARG}" --identifier "com.opensource.skymymac" "${APP_DIR}"
codesign --verify --deep --strict "${APP_DIR}"
echo "✅ Signature verified: ${APP_DIR}"

COPYFILE_DISABLE=1 ditto -c -k --norsrc --keepParent "${APP_DIR}" "${BUILD_DIR}/SkyMyMac.zip"
echo "✅ SkyMyMac.app & SkyMyMac.zip ready in ${BUILD_DIR}/"
