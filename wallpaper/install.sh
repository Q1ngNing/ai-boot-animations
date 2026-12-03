#!/bin/zsh
# 编译 → 暂存并验证新 App / 屏保 / LaunchAgent → 停旧版与新版进程 → 成套替换并启自启（失败自动回滚）
# 在源码目录里运行会现场编译；在 Release 压缩包里运行（旁边有编好的 .app 和 .saver）就直接装
set -e
setopt pipefail
cd "${0:A:h}"

if [[ -f Sources/main.swift ]]; then
  ./build.sh
  SRC_APP="build/AI Wallpaper.app"
  SRC_SAVER="build/AI Wallpaper.saver"
else
  SRC_APP="AI Wallpaper.app"
  SRC_SAVER="AI Wallpaper.saver"
  [[ -d "$SRC_APP" ]] || { echo "错误：找不到 $SRC_APP" >&2; exit 1; }
  [[ -d "$SRC_SAVER" ]] || { echo "错误：找不到 $SRC_SAVER" >&2; exit 1; }
fi

LABEL="io.github.celestewynne0506-pixel.ai-wallpaper"
LEGACY_LABEL="local.xiaoke.wallpaper"
DEST_APP="$HOME/Applications/AI Wallpaper.app"
DEST_SAVER="$HOME/Library/Screen Savers/AI Wallpaper.saver"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
UID_=$(id -u)

STAGE_APP="$DEST_APP.new.$$"
STAGE_SAVER="$DEST_SAVER.new.$$"
STAGE_PLIST="$PLIST.new.$$"
BAK_APP="$DEST_APP.bak.$$"
BAK_SAVER="$DEST_SAVER.bak.$$"
BAK_PLIST="$PLIST.bak.$$"

HAD_NEW_AGENT=0
HAD_OLD_APP=0
HAD_OLD_SAVER=0
HAD_OLD_PLIST=0
SWAPPED_APP=0
SWAPPED_SAVER=0
SWAPPED_PLIST=0
BOOTSTRAPPED_NEW=0
STOPPED_OLD=0
INSTALL_DONE=0
ROLLED_BACK=0
typeset -a LEGACY_PLISTS=()
typeset -a LEGACY_LABELS=()
typeset -a LEGACY_WAS_LOADED=()
typeset -a REMOVED_LOGIN_ITEMS=()

cleanup_staging() {
  rm -rf "$STAGE_APP" "$STAGE_SAVER" "$STAGE_PLIST"
}

on_exit() {
  local rc=$?
  if (( INSTALL_DONE == 0 && STOPPED_OLD == 1 && ROLLED_BACK == 0 )); then
    rollback
  else
    cleanup_staging
  fi
  return $rc
}
trap on_exit EXIT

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

wait_processes_stopped() {
  local max_ticks=50
  local tick=0
  local pids=""
  while (( tick < max_ticks )); do
    pids=$(list_target_pids)
    [[ -z "$pids" ]] && return 0
    sleep 0.2
    (( tick += 1 ))
  done
  pids=$(list_target_pids)
  [[ -z "$pids" ]]
}

plist_is_legacy_wallpaper() {
  local file="$1"
  local lbl="" dumped="" arg="" app_path="" bid=""
  lbl=$(plutil -extract Label raw -o - "$file" 2>/dev/null || true)
  [[ "$lbl" == "$LEGACY_LABEL" ]] && return 0
  dumped=$(plutil -p "$file" 2>/dev/null || true)
  [[ "$dumped" == *"$LEGACY_LABEL"* || "$dumped" == *"XiaokeWallpaper"* ]] && return 0

  # 检查 ProgramArguments[0] 指向的 .app 的 CFBundleIdentifier 是否是旧版
  arg=$(plutil -extract ProgramArguments.0 raw -o - "$file" 2>/dev/null || true)
  if [[ "$arg" == *".app/"* ]]; then
    app_path="${arg%%.app/*}.app"
    if [[ -f "$app_path/Contents/Info.plist" ]]; then
      bid=$(plutil -extract CFBundleIdentifier raw -o - "$app_path/Contents/Info.plist" 2>/dev/null || true)
      [[ "$bid" == "$LEGACY_LABEL" ]] && return 0
    fi
  fi
  return 1
}

remove_legacy_login_items() {
  local raw="" line="" item_name="" item_path="" bid="" matched=0
  raw=$(osascript 2>/dev/null <<'OSA'
tell application "System Events"
  set outText to ""
  repeat with li in every login item
    try
      set n to name of li
      set p to path of li
      set outText to outText & n & tab & p & linefeed
    end try
  end repeat
  return outText
end tell
OSA
  ) || return 0

  while IFS=$'\t' read -r item_name item_path; do
    [[ -z "$item_name" && -z "$item_path" ]] && continue
    matched=0
    if [[ "$item_name" == "XiaokeWallpaper" || "$item_path" == *"XiaokeWallpaper"* ]]; then
      matched=1
    elif [[ -n "$item_path" && -f "$item_path/Contents/Info.plist" ]]; then
      bid=$(plutil -extract CFBundleIdentifier raw -o - "$item_path/Contents/Info.plist" 2>/dev/null || true)
      [[ "$bid" == "$LEGACY_LABEL" ]] && matched=1
    fi
    if (( matched == 1 )); then
      if osascript - "$item_name" >/dev/null 2>&1 <<'OSA'
on run argv
  set targetName to item 1 of argv
  tell application "System Events"
    delete (every login item whose name is targetName)
  end tell
end run
OSA
      then
        REMOVED_LOGIN_ITEMS+=("${item_name}"$'\t'"${item_path}")
      fi
    fi
  done <<< "$raw"
}

restore_legacy_login_items() {
  local entry="" item_name="" item_path=""
  for entry in "${REMOVED_LOGIN_ITEMS[@]}"; do
    IFS=$'\t' read -r item_name item_path <<< "$entry"
    [[ -n "$item_path" && -e "$item_path" ]] || continue
    osascript - "$item_path" >/dev/null 2>&1 <<'OSA' || true
on run argv
  set targetPath to item 1 of argv
  tell application "System Events"
    make login item at end with properties {path:targetPath, hidden:false}
  end tell
end run
OSA
  done
}

rollback() {
  (( ROLLED_BACK == 1 )) && return 0
  ROLLED_BACK=1
  echo "安装中途出错，正在还原旧文件与旧自启配置…" >&2
  if (( BOOTSTRAPPED_NEW == 1 )); then
    launchctl bootout "gui/$UID_/$LABEL" 2>/dev/null || true
  fi
  if (( SWAPPED_PLIST == 1 )); then
    rm -f "$PLIST"
    if (( HAD_OLD_PLIST == 1 )) && [[ -f "$BAK_PLIST" ]]; then
      mv "$BAK_PLIST" "$PLIST" || true
    fi
  fi
  if (( SWAPPED_SAVER == 1 )); then
    rm -rf "$DEST_SAVER"
    if (( HAD_OLD_SAVER == 1 )) && [[ -d "$BAK_SAVER" ]]; then
      mv "$BAK_SAVER" "$DEST_SAVER" || true
    fi
  fi
  if (( SWAPPED_APP == 1 )); then
    rm -rf "$DEST_APP"
    if (( HAD_OLD_APP == 1 )) && [[ -d "$BAK_APP" ]]; then
      mv "$BAK_APP" "$DEST_APP" || true
    fi
  fi

  local idx=1
  local total=${#LEGACY_PLISTS[@]}
  while (( idx <= total )); do
    local lf="${LEGACY_PLISTS[$idx]}"
    local ll="${LEGACY_LABELS[$idx]}"
    local was_loaded="${LEGACY_WAS_LOADED[$idx]}"
    if [[ -f "$lf.legacy-bak.$$" ]]; then
      mv "$lf.legacy-bak.$$" "$lf" || true
    fi
    if (( was_loaded == 1 )) && [[ -f "$lf" ]]; then
      launchctl bootstrap "gui/$UID_" "$lf" 2>/dev/null || true
    fi
    (( idx += 1 ))
  done

  restore_legacy_login_items

  if (( HAD_NEW_AGENT == 1 )) && [[ -f "$PLIST" ]]; then
    launchctl bootstrap "gui/$UID_" "$PLIST" 2>/dev/null || true
  fi
  cleanup_staging
}

mkdir -p "$HOME/Applications" "$HOME/Library/Screen Savers" "$HOME/Library/LaunchAgents"

# 1. 先在目标旁边暂存新 App、新屏保和新 LaunchAgent 并逐项验证（此时尚未动旧服务）
rm -rf "$STAGE_APP" "$STAGE_SAVER" "$STAGE_PLIST"

ditto "$SRC_APP" "$STAGE_APP"
xattr -dr com.apple.quarantine "$STAGE_APP" 2>/dev/null || true
[[ -x "$STAGE_APP/Contents/MacOS/AIWallpaper" ]] || { echo "错误：新 App 缺少可执行文件" >&2; exit 1; }
for NAME in claude gpt gemini deepseek; do
  [[ -s "$STAGE_APP/Contents/Resources/$NAME.mp4" ]] || { echo "错误：新 App 缺少 $NAME.mp4" >&2; exit 1; }
  [[ -s "$STAGE_APP/Contents/Resources/$NAME.png" ]] || { echo "错误：新 App 缺少 $NAME.png" >&2; exit 1; }
done
codesign --verify --deep --strict "$STAGE_APP"

ditto "$SRC_SAVER" "$STAGE_SAVER"
xattr -dr com.apple.quarantine "$STAGE_SAVER" 2>/dev/null || true
[[ -x "$STAGE_SAVER/Contents/MacOS/AIWallpaperSaver" ]] || { echo "错误：新屏保缺少可执行文件" >&2; exit 1; }
[[ -s "$STAGE_SAVER/Contents/Resources/loop.mp4" ]] || { echo "错误：新屏保缺少 loop.mp4" >&2; exit 1; }
codesign --verify --deep --strict "$STAGE_SAVER"

cat > "$STAGE_PLIST" <<PL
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
plutil -lint "$STAGE_PLIST" >/dev/null

# 2. 记录现有自启状态，并停掉正在运行的新旧服务与进程（含旧版 local.xiaoke.wallpaper / XiaokeWallpaper）
STOPPED_OLD=1
if launchctl print "gui/$UID_/$LABEL" >/dev/null 2>&1; then
  HAD_NEW_AGENT=1
fi
launchctl bootout "gui/$UID_/$LABEL" 2>/dev/null || true

# 停掉旧版 LaunchAgent（可能在任意文件名下）
for lf in "$HOME/Library/LaunchAgents/"*.plist(N); do
  [[ "$lf" == "$PLIST" || "$lf" == *.new.* || "$lf" == *.bak.* || "$lf" == *.legacy-bak.* ]] && continue
  if plist_is_legacy_wallpaper "$lf"; then
    ll=$(plutil -extract Label raw -o - "$lf" 2>/dev/null || true)
    was_loaded=0
    if [[ -n "$ll" ]] && launchctl print "gui/$UID_/$ll" >/dev/null 2>&1; then
      was_loaded=1
    fi
    LEGACY_PLISTS+=("$lf")
    LEGACY_LABELS+=("$ll")
    LEGACY_WAS_LOADED+=("$was_loaded")
    [[ -n "$ll" ]] && launchctl bootout "gui/$UID_/$ll" 2>/dev/null || true
    launchctl bootout "gui/$UID_" "$lf" 2>/dev/null || true
    mv "$lf" "$lf.legacy-bak.$$"
  fi
done
launchctl bootout "gui/$UID_/$LEGACY_LABEL" 2>/dev/null || true

# 移除旧版登录项（如通过系统设置登录项启动）
remove_legacy_login_items

# 结束所有正在运行的旧版/新版进程（无论从哪个路径启动）并确认已彻底退出
PIDS=$(list_target_pids)
if [[ -n "$PIDS" ]]; then
  for p in ${(f)PIDS}; do
    kill -TERM "$p" 2>/dev/null || true
  done
  if ! wait_processes_stopped; then
    echo "错误：旧进程在 10 秒内未能退出，已中止安装并还原旧配置。请手动退出旧版壁纸程序后重试。" >&2
    rollback
    exit 1
  fi
fi

# 3. 成套替换并加载新 LaunchAgent，任何一步失败则立即回滚
fail_swap() {
  echo "错误：$1" >&2
  rollback
  exit 1
}

if [[ -e "$DEST_APP" ]]; then
  mv "$DEST_APP" "$BAK_APP" || fail_swap "备份旧 App 失败"
  HAD_OLD_APP=1
fi
mv "$STAGE_APP" "$DEST_APP" || fail_swap "替换 App 失败"
SWAPPED_APP=1

if [[ -e "$DEST_SAVER" ]]; then
  mv "$DEST_SAVER" "$BAK_SAVER" || fail_swap "备份旧屏保失败"
  HAD_OLD_SAVER=1
fi
mv "$STAGE_SAVER" "$DEST_SAVER" || fail_swap "替换屏保失败"
SWAPPED_SAVER=1

if [[ -e "$PLIST" ]]; then
  mv "$PLIST" "$BAK_PLIST" || fail_swap "备份旧 LaunchAgent 失败"
  HAD_OLD_PLIST=1
fi
mv "$STAGE_PLIST" "$PLIST" || fail_swap "替换 LaunchAgent 失败"
SWAPPED_PLIST=1

launchctl bootstrap "gui/$UID_" "$PLIST" || fail_swap "加载新 LaunchAgent 失败"
BOOTSTRAPPED_NEW=1
launchctl print "gui/$UID_/$LABEL" >/dev/null 2>&1 || fail_swap "核对新 LaunchAgent 状态失败"

INSTALL_DONE=1

# 4. 全部成功后再清理备份文件与旧版 LaunchAgent 备份
rm -rf "$BAK_APP" "$BAK_SAVER" "$BAK_PLIST"
for lf in "${LEGACY_PLISTS[@]}"; do
  rm -f "$lf.legacy-bak.$$"
done

echo
echo "✨ AI Wallpaper 装好了！菜单栏右边会出现「✨ 壁纸」图标，动态壁纸已开启。"
echo "   点菜单可分别切换桌面动画和屏保动画（Claude / GPT / Gemini / DeepSeek），也能随时暂停、关闭或开关「屏保用动画」。"
