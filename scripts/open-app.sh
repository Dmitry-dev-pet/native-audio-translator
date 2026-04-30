#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

APP_DIR=".build/NativeAudioTranslator.app"

if [ ! -d "${APP_DIR}" ]; then
  echo "${APP_DIR} does not exist. Run ./scripts/build-app-bundle.sh first." >&2
  exit 1
fi

open "${APP_DIR}"
echo "Opened ${APP_DIR}"
