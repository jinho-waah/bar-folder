#!/bin/bash
# 앱을 빌드해 /Applications/Bar Folder.app 으로 설치한다.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release --product BarFolder
NAME="Bar Folder"
APP="build/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp "$(swift build -c release --show-bin-path)/BarFolder" "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>local.barfolder</string>
    <key>CFBundleName</key><string>Bar Folder</string>
    <key>CFBundleExecutable</key><string>BarFolder</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleDevelopmentRegion</key><string>ko</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>27.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
# 늘 같은 인증서로 서명해야 다시 설치해도 권한이 유지된다. DimSum을 만들 때 쓴 인증서를 함께 쓴다.
IDENTITY="${BARFOLDER_IDENTITY:-DimSum Local Signing}"
if ! security find-certificate -c "$IDENTITY" >/dev/null 2>&1; then
    echo "인증서 '$IDENTITY'가 없어 임시 서명합니다. 다시 설치할 때마다 권한을 새로 허용해야 합니다."
    IDENTITY="-"
fi
# 감춘 아이콘을 모아 두는 스위치는 시스템 설정에 이 앱의 이름과 아이콘으로 보인다. Bar Folder가 켜질 때 밖에 꺼내 놓는다(Hider.registerShelf).
# 여기서 .app으로 끝나게 두면 macOS가 Bar Folder에 딸린 앱으로 알고 두 스위치를 합쳐 버린다.
SHELF="$APP/Contents/Resources/Shelf"
mkdir -p "$SHELF/Contents/MacOS" "$SHELF/Contents/Resources"
cp Resources/AppIcon.icns "$SHELF/Contents/Resources/"
echo 'int main(void) { return 0; }' | clang -x c -O2 -o "$SHELF/Contents/MacOS/Shelf" -
cat > "$SHELF/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>local.barfolder.shelf</string>
    <key>CFBundleName</key><string>Bar Folder에 담긴 앱</string>
    <key>CFBundleExecutable</key><string>Shelf</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign "$IDENTITY" "$SHELF"
codesign --force --sign "$IDENTITY" "$APP"
# 켜져 있으면 끄고 바꾼 뒤 다시 켠다. 앱은 끝나기 전에 감췄던 아이콘을 모두 되돌린다.
WAS_RUNNING=$(pgrep -x BarFolder || true)
if [ -n "$WAS_RUNNING" ]; then
    kill $WAS_RUNNING
    while pgrep -x BarFolder >/dev/null; do sleep 0.1; done
fi
rm -rf "/Applications/$NAME.app"
mv "$APP" /Applications/
if [ -n "$WAS_RUNNING" ]; then
    # 막 끝낸 앱은 macOS가 정리를 마칠 때까지 잠깐 열리지 않는다(-600).
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        open "/Applications/$NAME.app" 2>/dev/null && break
        sleep 0.5
    done
fi
echo "완료: /Applications/$NAME.app"
