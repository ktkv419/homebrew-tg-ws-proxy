#!/usr/bin/env bash
set -euo pipefail

CASK_RELATIVE_PATH="Casks/tg-ws-proxy.rb"
EXPECTED_URL_PREFIX="https://github.com/Flowseal/tg-ws-proxy/releases/download/v"
EXPECTED_URL_TEMPLATE="https://github.com/Flowseal/tg-ws-proxy/releases/download/v#{version}/TgWsProxy_macos_universal.dmg"
EXPECTED_ASSET="TgWsProxy_macos_universal.dmg"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
CASK_PATH="${ROOT_DIR}/${CASK_RELATIVE_PATH}"

SKIP_DOWNLOAD="false"

usage() {
  cat <<'EOF'
Usage: scripts/validate.sh [options]

Validate the cask structure and, unless skipped, download the release asset
and verify its SHA256 checksum.

Options:
  --skip-download   Do not download the DMG (structure checks only).
  -h, --help        Show this help.
EOF
}

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --skip-download)
      SKIP_DOWNLOAD="true"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "unknown argument: $1"
      ;;
  esac
done

[ -f "$CASK_PATH" ] || die "cask not found: $CASK_PATH"

read_value() {
  local field="$1"
  sed -n "s/^  ${field} \"\\(.*\\)\"$/\\1/p" "$CASK_PATH"
}

VERSION_LINES="$(read_value version)"
SHA256_LINES="$(read_value sha256)"

[ "$(printf '%s\n' "$VERSION_LINES" | grep -c .)" -eq 1 ] ||
  die "expected exactly one version stanza"
[ "$(printf '%s\n' "$SHA256_LINES" | grep -c .)" -eq 1 ] ||
  die "expected exactly one sha256 stanza"

VERSION="$VERSION_LINES"
SHA256="$SHA256_LINES"

grep -Eq '^[0-9]+(\.[0-9]+){1,2}([-.][0-9A-Za-z.-]+)?$' <<<"$VERSION" ||
  die "invalid cask version: ${VERSION}"
grep -Eq '^[0-9a-f]{64}$' <<<"$SHA256" ||
  die "invalid SHA256: ${SHA256}"

EXPECTED_URL="${EXPECTED_URL_PREFIX}${VERSION}/${EXPECTED_ASSET}"
grep -Fq "\"${EXPECTED_URL_TEMPLATE}\"" "$CASK_PATH" ||
  die "cask does not contain the expected URL template: ${EXPECTED_URL_TEMPLATE}"

grep -Fq 'app "TG WS Proxy.app"' "$CASK_PATH" ||
  die "missing app artifact"
grep -Fq 'uninstall quit: "com.tgwsproxy.app"' "$CASK_PATH" ||
  die "missing bundle-id based uninstall stanza"
grep -Fq '"~/Library/Application Support/TgWsProxy"' "$CASK_PATH" ||
  die "missing zap path for the application's configuration"

if grep -Eq '^[[:space:]]*(on_arm|on_intel)[[:space:]]+do' "$CASK_PATH"; then
  die "architecture overrides are unexpected for the universal DMG"
fi

echo "Cask structure OK: tg-ws-proxy ${VERSION}"

if [ "$SKIP_DOWNLOAD" = "true" ]; then
  exit 0
fi

command -v curl >/dev/null 2>&1 || die "required command not found: curl"

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/tgws-validate.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT HUP INT TERM

echo "Downloading ${EXPECTED_URL}"
curl --fail --location --silent --show-error \
  --retry 3 --retry-delay 5 --connect-timeout 20 --max-time 600 \
  --output "${TMP_DIR}/${EXPECTED_ASSET}" "$EXPECTED_URL" ||
  die "failed to download ${EXPECTED_URL}"

if command -v sha256sum >/dev/null 2>&1; then
  ACTUAL_SHA256="$(sha256sum "${TMP_DIR}/${EXPECTED_ASSET}" | awk '{print $1}')"
elif command -v shasum >/dev/null 2>&1; then
  ACTUAL_SHA256="$(shasum -a 256 "${TMP_DIR}/${EXPECTED_ASSET}" | awk '{print $1}')"
else
  die "sha256sum or shasum is required"
fi

[ "$ACTUAL_SHA256" = "$SHA256" ] ||
  die "SHA256 mismatch: cask has ${SHA256}, downloaded file has ${ACTUAL_SHA256}"

echo "Checksum OK: ${ACTUAL_SHA256}"
