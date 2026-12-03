#!/bin/zsh
# 编译 → 装到 ~/Applications 与 ~/Library/Screen Savers → 设为登录自动启动
# 在源码目录里运行会现场编译；在 Release 压缩包里运行（旁边有编好的 .app 和 .saver）就直接装
set -e
cd "${0:A:h}"

if [[ -f Sources/main.swift ]]; then
  ./build.sh
  SRC_APP="build/AI Wallpaper.app"
  SRC_SAVER="build/AI Wallpaper.saver"
else
  SRC_APP="AI Wallpaper.app"
  SRC_SAVER="AI Wallpaper.saver"
  [[ -d "$SRC_APP" ]] || { echo "找不到 $SRC_APP"; exit 1; }
  [[ -d "$SRC_SAVER" ]] || { echo "找不到 $SRC_SAVER"; exit 1; }
fi

LABEL="io.github.celestewynne0506-pixel.ai-wallpaper"
DEST_APP="$HOME/Applications/AI Wallpaper.app"
DEST_SAVER="$HOME/Library/Screen Savers/AI Wallpaper.saver"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
UID_=$(id -u)

# 先停掉正在运行的旧进程
launchctl bootout "gui/$UID_/$LABEL" 2>/dev/null || true
rm -f "$PLIST"
pkill -f 'AI Wallpaper\.app/Contents/MacOS/AIWallpaper' 2>/dev/null || true

mkdir -p "$HOME/Applications" "$HOME/Library/Screen Savers" "$HOME/Library/LaunchAgents"

# 先复制到旁边临时名字，复制成功后再替换旧版，避免中途失败把旧版删空
rm -rf "$DEST_APP.new"; ditto "$SRC_APP" "$DEST_APP.new"
rm -rf "$DEST_APP"; mv "$DEST_APP.new" "$DEST_APP"
xattr -dr com.apple.quarantine "$DEST_APP" 2>/dev/null || true

rm -rf "$DEST_SAVER.new"; ditto "$SRC_SAVER" "$DEST_SAVER.new"
rm -rf "$DEST_SAVER"; mv "$DEST_SAVER.new" "$DEST_SAVER"
xattr -dr com.apple.quarantine "$DEST_SAVER" 2>/dev/null || true

cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$DEST_APP/Contents/MacOS/AIWallpaper</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>ProcessType</key><string>Interactive</string>
</dict></plist>
PL

launchctl bootstrap "gui/$UID_" "$PLIST"

echo
echo "✨ AI Wallpaper 装好了！菜单栏右边会出现「✨ 壁纸」图标，动态壁纸已开启。"
echo "   点菜单可分别切换桌面动画和屏保动画（Claude / GPT / Gemini / DeepSeek），也能随时暂停、关闭或开关「屏保用动画」。"
