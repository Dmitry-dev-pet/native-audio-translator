#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
APP_DIR="$(./scripts/build-app-bundle.sh)"
open "${APP_DIR}"
echo "Opened ${APP_DIR}"
