#!/usr/bin/env bash
# Run qhen_serve in HTTP proxy mode (no Wi-Fi AP needed; works with WSL mirrored networking).
# Prints:  [+] Configure HTTP proxy on Portal: <HOST_IP>:8080   <- type that into the Portal.
# Keep it running from before the Portal proxy setup until Android 15 is installed.
set -euo pipefail
cd "$HOME"
exec ./Q-HEN/host/qhen_serve/qhen_serve --proxy \
    --web-dir psportal-6.0.0-root/build/www_fw73 "$@"
