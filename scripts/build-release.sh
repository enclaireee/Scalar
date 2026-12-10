#!/usr/bin/env bash
set -euo pipefail

# Scalar macOS Release Builder & Packager
# Builds Engine/scalar-engine, generates Scalar.xcodeproj, compiles Release Scalar.app,
# verifies bundle integrity & zero WebKit linkage, and optionally creates .zip, .dmg,
# SHA-256 checksums, and dist/appcast.json.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

CHECK_ONLY=0
NO_PACKAGE=0
VERSION="${SCALAR_VERSION:-}"
FEED_BASE_URL="${SCALAR_FEED_BASE_URL:-https://github.com/taufanzamzami/Scalar/releases/download}"
ARCH="${SCALAR_ARCH:-arm64}"
DERIVED_DATA="${REPO_ROOT}/build/DerivedData"
DIST_DIR="${REPO_ROOT}/dist"

usage() {
    cat <<'EOF'
Usage: scripts/build-release.sh [OPTIONS]

Options:
  --check-only            Validate toolchain, dependencies, and configuration without building
  --no-package            Build and verify Release Scalar.app without creating .zip/.dmg/appcast
  --version <semver>      Override marketing version (defaults to MARKETING_VERSION in project.yml)
  --feed-base-url <url>   Base download URL prefix for dist/appcast.json
  --arch <arch>           Target architecture label for release artifacts (default: arm64)
  -h, --help              Show this help message

Environment:
  USE_GIAC=0|1            Force libgiac support off or on (default: auto-detect via Homebrew)
  HOMEBREW_PREFIX=<path>  Override Homebrew prefix (default: auto-detected)
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --check-only)
            CHECK_ONLY=1
            shift
            ;;
        --no-package)
            NO_PACKAGE=1
            shift
            ;;
        --version)
            [[ $# -ge 2 ]] || { echo "Error: --version requires an argument" >&2; exit 1; }
            VERSION="${2#v}"
            shift 2
            ;;
        --feed-base-url)
            [[ $# -ge 2 ]] || { echo "Error: --feed-base-url requires an argument" >&2; exit 1; }
            FEED_BASE_URL="${2%/}"
            shift 2
            ;;
        --arch)
            [[ $# -ge 2 ]] || { echo "Error: --arch requires an argument" >&2; exit 1; }
            ARCH="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Error: Unknown option '$1'" >&2
            usage >&2
            exit 1
            ;;
    esac
done

log() {
    printf '==> %s\n' "$*"
}

fail() {
    printf 'ERROR: %s\n' "$*" >&2
    exit 1
}

require_cmd() {
    command -v "$1" >/dev/null 2>&1 || fail "Required tool '$1' not found in PATH."
}

# Resolve Homebrew prefix
if [[ -z "${HOMEBREW_PREFIX:-}" ]]; then
    if command -v brew >/dev/null 2>&1; then
        HOMEBREW_PREFIX="$(brew --prefix)"
    elif [[ -d /opt/homebrew ]]; then
        HOMEBREW_PREFIX="/opt/homebrew"
    else
        HOMEBREW_PREFIX="/usr/local"
    fi
fi

# Resolve version from project.yml if not explicitly specified
if [[ -z "$VERSION" ]]; then
    VERSION="$(awk -F': ' '/MARKETING_VERSION:/ { gsub(/"/, "", $2); gsub(/ /, "", $2); print $2; exit }' "${REPO_ROOT}/project.yml")"
    VERSION="${VERSION:-1.0.0}"
fi

# Detect optional Giac support
if [[ -n "${USE_GIAC:-}" ]]; then
    EFFECTIVE_USE_GIAC="${USE_GIAC}"
elif [[ -f "${HOMEBREW_PREFIX}/opt/giac/include/giac/giac.h" ]]; then
    EFFECTIVE_USE_GIAC=1
else
    EFFECTIVE_USE_GIAC=0
fi

log "Scalar Release Configuration"
echo "    Repo root:        ${REPO_ROOT}"
echo "    Version:          ${VERSION}"
echo "    Architecture:     ${ARCH}"
echo "    Homebrew prefix:  ${HOMEBREW_PREFIX}"
echo "    USE_GIAC:         ${EFFECTIVE_USE_GIAC}"

# 1. Prerequisite checks
log "Checking required tools and C++ dependencies..."
for tool in clang++ make xcodegen xcodebuild ditto shasum otool hdiutil python3; do
    require_cmd "$tool"
done

for dep in gmp mpfr eigen yyjson; do
    if [[ ! -d "${HOMEBREW_PREFIX}/opt/${dep}" ]]; then
        fail "Missing Homebrew dependency '${dep}' at ${HOMEBREW_PREFIX}/opt/${dep}. Install with: brew install gmp mpfr eigen yyjson xcodegen"
    fi
done

[[ -f "${REPO_ROOT}/project.yml" ]] || fail "project.yml not found at ${REPO_ROOT}/project.yml"
[[ -f "${REPO_ROOT}/Engine/Makefile" ]] || fail "Engine/Makefile not found at ${REPO_ROOT}/Engine/Makefile"

if [[ "$CHECK_ONLY" -eq 1 ]]; then
    log "Prerequisite check passed cleanly (--check-only)."
    exit 0
fi

# 2. Build Engine/scalar-engine
log "Building C++17 math engine (Engine/scalar-engine, USE_GIAC=${EFFECTIVE_USE_GIAC})..."
make -C "${REPO_ROOT}/Engine" \
    HOMEBREW_PREFIX="${HOMEBREW_PREFIX}" \
    USE_GIAC="${EFFECTIVE_USE_GIAC}" \
    all

[[ -x "${REPO_ROOT}/Engine/scalar-engine" ]] || fail "Engine/scalar-engine was not produced."

# 3. Generate Xcode project
log "Generating Scalar.xcodeproj with XcodeGen..."
(
    cd "${REPO_ROOT}"
    xcodegen generate --spec "${REPO_ROOT}/project.yml"
)

# 4. Build Release Scalar.app
log "Building Release Scalar.app (version ${VERSION})..."
xcodebuild \
    -project "${REPO_ROOT}/Scalar.xcodeproj" \
    -scheme Scalar \
    -configuration Release \
    -derivedDataPath "${DERIVED_DATA}" \
    MARKETING_VERSION="${VERSION}" \
    build \
    | awk '/error:|warning:|BUILD SUCCEEDED|BUILD FAILED/ { print } END { }'

APP_PATH="${DERIVED_DATA}/Build/Products/Release/Scalar.app"
[[ -d "${APP_PATH}" ]] || fail "Release Scalar.app not found at ${APP_PATH}"

# 5. Verify bundle integrity & zero WebKit linkage
log "Verifying Scalar.app bundle integrity..."
MAIN_BIN="${APP_PATH}/Contents/MacOS/Scalar"
BUNDLED_ENGINE="${APP_PATH}/Contents/Resources/scalar-engine"
INFO_PLIST="${APP_PATH}/Contents/Info.plist"

[[ -x "${MAIN_BIN}" ]] || fail "Main binary missing or not executable: ${MAIN_BIN}"
[[ -x "${BUNDLED_ENGINE}" ]] || fail "Bundled scalar-engine missing or not executable: ${BUNDLED_ENGINE}"
[[ -f "${INFO_PLIST}" ]] || fail "Info.plist missing: ${INFO_PLIST}"

# Ensure zero WebKit / JavaScriptCore linkage
LINKED_LIBS="$(otool -L "${MAIN_BIN}")"
if echo "${LINKED_LIBS}" | grep -Eqi 'WebKit|JavaScriptCore'; then
    echo "${LINKED_LIBS}" >&2
    fail "Scalar links against WebKit or JavaScriptCore!"
fi
echo "    [OK] Main executable present (${MAIN_BIN})"
echo "    [OK] scalar-engine bundled (${BUNDLED_ENGINE})"
echo "    [OK] Zero WebKit / JavaScriptCore linkage"

PLIST_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${INFO_PLIST}" 2>/dev/null || echo "")"
[[ -n "${PLIST_VERSION}" ]] || fail "CFBundleShortVersionString missing from Info.plist"
echo "    [OK] CFBundleShortVersionString: ${PLIST_VERSION}"

if PLIST_FEED="$(/usr/libexec/PlistBuddy -c 'Print :ScalarUpdateFeedURL' "${INFO_PLIST}" 2>/dev/null)"; then
    echo "    [OK] ScalarUpdateFeedURL: ${PLIST_FEED}"
else
    echo "    [INFO] ScalarUpdateFeedURL not set in Info.plist (UpdateManager uses ScalarSettings default)"
fi

if [[ -f "${APP_PATH}/Contents/Resources/AppIcon.icns" ]]; then
    echo "    [OK] AppIcon.icns bundled"
else
    echo "    [INFO] AppIcon.icns not present in bundle Resources"
fi

if [[ "$NO_PACKAGE" -eq 1 ]]; then
    log "Build & verification complete (--no-package). App bundle: ${APP_PATH}"
    exit 0
fi

# 6. Package .zip, .dmg, SHA-256 checksums, and appcast.json
log "Packaging release artifacts into ${DIST_DIR}..."
mkdir -p "${DIST_DIR}"

ZIP_NAME="Scalar-${VERSION}-${ARCH}.zip"
DMG_NAME="Scalar-${VERSION}-${ARCH}.dmg"
ZIP_PATH="${DIST_DIR}/${ZIP_NAME}"
DMG_PATH="${DIST_DIR}/${DMG_NAME}"

rm -f "${ZIP_PATH}" "${ZIP_PATH}.sha256" "${DMG_PATH}" "${DMG_PATH}.sha256"

# Create .zip preserving bundle attributes and signatures
log "Creating ${ZIP_NAME}..."
ditto -c -k --sequesterRsrc --keepParent "${APP_PATH}" "${ZIP_PATH}"

# Create .dmg with Applications symlink
log "Creating ${DMG_NAME}..."
DMG_STAGE="$(mktemp -d)"
trap 'rm -rf "${DMG_STAGE}"' EXIT
ditto "${APP_PATH}" "${DMG_STAGE}/Scalar.app"
ln -s /Applications "${DMG_STAGE}/Applications"

hdiutil create \
    -volname "Scalar ${VERSION}" \
    -srcfolder "${DMG_STAGE}" \
    -ov \
    -format UDZO \
    "${DMG_PATH}" >/dev/null

# Compute SHA-256 digests
log "Generating SHA-256 checksums..."
ZIP_SHA256="$(shasum -a 256 "${ZIP_PATH}" | awk '{print $1}')"
DMG_SHA256="$(shasum -a 256 "${DMG_PATH}" | awk '{print $1}')"

printf '%s  %s\n' "${ZIP_SHA256}" "${ZIP_NAME}" > "${ZIP_PATH}.sha256"
printf '%s  %s\n' "${DMG_SHA256}" "${DMG_NAME}" > "${DMG_PATH}.sha256"
cat "${ZIP_PATH}.sha256" "${DMG_PATH}.sha256" > "${DIST_DIR}/SHA256SUMS.txt"

# Generate dist/appcast.json
log "Generating dist/appcast.json..."
PUBLISHED_AT="$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
DOWNLOAD_URL="${FEED_BASE_URL}/v${VERSION}/${ZIP_NAME}"

python3 - "${DIST_DIR}/appcast.json" "${VERSION}" "${DOWNLOAD_URL}" "${ZIP_SHA256}" "${PUBLISHED_AT}" "${REPO_ROOT}/CHANGELOG.md" <<'PY'
import json
import re
import sys
from pathlib import Path

out_path, version, download_url, sha256, published_at, changelog_path = sys.argv[1:7]

notes = f"Scalar {version} release."
cl = Path(changelog_path)
if cl.exists():
    text = cl.read_text(encoding="utf-8")
    pattern = re.compile(rf"^## \[{re.escape(version)}\][^\n]*\n(.*?)(?=^## \[|\Z)", re.M | re.S)
    m = pattern.search(text)
    if m and m.group(1).strip():
        notes = m.group(1).strip()

payload = {
    "version": version,
    "title": f"Scalar {version}",
    "releaseNotes": notes,
    "downloadURL": download_url,
    "sha256": sha256,
    "publishedAt": published_at,
}

Path(out_path).write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
PY

log "Release build complete!"
echo "    App bundle:   ${APP_PATH}"
echo "    ZIP archive:  ${ZIP_PATH} (sha256: ${ZIP_SHA256})"
echo "    DMG image:    ${DMG_PATH} (sha256: ${DMG_SHA256})"
echo "    Appcast:      ${DIST_DIR}/appcast.json"
