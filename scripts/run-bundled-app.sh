#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
echo "Deprecated: use ./scripts/build-app-bundle.sh only before granting permissions, then ./scripts/open-app.sh." >&2
exec ./scripts/open-app.sh
