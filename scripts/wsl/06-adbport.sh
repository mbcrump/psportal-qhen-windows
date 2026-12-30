#!/usr/bin/env bash
# Add Q-HEN/toolchain env to ~/.bashrc (idempotent).
# ANDROID_ADB_SERVER_PORT matters: Windows adb.exe owns 127.0.0.1:5037 and WSL mirrored networking
# shares loopback, so the Linux `adb start-server` would hang on EADDRINUSE.
# NOTE: non-interactive shells (`bash -lc "..."`) do NOT apply these exports - export them in scripts.
set -euo pipefail
if ! grep -q 'Q-HEN: ANDROID_ADB_SERVER_PORT' "$HOME/.bashrc"; then
    cat >> "$HOME/.bashrc" <<'EOF'

# Q-HEN: toolchain + Windows-adb port clash workaround (WSL mirrored networking)
export ANDROID_HOME="$HOME/Android/Sdk"
export PATH="$PATH:$ANDROID_HOME/tools:$ANDROID_HOME/tools/bin:$ANDROID_HOME/platform-tools"
export ANDROID_ADB_SERVER_PORT=5038
EOF
fi
tail -6 "$HOME/.bashrc"
echo "BASHRC_DONE"
