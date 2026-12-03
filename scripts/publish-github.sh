#!/bin/bash
# One-command GitHub Source Push + Clean Release Publisher for SkyMyMac
set -euo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

REPO_SLUG="fast4gvpn/SKYMYMAC"
VERSION="1.4.2"
TAG="v${VERSION}"
ZIP_FILE="build/SkyMyMac.zip"

cd "$(dirname "$0")/.."

if ! command -v gh >/dev/null 2>&1; then
    echo "📦 Đang cài đặt GitHub CLI (gh) qua Homebrew..."
    brew install gh
fi

if ! gh auth status >/dev/null 2>&1; then
    echo "🔑 Vui lòng xác thực tài khoản GitHub (fast4gvpn) trên trình duyệt..."
    gh auth login --web -h github.com -p https
fi

gh auth setup-git

if [ ! -f "${ZIP_FILE}" ]; then
    echo "🛠 Đang đóng gói bản xuất bản trắng (SkyMyMac.zip)..."
    SKYMAC_CLEAN_RELEASE=1 ./build.sh
fi

echo "🚀 Đang đẩy mã nguồn & tag ${TAG} lên https://github.com/${REPO_SLUG}..."
git push -u origin main --force-with-lease
git push origin "${TAG}" --force

echo "🎉 Đang tạo bản phát hành (Release ${TAG}) kèm tệp ${ZIP_FILE}..."
if gh release view "${TAG}" --repo "${REPO_SLUG}" >/dev/null 2>&1; then
    gh release upload "${TAG}" "${ZIP_FILE}" --clobber --repo "${REPO_SLUG}"
else
    gh release create "${TAG}" "${ZIP_FILE}" \
        --repo "${REPO_SLUG}" \
        --title "SkyMyMac ${TAG} — All-in-One macOS Menu Bar Toolkit" \
        --notes "## ⚡ SkyMyMac ${TAG} (Bản cài đặt sạch cho macOS 14.0+)

### 📥 Tải về & Cài đặt
1. Tải tệp **\`SkyMyMac.zip\`** bên dưới, giải nén và kéo **\`SkyMyMac.app\`** vào thư mục **\`/Applications\`**.
2. Nếu mở lần đầu gặp cảnh báo Gatekeeper, chạy lệnh sau trong Terminal:
   \`\`\`bash
   xattr -cr /Applications/SkyMyMac.app && open /Applications/SkyMyMac.app
   \`\`\`
3. Cấp quyền 1 chạm trong mục **Quyền hệ thống** của ứng dụng.
4. Các bản cập nhật sau có thể bấm trực tiếp nút **\`v${VERSION} ↻\`** ngay trong phần mềm để tự động cập nhật."
fi

echo "✅ Hoàn tất! Xem bản phát hành tại: https://github.com/${REPO_SLUG}/releases/tag/${TAG}"
