#!/bin/bash
# Install privileged helper for Battery Charge Limit & Fan Control.
# Usage (as root): install-helper.sh <smc_path> <skymac-power_path> <target_user>
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

SRC_SMC="${1:-}"
SRC_HELPER="${2:-}"
TARGET_USER="${3:-}"
SRC_NTFS_MACFUSE="${4:-}"

DIR=/Library/PrivilegedHelperTools
POWER="$DIR/com.opensource.skymac.power"
SMC="$DIR/com.opensource.skymac.smc"
SUDOERS=/etc/sudoers.d/skymac_power

if [ -z "$SRC_SMC" ] || [ -z "$SRC_HELPER" ] || [ -z "$TARGET_USER" ]; then
    echo "Error: Missing arguments"
    exit 1
fi

if [ ! -f "$SRC_SMC" ] || [ -L "$SRC_SMC" ] || [ ! -f "$SRC_HELPER" ] || [ -L "$SRC_HELPER" ]; then
    echo "Error: Invalid source files"
    exit 1
fi

case "$TARGET_USER" in
    *[!A-Za-z0-9._-]*|-*|.|..|ALL|root) echo "Error: invalid user name"; exit 1 ;;
esac
id -u "$TARGET_USER" >/dev/null 2>&1 || { echo "Error: unknown user"; exit 1; }

mkdir -p "$DIR" /etc/sudoers.d
chown root:wheel "$DIR"
chmod 755 "$DIR"

TMP=$(/usr/bin/mktemp /private/tmp/skymac-sudoers.XXXXXXXX)
SMC_NEW="${SMC}.new.$$"
POWER_NEW="${POWER}.new.$$"
trap '/bin/rm -f "$TMP" "$SMC_NEW" "$POWER_NEW"' EXIT

# Preserve other users' valid entries on multi-user Macs while updating TARGET_USER
if [ -f "$SUDOERS" ]; then
    /usr/bin/grep -v "^${TARGET_USER} ALL=(root) NOPASSWD: " "$SUDOERS" > "$TMP" || true
fi
echo "$TARGET_USER ALL=(root) NOPASSWD: $POWER" >> "$TMP"
/usr/sbin/visudo -cf "$TMP" >/dev/null

# Stage binaries first and atomically swap only after visudo validation passes
/usr/bin/install -o root -g wheel -m 755 "$SRC_SMC" "$SMC_NEW"
/usr/bin/install -o root -g wheel -m 755 "$SRC_HELPER" "$POWER_NEW"
/bin/mv -f "$SMC_NEW" "$SMC"
/bin/mv -f "$POWER_NEW" "$POWER"
/usr/bin/install -o root -g wheel -m 440 "$TMP" "$SUDOERS"

# Also refresh already-installed ntfs-3g-macfuse with the bundled /dev/rdisk-accelerated binary
if [ -n "$SRC_NTFS_MACFUSE" ] && [ -f "$SRC_NTFS_MACFUSE" ] && [ ! -L "$SRC_NTFS_MACFUSE" ]; then
    for DST_NTFS in "/usr/local/bin/ntfs-3g-macfuse" "/Library/Application Support/SkyMyMac/ntfs/ntfs-3g-macfuse"; do
        if [ -f "$DST_NTFS" ] && [ ! -L "$DST_NTFS" ]; then
            NTFS_NEW="${DST_NTFS}.new.$$"
            /usr/bin/install -o root -g wheel -m 755 "$SRC_NTFS_MACFUSE" "$NTFS_NEW"
            /bin/mv -f "$NTFS_NEW" "$DST_NTFS"
        fi
    done
fi

trap - EXIT
/bin/rm -f "$TMP"
echo "SUCCESS"
