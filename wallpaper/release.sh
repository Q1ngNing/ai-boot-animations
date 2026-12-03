#!/bin/zsh
# 维护者用：打包 Mac 通用版 build/AIWallpaper-mac-v<版本>.zip，供上传到 GitHub Releases
# 用法：./release.sh                        只打包
#       ./release.sh --publish              打包并用 gh 发布 wallpaper-v$(cat VERSION)
#       ./release.sh wallpaper-v1.0.0       同上（须与 VERSION 一致）
set -e
cd "${0:A:h}"

[[ -f VERSION ]] || { echo "找不到 VERSION 文件"; exit 1; }
VERSION=$(tr -d '[:space:]' < VERSION)
[[ -n "$VERSION" ]] || { echo "VERSION 文件为空"; exit 1; }
TAG="wallpaper-v$VERSION"
ZIP="build/AIWallpaper-mac-v$VERSION.zip"

# 发版前检查 web-install.sh 里写死的 TAG 是否与 VERSION 一致
WEB_TAG=$(sed -n 's/^TAG="\([^"]*\)"$/\1/p' web-install.sh)
if [[ "$WEB_TAG" != "$TAG" ]]; then
  echo "错误：web-install.sh 里的 TAG（${WEB_TAG:-未找到}）与 VERSION（$TAG）不一致，请先同步修改。" >&2
  exit 1
fi

if [[ -n "$1" && "$1" != "--publish" && "$1" != "$TAG" ]]; then
  echo "错误：传入标签 $1 与 VERSION（$TAG）不一致，请改 VERSION 或直接运行 ./release.sh --publish" >&2
  exit 1
fi

./build.sh

OUT="build/release/AIWallpaper"
rm -rf build/release "$ZIP"
mkdir -p "$OUT/assets"

ditto "build/AI Wallpaper.app" "$OUT/AI Wallpaper.app"
ditto "build/AI Wallpaper.saver" "$OUT/AI Wallpaper.saver"
cp install.sh uninstall.sh README.md README.en.md CREDITS.md ../LICENSE "$OUT/"
cp assets/LICENSE.md "$OUT/assets/LICENSE.md"
cp ../claude/assets/LICENSE.md "$OUT/assets/LICENSE-Claude.md"
cp ../codex/assets/LICENSE.md "$OUT/assets/LICENSE-GPT.md"
cp ../antigravity/assets/LICENSE.md "$OUT/assets/LICENSE-Gemini.md"
cp ../deepseek/assets/LICENSE.md "$OUT/assets/LICENSE-DeepSeek.md"

ditto -c -k --norsrc --noextattr --keepParent "$OUT" "$ZIP"
echo "压缩包：$ZIP（$(du -h "$ZIP" | cut -f1)）"

# 和其他版本共用一个仓库，标成 --latest=false，免得抢走 releases/latest
if [[ -n "$1" ]]; then
  gh release create "$TAG" "$ZIP" --latest=false --title "AI Wallpaper $TAG" \
    --notes "${NOTES:-AI Wallpaper（macOS 13+，Apple 芯片 / Intel）。把 Claude / GPT / Gemini / DeepSeek 四段开机动画的循环段放成动态桌面壁纸，另带系统屏保插件。一行命令安装见 wallpaper/README.md。}"
fi
