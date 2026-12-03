# AI Wallpaper · AI 动态壁纸与屏保

中文 | [English](README.en.md)

> 属于 [ai-boot-animations](../README.md) 合集，将 [Claude](../claude/)、[GPT](../codex/)、[Gemini](../antigravity/)、[DeepSeek](../deepseek/) 四段开机动画的循环段做成 macOS 动态桌面壁纸，并附带系统屏保插件。

一个轻量级 **macOS 专用**菜单栏小程序，把四段开机动画的循环画面静音平铺在桌面层循环播放，并同时安装一个系统屏幕保护程序插件 `AI Wallpaper.saver`。

- 🖼️ **动态桌面壁纸**：在桌面层循环播放 Claude / GPT / Gemini / DeepSeek 任意一段循环动画，多显示器自动适配，息屏自动暂停
- 🌙 **独立屏保插件**：在 `~/Library/Screen Savers/` 安装 `AI Wallpaper.saver`，桌面和屏保可以分别选不同的动画，不影响系统原有屏保
- ✨ **菜单栏随时控制**：随时开关壁纸、暂停/继续、切换桌面或屏保动画、一键切换「屏保用动画」
- 💻 **仅支持 Mac**：需要 **macOS 13 或更新**，Apple 芯片和 Intel 均原生支持（通用二进制）

> 非官方同人项目，与 Anthropic、OpenAI、Google、DeepSeek 等公司无关。

## 安装

需要 **macOS 13 或更新**（Apple 芯片和 Intel 都行，仅提供 Mac 版）。

**一行命令安装（推荐）**：打开「终端」，粘贴这一行，回车：

```bash
curl -fsSL https://raw.githubusercontent.com/wynneceles/ai-boot-animations/main/wallpaper/web-install.sh | zsh
```

会从本仓库的 [Releases](https://github.com/wynneceles/ai-boot-animations/releases) 下载编好的通用版程序并安装，不需要装 Xcode。

**手动从源码编译安装**：需要 Xcode 命令行工具（没有的话先运行 `xcode-select --install`）：

```bash
git clone https://github.com/wynneceles/ai-boot-animations.git
cd ai-boot-animations/wallpaper
./install.sh
```

安装脚本会把程序装到 `~/Applications/AI Wallpaper.app`，把屏保插件装到 `~/Library/Screen Savers/AI Wallpaper.saver`，并配置登录自动启动（`~/Library/LaunchAgents/io.github.celestewynne0506-pixel.ai-wallpaper.plist`）。

## 菜单栏「✨ 壁纸」说明

装好后菜单栏右边会出现 **✨ 壁纸** 图标，点开就能操作：

- **启用壁纸**：开关动态桌面壁纸。取消勾选会拆掉壁纸窗口并换回原来的系统壁纸
- **暂停 / 继续播放**：停住或继续当前视频画面（仅在启用壁纸时显示）；暂停不会换回原壁纸
- **桌面动画**（`Claude` / `GPT` / `Gemini` / `DeepSeek`）：选择桌面播放哪一段循环动画。若当前未启用壁纸，选中后会自动启用
- **屏保用动画**：把系统屏保切换为 `AI Wallpaper.saver`，再点一次换回原来的屏保
- **屏保动画**（`Claude` / `GPT` / `Gemini` / `DeepSeek`）：单独选择屏保播放哪一段循环动画，不影响桌面
- **彻底退出（菜单栏图标也会消失）**（`⌘Q`）：换回原桌面壁纸并退出程序（不会改动屏保设置）

> 💡 如果菜单栏图标被刘海挡住或空间不够看不到：在「应用程序」或聚焦搜索（`⌘ 空格`）里再打开一次 `AI Wallpaper.app`，可以直接切换壁纸开关。

## 风险说明

使用前请了解它的工作原理和潜在风险：

1. **桌面窗口 + 静态首帧壁纸**：动态画面是一个铺在桌面层的无边框窗口；同时程序会把系统静态壁纸临时换成当前动画的第一帧（保存在 `~/Library/Application Support/AI Wallpaper/`），免得菜单栏透明底、切换桌面空间和调度中心露出原来的壁纸。
2. **直接修改系统未公开配置文件**：在把所有桌面空间换上首帧壁纸、或切换系统屏保时，程序会直接读写 macOS 没有公开格式的设置文件：
   `~/Library/Application Support/com.apple.wallpaper/Store/Index.plist`
   修改前会把你原来的壁纸和屏保配置记下来用于恢复。如果苹果在未来的 macOS 更新里改了这个文件的格式，可能会出现恢复不完整的情况——遇到这种情况，只需打开 **「系统设置 → 墙纸 / 屏幕保护程序」** 手动把你原来的壁纸或屏保选回来即可，不会损坏系统。
3. **如何恢复原样**：
   - 菜单里取消 **「启用壁纸」** 或点击 **「彻底退出」**：会换回原来的桌面壁纸
   - 菜单里取消 **「屏保用动画」**：会换回原来的系统屏保
   - 运行 `./uninstall.sh`：桌面壁纸和屏保两样都会换回原样
   - **「暂停」** 只是让动态画面停在当前帧，**不会**换回原壁纸

## 卸载

在源码目录或 Release 压缩包目录里运行：

```bash
./uninstall.sh
```

卸载脚本会先运行 `AIWallpaper --restore-and-quit` 把桌面壁纸和系统屏保恢复原样，再停掉登录自启，删除 `~/Applications/AI Wallpaper.app`、`~/Library/Screen Savers/AI Wallpaper.saver`、`~/Library/Application Support/AI Wallpaper` 以及偏好设置。

## 授权

- 代码：[GPL-3.0](../LICENSE)，可自由使用、学习和修改；发布修改版须同样以 GPL-3.0 开源并保留原作者署名
- 动画素材：本子项目不另行存放视频，编译时复用仓库内四个子项目的循环视频，各自授权见 [assets/LICENSE.md](assets/LICENSE.md)
- 署名与素材来源：见 [CREDITS.md](CREDITS.md)
