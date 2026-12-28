#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_NAME="MacPulse"
VERSION="1.0.0"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
DMG_STAGING="$BUILD_DIR/dmg_staging"
DMG_OUTPUT="$BUILD_DIR/${APP_NAME}-${VERSION}.dmg"
ICONSET_ASSET_DIR="$ROOT_DIR/MacHide/Assets.xcassets/AppIcon.appiconset"

echo "Cleaning build directory..."
rm -rf "$BUILD_DIR"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Frameworks"
mkdir -p "$APP_BUNDLE/Contents/Resources"
mkdir -p "$BUILD_DIR/obj/arm64" "$BUILD_DIR/obj/x86_64"

echo "Generating app icon PNGs via scripts/generate_icon.swift..."
swift "$ROOT_DIR/scripts/generate_icon.swift" "$ICONSET_ASSET_DIR"

echo "Generating AppIcon.icns..."
ICONSET_TMP="$BUILD_DIR/AppIcon.iconset"
mkdir -p "$ICONSET_TMP"
cp "$ICONSET_ASSET_DIR/"*.png "$ICONSET_TMP/"
iconutil -c icns "$ICONSET_TMP" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

SDK_PATH="$(xcrun --show-sdk-path)"
CORE_SOURCES=($(find "$ROOT_DIR/MacHide/Core" -name '*.swift' | sort))
APP_SOURCES=($(find "$ROOT_DIR/MacHide/App" "$ROOT_DIR/MacHide/Views" -name '*.swift' | sort))

build_arch() {
  local ARCH="$1"
  local TARGET="${ARCH}-apple-macos13.0"
  local OBJ_DIR="$BUILD_DIR/obj/$ARCH"

  echo "Compiling MacHideCore ($ARCH)..."
  swiftc \
    -emit-library \
    -emit-module \
    -module-name MacHideCore \
    -parse-as-library \
    -O \
    -target "$TARGET" \
    -sdk "$SDK_PATH" \
    -Xlinker -install_name -Xlinker "@rpath/libMacHideCore.dylib" \
    -o "$OBJ_DIR/libMacHideCore.dylib" \
    -emit-module-path "$OBJ_DIR/MacHideCore.swiftmodule" \
    "${CORE_SOURCES[@]}"

  echo "Compiling MacHide ($ARCH)..."
  swiftc \
    -parse-as-library \
    -O \
    -target "$TARGET" \
    -sdk "$SDK_PATH" \
    -I "$OBJ_DIR" \
    -L "$OBJ_DIR" \
    -lMacHideCore \
    -Xlinker -rpath -Xlinker "@executable_path/../Frameworks" \
    -o "$OBJ_DIR/$APP_NAME" \
    "${APP_SOURCES[@]}"

  echo "Compiling macpulse-cli ($ARCH)..."
  swiftc \
    -O \
    -target "$TARGET" \
    -sdk "$SDK_PATH" \
    -I "$OBJ_DIR" \
    -L "$OBJ_DIR" \
    -lMacHideCore \
    -Xlinker -rpath -Xlinker "@executable_path/../Frameworks" \
    -o "$OBJ_DIR/macpulse-cli" \
    "$ROOT_DIR/MacHideCLI/main.swift"
}

build_arch arm64
build_arch x86_64

echo "Creating Universal Binaries (arm64 + x86_64)..."
lipo -create \
  "$BUILD_DIR/obj/arm64/libMacHideCore.dylib" \
  "$BUILD_DIR/obj/x86_64/libMacHideCore.dylib" \
  -output "$APP_BUNDLE/Contents/Frameworks/libMacHideCore.dylib"

lipo -create \
  "$BUILD_DIR/obj/arm64/$APP_NAME" \
  "$BUILD_DIR/obj/x86_64/$APP_NAME" \
  -output "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

lipo -create \
  "$BUILD_DIR/obj/arm64/macpulse-cli" \
  "$BUILD_DIR/obj/x86_64/macpulse-cli" \
  -output "$APP_BUNDLE/Contents/MacOS/macpulse-cli"

echo "Copying Info.plist..."
sed \
  -e 's/$(DEVELOPMENT_LANGUAGE)/en/g' \
  -e "s/\$(EXECUTABLE_NAME)/$APP_NAME/g" \
  -e 's/$(PRODUCT_BUNDLE_IDENTIFIER)/com.macpulse.app/g' \
  "$ROOT_DIR/MacHide/Info.plist" > "$APP_BUNDLE/Contents/Info.plist"

SIGN_IDENTITY="${SIGN_IDENTITY:--}"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  echo "Ad-hoc signing Universal App bundle..."
  codesign --force --deep --sign - "$APP_BUNDLE"
else
  echo "Signing Universal App bundle with Developer ID ($SIGN_IDENTITY) and Hardened Runtime..."
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
fi

echo "Creating DMG at $DMG_OUTPUT..."
mkdir -p "$DMG_STAGING"
cp -R "$APP_BUNDLE" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"

hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$DMG_STAGING" \
  -ov \
  -format UDZO \
  "$DMG_OUTPUT"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  echo "Submitting DMG for notarization with profile '$NOTARY_PROFILE'..."
  xcrun notarytool submit "$DMG_OUTPUT" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG_OUTPUT"
fi

echo "Cleaning temporary staging files..."
rm -rf "$DMG_STAGING" "$BUILD_DIR/obj" "$ICONSET_TMP"

if [[ "${1:-}" == "--install" ]]; then
  echo "Installing $APP_NAME.app to /Applications (removing any previous copies)..."
  rm -rf "/Applications/${APP_NAME}.app" "$HOME/Applications/${APP_NAME}.app" "/Applications/MacHide.app" "$HOME/Applications/MacHide.app"
  cp -R "$APP_BUNDLE" "/Applications/${APP_NAME}.app"
  rm -rf "$APP_BUNDLE"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "/Applications/${APP_NAME}.app" || true
  echo "Installed: /Applications/${APP_NAME}.app"
else
  echo "Done! App: $APP_BUNDLE"
fi

echo "DMG: $DMG_OUTPUT"
