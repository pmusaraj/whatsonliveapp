#!/bin/bash
set -euo pipefail

# Simulator builds never go to App Store Connect and intentionally contain simulator slices.
if [[ "${PLATFORM_NAME:-}" == *simulator* ]]; then
  exit 0
fi

FRAMEWORKS_DIR="${TARGET_BUILD_DIR:-}/${FRAMEWORKS_FOLDER_PATH:-}"
if [[ -z "${FRAMEWORKS_FOLDER_PATH:-}" || ! -d "$FRAMEWORKS_DIR" ]]; then
  exit 0
fi

for FW in "$FRAMEWORKS_DIR"/*.framework; do
  [[ -d "$FW" ]] || continue

  PLIST="$FW/Info.plist"
  BIN_NAME=""
  if [[ -f "$PLIST" ]]; then
    BIN_NAME="$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$PLIST" 2>/dev/null || true)"
  fi
  if [[ -z "$BIN_NAME" ]]; then
    BIN_NAME="$(basename "$FW" .framework)"
  fi

  BIN="$FW/$BIN_NAME"
  MODIFIED=0

  # Thin fat binaries (e.g. MobileVLCKit armv7/armv7s/arm64) to arm64 for App Store compliance (ITMS-90087).
  if [[ -f "$BIN" ]]; then
    LIPO_INFO="$(/usr/bin/lipo -info "$BIN" 2>/dev/null || true)"
    if [[ "$LIPO_INFO" == *"Architectures in the fat file"* ]] && [[ "$LIPO_INFO" =~ (^|[[:space:]])arm64([[:space:]]|$) ]]; then
      echo "Thinning embedded framework binary to arm64: $BIN"
      /usr/bin/lipo -thin arm64 "$BIN" -output "$BIN.arm64"
      mv "$BIN.arm64" "$BIN"
      MODIFIED=1
    fi
  fi

  # Raise legacy MinimumOSVersion values (< 12.0, e.g. VLCKit 9.0 / 10.2) to prevent ITMS-90208.
  if [[ -f "$PLIST" ]]; then
    MIN_OS="$(/usr/libexec/PlistBuddy -c "Print :MinimumOSVersion" "$PLIST" 2>/dev/null || true)"
    MAJOR="${MIN_OS%%.*}"
    if [[ "$MAJOR" =~ ^[0-9]+$ ]] && (( MAJOR < 12 )); then
      echo "Updating MinimumOSVersion from $MIN_OS to 12.0 in $PLIST"
      /usr/libexec/PlistBuddy -c "Set :MinimumOSVersion 12.0" "$PLIST"
      MODIFIED=1
    fi
  fi

  if (( MODIFIED == 1 )) && [[ "${CODE_SIGNING_ALLOWED:-NO}" == "YES" ]] && [[ -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]]; then
    echo "Re-signing modified framework: $FW"
    /usr/bin/codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY}" --preserve-metadata=identifier,entitlements --timestamp=none "$FW"
  fi
done
