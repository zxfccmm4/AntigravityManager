#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

if [ -z "${DEVELOPER_DIR:-}" ]; then
  if [ -d "/Applications/Xcode.app/Contents/Developer" ]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
  else
    XCODE_CANDIDATE="$(ls -d /Applications/Xcode*.app/Contents/Developer 2>/dev/null | head -n 1 || true)"
    if [ -n "$XCODE_CANDIDATE" ]; then
      export DEVELOPER_DIR="$XCODE_CANDIDATE"
    fi
  fi
fi

if command -v xcodegen >/dev/null 2>&1; then
  xcodegen generate >/dev/null
fi

DERIVED="$ROOT_DIR/.build_derived"
xcodebuild \
  -project AntigravityManager.xcodeproj \
  -scheme AntigravityManager \
  -configuration Debug \
  -destination 'platform=macOS,variant=Mac Catalyst' \
  -derivedDataPath "$DERIVED" \
  build \
  CODE_SIGN_IDENTITY='-' \
  CODE_SIGNING_REQUIRED=NO

APP_PATH="$DERIVED/Build/Products/Debug-maccatalyst/AntigravityManager.app"
echo "Built: $APP_PATH"
open "$APP_PATH"
