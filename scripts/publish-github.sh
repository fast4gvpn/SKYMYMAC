#!/bin/bash
# One-command GitHub Source Push + Clean Release Publisher (macOS + Windows CI + Changelog Notes)
set -euo pipefail
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

REPO_SLUG="fast4gvpn/SKYMYMAC"
VERSION="1.6.0"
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
    echo "🛠 Đang đóng gói bản xuất bản trắng macOS (SkyMyMac.zip)..."
    SKYMAC_CLEAN_RELEASE=1 ./build.sh
fi

NOTES_FILE="/tmp/skymymac_release_notes_${VERSION}.md"
{
    if [ -f "CHANGELOG.md" ]; then
        # Extract current version section + recent history summary from CHANGELOG.md
        awk '
            /^## v/ { section_count++ }
            section_count >= 1 && section_count <= 4 { print }
        ' CHANGELOG.md
    else
        echo "## ⚡ SkyMyMac ${TAG}"
    fi
    cat << EOF

---

### 📥 Hướng dẫn Tải về & Cài đặt

#### 🍎 Bản macOS 14.0+ (Apple Silicon M1–M4 & Intel)
1. Tải tệp **\`SkyMyMac.zip\`** bên dưới, giải nén và kéo **\`SkyMyMac.app\`** vào **\`/Applications\`**.
2. Nếu mở lần đầu gặp cảnh báo Gatekeeper, chạy trong Terminal:
   \`\`\`bash
   xattr -cr /Applications/SkyMyMac.app && open /Applications/SkyMyMac.app
   \`\`\`
3. Các bản sau có thể bấm trực tiếp nút **\`v${VERSION} ↻\`** ngay trong ứng dụng để tự cập nhật.

#### 🪟 Bản Windows 10 / 11 (x64)
1. Tải trực tiếp **\`SkyMyMac-Windows-x64.exe\`** (hoặc **\`SkyMyMac-Windows-x64.zip\`**) bên dưới và mở chạy ngay — đã đóng gói trọn bộ, **không cần cài thêm .NET**.
2. Nếu Windows SmartScreen hỏi lần đầu: bấm **More info** (*Thông tin thêm*) → **Run anyway** (*Vẫn chạy*).
3. Mở tab **SkyLink** trên cả Mac và Windows (cùng Wi-Fi/LAN) và nhập khớp **mã PIN 6 số** để đồng bộ Copy–Paste chữ/ảnh 2 chiều, Handoff Web & bắn tệp (hoặc quét mã QR bằng Camera iPhone).

👉 Xem toàn bộ lịch sử thay đổi chi tiết tại [\`CHANGELOG.md\`](https://github.com/${REPO_SLUG}/blob/main/CHANGELOG.md).
EOF
} > "${NOTES_FILE}"

echo "🚀 Đang đẩy mã nguồn & tag ${TAG} lên https://github.com/${REPO_SLUG}..."
git push -u origin main --force-with-lease
git push origin "${TAG}" --force

echo "🎉 Đang tạo/cập nhật bản phát hành (Release ${TAG}) kèm ghi chú lịch sử phiên bản..."
if gh release view "${TAG}" --repo "${REPO_SLUG}" >/dev/null 2>&1; then
    gh release upload "${TAG}" "${ZIP_FILE}" --clobber --repo "${REPO_SLUG}"
    gh release edit "${TAG}" \
        --repo "${REPO_SLUG}" \
        --title "SkyMyMac ${TAG} — All-in-One Toolkit (macOS & Windows)" \
        --notes-file "${NOTES_FILE}"
else
    gh release create "${TAG}" "${ZIP_FILE}" \
        --repo "${REPO_SLUG}" \
        --title "SkyMyMac ${TAG} — All-in-One Toolkit (macOS & Windows)" \
        --notes-file "${NOTES_FILE}"
fi

rm -f "${NOTES_FILE}"
echo "✅ Hoàn tất! Xem bản phát hành tại: https://github.com/${REPO_SLUG}/releases/tag/${TAG}"
