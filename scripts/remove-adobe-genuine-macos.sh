#!/bin/bash
# Cài hoặc hoàn tác chặn Adobe Genuine Service. macOS 12+; chạy bằng sudo.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

if [ "$(id -u)" -ne 0 ]; then
    echo "Chạy bằng: sudo bash $0 [install|undo]" >&2
    exit 1
fi
mode=${1:-install}
case "$mode" in install|undo) ;; *) echo "Cách dùng: sudo bash $0 [install|undo]" >&2; exit 2 ;; esac
hosts=/etc/hosts
client='/Library/Application Support/Adobe/AdobeGCClient'
parent='/Library/Application Support/Adobe'
marker="$parent/.skymac-ags-block"
acl='everyone deny add_file,add_subdirectory,delete,delete_child,writeattr,writeextattr'
begin='# BEGIN SKYMAC ADOBE GENUINE BLOCK'
end='# END SKYMAC ADOBE GENUINE BLOCK'

[ -f "$hosts" ] && [ ! -L "$hosts" ] || { echo 'Tệp hosts không hợp lệ.' >&2; exit 1; }
mkdir -p "$parent"
[ ! -L "$parent" ] && [ ! -L "$client" ] || { echo 'Từ chối đường dẫn Adobe dạng liên kết.' >&2; exit 1; }
tmp=$(/usr/bin/mktemp -t skymac-hosts.XXXXXX)
trap '/bin/rm -f "$tmp"' EXIT
# Remove only blocks previously written by this script. Preserve all other entries.
/usr/bin/awk -v begin="$begin" -v end="$end" '
    $0 == begin { if (inside) exit 2; inside=1; next }
    $0 == end { if (!inside) exit 2; inside=0; next }
    !inside { print }
    END { if (inside) exit 2 }
' "$hosts" > "$tmp" || { echo 'Khối hosts không hợp lệ; không thay đổi.' >&2; exit 1; }
# Migrate away from the previous release's managed block without touching
# user-created entries or other Adobe domains.
if ! /usr/bin/cmp -s "$hosts" "$tmp"; then
    backup="/etc/hosts.skymac-$(/bin/date +%Y%m%d-%H%M%S)-$$.bak"
    /bin/cp -p "$hosts" "$backup"
    /bin/cat "$tmp" > "$hosts" || { /bin/cp "$backup" "$hosts"; echo 'Không cập nhật được hosts.' >&2; exit 1; }
    /usr/bin/dscacheutil -flushcache || true
    /usr/bin/killall -HUP mDNSResponder 2>/dev/null || true
    echo "Đã xoá khối hosts do bản cũ tạo. Bản sao: $backup"
fi
if [ "$mode" = undo ]; then
    if [ -f "$marker" ] && [ -d "$client" ] && [ ! -L "$client" ]; then
        /bin/chmod -a "$acl" "$client" 2>/dev/null || true
        /bin/chmod 755 "$client"
        /bin/rm -f "$marker"
    fi
    echo 'Đã gỡ khối hosts và quyền chặn của script. Các dịch vụ đã xoá cần cài lại bằng trình cài Adobe.'
    exit 0
fi

failed=0
for plist in \
    /Library/LaunchAgents/com.adobe.AdobeGCInvoker-1.0.plist \
    /Library/LaunchAgents/com.adobe.AGSService.plist \
    /Library/LaunchDaemons/com.adobe.agsservice.plist \
    /Library/LaunchDaemons/com.adobe.AGService.plist; do
    [ -f "$plist" ] && [ ! -L "$plist" ] || continue
    label=$(/usr/libexec/PlistBuddy -c 'Print :Label' "$plist" 2>/dev/null || true)
    case "$label" in
        com.adobe.AdobeGCInvoker-1.0|com.adobe.AGSService|com.adobe.agsservice|com.adobe.AGService) ;;
        *) echo "Bỏ qua plist có Label không khớp: $plist" >&2; failed=1; continue ;;
    esac
    case "$plist" in
        /Library/LaunchDaemons/*) /bin/launchctl bootout system "$plist" 2>/dev/null || true ;;
        *) uid=$(/usr/bin/stat -f '%u' /dev/console); if [ "$uid" -gt 0 ]; then /bin/launchctl bootout "gui/$uid" "$plist" 2>/dev/null || true; fi ;;
    esac
    if /bin/rm -f "$plist"; then echo "Đã xoá: $plist"; else failed=1; fi
done

# Remove the original client then create a root-owned restricted placeholder.
if [ -f "$marker" ] && [ -d "$client" ] && [ ! -L "$client" ]; then
    /bin/chmod -a "$acl" "$client" 2>/dev/null || true
    /bin/chmod 755 "$client"
fi
if [ -e "$client" ]; then /bin/rm -rf -- "$client" || failed=1; fi
if [ ! -e "$client" ]; then
    /bin/mkdir "$client" || failed=1
fi
if [ -d "$client" ] && [ ! -L "$client" ]; then
    /usr/bin/touch "$marker" || failed=1
    /usr/sbin/chown root:wheel "$client" || failed=1
    /bin/chmod 000 "$client" || failed=1
    /bin/chmod -a "$acl" "$client" 2>/dev/null || true
    if ! /bin/chmod +a "$acl" "$client"; then
        echo 'Không thiết lập được ACL; chưa thể chặn việc ghi vào thư mục.' >&2
        failed=1
    fi
else
    echo 'Không tạo được thư mục chặn.' >&2
    failed=1
fi
[ "$failed" -eq 0 ] || { echo 'Có bước thất bại; kiểm tra thông báo.' >&2; exit 1; }
echo 'Đã xử lý. Tiến trình cài đặt có quyền quản trị vẫn có thể thay đổi ACL hoặc cài lại dịch vụ.'
