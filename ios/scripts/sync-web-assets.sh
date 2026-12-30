#!/usr/bin/env bash
set -euo pipefail

# Verify built web assets in ../dist and optionally sync them into a destination
# directory (e.g. Xcode's "${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/web").

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
DIST_DIR="${REPO_ROOT}/dist"

log() {
  printf '[sync-web-assets] %s\n' "$*"
}

fail() {
  printf '[sync-web-assets] ERROR: %s\n' "$*" >&2
  exit 1
}

if [[ ! -f "${DIST_DIR}/index.html" ]]; then
  fail "Missing ${DIST_DIR}/index.html. Run 'npm run build' in the repository root before building the iOS/iPadOS app."
fi

if [[ $# -ge 1 && -n "$1" ]]; then
  DEST_DIR="$1"
  mkdir -p "${DEST_DIR}"
  if command -v rsync >/dev/null 2>&1; then
    rsync -a --delete "${DIST_DIR}/" "${DEST_DIR}/"
  else
    rm -rf "${DEST_DIR:?}"/*
    cp -R "${DIST_DIR}/." "${DEST_DIR}/"
  fi
  FILE_COUNT="$(find "${DEST_DIR}" -type f | wc -l | tr -d ' ')"
  log "Synced ${FILE_COUNT} web asset files from dist/ -> ${DEST_DIR}"
else
  FILE_COUNT="$(find "${DIST_DIR}" -type f | wc -l | tr -d ' ')"
  TOTAL_SIZE="$(du -sh "${DIST_DIR}" | awk '{print $1}')"
  log "Verified dist/index.html (${FILE_COUNT} files, ${TOTAL_SIZE})."
  log "Pass a target directory as \$1 to copy dist/ into an app bundle's web/ folder."
fi
