#!/bin/zsh
# 维护者用：打包 Mac 四合一通用版 build/AIBootAnimations.zip，供上传到 GitHub Releases
# 用法：./release.sh            只打包
#       ./release.sh aio-v1.0.0 打包并用 gh 发布这个版本
set -e
cd "${0:A:h}"
./build.sh
OUT=build/release/AIBootAnimations
rm -rf build/release build/AIBootAnimations.zip; mkdir -p "$OUT"
ditto build/AIBootAnimations.app "$OUT/AIBootAnimations.app"
cp install.sh uninstall.sh ../LICENSE "$OUT/"
# 四段动画各自的素材授权都要带上
cp ../claude/assets/LICENSE.md "$OUT/ASSETS-LICENSE-Claude.md"
cp ../codex/assets/LICENSE.md "$OUT/ASSETS-LICENSE-GPT.md"
cp ../antigravity/assets/LICENSE.md "$OUT/ASSETS-LICENSE-Gemini.md"
cp ../deepseek/assets/LICENSE.md "$OUT/ASSETS-LICENSE-DeepSeek.md"
ditto -c -k --norsrc --noextattr --keepParent "$OUT" build/AIBootAnimations.zip
echo "压缩包：build/AIBootAnimations.zip（$(du -h build/AIBootAnimations.zip | cut -f1)）"

# 和 Claude 版共用一个仓库，所以：版本号用 aio- 开头，并且标成「不是最新」，
# 免得抢走 Claude 版一行安装要用的 releases/latest。发完记得把 web-install.sh 里的 TAG 改成新版本号。
if [[ -n "$1" ]]; then
  [[ "$1" == aio-* ]] || { echo "版本号要以 aio- 开头，例如 aio-v1.0.0"; exit 1; }
  gh release create "$1" build/AIBootAnimations.zip --latest=false --title "AI 开机动画 Mac 四合一 $1" \
    --notes "${NOTES:-macOS 13+（Apple 芯片 / Intel）。一个菜单栏图标管 Claude / GPT / Gemini / DeepSeek 四个开机动画。一行命令安装见 mac-all-in-one/README.md。}"
fi
