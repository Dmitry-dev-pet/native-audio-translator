#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
echo "Use scripts/run-bundled-app.sh so macOS permissions belong to NativeAudioTranslator.app." >&2
exec ./scripts/run-bundled-app.sh
