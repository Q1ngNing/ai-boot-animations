# AI Boot Animations

[中文](README.md) | English

[![License: GPL-3.0](https://img.shields.io/github/license/wynneceles/ai-boot-animations?color=blue)](LICENSE) [![Release](https://img.shields.io/github/v/release/wynneceles/ai-boot-animations?label=release)](https://github.com/wynneceles/ai-boot-animations/releases/latest) ![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black?logo=apple) ![Windows 10/11](https://img.shields.io/badge/Windows-10%20%2F%2011-0078D4) [![Stars](https://img.shields.io/github/stars/wynneceles/ai-boot-animations?style=flat&color=yellow&logo=data:image/svg%2Bxml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCAyNCAyNCI+PHBhdGggZD0iTTEyIDIuOGwyLjcgNS42IDYuMS45LTQuNCA0LjMgMSA2LjFMMTIgMTYuOGwtNS40IDIuOSAxLTYuMS00LjQtNC4zIDYuMS0uOXoiIGZpbGw9Im5vbmUiIHN0cm9rZT0id2hpdGUiIHN0cm9rZS13aWR0aD0iMiIgc3Ryb2tlLWxpbmVqb2luPSJyb3VuZCIvPjwvc3ZnPg==)](https://github.com/wynneceles/ai-boot-animations/stargazers)

Add boot animations to AI desktop apps on macOS and Windows: whenever you open an app, an intro animation plays over its window, then fades out to reveal the real UI underneath, leaving a translucent animated background. Each animation is a standalone lightweight helper that **never modifies the app itself** and can be uninstalled in one click at any time.

| App | Animation | Install |
|---|---|---|
| **Claude** Desktop | Swordswoman under the moonlight: line art → color → sword slash, phoenix, and fireworks, with sound effects and English subtitles; adjustable via the ✨ menu bar icon (background opacity, intro volume, or loop background only) | [claude/](claude/README.en.md) |
| **ChatGPT** Desktop (including Codex) | Starry tarot dragon girl: glowing line art → spreading wings, seven tarot cards lighting up → swirling ribbons of light → light gathering into a card in her palm → flicking a card over her lips, with sound effects, English voiceover, and subtitles; adjustable via the 🌙 menu bar icon, can be installed alongside the Claude edition; available for macOS and Windows | [codex/](codex/README.en.md) |
| **Antigravity** (Google's AI coding tool) | Twin-blade Gemini girl: glowing line art → starlight at the blade tips → twin blades clashing, with sound effects, English voiceover, and subtitles; adjustable via the ✦ menu bar icon, can be installed alongside the Claude and GPT editions; available for macOS and Windows | [antigravity/](antigravity/README.en.md) |
| **DeepSeek Harness** (DeepSeek's AI coding tool) | Deep-sea archer whale girl: glowing line art → leaping out of the sea and drawing a bow at the moon → arrow streaking past with a trail of light → opening eyes beneath the moon, with sound effects, English voiceover, and subtitles; adjustable via the 🐟 menu bar icon, can be installed alongside the Claude, GPT, and Gemini editions; available for macOS and Windows | [deepseek/](deepseek/README.en.md) |
| **macOS All-in-One** | Combines all animation menu bar controls under a single ✨ icon; migrates settings from standalone editions during install and asks whether to uninstall them | [mac-all-in-one/](mac-all-in-one/README.en.md) |
| **AI Wallpaper** (macOS only) | Turns the loop segments of all four boot animations into a live desktop wallpaper with a companion screen saver plugin (desktop and screen saver selectable independently); one-line install: `curl -fsSL https://raw.githubusercontent.com/wynneceles/ai-boot-animations/main/wallpaper/web-install.sh \| zsh` | [wallpaper/](wallpaper/README.en.md) |

More animations coming soon.

![Claude boot animation preview](claude/docs/preview.jpg)

![GPT boot animation preview](codex/docs/preview.jpg)

![Gemini boot animation preview](antigravity/docs/preview.jpg)

![DeepSeek boot animation preview](deepseek/docs/preview.jpg)

## Quick Install (Claude as an example)

### macOS

Requires macOS 13 or later (both Apple Silicon and Intel are supported). Open Terminal, paste this line, and press Return:

```bash
curl -fsSL https://raw.githubusercontent.com/wynneceles/ai-boot-animations/main/claude/web-install.sh | zsh
```

It installs in seconds, adds ✨ to the right side of your menu bar (to the left of the battery icon), and opens the settings window. No Xcode installation required.

<details>
<summary>Want to build from source?</summary>

Requires Xcode Command Line Tools (if you don't have them, run `xcode-select --install` first):

```bash
git clone https://github.com/wynneceles/ai-boot-animations.git
cd ai-boot-animations/claude
./install.sh
```

</details>

### Windows 10 / 11

Open PowerShell (search for PowerShell in the Start menu), paste this line, and press Enter:

```powershell
[Net.ServicePointManager]::SecurityProtocol='Tls12'; irm https://raw.githubusercontent.com/wynneceles/ai-boot-animations/main/claude/windows/web-install.ps1 | iex
```

If `raw.githubusercontent.com` is unreachable, replace the URL with `https://cdn.jsdelivr.net/gh/wynneceles/ai-boot-animations@main/claude/windows/web-install.ps1`.

It downloads about 48 MB, compiles locally with Windows' built-in compiler (no SDK needed), and installs to **the non-system drive with the most free space** (e.g. `D:\AIBootAnimations\ClaudeBootAnimation`; it only falls back to C: if C: is the only drive. To pick a custom path, run `$env:CBA_DIR='E:\SomeFolder'` first, then paste the install command). Once done, ✨ appears in the bottom-right system tray and the settings window opens.

## What the ✨ Menu Bar Icon Can Do

Once installed, a small star ✨ stays in the menu bar (or the bottom-right system tray on Windows). Click it to adjust everything—**changes take effect immediately as you drag**:

- **When opening Claude**: toggle whether to play the intro animation and whether to keep the loop background (turning both off = stock Claude)
- **Background opacity (「背景不透明度」)**: how prominent the loop background is, from 0% to 60%
- **Freeze background on the last intro frame (「背景停在开屏最后一帧」)**: after the intro, the background freezes into a still image instead of playing the loop video, saving power (off by default)
- **Intro volume (「开屏音量」)**: scales proportionally with system volume, and automatically mutes when the system is muted
- **Now, on the Claude window (「现在，在 Claude 窗口上」)**: immediately play the intro once / turn on loop background / turn off
- **Rendering GPU (「渲染显卡」)** (Windows dual-GPU machines only): Let Windows decide (「让 Windows 决定」) / Power saving (iGPU) (「省电（核显）」) / High performance (dGPU) (「高性能（独显）」). Which is more power-efficient or smoother varies by machine; the helper restarts automatically after you select an option
- **Settings window, config file, uninstall**

<p align="center">
  <img src="claude/docs/menu.png" width="300" alt="Menu bar ✨ menu">
  &nbsp;&nbsp;
  <img src="claude/docs/settings.png" width="330" alt="Settings window">
</p>

For detailed instructions, config options, and uninstall steps, see [claude/README.en.md](claude/README.en.md).

## License

- Code: [GPL-3.0](LICENSE) — free to use and modify; if you distribute modified versions, you must open-source them under the same license and retain attribution
- Animation assets: documented individually in each folder's `assets/LICENSE.md` (the Claude animation is licensed under CC BY-NC-ND 4.0: free to install and share, no commercial use, no modified redistribution)

> Unofficial fan project, not affiliated with the developers of the respective AI apps. Claude is a trademark of Anthropic, ChatGPT and Codex are trademarks of OpenAI, Gemini and Antigravity are trademarks of Google, and DeepSeek is a trademark of its respective owner.
