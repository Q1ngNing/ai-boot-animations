#!/bin/zsh
# 维护者用：打包 Mac 通用版 build/AIWallpaper-mac-v<版本>.zip，供上传到 GitHub Releases
# 用法：./release.sh                        只打包
#       ./release.sh --publish              检查干净且已推送后，打包并用 gh 发布到当前提交
#       ./release.sh wallpaper-v1.0.0       同上（须与 VERSION 一致）
set -e
setopt pipefail
cd "${0:A:h}"

[[ -f VERSION ]] || { echo "错误：找不到 VERSION 文件" >&2; exit 1; }
VERSION=$(tr -d '[:space:]' < VERSION)
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
  echo "错误：VERSION 必须符合 数字.数字.数字 格式（当前：${VERSION:-空}）" >&2
  exit 1
}

TAG="wallpaper-v$VERSION"
ZIP="build/AIWallpaper-mac-v$VERSION.zip"
PUBLISH=0

if [[ -n "$1" ]]; then
  if [[ "$1" != "--publish" && "$1" != "$TAG" ]]; then
    echo "错误：传入参数 $1 与 VERSION（$TAG）不一致，请改 VERSION 或直接运行 ./release.sh --publish" >&2
    exit 1
  fi
  PUBLISH=1
fi

# 发版前检查 web-install.sh 里写死的 TAG 是否与 VERSION 一致
WEB_TAG=$(sed -n 's/^TAG="\([^"]*\)"$/\1/p' web-install.sh)
if [[ "$WEB_TAG" != "$TAG" ]]; then
  echo "错误：web-install.sh 里的 TAG（${WEB_TAG:-未找到}）与 VERSION（$TAG）不一致，请先同步修改。" >&2
  exit 1
fi

REMOTE="${REMOTE:-origin}"
HEAD_SHA=""

if (( PUBLISH == 1 )); then
  command -v git >/dev/null || { echo "错误：找不到 git" >&2; exit 1; }
  command -v gh >/dev/null || { echo "错误：找不到 gh CLI" >&2; exit 1; }

  # 检查工作区干净（不能带未提交改动发版）
  if [[ -n "$(git status --porcelain)" ]]; then
    echo "错误：当前 git 工作区不干净，请先提交或清理后再发布：" >&2
    git status --short >&2
    exit 1
  fi

  HEAD_SHA=$(git rev-parse --verify HEAD)
  [[ "$HEAD_SHA" =~ ^[0-9a-f]{40}$ ]] || { echo "错误：无法获取当前完整提交号" >&2; exit 1; }

  # 检查当前提交已推送到远端
  git fetch "$REMOTE" --prune --quiet
  if [[ -z "$(git branch -r --list "$REMOTE/*" --contains "$HEAD_SHA")" ]]; then
    echo "错误：当前提交 $HEAD_SHA 尚未推送到远端 $REMOTE，请先 git push 后再发布。" >&2
    exit 1
  fi

  # 若远端已存在同名标签，必须确认它指向同一个提交
  EXISTING_TAG_SHA=$(git ls-remote "$REMOTE" "refs/tags/$TAG^{}" | awk '{print $1}')
  [[ -z "$EXISTING_TAG_SHA" ]] && EXISTING_TAG_SHA=$(git ls-remote "$REMOTE" "refs/tags/$TAG" | awk '{print $1}')
  if [[ -n "$EXISTING_TAG_SHA" && "$EXISTING_TAG_SHA" != "$HEAD_SHA" ]]; then
    echo "错误：远端已存在标签 $TAG 且指向 $EXISTING_TAG_SHA，与当前提交 $HEAD_SHA 不一致。" >&2
    exit 1
  fi
fi

./build.sh

TMP_REL=$(mktemp -d)
ZIP_STAGE="$ZIP.new.$$"
trap 'rm -rf "$TMP_REL" "$ZIP_STAGE"' EXIT

OUT="$TMP_REL/AIWallpaper"
mkdir -p "$OUT/assets"

ditto "build/AI Wallpaper.app" "$OUT/AI Wallpaper.app"
ditto "build/AI Wallpaper.saver" "$OUT/AI Wallpaper.saver"
cp install.sh uninstall.sh README.md README.en.md CREDITS.md ../LICENSE "$OUT/"
cp assets/LICENSE.md "$OUT/assets/LICENSE.md"
cp ../claude/assets/LICENSE.md "$OUT/assets/LICENSE-Claude.md"
cp ../codex/assets/LICENSE.md "$OUT/assets/LICENSE-GPT.md"
cp ../antigravity/assets/LICENSE.md "$OUT/assets/LICENSE-Gemini.md"
cp ../deepseek/assets/LICENSE.md "$OUT/assets/LICENSE-DeepSeek.md"

ditto -c -k --norsrc --noextattr --keepParent "$OUT" "$ZIP_STAGE"
mv -f "$ZIP_STAGE" "$ZIP"
echo "压缩包：$ZIP（$(du -h "$ZIP" | cut -f1)）"

# 和其他版本共用一个仓库，标成 --latest=false，免得抢走 releases/latest；
# 用 --target 绑定当前完整提交号，避免在分支上发布时把标签打到默认分支
if (( PUBLISH == 1 )); then
  if [[ -n "$(git status --porcelain)" ]]; then
    echo "错误：构建后工作区发生变化，已中止发布。" >&2
    exit 1
  fi

  gh release create "$TAG" "$ZIP" \
    --target "$HEAD_SHA" \
    --latest=false \
    --title "AI Wallpaper $TAG" \
    --notes "${NOTES:-AI Wallpaper（macOS 13+，Apple 芯片 / Intel）。把 Claude / GPT / Gemini / DeepSeek 四段开机动画的循环段放成动态桌面壁纸，另带系统屏保插件。一行命令安装见 wallpaper/README.md。}"

  REMOTE_TAG_SHA=$(git ls-remote "$REMOTE" "refs/tags/$TAG^{}" | awk '{print $1}')
  [[ -z "$REMOTE_TAG_SHA" ]] && REMOTE_TAG_SHA=$(git ls-remote "$REMOTE" "refs/tags/$TAG" | awk '{print $1}')
  if [[ "$REMOTE_TAG_SHA" != "$HEAD_SHA" ]]; then
    echo "错误：远端标签 $TAG 指向 ${REMOTE_TAG_SHA:-未知}，与目标提交 $HEAD_SHA 不一致！" >&2
    exit 1
  fi

  ASSET_NAME="${ZIP:t}"
  if ! gh release view "$TAG" --json assets --jq '.assets[].name' | grep -Fxq "$ASSET_NAME"; then
    echo "错误：Release $TAG 中未检测到上传的资产 $ASSET_NAME" >&2
    exit 1
  fi

  CUR_BRANCH=$(git rev-parse --abbrev-ref HEAD)
  echo "发布成功：$TAG → $HEAD_SHA（资产 $ASSET_NAME 已校验可用）"
  if [[ "$CUR_BRANCH" != "main" ]]; then
    echo "提示：当前位于分支 $CUR_BRANCH；合并到 main 更新 web-install.sh 前，请确认上述 Release 资产可正常下载。"
  fi
fi
