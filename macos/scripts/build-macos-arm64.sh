#!/usr/bin/env bash
set -euo pipefail

# Build and package CatchMoon的自习室 for Apple Silicon (arm64 only).
# Produces:
#   build/macos-arm64/CatchMoon的自习室.app
#   build/macos-arm64/CatchMoon-macOS-arm64.zip
#   build/macos-arm64/CatchMoon-macOS-arm64.dmg

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

APP_DISPLAY_NAME="CatchMoon的自习室"
EXECUTABLE_NAME="CatchMoonApp"
MACOS_DIR="${REPO_ROOT}/macos"
DIST_DIR="${REPO_ROOT}/dist"
INFO_PLIST="${MACOS_DIR}/Resources/Info.plist"
ICON_FILE="${MACOS_DIR}/Resources/AppIcon.icns"
ICON_SCRIPT="${MACOS_DIR}/scripts/generate-icon.py"

OUT_DIR="${REPO_ROOT}/build/macos-arm64"
APP_BUNDLE="${OUT_DIR}/${APP_DISPLAY_NAME}.app"
ZIP_PATH="${OUT_DIR}/CatchMoon-macOS-arm64.zip"
DMG_PATH="${OUT_DIR}/CatchMoon-macOS-arm64.dmg"

REGEN_ICON=0

usage() {
  cat <<EOF
Usage: $(basename "$0") [--regen-icon]

Options:
  --regen-icon   Force regeneration of macos/Resources/AppIcon.icns before packaging
  -h, --help     Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --regen-icon)
      REGEN_ICON=1
      shift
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
  printf '[build-macos-arm64] %s\n' "$*"
}

fail() {
  printf '[build-macos-arm64] ERROR: %s\n' "$*" >&2
  exit 1
}

# 1. Verify host environment and required tools
[[ "$(uname -s)" == "Darwin" ]] || fail "This build script must be run on macOS."

HOST_ARCH="$(uname -m)"
if [[ "${HOST_ARCH}" != "arm64" ]]; then
  log "Warning: Host architecture is ${HOST_ARCH}; cross-compiling strictly for arm64."
fi

for cmd in swift lipo codesign ditto hdiutil xattr shasum python3; do
  command -v "${cmd}" >/dev/null 2>&1 || fail "Required tool '${cmd}' is not installed."
done

# 2. Ensure web frontend dist/ has been built
if [[ ! -f "${DIST_DIR}/index.html" ]]; then
  fail "Web build missing (${DIST_DIR}/index.html not found). Run 'npm run build' in ${REPO_ROOT} first."
fi

[[ -f "${INFO_PLIST}" ]] || fail "Missing Info.plist at ${INFO_PLIST}."

# 3. Generate AppIcon.icns if missing or requested
if [[ "${REGEN_ICON}" -eq 1 || ! -f "${ICON_FILE}" ]]; then
  log "Generating AppIcon.icns..."
  python3 "${ICON_SCRIPT}"
fi
[[ -f "${ICON_FILE}" ]] || fail "AppIcon.icns was not found at ${ICON_FILE}."

# 4. Build Swift release binary strictly for Apple Silicon (arm64)
log "Building ${EXECUTABLE_NAME} (release, arm64)..."
swift build -c release --arch arm64 --package-path "${MACOS_DIR}" \
  -Xswiftc -file-prefix-map -Xswiftc "${REPO_ROOT}=CatchMoon" \
  -Xswiftc -debug-prefix-map -Xswiftc "${REPO_ROOT}=CatchMoon"

BIN_DIR="$(swift build -c release --arch arm64 --package-path "${MACOS_DIR}" --show-bin-path)"
BUILT_BIN="${BIN_DIR}/${EXECUTABLE_NAME}"
[[ -x "${BUILT_BIN}" ]] || fail "Built executable not found at ${BUILT_BIN}."

# 5. Strictly verify arm64-only architecture
ARCHS="$(lipo -archs "${BUILT_BIN}" | tr -s '[:space:]' ' ' | sed 's/^ //; s/ $//')"
log "Binary architectures: ${ARCHS}"
if [[ "${ARCHS}" != "arm64" ]]; then
  fail "Expected strictly 'arm64' binary, but got '${ARCHS}'."
fi

# 6. Assemble .app bundle
log "Assembling ${APP_BUNDLE}..."
mkdir -p "${OUT_DIR}"
rm -rf "${APP_BUNDLE}" "${ZIP_PATH}" "${DMG_PATH}"

mkdir -p \
  "${APP_BUNDLE}/Contents/MacOS" \
  "${APP_BUNDLE}/Contents/Resources/web"

cp "${BUILT_BIN}" "${APP_BUNDLE}/Contents/MacOS/${EXECUTABLE_NAME}"
chmod 755 "${APP_BUNDLE}/Contents/MacOS/${EXECUTABLE_NAME}"
log "Stripping local debug symbols from binary..."
strip "${APP_BUNDLE}/Contents/MacOS/${EXECUTABLE_NAME}"
if strings -a "${APP_BUNDLE}/Contents/MacOS/${EXECUTABLE_NAME}" | grep -q "/Users/"; then
  fail "Local /Users/ path leaked into release binary strings."
fi
if nm -pa "${APP_BUNDLE}/Contents/MacOS/${EXECUTABLE_NAME}" 2>/dev/null | grep -q "/Users/"; then
  fail "Local /Users/ path leaked into release binary symbol table."
fi
cp "${INFO_PLIST}" "${APP_BUNDLE}/Contents/Info.plist"
cp "${ICON_FILE}" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
cp -R "${DIST_DIR}/." "${APP_BUNDLE}/Contents/Resources/web/"

# 7. Strip extended attributes and ad-hoc sign
log "Clearing extended attributes and applying ad-hoc signature..."
xattr -cr "${APP_BUNDLE}"
codesign --force --deep --sign - "${APP_BUNDLE}"
codesign --verify --deep --strict "${APP_BUNDLE}"

# 8. Package portable ZIP
log "Creating portable ZIP: ${ZIP_PATH}..."
ditto -c -k --sequesterRsrc --keepParent "${APP_BUNDLE}" "${ZIP_PATH}"

# 9. Package drag-to-Applications DMG
DMG_STAGE="$(mktemp -d "${TMPDIR:-/tmp}/catchmoon-dmg.XXXXXX")"
cleanup() {
  rm -rf "${DMG_STAGE}"
}
trap cleanup EXIT

log "Staging DMG contents..."
ditto "${APP_BUNDLE}" "${DMG_STAGE}/${APP_DISPLAY_NAME}.app"
ln -s /Applications "${DMG_STAGE}/Applications"

log "Creating DMG: ${DMG_PATH}..."
hdiutil create \
  -volname "${APP_DISPLAY_NAME}" \
  -srcfolder "${DMG_STAGE}" \
  -ov \
  -format UDZO \
  "${DMG_PATH}"

# 10. Print build summary with sizes and SHA-256 checksums
echo ""
echo "================================================================"
echo " Build Complete: ${APP_DISPLAY_NAME} (macOS Apple Silicon arm64)"
echo "================================================================"
echo "App Bundle : ${APP_BUNDLE} ($(du -sh "${APP_BUNDLE}" | awk '{print $1}'))"
echo "ZIP Archive: ${ZIP_PATH} ($(du -sh "${ZIP_PATH}" | awk '{print $1}'))"
echo "DMG Image  : ${DMG_PATH} ($(du -sh "${DMG_PATH}" | awk '{print $1}'))"
echo ""
echo "SHA-256 Checksums:"
shasum -a 256 "${ZIP_PATH}" "${DMG_PATH}"
echo "================================================================"
