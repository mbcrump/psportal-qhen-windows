#!/usr/bin/env bash
# Run qhen_serve in HTTP proxy mode (no Wi-Fi AP needed; works with WSL mirrored networking).
# Prints:  [+] Configure HTTP proxy on Portal: <HOST_IP>:8080   <- type that into the Portal.
# Keep it running from before the Portal proxy setup until Android 15 is installed.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/_qhen_bin.sh"
cd "$HOME"
SERVE="$(qhen_bin qhen_serve)"
exec "$SERVE" --proxy --web-dir psportal-6.0.0-root/build/www_fw73 "$@"
