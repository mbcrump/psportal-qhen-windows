#!/usr/bin/env bash
# Build the Android 15 GSI OTA from the decrypted 8.0.0 zip.
# Downloads Google's GSI (gsi_gms_arm64, ~1.5 GB), repacks and signs the OTA (~3-4 min).
# Add --no-wipe when updating an existing Q-HEN install and keeping user data.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/_qhen_bin.sh"
cd "$HOME/Q-HEN" || exit 1
TOOL="$(qhen_bin qhen_ota_build)"
"$TOOL" --gsi \
    -i PS_Portal_remote_player_8.0.0.zip \
    -o PS_Portal_remote_player_8.0.0_gsi.zip "$@"
ls -la PS_Portal_remote_player_8.0.0_gsi.zip
echo "GSI_DONE"
