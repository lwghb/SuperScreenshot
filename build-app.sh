#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
CACHE="$ROOT/work/cache"
ARM="$ROOT/work/arm"
INTEL="$ROOT/work/intel"
APP="$ROOT/outputs/SuperScreenshot.app"
PLIST="$ROOT/AppBundle/Info.plist"
mkdir -p "$CACHE/clang" "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
export CLANG_MODULE_CACHE_PATH="$CACHE/clang" SWIFTPM_MODULECACHE_OVERRIDE="$CACHE/clang"
cd "$ROOT"

# Local builds reuse the current version. Only an explicit release advances it.
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
BUILD_NUMBER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
NEXT_VERSION="$VERSION"
NEXT_BUILD_NUMBER="$BUILD_NUMBER"
if [[ $# == 1 && "$1" == "--release" ]]; then
    IFS=. read -r MAJOR MINOR PATCH <<< "$VERSION"
    NEXT_VERSION="${RELEASE_VERSION:-$MAJOR.$MINOR.$((PATCH + 1))}"
    if [[ ! "$NEXT_VERSION" =~ ^(0|[1-9][0-9]*)[.](0|[1-9][0-9]*)[.](0|[1-9][0-9]*)$ ]]; then
        echo "无效的发布版本号：$NEXT_VERSION" >&2
        exit 2
    fi
    IFS=. read -r A B C <<< "$NEXT_VERSION"
    if (( A < MAJOR || (A == MAJOR && B < MINOR) || (A == MAJOR && B == MINOR && C <= PATCH) )); then
        echo "发布版本必须高于 $VERSION" >&2
        exit 2
    fi
    NEXT_BUILD_NUMBER="$((BUILD_NUMBER + 1))"
elif [[ $# != 0 || -n "${RELEASE_VERSION:-}" ]]; then
    echo "用法：./build-app.sh [--release]，自定义 RELEASE_VERSION 仅用于 --release" >&2
    exit 2
fi

swift build -c release --disable-sandbox --scratch-path "$ARM"
swift build -c release --disable-sandbox --scratch-path "$INTEL" --triple x86_64-apple-macosx12.0
lipo -create "$ARM/arm64-apple-macosx/release/SuperScreenshot" "$INTEL/x86_64-apple-macosx/release/SuperScreenshot" -output "$APP/Contents/MacOS/SuperScreenshot"
rm -rf "$APP/Contents/Frameworks/Sparkle.framework"
ditto "$ARM/arm64-apple-macosx/release/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
cp "$PLIST" "$APP/Contents/Info.plist"
if [[ "$NEXT_VERSION" != "$VERSION" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $NEXT_VERSION" "$APP/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $NEXT_BUILD_NUMBER" "$APP/Contents/Info.plist"
fi
cp "$ROOT/AppBundle/Assets/SuperScreenshot.icns" "$APP/Contents/Resources/SuperScreenshot.icns"
for icon in DeepSeek.png Google.png Baidu.png Douban.ico; do
    cp "$ROOT/AppBundle/Assets/$icon" "$APP/Contents/Resources/$icon"
done
for LPROJ in "$ROOT"/AppBundle/Localizations/*.lproj; do
    [ -d "$LPROJ" ] || continue
    rm -rf "$APP/Contents/Resources/$(basename "$LPROJ")"
    cp -R "$LPROJ" "$APP/Contents/Resources/"
done
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
codesign --force --sign - --options runtime "$SPARKLE/XPCServices/Installer.xpc"
codesign --force --sign - --options runtime --preserve-metadata=entitlements "$SPARKLE/XPCServices/Downloader.xpc"
codesign --force --sign - --options runtime "$SPARKLE/Autoupdate"
codesign --force --sign - --options runtime "$SPARKLE/Updater.app"
codesign --force --sign - --options runtime "$APP/Contents/Frameworks/Sparkle.framework"
codesign --force --sign - \
    --requirements '=designated => identifier "com.lion.superscreenshot.screenkit"' \
    "$APP"
ZIP="$ROOT/outputs/SuperScreenshot-v${NEXT_VERSION}-Universal.zip"
# Keep an already published archive intact when rebuilding the same version locally.
if [[ "$NEXT_VERSION" == "$VERSION" ]] && grep -Fq "<sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>" "$ROOT/appcast.xml"; then
    ZIP="$ROOT/outputs/SuperScreenshot-v${VERSION}-Local-Universal.zip"
fi
codesign --verify --deep --strict "$APP"
lipo "$APP/Contents/MacOS/SuperScreenshot" -verify_arch arm64 x86_64
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
if [[ "$NEXT_VERSION" != "$VERSION" ]]; then
    cp "$APP/Contents/Info.plist" "$PLIST"
fi
echo "已生成：$APP"
echo "版本：$NEXT_VERSION ($NEXT_BUILD_NUMBER)"
echo "压缩包：$ZIP"
