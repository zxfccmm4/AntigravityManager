#!/usr/bin/env bash
set -euo pipefail

export PATH="$HOME/.cargo/bin:$PATH"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

echo "==> Running Rust tests"
cargo test --manifest-path "$ROOT_DIR/Cargo.toml" --workspace

echo "==> Building release agm CLI"
cargo build --manifest-path "$ROOT_DIR/Cargo.toml" --release -p agm-cli

echo "==> Building Tauri v2 Desktop App"
cd "$ROOT_DIR/apps/desktop"
pnpm tauri build
