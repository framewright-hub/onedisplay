#!/bin/zsh
# Builds OneDisplay.app into build/. With --install it copies the app to /Applications and adds the `onedisplay` command.
set -e
cd "$(dirname "$0")/.."
# The version lives in the VERSION file. The build number is derived from it, so it always grows with the version.
VERSION="$(tr -d ' \n' < VERSION)"
BUILD="$(echo "$VERSION" | awk -F. '{ print $1 * 10000 + $2 * 100 + $3 }')"
# Stop on a failed compile instead of packaging the previous binary.
if ! swift build -c release > .build-log.txt 2>&1; then
  grep -E "error" -A4 .build-log.txt | head -40
  echo "Build failed, see .build-log.txt"
  exit 1
fi
APP=build/OneDisplay.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/OneDisplay "$APP/Contents/MacOS/OneDisplay"
[ -f Resources/OneDisplay.icns ] && cp Resources/OneDisplay.icns "$APP/Contents/Resources/"
# Palette backgrounds. The bundle carries JPEG to stay small: JPEG sources are copied, PNG sources converted.
if [ -d Resources/backgrounds ]; then
  mkdir -p "$APP/Contents/Resources/backgrounds"
  for f in Resources/backgrounds/*.jpg(N); do
    cp "$f" "$APP/Contents/Resources/backgrounds/"
  done
  for f in Resources/backgrounds/*.png(N); do
    sips -s format jpeg -s formatOptions 88 "$f" --out "$APP/Contents/Resources/backgrounds/$(basename "${f%.png}").jpg" > /dev/null
  done
fi
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>cloud.framewright.onedisplay</string>
<key>CFBundleName</key><string>OneDisplay</string>
<key>CFBundleExecutable</key><string>OneDisplay</string>
<key>CFBundleIconFile</key><string>OneDisplay</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$BUILD</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHumanReadableCopyright</key><string>OneDisplay by Framewright. Apache License 2.0.</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSLocationUsageDescription</key><string>OneDisplay needs permission to show the current Wi-Fi name. Speed tests work without it.</string>
<key>NSLocationWhenInUseUsageDescription</key><string>OneDisplay needs permission to show the current Wi-Fi name. Speed tests work without it.</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
# Sign with the local identity when it has been set up (scripts/setup-signing.sh), so permissions such as
# Accessibility survive rebuilds. Without it the build falls back to an ad hoc signature.
SIGN_KEYCHAIN="$HOME/Library/Keychains/onedisplay-signing.keychain-db"
SIGN_PW="$HOME/.config/onedisplay/signing-keychain-password"
if [ -f "$SIGN_KEYCHAIN" ] && [ -f "$SIGN_PW" ]; then
  security unlock-keychain -p "$(cat "$SIGN_PW")" "$SIGN_KEYCHAIN"
  codesign --force --keychain "$SIGN_KEYCHAIN" --sign "OneDisplay Local Signing" "$APP"
else
  codesign --force --sign - "$APP"
fi
echo "Built $APP ($VERSION, build $BUILD)"
if [ "$1" = "--install" ]; then
  pkill -x OneDisplay 2>/dev/null || true
  sleep 1
  rm -rf /Applications/OneDisplay.app
  cp -R "$APP" /Applications/OneDisplay.app
  mkdir -p "$HOME/.local/bin"
  # A wrapper, not a symlink: run through a symlink the binary does not see its bundle and would read
  # and write a different set of preferences than the app.
  /bin/rm -f "$HOME/.local/bin/onedisplay"
  printf '#!/bin/sh\nexec /Applications/OneDisplay.app/Contents/MacOS/OneDisplay "$@"\n' > "$HOME/.local/bin/onedisplay"
  chmod +x "$HOME/.local/bin/onedisplay"
  open /Applications/OneDisplay.app
  echo "Installed to /Applications/OneDisplay.app, command: ~/.local/bin/onedisplay"
fi
