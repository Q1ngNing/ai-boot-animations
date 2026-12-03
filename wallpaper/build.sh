#!/bin/zsh
# 编译并打包成 build/AI Wallpaper.app 和 build/AI Wallpaper.saver（只编译，不安装）
# 视频从仓库里四个子项目的 assets/loop.mp4 复制，首帧 PNG 在编译时现场提取
set -e
cd "${0:A:h}"

[[ -f VERSION ]] || { echo "找不到 VERSION 文件"; exit 1; }
VERSION=$(tr -d '[:space:]' < VERSION)
[[ -n "$VERSION" ]] || { echo "VERSION 文件为空"; exit 1; }

command -v swiftc >/dev/null || { echo "需要先装 Xcode 命令行工具：xcode-select --install"; exit 1; }

typeset -A VIDEOS=(
  claude   "../claude/assets/loop.mp4"
  gpt      "../codex/assets/loop.mp4"
  gemini   "../antigravity/assets/loop.mp4"
  deepseek "../deepseek/assets/loop.mp4"
)

for NAME in claude gpt gemini deepseek; do
  [[ -f "${VIDEOS[$NAME]}" ]] || { echo "找不到视频：${VIDEOS[$NAME]}"; exit 1; }
done

APP="build/AI Wallpaper.app"
SAVER="build/AI Wallpaper.saver"
rm -rf "$APP" "$SAVER"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
mkdir -p "$SAVER/Contents/MacOS" "$SAVER/Contents/Resources"

TMPB=$(mktemp -d)
trap 'rm -rf "$TMPB"' EXIT

# 同时编出 Apple 芯片和 Intel 两份，再合成通用程序
for ARCH in arm64 x86_64; do
  swiftc -O -target "$ARCH-apple-macos13" -o "$TMPB/app-$ARCH" Sources/main.swift \
    -framework AppKit -framework AVFoundation 2> >(grep -v -E 'deprecated|^\s*(\||`|[0-9]+ \|)' >&2)
  swiftc -O -module-name AIWallpaperSaver -emit-library -Xlinker -bundle \
    -target "$ARCH-apple-macos13" -o "$TMPB/saver-$ARCH" Sources/saver.swift \
    -framework ScreenSaver -framework AVFoundation 2> >(grep -v -E 'deprecated|^\s*(\||`|[0-9]+ \|)' >&2)
done

lipo -create "$TMPB/app-arm64" "$TMPB/app-x86_64" -output "$APP/Contents/MacOS/AIWallpaper"
lipo -create "$TMPB/saver-arm64" "$TMPB/saver-x86_64" -output "$SAVER/Contents/MacOS/AIWallpaperSaver"

# 编译首帧提取工具（仅本机当前架构，运行一次提取四张首帧 PNG）
swiftc -O -o "$TMPB/first_frame" tools/first_frame.swift \
  -framework AVFoundation -framework ImageIO -framework UniformTypeIdentifiers \
  2> >(grep -v -E 'deprecated|^\s*(\||`|[0-9]+ \|)' >&2)

for NAME in claude gpt gemini deepseek; do
  SRC="${VIDEOS[$NAME]}"
  cp "$SRC" "$APP/Contents/Resources/$NAME.mp4"
  "$TMPB/first_frame" "$SRC" "$APP/Contents/Resources/$NAME.png"
done

# 屏保默认放 Claude 循环段（App 启动或切换屏保动画时会自动同步）
cp "${VIDEOS[claude]}" "$SAVER/Contents/Resources/loop.mp4"

cat > "$APP/Contents/Info.plist" <<PLIST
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

cat > "$SAVER/Contents/Info.plist" <<PLIST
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

codesign --force --sign - "$APP" 2>/dev/null
codesign --force --sign - "$SAVER" 2>/dev/null

echo "打包完成：$APP"
echo "打包完成：$SAVER"
