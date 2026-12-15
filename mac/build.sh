#!/bin/zsh
# Build Blockwise.app (universal: Apple Silicon + Intel).
#   ./build.sh            build into build/Blockwise.app
#   ./build.sh --install  also copy to /Applications and launch it
#   ./build.sh --zip      also make build/Blockwise-mac.zip to share
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release --product BlockwiseBar --arch arm64 --arch x86_64
BIN=.build/out/Products/Release/BlockwiseBar
[[ -f "$BIN" ]] || BIN=.build/apple/Products/Release/BlockwiseBar

APP=build/Blockwise.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/BlockwiseBar"
cp Resources/Info.plist "$APP/Contents/Info.plist"
[[ -f Resources/AppIcon.icns ]] || swift Resources/make-icon.swift Resources/AppIcon.icns
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

if [[ "${1:-}" == "--zip" ]]; then
  # Shared copies are ad-hoc signed; without a paid Apple Developer ID they can't be
  # notarized, so first launch needs "Open Anyway" (see README).
  codesign --force --deep --sign - "$APP"
else
  # A stable identity keeps the Keychain grant across rebuilds on this Mac.
  IDENTITY=$(security find-identity -v -p codesigning | grep -o '"Apple Development: [^"]*"' | head -1 | tr -d '"' || true)
  if [[ -n "$IDENTITY" ]]; then
    codesign --force --sign "$IDENTITY" --timestamp=none "$APP"
  else
    codesign --force --sign - "$APP"
  fi
fi
echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/BlockwiseBar"))"

case "${1:-}" in
  --install)
    DEST=/Applications/Blockwise.app
    [[ -w /Applications ]] || DEST="$HOME/Applications/Blockwise.app"
    mkdir -p "$(dirname "$DEST")"
    pkill -x BlockwiseBar 2>/dev/null || true
    rm -rf "$DEST"
    cp -R "$APP" "$DEST"
    open "$DEST"
    echo "Installed and launched $DEST"
    ;;
  --zip)
    rm -f build/Blockwise-mac.zip
    ditto -c -k --keepParent "$APP" build/Blockwise-mac.zip
    echo "Made build/Blockwise-mac.zip ($(du -h build/Blockwise-mac.zip | cut -f1))"
    ;;
esac
