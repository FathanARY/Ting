#!/bin/sh
set -eu

# Copies google_mlkit_text_recognition's LatinOCRResources.bundle into Runner.app.
# Required for SwiftPM builds (google_mlkit_text_recognition >= 1.0.0) because
# SwiftPM binary targets cannot bundle model weights into Bundle.main automatically.

PROJECT_ROOT="$(cd "${SRCROOT}/.." && pwd)"
PKG_CONFIG="${PROJECT_ROOT}/.dart_tool/package_config.json"
DEST_DIR="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}"
DEST_BUNDLE="${DEST_DIR}/LatinOCRResources.bundle"

SRC_BUNDLE=""

if [ -f "${PKG_CONFIG}" ] && command -v python3 >/dev/null 2>&1; then
  PKG_ROOT="$(python3 -c '
import json, sys, urllib.parse
with open(sys.argv[1], "r", encoding="utf-8") as f:
    cfg = json.load(f)
for pkg in cfg.get("packages", []):
    if pkg.get("name") == "google_mlkit_text_recognition":
        uri = pkg.get("rootUri", "")
        if uri.startswith("file://"):
            print(urllib.parse.unquote(urllib.parse.urlparse(uri).path))
        else:
            print(uri)
        break
' "${PKG_CONFIG}")"

  if [ -n "${PKG_ROOT}" ]; then
    case "${PKG_ROOT}" in
      /*) ;;
      *) PKG_ROOT="${PROJECT_ROOT}/.dart_tool/${PKG_ROOT}" ;;
    esac
    CANDIDATE="${PKG_ROOT}/ios/google_mlkit_text_recognition/Sources/google_mlkit_text_recognition/LatinOCRResources.bundle"
    if [ -d "${CANDIDATE}" ]; then
      SRC_BUNDLE="${CANDIDATE}"
    fi
  fi
fi

if [ -z "${SRC_BUNDLE}" ]; then
  PUB_CACHE_DIR="${PUB_CACHE:-${HOME}/.pub-cache}"
  if [ -d "${PUB_CACHE_DIR}/hosted" ]; then
    FOUND="$(find "${PUB_CACHE_DIR}/hosted" -maxdepth 6 -type d -name "LatinOCRResources.bundle" 2>/dev/null | head -n 1 || true)"
    if [ -n "${FOUND}" ] && [ -d "${FOUND}" ]; then
      SRC_BUNDLE="${FOUND}"
    fi
  fi
fi

if [ -z "${SRC_BUNDLE}" ] || [ ! -d "${SRC_BUNDLE}" ]; then
  echo "error: LatinOCRResources.bundle not found for google_mlkit_text_recognition. Run 'flutter pub get' first." >&2
  exit 1
fi

mkdir -p "${DEST_DIR}"
rm -rf "${DEST_BUNDLE}"
cp -R "${SRC_BUNDLE}" "${DEST_BUNDLE}"
echo "Copied ML Kit OCR bundle: ${SRC_BUNDLE} -> ${DEST_BUNDLE}"
