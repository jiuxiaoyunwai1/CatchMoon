#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IOS_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_ROOT="$(cd "${IOS_DIR}/.." && pwd)"

PROJECT="${IOS_DIR}/CatchMoonIOS.xcodeproj"
SCHEME="CatchMoonIOS"
DERIVED_DATA="${REPO_ROOT}/build/ios-ipa-derived"
OUT_DIR="${REPO_ROOT}/build/ios-ipa"
IPA_PATH="${OUT_DIR}/CatchMoon-iPadOS-iOS-arm64-unsigned.ipa"

log() {
  printf '[build-ios-ipa] %s\n' "$*"
}

fail() {
  printf '[build-ios-ipa] ERROR: %s\n' "$*" >&2
  exit 1
}

[[ "$(uname -s)" == "Darwin" ]] || fail "This script must be run on macOS with Xcode."
for cmd in xcodebuild lipo strip zip shasum python3; do
  command -v "${cmd}" >/dev/null 2>&1 || fail "Required tool '${cmd}' is not installed."
done

# 1. Verify dist/ and AppIcon exist
"${SCRIPT_DIR}/sync-web-assets.sh"
ICON_PNG="${IOS_DIR}/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"
if [[ ! -f "${ICON_PNG}" ]]; then
  log "Generating iOS AppIcon..."
  python3 "${SCRIPT_DIR}/generate-ios-icon.py"
fi

# 2. Build unsigned Release arm64 .app for iphoneos
log "Building ${SCHEME} (Release, iphoneos arm64, unsigned)..."
rm -rf "${DERIVED_DATA}" "${OUT_DIR}"
mkdir -p "${OUT_DIR}"

xcodebuild \
  -project "${PROJECT}" \
  -scheme "${SCHEME}" \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "${DERIVED_DATA}" \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  OTHER_SWIFT_FLAGS="\$(inherited) -file-prefix-map ${REPO_ROOT}=CatchMoon -debug-prefix-map ${REPO_ROOT}=CatchMoon" \
  build >/tmp/catchmoon-ios-ipa-build.log || {
    tail -n 60 /tmp/catchmoon-ios-ipa-build.log >&2
    fail "xcodebuild failed."
  }
rm -f /tmp/catchmoon-ios-ipa-build.log

APP_PATH="${DERIVED_DATA}/Build/Products/Release-iphoneos/${SCHEME}.app"
[[ -d "${APP_PATH}" ]] || fail "Built app not found at ${APP_PATH}."
[[ -f "${APP_PATH}/web/index.html" ]] || fail "Bundled web/index.html missing inside ${APP_PATH}."

# 3. Verify arm64 architecture and strip local debug symbols
BIN_PATH="${APP_PATH}/${SCHEME}"
ARCHS="$(lipo -archs "${BIN_PATH}" | tr -s '[:space:]' ' ' | sed 's/^ //; s/ $//')"
log "Binary architectures: ${ARCHS}"
[[ "${ARCHS}" == "arm64" ]] || fail "Expected strictly 'arm64' binary, got '${ARCHS}'."

log "Stripping local debug symbols..."
strip "${BIN_PATH}"
if strings -a "${BIN_PATH}" | grep -q "/Users/"; then
  fail "Local /Users/ path leaked into iOS binary strings."
fi
if nm -pa "${BIN_PATH}" 2>/dev/null | grep -q "/Users/"; then
  fail "Local /Users/ path leaked into iOS binary symbol table."
fi

# 4. Package standard Payload/CatchMoonIOS.app -> .ipa
STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "${STAGE_DIR}"' EXIT
mkdir -p "${STAGE_DIR}/Payload"
cp -R "${APP_PATH}" "${STAGE_DIR}/Payload/${SCHEME}.app"
if [[ -d "${IOS_DIR}/Resources/zh-Hans.lproj" ]]; then
  cp -R "${IOS_DIR}/Resources/zh-Hans.lproj" "${STAGE_DIR}/Payload/${SCHEME}.app/"
fi
rm -rf "${STAGE_DIR}/Payload/${SCHEME}.app/_CodeSignature"

log "Creating ${IPA_PATH}..."
(cd "${STAGE_DIR}" && zip -r -y -q "${IPA_PATH}" Payload)

SIZE="$(du -sh "${IPA_PATH}" | awk '{print $1}')"
SHA="$(shasum -a 256 "${IPA_PATH}" | awk '{print $1}')"
cat <<EOF

================================================================
 Build Complete: CatchMoon的自习室 (iPadOS / iOS arm64 unsigned IPA)
================================================================
IPA File: ${IPA_PATH} (${SIZE})
SHA-256 : ${SHA}
================================================================
EOF
