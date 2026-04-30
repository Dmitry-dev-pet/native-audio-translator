#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="NativeAudioTranslator"
PRODUCT_NAME="NativeAudioTranslatorApp"
CONFIGURATION="${CONFIGURATION:-debug}"
BUILD_DIR=".build/${CONFIGURATION}"
APP_DIR=".build/${APP_NAME}.app"
STAGING_ROOT="$(mktemp -d)"
STAGING_APP_DIR="${STAGING_ROOT}/${APP_NAME}.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
SIGNING_KEYCHAIN="${PWD}/.build/native-audio-translator-signing.keychain-db"
SIGNING_PASSWORD="${NATIVE_AUDIO_TRANSLATOR_KEYCHAIN_PASSWORD:-native-audio-translator}"
SIGNING_IDENTITY="Native Audio Translator Local"

swift build --product "${PRODUCT_NAME}" ${SWIFT_BUILD_FLAGS:-} >&2

trap 'rm -rf "${STAGING_ROOT}"' EXIT

CONTENTS_DIR="${STAGING_APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

rm -rf "${STAGING_APP_DIR}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BUILD_DIR}/${PRODUCT_NAME}" "${MACOS_DIR}/${PRODUCT_NAME}"
cp "packaging/macos/Info.plist" "${CONTENTS_DIR}/Info.plist"

chmod +x "${MACOS_DIR}/${PRODUCT_NAME}"

ensure_signing_identity() {
  if security find-identity -v -p codesigning "${SIGNING_KEYCHAIN}" 2>/dev/null | grep -q "${SIGNING_IDENTITY}"; then
    if security unlock-keychain -p "${SIGNING_PASSWORD}" "${SIGNING_KEYCHAIN}" 2>/dev/null; then
      return
    fi

    rm -f "${SIGNING_KEYCHAIN}"
  else
    rm -f "${SIGNING_KEYCHAIN}"
  fi

  if security find-identity -v -p codesigning "${SIGNING_KEYCHAIN}" 2>/dev/null | grep -q "${SIGNING_IDENTITY}"; then
    return
  fi

  local tmp_dir
  tmp_dir="$(mktemp -d)"
  local openssl_config="${tmp_dir}/openssl.cnf"
  local key_path="${tmp_dir}/signing.key"
  local cert_path="${tmp_dir}/signing.crt"
  local p12_path="${tmp_dir}/signing.p12"

  cat > "${openssl_config}" <<EOF
[ req ]
distinguished_name = dn
x509_extensions = v3_req
prompt = no

[ dn ]
CN = ${SIGNING_IDENTITY}

[ v3_req ]
keyUsage = critical, digitalSignature
extendedKeyUsage = codeSigning
basicConstraints = critical, CA:false
subjectKeyIdentifier = hash
EOF

  openssl req -newkey rsa:2048 -nodes -x509 -days 3650 \
    -config "${openssl_config}" \
    -extensions v3_req \
    -keyout "${key_path}" \
    -out "${cert_path}" >&2
  openssl pkcs12 -export \
    -inkey "${key_path}" \
    -in "${cert_path}" \
    -name "${SIGNING_IDENTITY}" \
    -out "${p12_path}" \
    -passout "pass:${SIGNING_PASSWORD}" >&2

  security create-keychain -p "${SIGNING_PASSWORD}" "${SIGNING_KEYCHAIN}" >&2
  security unlock-keychain -p "${SIGNING_PASSWORD}" "${SIGNING_KEYCHAIN}" >&2
  security import "${p12_path}" \
    -k "${SIGNING_KEYCHAIN}" \
    -P "${SIGNING_PASSWORD}" \
    -T /usr/bin/codesign >&2
  security add-trusted-cert -r trustRoot -k "${SIGNING_KEYCHAIN}" "${cert_path}" >&2
  security set-key-partition-list \
    -S apple-tool:,apple:,codesign: \
    -s \
    -k "${SIGNING_PASSWORD}" \
    "${SIGNING_KEYCHAIN}" >&2
}

if command -v codesign >/dev/null 2>&1; then
  ensure_signing_identity
  security unlock-keychain -p "${SIGNING_PASSWORD}" "${SIGNING_KEYCHAIN}" >&2
  security set-key-partition-list \
    -S apple-tool:,apple:,codesign: \
    -s \
    -k "${SIGNING_PASSWORD}" \
    "${SIGNING_KEYCHAIN}" >&2
  security list-keychains -d user -s \
    "${SIGNING_KEYCHAIN}" \
    "${HOME}/Library/Keychains/login.keychain-db" \
    /Library/Keychains/System.keychain >&2
  xattr -cr "${STAGING_APP_DIR}"
  find "${STAGING_APP_DIR}" -exec xattr -d com.apple.FinderInfo {} + 2>/dev/null || true
  find "${STAGING_APP_DIR}" -exec xattr -d 'com.apple.fileprovider.fpfs#P' {} + 2>/dev/null || true
  codesign --force --sign "${SIGNING_IDENTITY}" --keychain "${SIGNING_KEYCHAIN}" "${STAGING_APP_DIR}" >&2
fi

rm -rf "${APP_DIR}"
ditto --noextattr --noqtn "${STAGING_APP_DIR}" "${APP_DIR}"

echo "${APP_DIR}"
