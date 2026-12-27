#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "Usage: $0 <xcarchive-path> <output-ipa-path>" >&2
  exit 1
fi

ARCHIVE_PATH="$1"
OUTPUT_IPA="$2"
APP_PATH="$ARCHIVE_PATH/Products/Applications/SkylarkWallet.app"

if [ ! -d "$APP_PATH" ]; then
  echo "::error::App bundle not found: $APP_PATH" >&2
  exit 1
fi

MIN_OS=$(/usr/libexec/PlistBuddy -c "Print :MinimumOSVersion" "$APP_PATH/Info.plist")
SHORT_VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_PATH/Info.plist")
BUILD_VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP_PATH/Info.plist")
echo "MinimumOSVersion=$MIN_OS CFBundleShortVersionString=$SHORT_VER CFBundleVersion=$BUILD_VER"
test "$MIN_OS" = "18.0"

OUTPUT_DIR="$(dirname "$OUTPUT_IPA")"
mkdir -p "$OUTPUT_DIR"
ABS_OUTPUT_IPA="$(cd "$OUTPUT_DIR" && pwd)/$(basename "$OUTPUT_IPA")"

STAGE_DIR="$(mktemp -d "${RUNNER_TEMP:-/tmp}/ipa-stage.XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT

mkdir -p "$STAGE_DIR/Payload"
cp -R "$APP_PATH" "$STAGE_DIR/Payload/"
rm -f "$ABS_OUTPUT_IPA"
(cd "$STAGE_DIR" && zip -qry "$ABS_OUTPUT_IPA" Payload)

# pipefail 下でも SIGPIPE (141) を起こさないよう sed で全出力を消費する
unzip -l "$ABS_OUTPUT_IPA" | sed -n '1,30p'
