# AI Wallpaper · Live Desktop Wallpaper & Screen Saver for macOS

[中文](README.md) | English

> Part of the [ai-boot-animations](../README.en.md) collection. Turns the looping segments of the [Claude](../claude/README.en.md), [GPT](../codex/README.en.md), [Gemini](../antigravity/README.en.md), and [DeepSeek](../deepseek/README.en.md) boot animations into a macOS live desktop wallpaper with an accompanying screen saver plugin.

A lightweight **macOS-only** menu bar app that plays any of the four boot-animation loops silently on the desktop layer, bundled with a native macOS screen saver plugin (`AI Wallpaper.saver`).

- 🖼️ **Live desktop wallpaper**: loops any of the four animations (Claude / GPT / Gemini / DeepSeek) across all displays, automatically pausing when displays sleep
- 🌙 **Independent screen saver plugin**: installs `AI Wallpaper.saver` into `~/Library/Screen Savers/`; pick desktop and screen saver animations separately without removing any built-in screen savers
- ✨ **Menu bar controls**: enable/disable wallpaper, pause/resume playback, switch desktop or screen saver animations independently, and toggle the screen saver on or off
- 💻 **macOS only**: requires **macOS 13 or later** (universal binary supporting both Apple Silicon and Intel)

> Unofficial fan project, not affiliated with Anthropic, OpenAI, Google, or DeepSeek.

## Installation

Requires **macOS 13 or later** (Apple Silicon and Intel are both supported; macOS only).

**One-line install (recommended)**: open Terminal, paste this line, and press Return:

```bash
curl -fsSL https://raw.githubusercontent.com/wynneceles/ai-boot-animations/main/wallpaper/web-install.sh | zsh
```

This downloads the prebuilt universal binary from this repository's [Releases](https://github.com/wynneceles/ai-boot-animations/releases) and installs it—no Xcode required.

**Build and install from source**: requires Xcode Command Line Tools (if you don't have them, run `xcode-select --install` first):

```bash
git clone https://github.com/wynneceles/ai-boot-animations.git
cd ai-boot-animations/wallpaper
./install.sh
```

The installer places the app at `~/Applications/AI Wallpaper.app`, installs the screen saver plugin at `~/Library/Screen Savers/AI Wallpaper.saver`, and registers a LaunchAgent (`~/Library/LaunchAgents/io.github.celestewynne0506-pixel.ai-wallpaper.plist`) for login auto-start.

## Menu Bar Controls (✨ 壁纸)

Once installed, **✨ 壁纸** appears on the right side of the menu bar (menu labels are currently in Chinese):

- **Enable wallpaper (「启用壁纸」)**: turns the live desktop wallpaper on or off. Unchecking closes the desktop windows and restores your original static wallpaper
- **Pause / Resume (「暂停」 / 「继续播放」)**: freezes or resumes the video playback (only shown while wallpaper is enabled); pausing does **not** restore your original wallpaper
- **Desktop animation (「桌面动画」)** (`Claude` / `GPT` / `Gemini` / `DeepSeek`): selects which loop plays on the desktop (also enables wallpaper if it was off)
- **Use animation as screen saver (「屏保用动画」)**: switches the macOS screen saver to `AI Wallpaper.saver`, or switches back to your previous screen saver when unchecked
- **Screen saver animation (「屏保动画」)** (`Claude` / `GPT` / `Gemini` / `DeepSeek`): selects which loop plays in the screen saver independently of the desktop
- **Quit completely (「彻底退出（菜单栏图标也会消失）」)** (`⌘Q`): restores your original desktop wallpaper and exits the app (leaves screen saver settings untouched)

> 💡 If the menu bar icon is hidden by the notch or crowded menu bar items, reopening `AI Wallpaper.app` (from `~/Applications` or Spotlight `⌘ Space`) toggles the desktop wallpaper on/off.

## Risk Notice

Please understand how AI Wallpaper works and its caveats before installing:

1. **Desktop window + first-frame static wallpaper**: the live video is a borderless window placed on the desktop layer. At the same time, the app temporarily sets your macOS static wallpaper to the first frame of the active animation (stored in `~/Library/Application Support/AI Wallpaper/`) so the translucent menu bar, Space switching, and Mission Control don't flash your old wallpaper underneath.
2. **Direct edits to an undocumented macOS plist**: when updating static wallpapers across all Spaces or toggling the screen saver, the app directly reads and writes macOS's undocumented wallpaper store:
   `~/Library/Application Support/com.apple.wallpaper/Store/Index.plist`
   Before making its first change, the app persists the full original configuration for every Space, display, and `SystemDefault`. During restoration, it only writes back entries that still point to AI Wallpaper's first-frame directory or screen saver plugin (leaving any wallpaper or screen saver you manually changed in System Settings untouched), re-reads `Index.plist` to verify every restored entry, and deletes backups only after everything succeeds.
   Even in the **current version**, automatic restoration can still be incomplete or limited under certain conditions:
   - The `Index.plist` layout is unrecognized (e.g., a future macOS update changes the schema, or macOS 13 has no `Index.plist`): the app stops writing to `Index.plist` and shows a limited-functionality notice at the top of the menu;
   - Backup preferences were manually cleared or corrupted, or upgraded from an earlier version with incomplete backups;
   - System Settings or another process keeps modifying `Index.plist` concurrently during writes, or an original static wallpaper file was moved/deleted.
   Whenever any item fails to restore, AI Wallpaper preserves all remaining backups and reports the exact failing entry; you can always re-select your preferred wallpaper or screen saver in **System Settings → Wallpaper / Screen Saver** without harming the system.
3. **How to restore everything**:
   - Unchecking **Enable wallpaper (「启用壁纸」)** or choosing **Quit (「彻底退出」)** restores your original desktop wallpaper
   - Unchecking **Use animation as screen saver (「屏保用动画」)** restores your original screen saver
   - Running `./uninstall.sh` restores **both** your desktop wallpaper and screen saver
   - **Pause (「暂停」)** only pauses video playback and does **not** restore your original wallpaper

## Uninstall

Run from the source directory or the extracted Release archive:

```bash
./uninstall.sh
```

The uninstall script runs in the following order:
1. Unloads the LaunchAgent and stops any running current or legacy wallpaper processes, waiting up to 10 seconds to confirm all processes have exited (so no running process can write back first-frame wallpapers during restoration);
2. Runs `AIWallpaper --restore-and-quit` to restore every desktop wallpaper and screen saver entry still pointing to AI Wallpaper and verifies the restored state on disk;
3. **Only after both desktop wallpaper and screen saver restoration completely succeed (exit code 0)** does it remove the LaunchAgent plist, `~/Applications/AI Wallpaper.app`, `~/Library/Screen Savers/AI Wallpaper.saver`, `~/Library/Application Support/AI Wallpaper`, and app preferences.

If the old process fails to exit, the binary is missing, or any restoration item fails, the script aborts immediately **without deleting** the app, screen saver plugin, first-frame files, or preference backups. You can then manually re-select your wallpaper/screen saver in **System Settings → Wallpaper / Screen Saver**, or fix the reported issue and re-run `./uninstall.sh`.

## License

- Code: [GPL-3.0](../LICENSE) — free to use, study, and modify; any modified version you distribute must also be open-sourced under GPL-3.0 with original author attribution
- Animation assets: this subproject does not store its own video files and reuses the loop videos from the four subprojects at build time; see [assets/LICENSE.md](assets/LICENSE.md) for license terms
- Credits & asset sources: see [CREDITS.md](CREDITS.md)
