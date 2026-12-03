// AI Wallpaper 动态壁纸：在桌面层循环播放一段视频（Claude / GPT / Gemini / DeepSeek 四选一）。
// 屏保放哪段跟桌面分开选。
// 视频是盖在桌面上的一个窗口；同时把系统壁纸临时换成这段视频的第一帧，
// 这样菜单栏、切换桌面、调度中心露出来的底色跟视频一致，不会是原壁纸的白底。
// 关掉壁纸或退出程序时，系统壁纸换回原来那张。
// 程序常驻菜单栏；「启用壁纸」可以随时开关壁纸本身。
// 菜单栏图标万一看不到：再双击一次 app，也能开关壁纸。
// 「屏保用动画」：把系统屏保切到 AI Wallpaper.saver（saver.swift 编出来的插件），再点一下换回原来的。
//
// Copyright (C) 2026 wynneceles
// 本程序以 GNU GPL v3 发布，见仓库根目录 LICENSE。
// This program is free software under the GNU General Public License v3.

import AppKit
import AVFoundation

final class WallpaperWindow: NSWindow {
    let player: AVQueuePlayer
    var looper: AVPlayerLooper?

    init(screen: NSScreen, url: URL) {
        player = AVQueuePlayer()
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        setFrame(screen.frame, display: true)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        ignoresMouseEvents = true
        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        isReleasedWhenClosed = false

        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        view.layer?.addSublayer(layer)
        contentView = view

        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
    }

    func shutdown() {
        player.pause()
        looper?.disableLooping()
        looper = nil
        player.removeAllItems()
        orderOut(nil)
    }
}

enum Animation: String, CaseIterable {
    case claude, gpt, gemini, deepseek
    var title: String { ["claude": "Claude", "gpt": "GPT", "gemini": "Gemini", "deepseek": "DeepSeek"][rawValue]! }
    var videoURL: URL? { Bundle.main.url(forResource: rawValue, withExtension: "mp4") }
    var frameURL: URL? { Bundle.main.url(forResource: rawValue, withExtension: "png") }
}

// 系统壁纸换成视频首帧 / 换回原来那张。首帧拷到 ~/Library/Application Support/AI Wallpaper/ 里再设，
// 以后 app 挪了位置也不会让系统壁纸变成找不到的图。
// 系统接口只改当前桌面空间，所以再直接改系统壁纸设置文件，把每个空间、每个显示器都换掉；
// 换之前把每处原来的设置按位置记下来，关掉时逐个原样放回去。
enum StillWallpaper {
    static let dir = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/AI Wallpaper", isDirectory: true)
    static let legacyDir = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/壁纸", isDirectory: true)
    static let savedKey = "originalWallpapers"        // [显示器编号: 原壁纸路径]（兜底用）
    static let savedChoicesKey = "originalDesktopChoices"   // [设置文件里的位置: 原来的 Choices]
    static let currentDirMarks = ["AI%20Wallpaper/", "AI Wallpaper/"]
    static let allOurMarks = [
        "AI%20Wallpaper/",
        "AI Wallpaper/",
        "%E5%A3%81%E7%BA%B8/", // 旧目录「壁纸/」
        "/壁纸/"               // 旧目录未编码形式兜底
    ]

    static func key(_ s: NSScreen) -> String {
        ((s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue) ?? "main"
    }
    static func isOurs(_ url: URL?) -> Bool {
        guard let path = url?.path else { return false }
        return path == dir.path || path.hasPrefix(dir.path + "/")
            || path == legacyDir.path || path.hasPrefix(legacyDir.path + "/")
    }
    private static func configStrings(_ c: Any?) -> [String] {
        guard let arr = c as? [[String: Any]] else { return [] }
        return arr.compactMap { $0["Configuration"] as? Data }.flatMap { data -> [String] in
            var out = [String(decoding: data, as: UTF8.self)]
            if let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) {
                out.append("\(plist)")
            }
            return out
        }
    }
    static func choicesAreOurs(_ c: Any?) -> Bool {
        configStrings(c).contains { s in allOurMarks.contains { s.contains($0) } }
    }
    private static func choicesMatchCurrent(_ c: Any?, filename: String) -> Bool {
        configStrings(c).contains { s in currentDirMarks.contains { s.contains($0 + filename) } }
    }
    static func imageChoice(_ url: URL) -> [[String: Any]] {
        let cfg: [String: Any] = ["type": "imageFile", "url": ["relative": url.absoluteString]]
        let data = (try? PropertyListSerialization.data(fromPropertyList: cfg, format: .binary, options: 0)) ?? Data()
        return [["Configuration": data, "Files": [Any](), "Provider": "com.apple.wallpaper.choice.image"]]
    }

    // 遍历设置文件里所有「Desktop」项，交给 body 决定换成什么（返回 nil 表示不动）
    static func patchStore(_ body: (String, Any?) -> [[String: Any]]?) {
        guard var root = ScreenSaverSwitch.load() else { return }
        var changed = false
        func walk(_ d: inout [String: Any], _ path: String) {
            for (k, v) in d {
                guard var sub = v as? [String: Any] else { continue }
                let p = path + "/" + k
                if k == "Desktop", var content = sub["Content"] as? [String: Any] {
                    if let new = body(p, content["Choices"]) {
                        content["Choices"] = new; sub["Content"] = content; sub["LastSet"] = Date(); changed = true
                    }
                } else if k != "Idle" {
                    walk(&sub, p)
                }
                d[k] = sub
            }
        }
        walk(&root, "")
        if changed { ScreenSaverSwitch.write(root) }
    }

    static func apply(_ anim: Animation) {
        guard let src = anim.frameURL else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dst = dir.appendingPathComponent(anim.rawValue + ".png")
        try? FileManager.default.removeItem(at: dst)
        try? FileManager.default.copyItem(at: src, to: dst)
        let d = UserDefaults.standard
        var saved = d.dictionary(forKey: savedKey) as? [String: String] ?? [:]
        let ws = NSWorkspace.shared
        for s in NSScreen.screens {
            let cur = ws.desktopImageURL(for: s)
            if let cur, !isOurs(cur) { saved[key(s)] = cur.path }   // 只记「原来的」，不把自己的首帧当原壁纸
            try? ws.setDesktopImageURL(dst, for: s, options: [
                .imageScaling: NSNumber(value: NSImageScaling.scaleProportionallyUpOrDown.rawValue),
                .allowClipping: true])
        }
        d.set(saved, forKey: savedKey)
        // 等系统把当前空间写完，再把其余空间也换掉
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            var orig = (d.dictionary(forKey: savedChoicesKey) as? [String: Data]) ?? [:]
            let mine = imageChoice(dst)
            patchStore { path, choices in
                if !choicesAreOurs(choices), let c = choices,
                   let data = try? PropertyListSerialization.data(fromPropertyList: c, format: .binary, options: 0) {
                    orig[path] = data
                }
                return choicesMatchCurrent(choices, filename: anim.rawValue + ".png") ? nil : mine
            }
            d.set(orig, forKey: savedChoicesKey)
        }
    }

    static func restore() {
        let d = UserDefaults.standard
        let saved = d.dictionary(forKey: savedKey) as? [String: String] ?? [:]
        let orig = (d.dictionary(forKey: savedChoicesKey) as? [String: Data]) ?? [:]
        let ws = NSWorkspace.shared
        for s in NSScreen.screens where isOurs(ws.desktopImageURL(for: s)) {
            guard let p = saved[key(s)] ?? saved.values.first, FileManager.default.fileExists(atPath: p) else { continue }
            try? ws.setDesktopImageURL(URL(fileURLWithPath: p), for: s, options: [:])
        }
        Thread.sleep(forTimeInterval: 0.8)   // 等系统写完当前空间
        let fallback = (saved.values.first).flatMap { FileManager.default.fileExists(atPath: $0) ? imageChoice(URL(fileURLWithPath: $0)) : nil }
        patchStore { path, choices in
            guard choicesAreOurs(choices) else { return nil }
            if let data = orig[path], let c = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]] { return c }
            return fallback
        }
        d.removeObject(forKey: savedChoicesKey)
    }
}

// 屏保开关：改的是系统设置「屏幕保护程序」里选中的那一项，跟在系统设置里手点一模一样。
// 打开时先把你原来选的屏保记下来，关掉时原样换回去；系统自带的屏保一个都不删。
enum ScreenSaverSwitch {
    static let storePath = NSHomeDirectory() + "/Library/Application Support/com.apple.wallpaper/Store/Index.plist"
    static let saverPath = NSHomeDirectory() + "/Library/Screen Savers/AI Wallpaper.saver"
    static let savedKey = "previousIdleChoices"
    static let saverFileEncoded = "AI%20Wallpaper.saver"
    // 从旧版迁移：旧插件「壁纸.saver」和更早的「小克壁纸.saver」
    static let legacySaverFilesEncoded = [
        "%E5%A3%81%E7%BA%B8.saver",
        "%E5%B0%8F%E5%85%8B%E5%A3%81%E7%BA%B8.saver"
    ]

    static var ourSaverChoice: [String: Any] {
        let config: [String: Any] = ["module": ["relative": URL(fileURLWithPath: saverPath).absoluteString]]
        let data = (try? PropertyListSerialization.data(fromPropertyList: config, format: .binary, options: 0)) ?? Data()
        return ["Configuration": data, "Files": [Any](), "Provider": "com.apple.wallpaper.choice.screen-saver"]
    }

    private static func moduleRelativePath(_ choices: [[String: Any]]?, requireProvider: Bool) -> String? {
        guard let c = choices?.first else { return nil }
        if requireProvider, c["Provider"] as? String != "com.apple.wallpaper.choice.screen-saver" { return nil }
        guard let data = c["Configuration"] as? Data,
              let cfg = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let rel = (cfg["module"] as? [String: Any])?["relative"] as? String else { return nil }
        return rel
    }

    static func isCurrentSaver(_ choices: [[String: Any]]?) -> Bool {
        guard let rel = moduleRelativePath(choices, requireProvider: true) else { return false }
        return rel.contains(saverFileEncoded) || rel.contains("AI Wallpaper.saver")
    }

    // 旧版装的是「小克壁纸.saver」或「壁纸.saver」，升级后系统设置里指着旧插件的地方都要换成新插件
    static func isLegacySaver(_ choices: [[String: Any]]?) -> Bool {
        guard let rel = moduleRelativePath(choices, requireProvider: false) else { return false }
        return legacySaverFilesEncoded.contains { rel.contains($0) } || rel.contains("壁纸.saver")
    }

    static func isOurSaver(_ choices: [[String: Any]]?) -> Bool {
        isCurrentSaver(choices) || isLegacySaver(choices)
    }

    static func migrateOldName() {
        guard FileManager.default.fileExists(atPath: saverPath), var root = load(),
              let before = try? PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0) else { return }
        apply([ourSaverChoice], to: &root, onlyIf: isLegacySaver, includeSystemDefault: true)
        if let after = try? PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0), after != before {
            write(root)
        }
    }

    // 屏保插件里的 loop.mp4 换成当前选的动画（改完重新签名，不然系统可能不认）
    static func syncVideo(_ anim: Animation) {
        guard let src = anim.videoURL, FileManager.default.fileExists(atPath: saverPath) else { return }
        let dst = URL(fileURLWithPath: saverPath + "/Contents/Resources/loop.mp4")
        if let a = try? FileManager.default.attributesOfItem(atPath: dst.path)[.size] as? Int,
           let b = try? FileManager.default.attributesOfItem(atPath: src.path)[.size] as? Int, a == b,
           FileManager.default.contentsEqual(atPath: src.path, andPath: dst.path) { return }
        try? FileManager.default.removeItem(at: dst)
        try? FileManager.default.copyItem(at: src, to: dst)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        p.arguments = ["--force", "--sign", "-", saverPath]
        try? p.run(); p.waitUntilExit()
    }

    @discardableResult
    static func write(_ root: [String: Any]) -> Bool {
        guard let out = try? PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0),
              (try? out.write(to: URL(fileURLWithPath: storePath), options: .atomic)) != nil else { return false }
        // 让系统的壁纸/屏保服务重新读设置（它会自己马上重启，桌面壁纸不受影响）
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = ["WallpaperAgent"]
        try? p.run(); p.waitUntilExit()
        return true
    }

    static func load() -> [String: Any]? {
        guard let d = FileManager.default.contents(atPath: storePath) else { return nil }
        return try? PropertyListSerialization.propertyList(from: d, options: [], format: nil) as? [String: Any]
    }

    static func currentChoices(_ root: [String: Any]) -> [[String: Any]]? {
        (((root["AllSpacesAndDisplays"] as? [String: Any])?["Idle"] as? [String: Any])?["Content"] as? [String: Any])?["Choices"] as? [[String: Any]]
    }

    static var isOn: Bool { load().map { isOurSaver(currentChoices($0)) } ?? false }

    // 把 AllSpacesAndDisplays 和各显示器/空间（含空间里再分显示器）单独设置的屏保都换成 choices。
    // onlyIf：只换满足条件的那些（迁移旧名时用）；includeSystemDefault：连系统默认那份也换
    static func apply(_ choices: [[String: Any]], to root: inout [String: Any],
                      onlyIf: (([[String: Any]]?) -> Bool)? = nil, includeSystemDefault: Bool = false) {
        func walk(_ d: inout [String: Any]) {
            for (k, v) in d {
                guard var sub = v as? [String: Any] else { continue }
                if k == "Idle", var content = sub["Content"] as? [String: Any] {
                    if onlyIf == nil || onlyIf!(content["Choices"] as? [[String: Any]]) {
                        content["Choices"] = choices
                        sub["Content"] = content
                        sub["LastSet"] = Date()
                    }
                } else {
                    walk(&sub)
                }
                d[k] = sub
            }
        }
        for key in root.keys where includeSystemDefault || key != "SystemDefault" {
            guard var sub = root[key] as? [String: Any] else { continue }
            walk(&sub)
            root[key] = sub
        }
    }

    @discardableResult
    static func set(_ on: Bool) -> String? {
        if on {
            guard FileManager.default.fileExists(atPath: saverPath) else { return "找不到 AI Wallpaper.saver，屏保插件没装" }
        }
        guard var root = load(), let current = currentChoices(root) else { return "读不到系统的屏保设置" }
        let defaults = UserDefaults.standard
        if on {
            if isCurrentSaver(current) { return nil }
            if !isOurSaver(current),
               let d = try? PropertyListSerialization.data(fromPropertyList: current, format: .binary, options: 0) {
                defaults.set(d, forKey: savedKey)
            }
            apply([ourSaverChoice], to: &root)
        } else {
            if !isOurSaver(current) { return nil }
            var previous: [[String: Any]] = [["Configuration": Data(), "Files": [Any](), "Provider": "default"]]  // 兜底：系统「自动」
            if let d = defaults.data(forKey: savedKey),
               let p = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [[String: Any]], !isOurSaver(p) {
                previous = p
            }
            apply(previous, to: &root)
        }
        return write(root) ? nil : "写不进系统的屏保设置"
    }
}

// 从旧版设置域迁移（仅在新设置里还没有数据时执行一次）
enum LegacyMigration {
    static let legacySuiteName = "local.xiaoke.wallpaper"
    static let keys = [
        StillWallpaper.savedKey,        // "originalWallpapers"
        StillWallpaper.savedChoicesKey, // "originalDesktopChoices"
        ScreenSaverSwitch.savedKey,     // "previousIdleChoices"
        "animation",
        "saverAnimation",
    ]
    static let doneKey = "migratedFromLegacy"

    static func runIfNeeded() {
        let dst = UserDefaults.standard
        if dst.bool(forKey: doneKey) { return }
        if keys.contains(where: { dst.object(forKey: $0) != nil }) {
            dst.set(true, forKey: doneKey)
            return
        }
        guard let src = UserDefaults(suiteName: legacySuiteName) else { return }
        var copied = false
        for k in keys {
            if let v = src.object(forKey: k) {
                dst.set(v, forKey: k)
                copied = true
            }
        }
        if copied {
            dst.set(true, forKey: doneKey)
            dst.synchronize()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var windows: [WallpaperWindow] = []
    var statusItem: NSStatusItem!
    var enableItem: NSMenuItem!
    var pauseItem: NSMenuItem!
    var saverItem: NSMenuItem!
    var saverAnimItems: [Animation: NSMenuItem] = [:]
    var animItems: [Animation: NSMenuItem] = [:]
    var termSource: DispatchSourceSignal?
    var enabled = true
    var userPaused = false
    var screensAsleep = false
    var anim: Animation = Animation(rawValue: UserDefaults.standard.string(forKey: "animation") ?? "") ?? .claude
    // 屏保单独选；没选过就沿用以前「跟桌面一样」的那段
    var saverAnim: Animation = Animation(rawValue: UserDefaults.standard.string(forKey: "saverAnimation")
        ?? UserDefaults.standard.string(forKey: "animation") ?? "") ?? .claude

    func applicationDidFinishLaunching(_ n: Notification) {
        guard Animation.allCases.allSatisfy({ $0.videoURL != nil }) else {
            let a = NSAlert(); a.messageText = "app 里缺动画视频（claude/gpt/gemini/deepseek.mp4）"; a.runModal()
            NSApp.terminate(nil); return
        }
        setupStatusItem()
        ScreenSaverSwitch.syncVideo(saverAnim)
        refresh()
        // 换系统壁纸后系统会重写设置文件，等它写完再迁移旧屏保名
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { ScreenSaverSwitch.migrateOldName() }

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // 被 kill / 关机时也走正常退出，好把系统壁纸换回去
        signal(SIGTERM, SIG_IGN)
        termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        termSource?.setEventHandler { NSApp.terminate(nil) }
        termSource?.resume()

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(sleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(wake), name: NSWorkspace.screensDidWakeNotification, object: nil)
    }

    func applicationWillTerminate(_ n: Notification) { StillWallpaper.restore() }

    func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "AIWallpaper"
        statusItem.isVisible = true
        if let b = statusItem.button {
            b.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "壁纸")
            b.imagePosition = .imageLeft
            b.title = "壁纸"
        }
        let menu = NSMenu()
        enableItem = NSMenuItem(title: "启用壁纸", action: #selector(toggleEnabled), keyEquivalent: "")
        pauseItem = NSMenuItem(title: "暂停", action: #selector(togglePause), keyEquivalent: "")
        saverItem = NSMenuItem(title: "屏保用动画", action: #selector(toggleSaver), keyEquivalent: "")
        menu.addItem(enableItem)
        menu.addItem(pauseItem)
        menu.addItem(.separator())
        let header = NSMenuItem(title: "桌面动画", action: nil, keyEquivalent: ""); header.isEnabled = false
        menu.addItem(header)
        for a in Animation.allCases {
            let it = NSMenuItem(title: a.title, action: #selector(pickAnimation(_:)), keyEquivalent: "")
            it.representedObject = a.rawValue
            it.indentationLevel = 1
            animItems[a] = it
            menu.addItem(it)
        }
        menu.addItem(.separator())
        menu.addItem(saverItem)
        let saverHeader = NSMenuItem(title: "屏保动画", action: nil, keyEquivalent: ""); saverHeader.isEnabled = false
        menu.addItem(saverHeader)
        for a in Animation.allCases {
            let it = NSMenuItem(title: a.title, action: #selector(pickSaverAnimation(_:)), keyEquivalent: "")
            it.representedObject = a.rawValue
            it.indentationLevel = 1
            saverAnimItems[a] = it
            menu.addItem(it)
        }
        menu.addItem(.separator())
        menu.delegate = self
        menu.addItem(NSMenuItem(title: "彻底退出（菜单栏图标也会消失）", action: #selector(quit), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    func buildWindows() {
        guard let url = anim.videoURL else { return }
        windows = NSScreen.screens.map { WallpaperWindow(screen: $0, url: url) }
        windows.forEach { $0.orderBack(nil) }
    }

    func tearDown() { windows.forEach { $0.shutdown() }; windows = [] }

    // 根据开关状态建/拆壁纸窗口，并同步系统壁纸
    func refresh() {
        if enabled && windows.isEmpty {
            buildWindows()
            StillWallpaper.apply(anim)
        } else if !enabled && !windows.isEmpty {
            tearDown()
            StillWallpaper.restore()
        }
        let play = enabled && !userPaused && !screensAsleep
        windows.forEach { play ? $0.player.play() : $0.player.pause() }
        enableItem.state = enabled ? .on : .off
        pauseItem.title = userPaused ? "继续播放" : "暂停"
        pauseItem.isHidden = !enabled
        for (a, it) in animItems { it.state = a == anim ? .on : .off }
        for (a, it) in saverAnimItems { it.state = a == saverAnim ? .on : .off }
    }

    // 已经在运行时再双击 app：开关壁纸（菜单栏图标看不到时的保底办法）
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        toggleEnabled()
        return false
    }

    @objc func toggleEnabled() { enabled.toggle(); if enabled { userPaused = false }; refresh() }
    @objc func togglePause() { userPaused.toggle(); refresh() }

    @objc func pickAnimation(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let a = Animation(rawValue: raw), a != anim else { return }
        anim = a
        UserDefaults.standard.set(a.rawValue, forKey: "animation")
        if enabled { tearDown() }   // 下面 refresh 会用新视频重建窗口、换系统壁纸首帧
        if !enabled { enabled = true; userPaused = false }
        refresh()
    }

    // 屏保放哪段：只换屏保插件里的视频，不动桌面
    @objc func pickSaverAnimation(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let a = Animation(rawValue: raw), a != saverAnim else { return }
        saverAnim = a
        UserDefaults.standard.set(a.rawValue, forKey: "saverAnimation")
        ScreenSaverSwitch.syncVideo(a)
        refresh()
    }

    // 每次点开菜单都现读一次系统设置，在系统设置里手动换过屏保也能对得上
    func menuWillOpen(_ menu: NSMenu) { saverItem.state = ScreenSaverSwitch.isOn ? .on : .off }

    @objc func toggleSaver() {
        if let err = ScreenSaverSwitch.set(!ScreenSaverSwitch.isOn) {
            let a = NSAlert(); a.messageText = "屏保没切换成功"; a.informativeText = err; a.runModal()
        }
        saverItem.state = ScreenSaverSwitch.isOn ? .on : .off
    }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func screensChanged() {
        tearDown()
        refresh()
    }
    @objc func sleep() { screensAsleep = true; refresh() }
    @objc func wake() { screensAsleep = false; refresh() }
}

LegacyMigration.runIfNeeded()

if CommandLine.arguments.contains("--restore-and-quit") {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    StillWallpaper.restore()
    _ = ScreenSaverSwitch.set(false)
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
