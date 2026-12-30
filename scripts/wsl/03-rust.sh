#!/usr/bin/env bash
# Rust toolchain + the two targets Q-HEN needs. Run as user.
set -euo pipefail
if [ ! -x "$HOME/.cargo/bin/rustup" ]; then
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs \
        | sh -s -- -y --no-modify-path --default-toolchain stable --profile minimal
fi
. "$HOME/.cargo/env"
rustup component add rustfmt
rustup target add aarch64-linux-android aarch64-unknown-linux-musl
rustc --version
cargo --version
echo "RUST_DONE"
