#!/usr/bin/env bash
set -euo pipefail

# Run CatchMoonIOSCore SwiftPM unit tests and build the Universal iPadOS/iOS
# app bundle for iOS Simulator via xcodebuild.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_ROOT="$(cd "${IOS_DIR}/.." && pwd)"

PROJECT_PATH="${IOS_DIR}/CatchMoonIOS.xcodeproj"
SCHEME_NAME="CatchMoonIOS"
DERIVED_DATA="${REPO_ROOT}/build/ios-derived"
DESTINATION="platform=iOS Simulator,name=iPad Pro 11-inch (M4)"
ICON_PATH="${IOS_DIR}/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"

usage() {
  cat <<EOF
Usage: $(basename "$0") [--destination <xcodebuild-destination>]

Options:
  --destination <dest>  Override xcodebuild simulator destination
                        (default: ${DESTINATION})
  -h, --help            Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --destination)
      [[ $# -ge 2 ]] || { echo "Error: --destination requires a value" >&2; exit 1; }
      DESTINATION="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: Unknown argument '$1'" >&2
      usage >&2
      exit 1
      ;;
  esac
done

log() {
  printf '[build-ios-simulator] %s\n' "$*"
}

fail() {
  printf '[build-ios-simulator] ERROR: %s\n' "$*" >&2
  exit 1
}

[[ "$(uname -s)" == "Darwin" ]] || fail "This script must be run on macOS with Xcode installed."

for cmd in swift xcodebuild python3; do
  command -v "${cmd}" >/dev/null 2>&1 || fail "Required tool '${cmd}' is not installed."
done

# 1. Verify built web frontend exists
"${SCRIPT_DIR}/sync-web-assets.sh"

# 2. Ensure iOS 1024x1024 AppIcon exists
if [[ ! -f "${ICON_PATH}" ]]; then
  log "Generating iOS AppIcon-1024.png..."
  python3 "${SCRIPT_DIR}/generate-ios-icon.py"
fi

# 3. Run CatchMoonIOSCore SwiftPM unit tests
log "Running SwiftPM unit tests (ios/)..."
swift test --package-path "${IOS_DIR}"

# 4. Build CatchMoonIOS for iOS Simulator (unsigned)
log "Building ${SCHEME_NAME} for ${DESTINATION}..."
xcodebuild \
  -project "${PROJECT_PATH}" \
  -scheme "${SCHEME_NAME}" \
  -sdk iphonesimulator \
  -destination "${DESTINATION}" \
  -derivedDataPath "${DERIVED_DATA}" \
  build \
  CODE_SIGNING_ALLOWED=NO

APP_PATH="${DERIVED_DATA}/Build/Products/Debug-iphonesimulator/CatchMoonIOS.app"
log "Build succeeded."
if [[ -d "${APP_PATH}" ]]; then
  log "Simulator App Bundle: ${APP_PATH}"
fi
