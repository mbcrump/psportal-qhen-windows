#!/usr/bin/env bash
# Android SDK: Build-Tools 34.0.0, Platform android-34, NDK 26.3.11579264. Run as user.
set -euo pipefail
export ANDROID_HOME="$HOME/Android/Sdk"
mkdir -p "$ANDROID_HOME"

if [ ! -x "$HOME/.local/bin/android" ]; then
    curl -fsSL https://dl.google.com/android/cli/latest/linux_x86_64/install.sh | bash
fi
export PATH="$HOME/.local/bin:$PATH"

"$HOME/.local/bin/android" --no-metrics sdk install \
    "build-tools;34.0.0" "platforms;android-34" "ndk;26.3.11579264" </dev/null

CC="$ANDROID_HOME/ndk/26.3.11579264/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android33-clang"
if [ -x "$CC" ]; then
    echo "NDK_OK: $CC"
else
    echo "NDK_MISSING: $CC" >&2
    echo "--- google sdk root contents:" >&2
    ls -la "$ANDROID_HOME" >&2 || true
    exit 1
fi
ls -d "$ANDROID_HOME/build-tools/34.0.0" "$ANDROID_HOME/platforms/android-34"
echo "SDK_DONE"
