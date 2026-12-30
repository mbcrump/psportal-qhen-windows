#!/usr/bin/env bash
# Clone Q-HEN + the 6.0.0 exploit repo into $HOME (skips if already present).
set -euo pipefail
cd "$HOME"
[ -d Q-HEN ] || git clone https://github.com/TheOfficialFloW/Q-HEN.git
[ -d psportal-6.0.0-root ] || git clone https://github.com/milh0usec/psportal-6.0.0-root
ls -d "$HOME/Q-HEN" "$HOME/psportal-6.0.0-root"
echo "CLONE_DONE"
