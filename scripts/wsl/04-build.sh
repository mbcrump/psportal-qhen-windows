#!/usr/bin/env bash
# Build all Q-HEN host + Android artifacts (README "Build"). Run as user.
set -euo pipefail
. "$HOME/.cargo/env"
export ANDROID_HOME="$HOME/Android/Sdk"
export PATH="$HOME/.local/bin:$ANDROID_HOME/tools:$ANDROID_HOME/tools/bin:$ANDROID_HOME/platform-tools:$PATH"
cd "$HOME/Q-HEN"

cargo fetch --locked
make -j"$(nproc)"

echo "--- artifacts:"
ls -la host/qhen_ota_build/qhen_ota_build \
       host/qhen_serve/qhen_serve \
       host/qhen_validate/qhen_validate \
       android/qhen_pup_decrypt/qhen_pup_decrypt \
       android/qhen_unlock/qhen_unlock
echo "BUILD_DONE"
