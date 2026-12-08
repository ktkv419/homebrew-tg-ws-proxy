#!/usr/bin/env bash
set -euo pipefail

UPSTREAM_REPO="Flowseal/tg-ws-proxy"
ASSET_NAME="TgWsProxy_macos_universal.dmg"
CASK_RELATIVE_PATH="Casks/tg-ws-proxy.rb"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
CASK_PATH="${ROOT_DIR}/${CASK_RELATIVE_PATH}"

TARGET_VERSION=""
ALLOW_PRERELEASE="${ALLOW_PRERELEASE:-false}"
DRY_RUN="${DRY_RUN:-false}"

usage() {
  cat <<'EOF'
Usage: scripts/update.sh [options]

Resolve a TG WS Proxy release, download its macOS DMG, calculate SHA256 and
update Casks/tg-ws-proxy.rb. Exits without changes when already current.

Options:
  --version <tag>       Package a specific release tag (for example v1.12.0).
  --allow-prerelease    Allow a prerelease when resolving the latest release.
  --dry-run             Resolve, download and verify but do not edit the cask.
  -h, --help            Show this help.

Environment:
  GH_TOKEN / GITHUB_TOKEN   Optional GitHub API token (recommended).
  ALLOW_PRERELEASE          Same as --allow-prerelease when set to true.
  DRY_RUN                   Same as --dry-run when set to true.
EOF
}

log() {
  printf '%s\n' "$*" >&2
}

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

normalize_bool() {
  case "${1:-}" in
    true|TRUE|1|yes|YES) printf 'true' ;;
    *) printf 'false' ;;
  esac
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --version)
      [ "$#" -ge 2 ] || die "--version requires a value"
      TARGET_VERSION="$2"
      shift 2
      ;;
    --allow-prerelease)
      ALLOW_PRERELEASE="true"
      shift
      ;;
    --dry-run)
      DRY_RUN="true"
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

ALLOW_PRERELEASE="$(normalize_bool "$ALLOW_PRERELEASE")"
DRY_RUN="$(normalize_bool "$DRY_RUN")"

for command_name in curl jq ruby; do
  command -v "$command_name" >/dev/null 2>&1 || die "required command not found: $command_name"
done

[ -f "$CASK_PATH" ] || die "cask not found: $CASK_PATH"

emit() {
  local key="$1"
  local value="$2"
  if [ -n "${GITHUB_OUTPUT:-}" ]; then
    printf '%s=%s\n' "$key" "$value" >>"$GITHUB_OUTPUT"
  fi
  printf '%s=%s\n' "$key" "$value"
}

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    die "sha256sum or shasum is required"
  fi
}

version_gt() {
  ruby -e 'require "rubygems"; exit(Gem::Version.new(ARGV[0]) > Gem::Version.new(ARGV[1]) ? 0 : 1)' "$1" "$2"
}

read_cask_value() {
  local field="$1"
  sed -n "s/^  ${field} \"\\(.*\\)\"$/\\1/p" "$CASK_PATH" | head -n 1
}

api_get() {
  local url="$1"
  local output_path="$2"
  local token="${GH_TOKEN:-${GITHUB_TOKEN:-}}"
  local http_code
  local curl_args=(
    --silent
    --show-error
    --location
    --retry 3
    --retry-delay 5
    --connect-timeout 20
    --max-time 90
    --output "$output_path"
    --write-out '%{http_code}'
    --header 'Accept: application/vnd.github+json'
    --header 'X-GitHub-Api-Version: 2022-11-28'
  )

  if [ -n "$token" ]; then
    curl_args+=(--header "Authorization: Bearer ${token}")
  fi

  http_code="$(curl "${curl_args[@]}" "$url")" || die "GitHub API request failed: $url"

  case "$http_code" in
    200)
      return 0
      ;;
    403|429)
      log "GitHub API returned HTTP ${http_code}. The token may be missing, invalid, or rate-limited."
      log "Response: $(head -c 300 "$output_path" 2>/dev/null || true)"
      die "GitHub API request was rejected"
      ;;
    *)
      log "Response: $(head -c 300 "$output_path" 2>/dev/null || true)"
      die "GitHub API returned HTTP ${http_code} for ${url}"
      ;;
  esac
}

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/tgws-update.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT HUP INT TERM

CURRENT_VERSION="$(read_cask_value version)"
CURRENT_SHA256="$(read_cask_value sha256)"

[ -n "$CURRENT_VERSION" ] || die "could not read version from ${CASK_RELATIVE_PATH}"
[ -n "$CURRENT_SHA256" ] || die "could not read sha256 from ${CASK_RELATIVE_PATH}"
grep -Eq '^[0-9a-f]{64}$' <<<"$CURRENT_SHA256" ||
  die "current sha256 is not a lowercase 64-character hex digest"

latest_is_prerelease="false"
RELEASE_JSON="${TMP_DIR}/release.json"
RELEASE_LIST="${TMP_DIR}/releases.json"

if [ -n "$TARGET_VERSION" ]; then
  TAG="$TARGET_VERSION"
  case "$TAG" in
    v*) ;;
    *) TAG="v${TAG}" ;;
  esac

  grep -Eq '^v[0-9]+(\.[0-9]+){1,2}([-.][0-9A-Za-z.-]+)?$' <<<"$TAG" ||
    die "invalid release tag: ${TAG}"

  api_get "https://api.github.com/repos/${UPSTREAM_REPO}/releases/tags/${TAG}" "$RELEASE_JSON"
else
  if [ "$ALLOW_PRERELEASE" = "true" ]; then
    api_get "https://api.github.com/repos/${UPSTREAM_REPO}/releases?per_page=50" "$RELEASE_LIST"
    TAG="$(
      jq -r '.[] | select(.draft == false) | .tag_name' "$RELEASE_LIST" |
        ruby -e '
          require "rubygems"
          tags = STDIN.readlines.map(&:strip).reject(&:empty?)
          tags.select! { |tag| tag.match?(/\Av[0-9]+(\.[0-9]+){1,2}([-.][0-9A-Za-z.-]+)?\z/) }
          print tags.max_by { |tag| Gem::Version.new(tag.sub(/\Av/, "")) }.to_s
        '
    )"
    [ -n "$TAG" ] || die "no valid release tags found"
    jq --arg tag "$TAG" '.[] | select(.tag_name == $tag)' "$RELEASE_LIST" >"$RELEASE_JSON"
  else
    api_get "https://api.github.com/repos/${UPSTREAM_REPO}/releases/latest" "$RELEASE_JSON"
    TAG="$(jq -r '.tag_name // empty' "$RELEASE_JSON")"
  fi
fi

grep -Eq '^v[0-9]+(\.[0-9]+){1,2}([-.][0-9A-Za-z.-]+)?$' <<<"$TAG" ||
  die "upstream returned an invalid tag: ${TAG}"

NEW_VERSION="${TAG#v}"
DRAFT="$(jq -r '.draft' "$RELEASE_JSON")"
PRERELEASE="$(jq -r '.prerelease' "$RELEASE_JSON")"

[ "$DRAFT" = "false" ] || die "release ${TAG} is a draft"
if [ "$PRERELEASE" = "true" ] && [ "$ALLOW_PRERELEASE" != "true" ]; then
  die "release ${TAG} is a prerelease; pass --allow-prerelease to package it"
fi
latest_is_prerelease="$PRERELEASE"

if ! version_gt "$NEW_VERSION" "$CURRENT_VERSION"; then
  if [ "$NEW_VERSION" = "$CURRENT_VERSION" ]; then
    log "tg-ws-proxy is already at ${NEW_VERSION}; nothing to do"
  else
    log "upstream ${NEW_VERSION} is not newer than packaged ${CURRENT_VERSION}; refusing to downgrade"
  fi
  emit changed false
  emit previous_version "$CURRENT_VERSION"
  emit version "$CURRENT_VERSION"
  exit 0
fi

ASSET_JSON="$(jq -c --arg name "$ASSET_NAME" '.assets[] | select(.name == $name)' "$RELEASE_JSON")"
[ -n "$ASSET_JSON" ] || die "release ${TAG} does not contain ${ASSET_NAME}"

ASSET_STATE="$(printf '%s' "$ASSET_JSON" | jq -r '.state')"
ASSET_SIZE="$(printf '%s' "$ASSET_JSON" | jq -r '.size')"
ASSET_DIGEST="$(printf '%s' "$ASSET_JSON" | jq -r '.digest // empty')"
ASSET_API_URL="$(printf '%s' "$ASSET_JSON" | jq -r '.browser_download_url')"

[ "$ASSET_STATE" = "uploaded" ] || die "asset ${ASSET_NAME} is not fully uploaded"
case "$ASSET_SIZE" in
  ''|*[!0-9]*) die "asset ${ASSET_NAME} has an invalid size" ;;
esac
[ "$ASSET_SIZE" -gt 1000000 ] || die "asset ${ASSET_NAME} is unexpectedly small"

ASSET_URL="https://github.com/${UPSTREAM_REPO}/releases/download/${TAG}/${ASSET_NAME}"
RELEASE_URL="https://github.com/${UPSTREAM_REPO}/releases/tag/${TAG}"
[ "$ASSET_API_URL" = "$ASSET_URL" ] ||
  die "release asset URL mismatch: expected ${ASSET_URL}, got ${ASSET_API_URL}"

log "downloading ${ASSET_URL}"
curl --fail --location --silent --show-error \
  --retry 3 --retry-delay 5 --connect-timeout 20 --max-time 600 \
  --output "${TMP_DIR}/${ASSET_NAME}" "$ASSET_URL" ||
  die "failed to download ${ASSET_URL}"

NEW_SHA256="$(sha256_file "${TMP_DIR}/${ASSET_NAME}")"
grep -Eq '^[0-9a-f]{64}$' <<<"$NEW_SHA256" ||
  die "calculated SHA256 is invalid"

if [ -n "$ASSET_DIGEST" ]; then
  API_SHA256="${ASSET_DIGEST#sha256:}"
  [ "$API_SHA256" = "$NEW_SHA256" ] ||
    die "SHA256 mismatch: downloaded ${NEW_SHA256}, GitHub reports ${API_SHA256}"
fi

log "verified ${ASSET_NAME}: ${NEW_SHA256}"

if [ "$DRY_RUN" = "true" ]; then
  log "dry run: not modifying ${CASK_RELATIVE_PATH}"
  emit changed true
  emit dry_run true
  emit previous_version "$CURRENT_VERSION"
  emit version "$NEW_VERSION"
  emit sha256 "$NEW_SHA256"
  emit release_url "$RELEASE_URL"
  emit asset_url "$ASSET_URL"
  emit prerelease "$latest_is_prerelease"
  exit 0
fi

ruby - "$CASK_PATH" "$NEW_VERSION" "$NEW_SHA256" <<'RUBY'
path, version, sha256 = ARGV

text = File.read(path)
version_count = text.scan(/^  version "[^"]+"$/).length
sha_count = text.scan(/^  sha256 "[0-9a-f]{64}"$/).length

abort "expected exactly one version stanza, found #{version_count}" unless version_count == 1
abort "expected exactly one sha256 stanza, found #{sha_count}" unless sha_count == 1

text = text.sub(/^  version "[^"]+"$/, %(  version "#{version}"))
text = text.sub(/^  sha256 "[0-9a-f]{64}"$/, %(  sha256 "#{sha256}"))

temporary_path = "#{path}.tmp"
File.write(temporary_path, text)
File.rename(temporary_path, path)
RUBY

ruby -c "$CASK_PATH" >/dev/null || die "updated cask has invalid Ruby syntax"

if command -v brew >/dev/null 2>&1; then
  HOMEBREW_NO_AUTO_UPDATE=1 brew style "$CASK_PATH" >/dev/null ||
    die "updated cask failed brew style"
fi

log "updated ${CASK_RELATIVE_PATH}: ${CURRENT_VERSION} -> ${NEW_VERSION}"

emit changed true
emit dry_run false
emit previous_version "$CURRENT_VERSION"
emit version "$NEW_VERSION"
emit sha256 "$NEW_SHA256"
emit release_url "$RELEASE_URL"
emit asset_url "$ASSET_URL"
emit prerelease "$latest_is_prerelease"
