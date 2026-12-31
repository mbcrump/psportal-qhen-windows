#!/usr/bin/env bash
# Build all Q-HEN host + Android artifacts (README "Build"). Run as user.
# Works with both upstream layouts: current build/host + build/android (upstream commit ee3b3bf
# "use build dir") and the older in-tree host/<name>/<name> / android/<name>/<name> paths.
set -euo pipefail
. "$HOME/.cargo/env"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Android/Sdk}"
export PATH="$HOME/.local/bin:$ANDROID_HOME/tools:$ANDROID_HOME/tools/bin:$ANDROID_HOME/platform-tools:$PATH"
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/_qhen_bin.sh"
cd "$HOME/Q-HEN"

cargo fetch --locked
make -j"$(nproc)"

echo "--- artifacts:"
for n in qhen_serve qhen_ota_build qhen_validate qhen_pup_decrypt qhen_unlock qhen_init qhen_unlock_init; do
    if p="$(qhen_bin "$n" 2>/dev/null)"; then
        printf '  %-16s %s (%s bytes)\n' "$n" "$p" "$(stat -c %s "$p")"
    else
        printf '  %-16s MISSING\n' "$n"
    fi
done
echo "--- kernel module / apks:"
ls -la android/qhen_kmod/build/*/qhen.ko build/android/apps/*/*.apk android/apps/*/*.apk 2>/dev/null || true
echo "BUILD_DONE"
