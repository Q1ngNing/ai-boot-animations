#!/bin/zsh
# 编译并打包成 build/AI Wallpaper.app 和 build/AI Wallpaper.saver（只编译，不安装）
# 全程在暂存目录完成双架构编译、首帧提取、签名与校验，全部通过后再替换 build/ 中的旧产物
set -e
setopt pipefail
cd "${0:A:h}"

[[ -f VERSION ]] || { echo "错误：找不到 VERSION 文件" >&2; exit 1; }
VERSION=$(tr -d '[:space:]' < VERSION)
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
  echo "错误：VERSION 必须符合 数字.数字.数字 格式（当前：${VERSION:-空}）" >&2
  exit 1
}

command -v swiftc >/dev/null || { echo "错误：需要先装 Xcode 命令行工具：xcode-select --install" >&2; exit 1; }
command -v lipo >/dev/null || { echo "错误：找不到 lipo" >&2; exit 1; }
command -v codesign >/dev/null || { echo "错误：找不到 codesign" >&2; exit 1; }
command -v plutil >/dev/null || { echo "错误：找不到 plutil" >&2; exit 1; }

typeset -A VIDEOS=(
  claude   "../claude/assets/loop.mp4"
  gpt      "../codex/assets/loop.mp4"
  gemini   "../antigravity/assets/loop.mp4"
  deepseek "../deepseek/assets/loop.mp4"
)

for NAME in claude gpt gemini deepseek; do
  [[ -s "${VIDEOS[$NAME]}" ]] || { echo "错误：找不到或为空的视频：${VIDEOS[$NAME]}" >&2; exit 1; }
done

MODCACHE="${SWIFT_MODULE_CACHE_PATH:-/tmp/swift-module-cache}"
mkdir -p "$MODCACHE"

TMPB=$(mktemp -d)
STAGE_APP="build/AI Wallpaper.app.new.$$"
STAGE_SAVER="build/AI Wallpaper.saver.new.$$"
BAK_APP="build/AI Wallpaper.app.bak.$$"
BAK_SAVER="build/AI Wallpaper.saver.bak.$$"

cleanup() {
  rm -rf "$TMPB" "$STAGE_APP" "$STAGE_SAVER"
}
trap cleanup EXIT

TMP_APP="$TMPB/AI Wallpaper.app"
TMP_SAVER="$TMPB/AI Wallpaper.saver"
mkdir -p "$TMP_APP/Contents/MacOS" "$TMP_APP/Contents/Resources"
mkdir -p "$TMP_SAVER/Contents/MacOS" "$TMP_SAVER/Contents/Resources"

# 同时编出 Apple 芯片和 Intel 两份，再合成通用程序（保留完整错误输出）
for ARCH in arm64 x86_64; do
  swiftc -O -module-cache-path "$MODCACHE" -target "$ARCH-apple-macos13" \
    -o "$TMPB/app-$ARCH" Sources/main.swift \
    -framework AppKit -framework AVFoundation
  swiftc -O -module-cache-path "$MODCACHE" -module-name AIWallpaperSaver -emit-library -Xlinker -bundle \
    -target "$ARCH-apple-macos13" -o "$TMPB/saver-$ARCH" Sources/saver.swift \
    -framework ScreenSaver -framework AVFoundation
done

lipo -create "$TMPB/app-arm64" "$TMPB/app-x86_64" -output "$TMP_APP/Contents/MacOS/AIWallpaper"
lipo -create "$TMPB/saver-arm64" "$TMPB/saver-x86_64" -output "$TMP_SAVER/Contents/MacOS/AIWallpaperSaver"

for BIN in "$TMP_APP/Contents/MacOS/AIWallpaper" "$TMP_SAVER/Contents/MacOS/AIWallpaperSaver"; do
  ARCHS=$(lipo -archs "$BIN")
  if [[ "$ARCHS" != *arm64* || "$ARCHS" != *x86_64* ]]; then
    echo "错误：$BIN 架构异常（实际：$ARCHS，期望同时包含 x86_64 与 arm64）" >&2
    exit 1
  fi
done

# 编译首帧提取工具（仅本机当前架构，运行一次提取四张首帧 PNG）
swiftc -O -module-cache-path "$MODCACHE" -o "$TMPB/first_frame" tools/first_frame.swift \
  -framework AVFoundation -framework ImageIO -framework UniformTypeIdentifiers

for NAME in claude gpt gemini deepseek; do
  SRC="${VIDEOS[$NAME]}"
  cp "$SRC" "$TMP_APP/Contents/Resources/$NAME.mp4"
  "$TMPB/first_frame" "$SRC" "$TMP_APP/Contents/Resources/$NAME.png"
  [[ -s "$TMP_APP/Contents/Resources/$NAME.mp4" ]] || { echo "错误：复制 $NAME.mp4 失败" >&2; exit 1; }
  [[ -s "$TMP_APP/Contents/Resources/$NAME.png" ]] || { echo "错误：提取 $NAME.png 失败" >&2; exit 1; }
done

# 屏保默认放 Claude 循环段（App 启动或切换屏保动画时会自动同步）
cp "${VIDEOS[claude]}" "$TMP_SAVER/Contents/Resources/loop.mp4"
[[ -s "$TMP_SAVER/Contents/Resources/loop.mp4" ]] || { echo "错误：复制屏保 loop.mp4 失败" >&2; exit 1; }

cat > "$TMP_APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>AI Wallpaper</string>
  <key>CFBundleDisplayName</key><string>AI Wallpaper</string>
  <key>CFBundleIdentifier</key><string>io.github.celestewynne0506-pixel.ai-wallpaper</string>
  <key>CFBundleExecutable</key><string>AIWallpaper</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST

cat > "$TMP_SAVER/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>AI Wallpaper</string>
  <key>CFBundleDisplayName</key><string>AI Wallpaper</string>
  <key>CFBundleIdentifier</key><string>io.github.celestewynne0506-pixel.ai-wallpaper.saver</string>
  <key>CFBundleExecutable</key><string>AIWallpaperSaver</string>
  <key>CFBundlePackageType</key><string>BNDL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>NSPrincipalClass</key><string>AIWallpaperSaverView</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
</dict></plist>
PLIST

plutil -lint "$TMP_APP/Contents/Info.plist" >/dev/null
plutil -lint "$TMP_SAVER/Contents/Info.plist" >/dev/null

# 签名并严格校验，不吞掉任何错误输出
codesign --force --sign - "$TMP_APP"
codesign --force --sign - "$TMP_SAVER"
codesign --verify --deep --strict "$TMP_APP"
codesign --verify --deep --strict "$TMP_SAVER"

# 全部校验通过后，先拷到 build/ 旁边的暂存路径再成套替换，失败时还原旧产物
mkdir -p build
APP="build/AI Wallpaper.app"
SAVER="build/AI Wallpaper.saver"
ditto "$TMP_APP" "$STAGE_APP"
ditto "$TMP_SAVER" "$STAGE_SAVER"
codesign --verify --deep --strict "$STAGE_APP"
codesign --verify --deep --strict "$STAGE_SAVER"

HAD_OLD_APP=0
HAD_OLD_SAVER=0
SWAPPED_APP=0
SWAPPED_SAVER=0

rollback_build() {
  if (( SWAPPED_SAVER == 1 )); then
    rm -rf "$SAVER"
    (( HAD_OLD_SAVER == 1 )) && [[ -d "$BAK_SAVER" ]] && mv "$BAK_SAVER" "$SAVER"
  fi
  if (( SWAPPED_APP == 1 )); then
    rm -rf "$APP"
    (( HAD_OLD_APP == 1 )) && [[ -d "$BAK_APP" ]] && mv "$BAK_APP" "$APP"
  fi
}

fail_swap_build() {
  rollback_build
  echo "错误：$1，已还原旧产物" >&2
  exit 1
}

if [[ -e "$APP" ]]; then
  mv "$APP" "$BAK_APP" || fail_swap_build "备份旧 App 失败"
  HAD_OLD_APP=1
fi
mv "$STAGE_APP" "$APP" || fail_swap_build "替换 App 失败"
SWAPPED_APP=1

if [[ -e "$SAVER" ]]; then
  mv "$SAVER" "$BAK_SAVER" || fail_swap_build "备份旧屏保失败"
  HAD_OLD_SAVER=1
fi
mv "$STAGE_SAVER" "$SAVER" || fail_swap_build "替换屏保失败"
SWAPPED_SAVER=1

rm -rf "$BAK_APP" "$BAK_SAVER"

echo "打包完成：$APP"
echo "打包完成：$SAVER"
