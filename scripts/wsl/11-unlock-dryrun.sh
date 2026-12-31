#!/usr/bin/env bash
# READ-ONLY preflight for the bootloader unlock: pushes qhen_unlock and runs --install --dry-run.
# Usage: PORTAL_IP=<PORTAL_IP> ./11-unlock-dryrun.sh
set -uo pipefail
PORTAL_IP="${PORTAL_IP:?set PORTAL_IP to the Portal LAN address}"
export ANDROID_ADB_SERVER_PORT="${ANDROID_ADB_SERVER_PORT:-5038}"
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/_qhen_bin.sh"
cd "$HOME/Q-HEN" || exit 1

TOOL="$(qhen_bin qhen_unlock)" || exit 1

adb -s "$PORTAL_IP:5555" push "$TOOL" /data/local/tmp/qhen_unlock || exit 2
adb -s "$PORTAL_IP:5555" shell chmod 755 /data/local/tmp/qhen_unlock || exit 3
adb -s "$PORTAL_IP:5555" shell /data/local/tmp/qhen_unlock --install --dry-run
echo "DRYRUN_RC=$?"
