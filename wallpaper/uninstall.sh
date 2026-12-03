#!/bin/zsh
# 彻底卸载：
# 1. 先停掉登录自启和正在运行的新旧进程，并等到进程彻底退出（最多 10 秒）；
# 2. 运行 AIWallpaper --restore-and-quit 逐项恢复并核对原桌面壁纸与原屏保；
# 3. 仅在恢复全部成功（退出码 0）后，才删除 LaunchAgent、App、屏保插件、首帧目录和偏好设置；
#    若恢复失败，则立即中止卸载，保留程序、插件与偏好备份，避免丢失原配置。
set -e
setopt pipefail

UID_=$(id -u)
LABEL="io.github.celestewynne0506-pixel.ai-wallpaper"
LEGACY_LABEL="local.xiaoke.wallpaper"
APP_PATH="$HOME/Applications/AI Wallpaper.app"
APP_BIN="$APP_PATH/Contents/MacOS/AIWallpaper"
SAVER_PATH="$HOME/Library/Screen Savers/AI Wallpaper.saver"
SUPPORT_DIR="$HOME/Library/Application Support/AI Wallpaper"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

get_bundle_pids() {
  local bid="$1" line asn pid
  while IFS= read -r line; do
    [[ "$line" == ASN:* ]] || continue
    asn="${line%%-\"*}"
    pid=$(lsappinfo info -only pid "$asn" 2>/dev/null | sed -n 's/^"pid"=\([0-9][0-9]*\)$/\1/p')
    [[ -n "$pid" ]] && echo "$pid"
  done < <(lsappinfo find "bundleid=$bid" 2>/dev/null || true)
}

list_target_pids() {
  {
    get_bundle_pids "$LABEL"
    get_bundle_pids "$LEGACY_LABEL"
    pgrep -x AIWallpaper 2>/dev/null || true
    pgrep -x XiaokeWallpaper 2>/dev/null || true
    pgrep -f '[A]I Wallpaper\.app/Contents/MacOS/AIWallpaper' 2>/dev/null || true
  } | awk '/^[0-9]+$/ { if (!seen[$0]++) print $0 }'
}

# 1. 先停掉登录自启服务和所有正在运行的壁纸进程
launchctl bootout "gui/$UID_/$LABEL" 2>/dev/null || true
launchctl bootout "gui/$UID_/$LEGACY_LABEL" 2>/dev/null || true

PIDS=$(list_target_pids)
if [[ -n "$PIDS" ]]; then
  for p in ${(f)PIDS}; do
    kill -TERM "$p" 2>/dev/null || true
  done
fi

# 等待进程完全退出（最多 10 秒），避免恢复期间旧进程把首帧写回去
MAX_TICKS=50
TICK=0
while (( TICK < MAX_TICKS )); do
  PIDS=$(list_target_pids)
  [[ -z "$PIDS" ]] && break
  sleep 0.2
  (( TICK += 1 ))
done

PIDS=$(list_target_pids)
if [[ -n "$PIDS" ]]; then
  echo "错误：壁纸进程在 10 秒内未能退出（PID: ${PIDS//$'\n'/, }），已停止卸载。" >&2
  echo "请先手动退出 AI Wallpaper，然后再重新运行 ./uninstall.sh。" >&2
  exit 1
fi

# 2. 检查恢复程序存在并执行恢复（不吞掉 stderr，让失败项清晰可见）
if [[ ! -x "$APP_BIN" ]]; then
  echo "错误：找不到 $APP_BIN，无法自动恢复原壁纸与原屏保，已停止卸载。" >&2
  echo "已保留屏保插件、首帧目录和偏好设置备份，未做删除。" >&2
  echo "请先到「系统设置 → 墙纸 / 屏幕保护程序」手动选回原来的设置，或重新安装后再运行 ./uninstall.sh。" >&2
  exit 1
fi

if ! "$APP_BIN" --restore-and-quit; then
  echo "" >&2
  echo "错误：恢复原壁纸或原屏保失败，已停止卸载。" >&2
  echo "已保留程序、屏保插件、首帧目录和偏好设置备份，未做删除。" >&2
  echo "请先到「系统设置 → 墙纸 / 屏幕保护程序」手动选回原来的壁纸和屏保，或修好上述问题后再运行一次 ./uninstall.sh。" >&2
  exit 1
fi

# 3. 全部恢复成功并核对通过后，再删除自启配置、程序、插件、首帧与偏好设置
rm -f "$PLIST"
rm -rf "$APP_PATH"
rm -rf "$SAVER_PATH"
rm -rf "$SUPPORT_DIR"
defaults delete "$LABEL" 2>/dev/null || true

echo "已卸载干净，原壁纸和原屏保已恢复。"
