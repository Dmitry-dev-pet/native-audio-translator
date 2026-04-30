#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="NativeAudioTranslator"
PRODUCT_NAME="NativeAudioTranslatorApp"
CONFIGURATION="${CONFIGURATION:-debug}"
BUILD_DIR=".build/${CONFIGURATION}"
APP_DIR=".build/${APP_NAME}.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

swift build --product "${PRODUCT_NAME}" ${SWIFT_BUILD_FLAGS:-}

rm -rf "${APP_DIR}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BUILD_DIR}/${PRODUCT_NAME}" "${MACOS_DIR}/${PRODUCT_NAME}"
cp "packaging/macos/Info.plist" "${CONTENTS_DIR}/Info.plist"

chmod +x "${MACOS_DIR}/${PRODUCT_NAME}"

if command -v codesign >/dev/null 2>&1; then
  codesign --force --sign - "${APP_DIR}" >/dev/null
fi

echo "${APP_DIR}"
