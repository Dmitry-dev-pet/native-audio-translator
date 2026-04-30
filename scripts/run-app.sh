#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
swift build --product NativeAudioTranslatorApp
exec .build/debug/NativeAudioTranslatorApp
