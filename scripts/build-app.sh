#!/bin/zsh
# SPDX-License-Identifier: CPAL-1.0
# Copyright (c) 2026 Daniel Cook (cook0001), d/b/a PatchCraft. All Rights Reserved.
#
# The contents of this file are subject to the Common Public Attribution License
# Version 1.0 (the "License"); you may not use this file except in compliance
# with the License. You may obtain a copy of the License at
# https://opensource.org/license/CPAL-1.0. The License is based on the Mozilla
# Public License Version 1.1 but Sections 14 and 15 have been added to cover use
# of software over a computer network and provide for limited attribution for
# the Original Developer. In addition, Exhibit A has been modified to be
# consistent with Exhibit B.
#
# Software distributed under the License is distributed on an "AS IS" basis,
# WITHOUT WARRANTY OF ANY KIND, either express or implied. See the License for
# the specific language governing rights and limitations under the License.
#
# The Original Code is MacAutomate.
# The Initial Developer of the Original Code is Daniel Cook (cook0001).
# Commercial dual-licensing is available at https://patchcraft.dev/licensing/.

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="MacAutomate.app"
APP_DIR="$ROOT_DIR/dist/$APP_NAME"
ENTITLEMENTS="$ROOT_DIR/Resources/PowerAutomate.entitlements"
INFO_PLIST="$ROOT_DIR/Resources/Info.plist"

CONFIG="debug"
UNIVERSAL=""
SIGN_IDENTITY="${SIGN_IDENTITY:-}"
NOTARIZE=0
NOTARY_PROFILE="${NOTARY_PROFILE:-}"
BUILD_DMG=0
BUILD_ZIP=0

usage() {
    cat <<'EOF'
Usage: scripts/build-app.sh [debug|release] [options]

Options:
  --universal           Build universal binary (arm64 + x86_64) [default for release]
  --native              Build host architecture only [default for debug]
  --sign <identity>     Signing identity ("auto" picks Developer ID Application, "-" for ad-hoc)
                        [env: SIGN_IDENTITY; default: "auto" for release, "-" for debug]
  --notarize            Notarize and staple via xcrun notarytool + stapler
  --profile <name>      notarytool keychain profile name [env: NOTARY_PROFILE]
  --dmg                 Package dist/MacAutomate-<ver>-<arch>.dmg (signed; notarized if --notarize)
  --zip                 Package dist/MacAutomate-<ver>-<arch>.zip (ditto archive of signed/stapled .app)
  --release-dist        Shorthand for: release --universal --sign auto --dmg --zip --notarize
  -h, --help            Show this help

Notarization authentication (when --notarize is set):
  1. Keychain profile:  --profile <name>  or  NOTARY_PROFILE=<name>
  2. ASC API key:       NOTARY_KEY_PATH, NOTARY_KEY_ID, and optional NOTARY_ISSUER_ID
  3. Apple ID:          APPLE_ID, APPLE_TEAM_ID, and APPLE_APP_SPECIFIC_PASSWORD
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        debug|release)
            CONFIG="$1"
            shift
            ;;
        --universal)
            UNIVERSAL=1
            shift
            ;;
        --native)
            UNIVERSAL=0
            shift
            ;;
        --sign)
            SIGN_IDENTITY="${2:-}"
            shift 2
            ;;
        --notarize)
            NOTARIZE=1
            shift
            ;;
        --profile)
            NOTARY_PROFILE="${2:-}"
            shift 2
            ;;
        --dmg)
            BUILD_DMG=1
            shift
            ;;
        --zip)
            BUILD_ZIP=1
            shift
            ;;
        --release-dist)
            CONFIG="release"
            UNIVERSAL=1
            SIGN_IDENTITY="${SIGN_IDENTITY:-auto}"
            BUILD_DMG=1
            BUILD_ZIP=1
            NOTARIZE=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown argument: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

if [[ -z "$UNIVERSAL" ]]; then
    if [[ "$CONFIG" == "release" ]]; then
        UNIVERSAL=1
    else
        UNIVERSAL=0
    fi
fi

if [[ -z "$SIGN_IDENTITY" ]]; then
    if [[ "$CONFIG" == "release" || "$NOTARIZE" -eq 1 ]]; then
        SIGN_IDENTITY="auto"
    else
        SIGN_IDENTITY="-"
    fi
fi

resolve_signing_identity() {
    if [[ "$SIGN_IDENTITY" != "auto" ]]; then
        echo "$SIGN_IDENTITY"
        return 0
    fi
    local hash
    hash="$(security find-identity -v -p codesigning 2>/dev/null \
        | awk '/"Developer ID Application:/ { print $2; exit }')"
    if [[ -z "$hash" ]]; then
        echo "Error: No valid 'Developer ID Application' certificate found in keychain." >&2
        echo "Pass --sign - for an ad-hoc local build, or install your Developer ID Application certificate." >&2
        exit 1
    fi
    echo "$hash"
}

RESOLVED_SIGN_ID="$(resolve_signing_identity)"
IS_DEVELOPER_SIGNED=0
if [[ "$RESOLVED_SIGN_ID" != "-" ]]; then
    IS_DEVELOPER_SIGNED=1
fi

if [[ "$NOTARIZE" -eq 1 && "$IS_DEVELOPER_SIGNED" -ne 1 ]]; then
    echo "Error: --notarize requires a Developer ID Application signing identity (cannot use ad-hoc '-')." >&2
    exit 1
fi

NOTARY_AUTH_ARGS=()
if [[ "$NOTARIZE" -eq 1 ]]; then
    if [[ -n "$NOTARY_PROFILE" ]]; then
        NOTARY_AUTH_ARGS=(--keychain-profile "$NOTARY_PROFILE")
    elif [[ -n "${NOTARY_KEY_PATH:-}" && -n "${NOTARY_KEY_ID:-}" ]]; then
        NOTARY_AUTH_ARGS=(--key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID")
        if [[ -n "${NOTARY_ISSUER_ID:-}" ]]; then
            NOTARY_AUTH_ARGS+=(--issuer "$NOTARY_ISSUER_ID")
        fi
    elif [[ -n "${APPLE_ID:-}" && -n "${APPLE_TEAM_ID:-}" && -n "${APPLE_APP_SPECIFIC_PASSWORD:-}" ]]; then
        NOTARY_AUTH_ARGS=(--apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_SPECIFIC_PASSWORD")
    else
        echo "Error: --notarize requires notarization credentials." >&2
        echo "Store a keychain profile once with:" >&2
        echo "  xcrun notarytool store-credentials \"MacAutomateNotary\" --apple-id <email> --team-id <TEAM_ID>" >&2
        echo "Then run with: --profile MacAutomateNotary  (or NOTARY_PROFILE=MacAutomateNotary)" >&2
        exit 1
    fi
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO_PLIST")"
ARCH_TAG="native"
BUILD_FLAGS=(-c "$CONFIG")
if [[ "$UNIVERSAL" -eq 1 ]]; then
    ARCH_TAG="universal"
    BUILD_FLAGS+=(--arch arm64 --arch x86_64)
else
    ARCH_TAG="$(uname -m)"
fi

cd "$ROOT_DIR"
echo "Building MacAutomate ($CONFIG, $ARCH_TAG)..."
swift build "${BUILD_FLAGS[@]}"

BIN_DIR="$(swift build "${BUILD_FLAGS[@]}" --show-bin-path)"
rm -rf "$ROOT_DIR/dist/PowerAutomate.app" "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp "$BIN_DIR/MacAutomate" "$APP_DIR/Contents/MacOS/MacAutomate"
cp "$BIN_DIR/macautomate-cli" "$APP_DIR/Contents/MacOS/macautomate-cli"
cp "$INFO_PLIST" "$APP_DIR/Contents/Info.plist"

if [[ "$UNIVERSAL" -eq 1 ]]; then
    for bin in "$APP_DIR/Contents/MacOS/MacAutomate" "$APP_DIR/Contents/MacOS/macautomate-cli"; do
        archs="$(lipo -archs "$bin")"
        if [[ "$archs" != *"arm64"* || "$archs" != *"x86_64"* ]]; then
            echo "Error: Expected universal binary (arm64 + x86_64) for $bin, got: $archs" >&2
            exit 1
        fi
    done
fi

ICONSET_TMP="$ROOT_DIR/.build/AppIcon.iconset"
rm -rf "$ICONSET_TMP"
swift "$ROOT_DIR/Resources/generate_icon.swift" "$ICONSET_TMP"
iconutil -c icns "$ICONSET_TMP" -o "$APP_DIR/Contents/Resources/AppIcon.icns"

# Strip Finder/provenance extended attributes before sealing signatures.
xattr -cr "$APP_DIR"

sign_binary() {
    local target="$1"
    if [[ "$IS_DEVELOPER_SIGNED" -eq 1 ]]; then
        codesign --force --options runtime --timestamp --entitlements "$ENTITLEMENTS" --sign "$RESOLVED_SIGN_ID" "$target"
    else
        codesign --force --entitlements "$ENTITLEMENTS" --sign - "$target"
    fi
}

echo "Signing bundle inner-to-outer..."
sign_binary "$APP_DIR/Contents/MacOS/macautomate-cli"
sign_binary "$APP_DIR"

codesign --verify --deep --strict --verbose=2 "$APP_DIR"
echo "Verified signature: $APP_DIR"

TMP_WORK="$(mktemp -d "${TMPDIR:-/tmp}/macautomate-dist.XXXXXX")"
trap 'rm -rf "$TMP_WORK"' EXIT

if [[ "$NOTARIZE" -eq 1 ]]; then
    APP_SUBMIT_ZIP="$TMP_WORK/MacAutomate-notarize.zip"
    ditto -c -k --keepParent "$APP_DIR" "$APP_SUBMIT_ZIP"
    echo "Submitting $APP_NAME to Apple Notary service..."
    xcrun notarytool submit "$APP_SUBMIT_ZIP" "${NOTARY_AUTH_ARGS[@]}" --wait
    echo "Stapling notarization ticket to $APP_NAME..."
    xcrun stapler staple "$APP_DIR"
    xcrun stapler validate "$APP_DIR"
    spctl --assess --type exec --verbose=4 "$APP_DIR"
fi

if [[ "$BUILD_ZIP" -eq 1 ]]; then
    DIST_ZIP="$ROOT_DIR/dist/MacAutomate-${VERSION}-${ARCH_TAG}.zip"
    rm -f "$DIST_ZIP"
    ditto -c -k --keepParent "$APP_DIR" "$DIST_ZIP"
    echo "Created $DIST_ZIP"
fi

if [[ "$BUILD_DMG" -eq 1 ]]; then
    DIST_DMG="$ROOT_DIR/dist/MacAutomate-${VERSION}-${ARCH_TAG}.dmg"
    rm -f "$DIST_DMG"
    DMG_STAGE="$TMP_WORK/dmg-stage"
    mkdir -p "$DMG_STAGE"
    ditto "$APP_DIR" "$DMG_STAGE/$APP_NAME"
    ln -s /Applications "$DMG_STAGE/Applications"

    echo "Creating disk image $DIST_DMG..."
    hdiutil create -volname "Mac Automate" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DIST_DMG"

    if [[ "$IS_DEVELOPER_SIGNED" -eq 1 ]]; then
        codesign --force --timestamp --sign "$RESOLVED_SIGN_ID" "$DIST_DMG"
        codesign --verify --verbose=2 "$DIST_DMG"
    fi

    if [[ "$NOTARIZE" -eq 1 ]]; then
        echo "Submitting DMG to Apple Notary service..."
        xcrun notarytool submit "$DIST_DMG" "${NOTARY_AUTH_ARGS[@]}" --wait
        xcrun stapler staple "$DIST_DMG"
        xcrun stapler validate "$DIST_DMG"
        spctl --assess --type open --context context:primary-signature --verbose=4 "$DIST_DMG"
    fi
    echo "Created $DIST_DMG"
fi

echo "Done: $APP_DIR"
