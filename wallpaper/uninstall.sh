#!/bin/zsh
# 彻底卸载：先停掉正在运行的壁纸（免得它在恢复之后又把首帧设回去），再恢复原壁纸与原屏保，
# 最后删 App、屏保插件、缓存目录和偏好设置。
UID_=$(id -u)
LABEL="io.github.celestewynne0506-pixel.ai-wallpaper"
APP_BIN="$HOME/Applications/AI Wallpaper.app/Contents/MacOS/AIWallpaper"

launchctl bootout "gui/$UID_/$LABEL" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
pkill -f 'AI Wallpaper\.app/Contents/MacOS/AIWallpaper' 2>/dev/null || true
sleep 1

# 恢复要读偏好设置里记下的原壁纸 / 原屏保，所以必须在删偏好设置之前做
if [[ -x "$APP_BIN" ]]; then
  "$APP_BIN" --restore-and-quit 2>/dev/null || echo "恢复原壁纸 / 原屏保时出错，请到「系统设置 → 墙纸 / 屏幕保护程序」手动选回来"
fi

rm -rf "$HOME/Applications/AI Wallpaper.app"
rm -rf "$HOME/Library/Screen Savers/AI Wallpaper.saver"
rm -rf "$HOME/Library/Application Support/AI Wallpaper"
defaults delete "$LABEL" 2>/dev/null || true
echo "已卸载干净，原壁纸和原屏保已恢复。"
