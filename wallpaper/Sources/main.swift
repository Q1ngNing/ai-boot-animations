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

// 精确路径规范化与匹配：只认本应用与两个历史版本的已知目录和屏保插件，避免误判用户自有资源
enum KnownPaths {
    static let homePath: String = normalizePath(NSHomeDirectory())
    static let currentStillDirPath: String = normalizePath(homePath + "/Library/Application Support/AI Wallpaper")
    static let legacyStillDirPath: String = normalizePath(homePath + "/Library/Application Support/壁纸")
    static let currentSaverPath: String = normalizePath(homePath + "/Library/Screen Savers/AI Wallpaper.saver")
    static let legacySaverPaths: [String] = [
        normalizePath(homePath + "/Library/Screen Savers/壁纸.saver"),
        normalizePath(homePath + "/Library/Screen Savers/小克壁纸.saver"),
    ]

    static func normalizePath(_ raw: String) -> String {
        var p = URL(fileURLWithPath: raw).standardizedFileURL.path.precomposedStringWithCanonicalMapping
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }

    static func decodeURLStringToPath(_ raw: String) -> String? {
        if let url = URL(string: raw), url.isFileURL {
            return normalizePath(url.path)
        }
        if raw.hasPrefix("file://") {
            let rest = String(raw.dropFirst("file://".count))
            let decoded = rest.removingPercentEncoding ?? rest
            guard decoded.hasPrefix("/") else { return nil }
            return normalizePath(decoded)
        }
        if raw.hasPrefix("/") {
            let decoded = raw.removingPercentEncoding ?? raw
            return normalizePath(decoded)
        }
        return nil
    }

    static func isInsideDirectory(_ path: String, directory: String) -> Bool {
        let normalized = normalizePath(path)
        return normalized == directory || normalized.hasPrefix(directory + "/")
    }

    static func isOurWallpaperPath(_ path: String) -> Bool {
        isInsideDirectory(path, directory: currentStillDirPath)
            || isInsideDirectory(path, directory: legacyStillDirPath)
    }

    static func isCurrentWallpaperFile(_ path: String, filename: String) -> Bool {
        normalizePath(path) == normalizePath(currentStillDirPath + "/" + filename)
    }

    static func isCurrentSaverPath(_ path: String) -> Bool {
        normalizePath(path) == currentSaverPath
    }

    static func isLegacySaverPath(_ path: String) -> Bool {
        legacySaverPaths.contains(normalizePath(path))
    }

    static func isOurSaverPath(_ path: String) -> Bool {
        isCurrentSaverPath(path) || isLegacySaverPath(path)
    }
}

struct RestoreResult {
    let ok: Bool
    let failures: [String]
}

// 统一管理 ~/Library/Application Support/com.apple.wallpaper/Store/Index.plist 的读、校验、修改、写前冲突检查、原子写与写后核对
enum WallpaperStore {
    static let storePath = KnownPaths.homePath + "/Library/Application Support/com.apple.wallpaper/Store/Index.plist"
    static let storeURL = URL(fileURLWithPath: storePath)
    static let linkedBackupKey = "originalLinkedConfigs"
    static let queue = DispatchQueue(label: "io.github.celestewynne0506-pixel.ai-wallpaper.store")

    enum Kind: String {
        case desktop = "Desktop"
        case idle = "Idle"

        var peer: Kind { self == .desktop ? .idle : .desktop }
    }

    struct Entry {
        let path: String               // 例：/AllSpacesAndDisplays/Desktop、/Spaces/<id>/Default/Desktop、/SystemDefault/Desktop
        let containerPath: String      // 例：/AllSpacesAndDisplays、/Spaces/<id>/Default、/SystemDefault
        let choices: [[String: Any]]
        let containerType: String?     // "individual" 或 "linked"
        let peerChoices: [[String: Any]]?
        let linkedContent: [String: Any]?
    }

    struct Mutation {
        var newChoices: [[String: Any]]?
        var newContainerType: String?
        var newPeerChoices: [[String: Any]]?
        var newPeerContent: [String: Any]?
    }

    struct LinkedBackup {
        let originalType: String
        let mirroredSide: String           // "Idle" 或 "Desktop"
        let mirroredChoices: [[String: Any]]
        let originalPeerChoices: [[String: Any]]
        let originalPrimaryChoices: [[String: Any]]

        func serialize() -> Data? {
            let dict: [String: Any] = [
                "originalType": originalType,
                "mirroredSide": mirroredSide,
                "mirroredChoices": mirroredChoices,
                "originalPeerChoices": originalPeerChoices,
                "originalPrimaryChoices": originalPrimaryChoices,
            ]
            return try? PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
        }

        static func deserialize(_ data: Data) -> LinkedBackup? {
            guard let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let originalType = dict["originalType"] as? String,
                  let mirroredSide = dict["mirroredSide"] as? String,
                  let mirroredChoices = dict["mirroredChoices"] as? [[String: Any]],
                  let originalPeerChoices = dict["originalPeerChoices"] as? [[String: Any]],
                  let originalPrimaryChoices = dict["originalPrimaryChoices"] as? [[String: Any]] else { return nil }
            return LinkedBackup(
                originalType: originalType,
                mirroredSide: mirroredSide,
                mirroredChoices: mirroredChoices,
                originalPeerChoices: originalPeerChoices,
                originalPrimaryChoices: originalPrimaryChoices
            )
        }
    }

    enum LayoutInspection {
        case supported(root: [String: Any], rawData: Data, entries: [Entry])
        case notFound
        case unsupported(String)
    }

    enum TransactionOutcome<T> {
        case committed(T)
        case noChange(T)
        case cancelled
        case notFound
        case unsupported(String)
        case failed(String)
    }

    static func choicesEqual(_ lhs: [[String: Any]], _ rhs: [[String: Any]]) -> Bool {
        (lhs as NSArray).isEqual(to: rhs)
    }

    static func serializeChoices(_ choices: [[String: Any]]) -> Data? {
        try? PropertyListSerialization.data(fromPropertyList: choices, format: .binary, options: 0)
    }

    static func deserializeChoices(_ data: Data) -> [[String: Any]]? {
        try? PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]]
    }

    static func loadLinkedBackups() -> [String: Data] {
        UserDefaults.standard.dictionary(forKey: linkedBackupKey) as? [String: Data] ?? [:]
    }

    static func saveLinkedBackups(_ map: [String: Data]) -> Bool {
        let d = UserDefaults.standard
        if map.isEmpty {
            d.removeObject(forKey: linkedBackupKey)
            d.synchronize()
            return d.object(forKey: linkedBackupKey) == nil
        }
        d.set(map, forKey: linkedBackupKey)
        d.synchronize()
        guard let readBack = d.dictionary(forKey: linkedBackupKey) as? [String: Data] else { return false }
        return readBack.count == map.count && map.keys.allSatisfy { readBack[$0] != nil }
    }

    static func inspect(kind: Kind) -> LayoutInspection {
        guard FileManager.default.fileExists(atPath: storePath) else {
            return .notFound
        }
        guard let rawData = try? Data(contentsOf: storeURL) else {
            return .unsupported("无法读取 Index.plist")
        }
        return parseAndValidate(rawData: rawData, kind: kind)
    }

    private static func parseAndValidate(rawData: Data, kind: Kind) -> LayoutInspection {
        guard let plist = try? PropertyListSerialization.propertyList(from: rawData, options: [], format: nil),
              let root = plist as? [String: Any] else {
            return .unsupported("Index.plist 顶层不是有效的属性列表字典")
        }
        guard root["AllSpacesAndDisplays"] is [String: Any] else {
            return .unsupported("Index.plist 缺少 AllSpacesAndDisplays 节点")
        }

        var entries: [Entry] = []
        var layoutError: String?

        func walk(_ dict: [String: Any], _ path: String) {
            if layoutError != nil { return }
            let sortedKeys = dict.keys.sorted()
            for key in sortedKeys {
                if layoutError != nil { return }
                let fullPath = path + "/" + key
                if key == kind.rawValue {
                    guard let sub = dict[key] as? [String: Any],
                          let content = sub["Content"] as? [String: Any],
                          let choices = content["Choices"] as? [[String: Any]] else {
                        layoutError = "节点 \(fullPath) 缺少预期的 Content/Choices 结构"
                        return
                    }
                    let peerChoices = (((dict[kind.peer.rawValue] as? [String: Any])?["Content"] as? [String: Any])?["Choices"]) as? [[String: Any]]
                    let linkedContent = (dict["Linked"] as? [String: Any])?["Content"] as? [String: Any]
                    entries.append(Entry(
                        path: fullPath,
                        containerPath: path,
                        choices: choices,
                        containerType: dict["Type"] as? String,
                        peerChoices: peerChoices,
                        linkedContent: linkedContent
                    ))
                } else if key == "Desktop" || key == "Idle" || key == "Linked" {
                    continue
                } else if let sub = dict[key] as? [String: Any] {
                    walk(sub, fullPath)
                }
            }
        }

        walk(root, "")
        if let err = layoutError {
            return .unsupported(err)
        }
        let requiredPath = "/AllSpacesAndDisplays/" + kind.rawValue
        guard entries.contains(where: { $0.path == requiredPath }) else {
            return .unsupported("Index.plist 缺少 \(requiredPath) 条目")
        }
        return .supported(root: root, rawData: rawData, entries: entries)
    }

    private static func applyMutations(_ mutations: [String: Mutation], to root: inout [String: Any], kind: Kind) -> Set<String> {
        var applied = Set<String>()

        func walk(_ dict: inout [String: Any], _ path: String) {
            let entryPath = path + "/" + kind.rawValue
            if let m = mutations[entryPath],
               var section = dict[kind.rawValue] as? [String: Any],
               var content = section["Content"] as? [String: Any] {
                if let newChoices = m.newChoices {
                    content["Choices"] = newChoices
                    section["Content"] = content
                    section["LastSet"] = Date()
                    dict[kind.rawValue] = section
                }
                if let newType = m.newContainerType {
                    dict["Type"] = newType
                }
                let peerKey = kind.peer.rawValue
                if let newPeerContent = m.newPeerContent, var peer = dict[peerKey] as? [String: Any] {
                    peer["Content"] = newPeerContent
                    peer["LastSet"] = Date()
                    dict[peerKey] = peer
                } else if let newPeerChoices = m.newPeerChoices,
                          var peer = dict[peerKey] as? [String: Any],
                          var peerContent = peer["Content"] as? [String: Any] {
                    peerContent["Choices"] = newPeerChoices
                    peer["Content"] = peerContent
                    peer["LastSet"] = Date()
                    dict[peerKey] = peer
                }
                applied.insert(entryPath)
            }

            for key in Array(dict.keys) {
                if key == "Desktop" || key == "Idle" || key == "Linked" { continue }
                guard var sub = dict[key] as? [String: Any] else { continue }
                walk(&sub, path + "/" + key)
                dict[key] = sub
            }
        }

        walk(&root, "")
        return applied
    }

    private static func verifyMutations(_ mutations: [String: Mutation], kind: Kind) -> String? {
        switch inspect(kind: kind) {
        case .notFound:
            return "核对失败：Index.plist 不存在"
        case .unsupported(let reason):
            return "核对失败：\(reason)"
        case .supported(_, _, let entries):
            let byPath = Dictionary(uniqueKeysWithValues: entries.map { ($0.path, $0) })
            for (path, m) in mutations {
                guard let entry = byPath[path] else {
                    return "核对失败：写入后找不到条目 \(path)"
                }
                if let expected = m.newChoices, !choicesEqual(entry.choices, expected) {
                    return "核对失败：条目 \(path) 的 Choices 与预期不一致"
                }
                if let expectedType = m.newContainerType, entry.containerType != expectedType {
                    return "核对失败：容器 \(entry.containerPath) 的 Type 与预期不一致"
                }
                if let expectedPeerContent = m.newPeerContent,
                   let expectedPeerChoices = expectedPeerContent["Choices"] as? [[String: Any]] {
                    guard let actualPeer = entry.peerChoices, choicesEqual(actualPeer, expectedPeerChoices) else {
                        return "核对失败：容器 \(entry.containerPath) 的联动对端条目与预期不一致"
                    }
                } else if let expectedPeerChoices = m.newPeerChoices {
                    guard let actualPeer = entry.peerChoices, choicesEqual(actualPeer, expectedPeerChoices) else {
                        return "核对失败：容器 \(entry.containerPath) 的对端条目与预期不一致"
                    }
                }
            }
            return nil
        }
    }

    private static func reloadWallpaperAgent() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        p.arguments = ["WallpaperAgent"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
    }

    // 统一事务：读 → 校验布局 → 准备修改（含先持久化备份）→ 写前确认文件未变化 → 原子写入 → 重读核对 → 重启 WallpaperAgent → 再次重读核对
    static func transact<T>(
        kind: Kind,
        maxAttempts: Int = 3,
        shouldContinue: (() -> Bool)? = nil,
        prepare: ([Entry]) -> Result<([String: Mutation], T), NSError>
    ) -> TransactionOutcome<T> {
        for attempt in 1...maxAttempts {
            if shouldContinue?() == false { return .cancelled }

            let inspection = inspect(kind: kind)
            var root: [String: Any]
            let beforeData: Data
            let entries: [Entry]
            switch inspection {
            case .notFound:
                return .notFound
            case .unsupported(let reason):
                return .unsupported(reason)
            case .supported(let r, let d, let e):
                root = r
                beforeData = d
                entries = e
            }

            let prepared = prepare(entries)
            let mutations: [String: Mutation]
            let payload: T
            switch prepared {
            case .failure(let err):
                return .failed(err.localizedDescription)
            case .success(let pair):
                mutations = pair.0
                payload = pair.1
            }

            if mutations.isEmpty {
                return .noChange(payload)
            }
            if shouldContinue?() == false { return .cancelled }

            let appliedPaths = applyMutations(mutations, to: &root, kind: kind)
            if appliedPaths.count != mutations.count {
                let missing = Set(mutations.keys).subtracting(appliedPaths).sorted().joined(separator: ", ")
                return .failed("无法应用全部目标条目：\(missing)")
            }

            guard let newData = try? PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0) else {
                return .failed("序列化 Index.plist 失败")
            }

            if shouldContinue?() == false { return .cancelled }

            // 写前确认文件没有被系统设置或其他进程修改
            guard let currentData = try? Data(contentsOf: storeURL) else {
                return .failed("写前重新读取 Index.plist 失败")
            }
            if currentData != beforeData {
                if attempt < maxAttempts {
                    Thread.sleep(forTimeInterval: 0.15)
                    continue
                }
                return .failed("Index.plist 在写入前被系统或其他程序修改，已放弃本次写入以防覆盖最新设置")
            }

            do {
                try newData.write(to: storeURL, options: .atomic)
            } catch {
                return .failed("写入 Index.plist 失败：\(error.localizedDescription)")
            }

            // 写后立即核对
            if let verifyErr = verifyMutations(mutations, kind: kind) {
                if attempt < maxAttempts {
                    Thread.sleep(forTimeInterval: 0.15)
                    continue
                }
                return .failed(verifyErr)
            }

            reloadWallpaperAgent()
            Thread.sleep(forTimeInterval: 0.25)

            if shouldContinue?() == false { return .cancelled }

            // 重启 WallpaperAgent 后再次核对，确认没有被旧状态覆写
            if let postReloadErr = verifyMutations(mutations, kind: kind) {
                if attempt < maxAttempts {
                    Thread.sleep(forTimeInterval: 0.2)
                    continue
                }
                return .failed("重启 WallpaperAgent 后\(postReloadErr)")
            }

            return .committed(payload)
        }
        return .failed("Index.plist 写入重试次数已耗尽")
    }
}

private func makeError(_ message: String) -> NSError {
    NSError(domain: "AIWallpaper", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
}

// 系统壁纸换成视频首帧 / 换回原来那张。首帧先写到临时文件并校验，再原子替换到
// ~/Library/Application Support/AI Wallpaper/，再通过统一的 Index.plist 事务同步所有空间与显示器；
// 修改前先把每处完整原配置按位置持久化，恢复时逐项写回并核对，全部成功才清理备份。
enum StillWallpaper {
    static let dir = URL(fileURLWithPath: KnownPaths.currentStillDirPath, isDirectory: true)
    static let savedKey = "originalWallpapers"                 // macOS 13 无 Index.plist 时的兜底：[显示器编号: 原壁纸路径]
    static let savedOptionsKey = "originalWallpaperOptions"    // macOS 13 兜底：[显示器编号: 原显示选项]
    static let savedChoicesKey = "originalDesktopChoices"      // [Index.plist 路径: 原来的 Choices 二进制 plist]

    // 取消过期的延迟/排队写入
    private static let stateLock = NSLock()
    private static var generation: UInt64 = 0
    private static var desiredEnabled: Bool = false
    private static var desiredAnim: Animation = .claude
    private static var pendingApplyWork: DispatchWorkItem?

    static func setDesiredState(enabled: Bool, anim: Animation) -> UInt64 {
        stateLock.lock()
        defer { stateLock.unlock() }
        generation &+= 1
        desiredEnabled = enabled
        desiredAnim = anim
        pendingApplyWork?.cancel()
        pendingApplyWork = nil
        return generation
    }

    static func cancelPending() -> UInt64 {
        stateLock.lock()
        defer { stateLock.unlock() }
        generation &+= 1
        desiredEnabled = false
        pendingApplyWork?.cancel()
        pendingApplyWork = nil
        return generation
    }

    static func shouldStillApply(generation expectedGen: UInt64, anim expectedAnim: Animation) -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return generation == expectedGen && desiredEnabled && desiredAnim == expectedAnim
    }

    static func screenKey(_ s: NSScreen) -> String {
        ((s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue) ?? "main"
    }

    static func isOurs(_ url: URL?) -> Bool {
        guard let path = url?.path else { return false }
        return KnownPaths.isOurWallpaperPath(path)
    }

    static func desktopImagePaths(_ choices: [[String: Any]]) -> [String] {
        choices.compactMap { item -> String? in
            guard let data = item["Configuration"] as? Data,
                  let cfg = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
                return nil
            }
            let raw: String?
            if let urlDict = cfg["url"] as? [String: Any] {
                raw = urlDict["relative"] as? String
            } else if let urlStr = cfg["url"] as? String {
                raw = urlStr
            } else {
                raw = nil
            }
            guard let raw else { return nil }
            return KnownPaths.decodeURLStringToPath(raw)
        }
    }

    static func choicesAreOurs(_ choices: [[String: Any]]) -> Bool {
        let paths = desktopImagePaths(choices)
        return !paths.isEmpty && paths.allSatisfy(KnownPaths.isOurWallpaperPath)
    }

    static func choicesMatchCurrent(_ choices: [[String: Any]], filename: String) -> Bool {
        let paths = desktopImagePaths(choices)
        return paths.count == 1 && KnownPaths.isCurrentWallpaperFile(paths[0], filename: filename)
    }

    static func imageChoice(_ url: URL) -> [[String: Any]] {
        let cfg: [String: Any] = ["type": "imageFile", "url": ["relative": url.absoluteString]]
        let data = (try? PropertyListSerialization.data(fromPropertyList: cfg, format: .binary, options: 0)) ?? Data()
        return [["Configuration": data, "Files": [Any](), "Provider": "com.apple.wallpaper.choice.image"]]
    }

    private static func prepareFrame(_ anim: Animation) -> Result<URL, NSError> {
        guard let src = anim.frameURL, FileManager.default.fileExists(atPath: src.path) else {
            return .failure(makeError("找不到 \(anim.title) 的首帧图片（\(anim.rawValue).png）"))
        }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let dst = dir.appendingPathComponent(anim.rawValue + ".png")
            if fm.fileExists(atPath: dst.path),
               let a = (try? fm.attributesOfItem(atPath: dst.path)[.size] as? NSNumber)?.intValue,
               let b = (try? fm.attributesOfItem(atPath: src.path)[.size] as? NSNumber)?.intValue,
               a > 0, a == b, fm.contentsEqual(atPath: src.path, andPath: dst.path) {
                return .success(dst)
            }
            let tmp = dir.appendingPathComponent(".\(anim.rawValue).tmp-\(UUID().uuidString).png")
            defer { try? fm.removeItem(at: tmp) }
            try fm.copyItem(at: src, to: tmp)
            guard let attrs = try? fm.attributesOfItem(atPath: tmp.path),
                  let size = (attrs[.size] as? NSNumber)?.intValue, size > 0 else {
                return .failure(makeError("复制首帧图片 \(anim.rawValue).png 后文件为空"))
            }
            if fm.fileExists(atPath: dst.path) {
                _ = try fm.replaceItemAt(dst, withItemAt: tmp)
            } else {
                try fm.moveItem(at: tmp, to: dst)
            }
            guard fm.fileExists(atPath: dst.path) else {
                return .failure(makeError("首帧图片落盘核对失败：\(dst.path)"))
            }
            return .success(dst)
        } catch {
            return .failure(makeError("准备首帧图片失败：\(error.localizedDescription)"))
        }
    }

    private static func saveChoicesBackup(_ map: [String: Data]) -> Bool {
        let d = UserDefaults.standard
        if map.isEmpty {
            d.removeObject(forKey: savedChoicesKey)
            d.synchronize()
            return d.object(forKey: savedChoicesKey) == nil
        }
        d.set(map, forKey: savedChoicesKey)
        d.synchronize()
        guard let readBack = d.dictionary(forKey: savedChoicesKey) as? [String: Data] else { return false }
        return readBack.count == map.count && map.keys.allSatisfy { readBack[$0] != nil }
    }

    static func scheduleApply(_ anim: Animation, completion: @escaping (String?) -> Void) {
        let gen = setDesiredState(enabled: true, anim: anim)
        let work = DispatchWorkItem {
            guard shouldStillApply(generation: gen, anim: anim) else { return }
            let warning = applySync(anim, generation: gen)
            DispatchQueue.main.async {
                guard shouldStillApply(generation: gen, anim: anim) else { return }
                completion(warning)
            }
        }
        stateLock.lock()
        pendingApplyWork = work
        stateLock.unlock()
        WallpaperStore.queue.async(execute: work)
    }

    // 返回 nil 表示成功或已取消；非 nil 表示受限/错误提示（不会破坏原壁纸）
    private static func applySync(_ anim: Animation, generation gen: UInt64) -> String? {
        guard shouldStillApply(generation: gen, anim: anim) else { return nil }
        let dst: URL
        switch prepareFrame(anim) {
        case .success(let u): dst = u
        case .failure(let err): return err.localizedDescription
        }
        guard shouldStillApply(generation: gen, anim: anim) else { return nil }

        let filename = anim.rawValue + ".png"
        let mine = imageChoice(dst)
        let outcome: WallpaperStore.TransactionOutcome<Void> = WallpaperStore.transact(
            kind: .desktop,
            shouldContinue: { shouldStillApply(generation: gen, anim: anim) }
        ) { entries in
            let d = UserDefaults.standard
            var orig = (d.dictionary(forKey: savedChoicesKey) as? [String: Data]) ?? [:]
            var linkedBackups = WallpaperStore.loadLinkedBackups()
            var mutations: [String: WallpaperStore.Mutation] = [:]
            var backupChanged = false
            var linkedChanged = false

            // 第一步：在任何修改之前，先收集并持久化所有非本应用位置的完整原配置
            for entry in entries {
                if !choicesAreOurs(entry.choices) {
                    guard let encoded = WallpaperStore.serializeChoices(entry.choices) else {
                        return .failure(makeError("无法序列化桌面壁纸原配置（\(entry.path)），已中止修改"))
                    }
                    if orig[entry.path] != encoded {
                        orig[entry.path] = encoded
                        backupChanged = true
                    }
                }
                if entry.containerType == "linked", linkedBackups[entry.containerPath] == nil {
                    if let linkedContent = entry.linkedContent,
                       let linkedChoices = linkedContent["Choices"] as? [[String: Any]],
                       let peerChoices = entry.peerChoices {
                        let backup = WallpaperStore.LinkedBackup(
                            originalType: "linked",
                            mirroredSide: WallpaperStore.Kind.idle.rawValue,
                            mirroredChoices: linkedChoices,
                            originalPeerChoices: peerChoices,
                            originalPrimaryChoices: entry.choices
                        )
                        guard let encoded = backup.serialize() else {
                            return .failure(makeError("无法序列化联动壁纸原配置（\(entry.containerPath)），已中止修改"))
                        }
                        linkedBackups[entry.containerPath] = encoded
                        linkedChanged = true
                    }
                }
            }

            if backupChanged && !saveChoicesBackup(orig) {
                return .failure(makeError("持久化保存原桌面壁纸备份失败，已中止修改系统设置"))
            }
            if linkedChanged && !WallpaperStore.saveLinkedBackups(linkedBackups) {
                return .failure(makeError("持久化保存联动壁纸备份失败，已中止修改系统设置"))
            }

            // 第二步：构建每个位置的修改
            for entry in entries {
                var m = WallpaperStore.Mutation()
                var needMutate = false
                if entry.containerType == "linked" {
                    m.newContainerType = "individual"
                    if let linkedContent = entry.linkedContent,
                       let peerChoices = entry.peerChoices,
                       !ScreenSaverSwitch.isOurSaver(peerChoices) {
                        m.newPeerContent = linkedContent
                    }
                    needMutate = true
                }
                if !choicesMatchCurrent(entry.choices, filename: filename) {
                    m.newChoices = mine
                    needMutate = true
                }
                if needMutate {
                    mutations[entry.path] = m
                }
            }
            return .success((mutations, ()))
        }

        switch outcome {
        case .committed, .noChange, .cancelled:
            return nil
        case .unsupported(let reason):
            return "未识别的系统壁纸配置格式（\(reason)），已停止写入 Index.plist"
        case .failed(let reason):
            return "应用静态首帧壁纸失败：\(reason)"
        case .notFound:
            // macOS 13（无 Index.plist）时退回 NSWorkspace 接口，按显示器精确备份后再设
            return applyLegacyNSWorkspace(dst: dst, generation: gen, anim: anim)
        }
    }

    private static func applyLegacyNSWorkspace(dst: URL, generation gen: UInt64, anim: Animation) -> String? {
        var resultWarning: String?
        let work = {
            guard shouldStillApply(generation: gen, anim: anim) else { return }
            let d = UserDefaults.standard
            var saved = d.dictionary(forKey: savedKey) as? [String: String] ?? [:]
            var savedOpts = d.dictionary(forKey: savedOptionsKey) as? [String: Data] ?? [:]
            let ws = NSWorkspace.shared

            for s in NSScreen.screens {
                let k = screenKey(s)
                if let cur = ws.desktopImageURL(for: s), !isOurs(cur) {
                    saved[k] = cur.path
                    if let opts = ws.desktopImageOptions(for: s) {
                        var simple: [String: Any] = [:]
                        if let v = opts[.imageScaling] as? NSNumber { simple["imageScaling"] = v }
                        if let v = opts[.allowClipping] as? NSNumber { simple["allowClipping"] = v }
                        if let data = try? PropertyListSerialization.data(fromPropertyList: simple, format: .binary, options: 0) {
                            savedOpts[k] = data
                        }
                    }
                }
            }
            d.set(saved, forKey: savedKey)
            d.set(savedOpts, forKey: savedOptionsKey)
            d.synchronize()

            for s in NSScreen.screens {
                guard shouldStillApply(generation: gen, anim: anim) else { return }
                do {
                    try ws.setDesktopImageURL(dst, for: s, options: [
                        .imageScaling: NSNumber(value: NSImageScaling.scaleProportionallyUpOrDown.rawValue),
                        .allowClipping: true,
                    ])
                } catch {
                    resultWarning = "设置显示器 \(screenKey(s)) 静态首帧失败：\(error.localizedDescription)"
                }
            }
        }
        if Thread.isMainThread { work() } else { DispatchQueue.main.sync(execute: work) }
        return resultWarning
    }

    static func restoreAsync(completion: @escaping (RestoreResult) -> Void) {
        _ = cancelPending()
        WallpaperStore.queue.async {
            let res = restoreOnStoreQueue()
            DispatchQueue.main.async { completion(res) }
        }
    }

    static func restoreSync() -> RestoreResult {
        _ = cancelPending()
        return WallpaperStore.queue.sync { restoreOnStoreQueue() }
    }

    // 必须在 WallpaperStore.queue 内运行
    private static func restoreOnStoreQueue() -> RestoreResult {
        let d = UserDefaults.standard
        let orig = (d.dictionary(forKey: savedChoicesKey) as? [String: Data]) ?? [:]
        var linkedBackups = WallpaperStore.loadLinkedBackups()
        var containersToClearLinked = Set<String>()

        let outcome: WallpaperStore.TransactionOutcome<[String]> = WallpaperStore.transact(kind: .desktop) { entries in
            var mutations: [String: WallpaperStore.Mutation] = [:]
            var missingFailures: [String] = []
            containersToClearLinked.removeAll()

            for entry in entries {
                // 只恢复当前仍指向本应用的条目；用户后来手动改过的绝不动
                guard choicesAreOurs(entry.choices) else { continue }
                guard let data = orig[entry.path],
                      let restored = WallpaperStore.deserializeChoices(data),
                      !choicesAreOurs(restored) else {
                    missingFailures.append("桌面壁纸条目 \(entry.path) 缺少有效备份，无法自动恢复")
                    continue
                }

                var m = WallpaperStore.Mutation(newChoices: restored)
                // 如果该容器原本是 linked（壁纸与屏保联动），且屏保侧不是我们的插件：
                // 仅当屏保侧仍等于我们当时镜像的值（用户没改过）时，恢复原屏保并还原 Type = linked
                if let lbData = linkedBackups[entry.containerPath],
                   let lb = WallpaperStore.LinkedBackup.deserialize(lbData) {
                    let peerIsOurs = entry.peerChoices.map { ScreenSaverSwitch.isOurSaver($0) } ?? false
                    if !peerIsOurs {
                        if lb.mirroredSide == WallpaperStore.Kind.idle.rawValue,
                           let peer = entry.peerChoices,
                           WallpaperStore.choicesEqual(peer, lb.mirroredChoices) {
                            m.newPeerChoices = lb.originalPeerChoices
                            m.newContainerType = lb.originalType
                        } else if lb.mirroredSide == WallpaperStore.Kind.desktop.rawValue,
                                  let peer = entry.peerChoices,
                                  WallpaperStore.choicesEqual(restored, lb.mirroredChoices),
                                  WallpaperStore.choicesEqual(peer, lb.originalPrimaryChoices) {
                            m.newChoices = lb.originalPeerChoices
                            m.newContainerType = lb.originalType
                        }
                        containersToClearLinked.insert(entry.containerPath)
                    }
                }
                mutations[entry.path] = m
            }
            return .success((mutations, missingFailures))
        }

        switch outcome {
        case .notFound:
            return restoreLegacyNSWorkspace()
        case .unsupported(let reason):
            return RestoreResult(ok: false, failures: ["系统壁纸配置格式不受支持（\(reason)），已保留备份"])
        case .failed(let reason):
            return RestoreResult(ok: false, failures: ["恢复桌面壁纸失败（\(reason)），已保留备份"])
        case .cancelled:
            return RestoreResult(ok: false, failures: ["桌面壁纸恢复被中止，已保留备份"])
        case .committed(let missingFailures), .noChange(let missingFailures):
            var failures = missingFailures
            // 最终重读核对：确认不再有任何桌面条目指向本应用
            switch WallpaperStore.inspect(kind: .desktop) {
            case .supported(_, _, let finalEntries):
                for entry in finalEntries where choicesAreOurs(entry.choices) {
                    let msg = "核对发现桌面壁纸条目 \(entry.path) 仍指向本应用首帧"
                    if !failures.contains(where: { $0.contains(entry.path) }) {
                        failures.append(msg)
                    }
                }
            case .unsupported(let reason):
                failures.append("恢复后核对失败：\(reason)")
            case .notFound:
                failures.append("恢复后核对失败：Index.plist 不存在")
            }

            if failures.isEmpty {
                for c in containersToClearLinked { linkedBackups.removeValue(forKey: c) }
                _ = WallpaperStore.saveLinkedBackups(linkedBackups)
                d.removeObject(forKey: savedChoicesKey)
                d.removeObject(forKey: savedKey)
                d.removeObject(forKey: savedOptionsKey)
                d.synchronize()
                return RestoreResult(ok: true, failures: [])
            }
            // 任何一项失败都保留全部备份
            return RestoreResult(ok: false, failures: failures)
        }
    }

    private static func restoreLegacyNSWorkspace() -> RestoreResult {
        var failures: [String] = []
        let work = {
            let d = UserDefaults.standard
            let saved = d.dictionary(forKey: savedKey) as? [String: String] ?? [:]
            let savedOpts = d.dictionary(forKey: savedOptionsKey) as? [String: Data] ?? [:]
            let ws = NSWorkspace.shared

            for s in NSScreen.screens where isOurs(ws.desktopImageURL(for: s)) {
                let k = screenKey(s)
                guard let path = saved[k], !KnownPaths.isOurWallpaperPath(path) else {
                    failures.append("显示器 \(k) 缺少原壁纸备份，无法自动恢复")
                    continue
                }
                guard FileManager.default.fileExists(atPath: path) else {
                    failures.append("显示器 \(k) 的原壁纸文件已不存在：\(path)")
                    continue
                }
                var options: [NSWorkspace.DesktopImageOptionKey: Any] = [:]
                if let data = savedOpts[k],
                   let raw = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
                    if let v = raw["imageScaling"] { options[.imageScaling] = v }
                    if let v = raw["allowClipping"] { options[.allowClipping] = v }
                }
                do {
                    try ws.setDesktopImageURL(URL(fileURLWithPath: path), for: s, options: options)
                    if isOurs(ws.desktopImageURL(for: s)) {
                        failures.append("显示器 \(k) 写回原壁纸后核对仍指向本应用首帧")
                    }
                } catch {
                    failures.append("恢复显示器 \(k) 壁纸失败：\(error.localizedDescription)")
                }
            }

            if failures.isEmpty {
                d.removeObject(forKey: savedKey)
                d.removeObject(forKey: savedOptionsKey)
                d.removeObject(forKey: savedChoicesKey)
                d.synchronize()
            }
        }
        if Thread.isMainThread { work() } else { DispatchQueue.main.sync(execute: work) }
        return RestoreResult(ok: failures.isEmpty, failures: failures)
    }
}

// 屏保开关：改的是系统设置「屏幕保护程序」里选中的那一项，按每个位置（AllSpacesAndDisplays / Displays / Spaces / SystemDefault）
// 分别备份原配置，恢复时只恢复当前仍指向本插件（含两个旧插件名）的位置，全部成功核对后才删备份。
enum ScreenSaverSwitch {
    static let saverPath = KnownPaths.currentSaverPath
    static let legacySavedKey = "previousIdleChoices"         // 旧版仅存全局一份的备份（仅作 /AllSpacesAndDisplays/Idle 兼容兜底）
    static let savedChoicesKey = "originalIdleChoices"        // [Index.plist 路径: 原来的 Idle Choices 二进制 plist]
    static let videoQueue = DispatchQueue(label: "io.github.celestewynne0506-pixel.ai-wallpaper.saver-video")

    static var ourSaverChoice: [String: Any] {
        let config: [String: Any] = ["module": ["relative": URL(fileURLWithPath: saverPath, isDirectory: true).absoluteString]]
        let data = (try? PropertyListSerialization.data(fromPropertyList: config, format: .binary, options: 0)) ?? Data()
        return ["Configuration": data, "Files": [Any](), "Provider": "com.apple.wallpaper.choice.screen-saver"]
    }

    private static func modulePath(_ choices: [[String: Any]], requireProvider: Bool) -> String? {
        guard choices.count == 1, let c = choices.first else { return nil }
        if requireProvider, c["Provider"] as? String != "com.apple.wallpaper.choice.screen-saver" { return nil }
        guard let data = c["Configuration"] as? Data,
              let cfg = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        let raw: String?
        if let mod = cfg["module"] as? [String: Any] {
            raw = mod["relative"] as? String
        } else if let modStr = cfg["module"] as? String {
            raw = modStr
        } else {
            raw = nil
        }
        guard let raw else { return nil }
        return KnownPaths.decodeURLStringToPath(raw)
    }

    static func isCurrentSaver(_ choices: [[String: Any]]) -> Bool {
        guard let p = modulePath(choices, requireProvider: true) else { return false }
        return KnownPaths.isCurrentSaverPath(p)
    }

    static func isLegacySaver(_ choices: [[String: Any]]) -> Bool {
        guard let p = modulePath(choices, requireProvider: false) else { return false }
        return KnownPaths.isLegacySaverPath(p)
    }

    static func isOurSaver(_ choices: [[String: Any]]) -> Bool {
        isCurrentSaver(choices) || isLegacySaver(choices)
    }

    static func validateSaverBundle(at path: String = saverPath) -> String? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path) else {
            return "找不到 AI Wallpaper.saver，屏保插件未安装"
        }
        let bin = path + "/Contents/MacOS/AIWallpaperSaver"
        let loop = path + "/Contents/Resources/loop.mp4"
        guard fm.isExecutableFile(atPath: bin) else {
            return "屏保插件缺少可执行文件：\(bin)"
        }
        guard fm.fileExists(atPath: loop) else {
            return "屏保插件缺少视频文件：\(loop)"
        }
        return nil
    }

    struct Status {
        let isOn: Bool
        let supported: Bool
        let warning: String?
    }

    static func status() -> Status {
        switch WallpaperStore.inspect(kind: .idle) {
        case .notFound:
            return Status(isOn: false, supported: false, warning: "当前系统未找到 Index.plist，屏保一键切换不可用")
        case .unsupported(let reason):
            return Status(isOn: false, supported: false, warning: "未识别的系统壁纸配置格式（\(reason)），屏保切换已禁用")
        case .supported(_, _, let entries):
            let anyOurs = entries.contains { isOurSaver($0.choices) }
            return Status(isOn: anyOurs, supported: true, warning: nil)
        }
    }

    private static func saveIdleBackup(_ map: [String: Data]) -> Bool {
        let d = UserDefaults.standard
        if map.isEmpty {
            d.removeObject(forKey: savedChoicesKey)
            d.synchronize()
            return d.object(forKey: savedChoicesKey) == nil
        }
        d.set(map, forKey: savedChoicesKey)
        d.synchronize()
        guard let readBack = d.dictionary(forKey: savedChoicesKey) as? [String: Data] else { return false }
        return readBack.count == map.count && map.keys.allSatisfy { readBack[$0] != nil }
    }

    // 升级旧插件名（「小克壁纸.saver」/「壁纸.saver」→「AI Wallpaper.saver」），覆盖同一组所有 Idle 位置
    static func migrateOldNameAsync(shouldContinue: @escaping () -> Bool, completion: @escaping (String?) -> Void) {
        WallpaperStore.queue.async {
            guard shouldContinue() else { return }
            guard validateSaverBundle() == nil else { return }
            let target = [ourSaverChoice]
            let outcome: WallpaperStore.TransactionOutcome<Void> = WallpaperStore.transact(
                kind: .idle,
                shouldContinue: shouldContinue
            ) { entries in
                var mutations: [String: WallpaperStore.Mutation] = [:]
                for entry in entries where isLegacySaver(entry.choices) {
                    mutations[entry.path] = WallpaperStore.Mutation(newChoices: target)
                }
                return .success((mutations, ()))
            }
            let warning: String?
            switch outcome {
            case .committed, .noChange, .cancelled, .notFound:
                warning = nil
            case .unsupported(let reason):
                warning = "未识别的系统壁纸配置格式（\(reason)），已停止迁移旧屏保"
            case .failed(let reason):
                warning = "迁移旧屏保引用失败：\(reason)"
            }
            if let warning {
                DispatchQueue.main.async { completion(warning) }
            }
        }
    }

    static func setAsync(_ on: Bool, completion: @escaping (RestoreResult) -> Void) {
        WallpaperStore.queue.async {
            let res = on ? enableOnStoreQueue() : restoreOnStoreQueue()
            DispatchQueue.main.async { completion(res) }
        }
    }

    static func restoreSync() -> RestoreResult {
        WallpaperStore.queue.sync { restoreOnStoreQueue() }
    }

    private static func enableOnStoreQueue() -> RestoreResult {
        if let bundleErr = validateSaverBundle() {
            return RestoreResult(ok: false, failures: [bundleErr])
        }
        let target = [ourSaverChoice]
        let outcome: WallpaperStore.TransactionOutcome<Void> = WallpaperStore.transact(kind: .idle) { entries in
            let d = UserDefaults.standard
            var orig = (d.dictionary(forKey: savedChoicesKey) as? [String: Data]) ?? [:]
            var linkedBackups = WallpaperStore.loadLinkedBackups()
            var mutations: [String: WallpaperStore.Mutation] = [:]
            var backupChanged = false
            var linkedChanged = false

            // 先备份每个非本插件位置的完整原屏保配置
            for entry in entries {
                if !isOurSaver(entry.choices) {
                    guard let encoded = WallpaperStore.serializeChoices(entry.choices) else {
                        return .failure(makeError("无法序列化屏保原配置（\(entry.path)），已中止修改"))
                    }
                    if orig[entry.path] != encoded {
                        orig[entry.path] = encoded
                        backupChanged = true
                    }
                }
                if entry.containerType == "linked", linkedBackups[entry.containerPath] == nil {
                    if let linkedContent = entry.linkedContent,
                       let linkedChoices = linkedContent["Choices"] as? [[String: Any]],
                       let peerChoices = entry.peerChoices {
                        let backup = WallpaperStore.LinkedBackup(
                            originalType: "linked",
                            mirroredSide: WallpaperStore.Kind.desktop.rawValue,
                            mirroredChoices: linkedChoices,
                            originalPeerChoices: peerChoices,
                            originalPrimaryChoices: entry.choices
                        )
                        guard let encoded = backup.serialize() else {
                            return .failure(makeError("无法序列化联动屏保原配置（\(entry.containerPath)），已中止修改"))
                        }
                        linkedBackups[entry.containerPath] = encoded
                        linkedChanged = true
                    }
                }
            }

            if backupChanged && !saveIdleBackup(orig) {
                return .failure(makeError("持久化保存原屏保备份失败，已中止修改系统设置"))
            }
            if linkedChanged && !WallpaperStore.saveLinkedBackups(linkedBackups) {
                return .failure(makeError("持久化保存联动配置备份失败，已中止修改系统设置"))
            }

            for entry in entries {
                var m = WallpaperStore.Mutation()
                var needMutate = false
                if entry.containerType == "linked" {
                    m.newContainerType = "individual"
                    if let linkedContent = entry.linkedContent,
                       let peerChoices = entry.peerChoices,
                       !StillWallpaper.choicesAreOurs(peerChoices) {
                        m.newPeerContent = linkedContent
                    }
                    needMutate = true
                }
                if !isCurrentSaver(entry.choices) {
                    m.newChoices = target
                    needMutate = true
                }
                if needMutate {
                    mutations[entry.path] = m
                }
            }
            return .success((mutations, ()))
        }

        switch outcome {
        case .committed, .noChange:
            return RestoreResult(ok: true, failures: [])
        case .cancelled:
            return RestoreResult(ok: false, failures: ["操作已取消"])
        case .notFound:
            return RestoreResult(ok: false, failures: ["当前系统未找到 Index.plist，无法自动切换屏保"])
        case .unsupported(let reason):
            return RestoreResult(ok: false, failures: ["系统壁纸配置格式不受支持（\(reason)）"])
        case .failed(let reason):
            return RestoreResult(ok: false, failures: [reason])
        }
    }

    private static func restoreOnStoreQueue() -> RestoreResult {
        let d = UserDefaults.standard
        let orig = (d.dictionary(forKey: savedChoicesKey) as? [String: Data]) ?? [:]
        let legacyAllSpaces = d.data(forKey: legacySavedKey)
        var linkedBackups = WallpaperStore.loadLinkedBackups()
        var containersToClearLinked = Set<String>()

        let outcome: WallpaperStore.TransactionOutcome<[String]> = WallpaperStore.transact(kind: .idle) { entries in
            var mutations: [String: WallpaperStore.Mutation] = [:]
            var missingFailures: [String] = []
            containersToClearLinked.removeAll()

            for entry in entries {
                // 只恢复当前仍指向本插件（含旧插件）的条目；用户后来手动换过的不动
                guard isOurSaver(entry.choices) else { continue }

                var restored: [[String: Any]]?
                if let data = orig[entry.path],
                   let decoded = WallpaperStore.deserializeChoices(data),
                   !isOurSaver(decoded) {
                    restored = decoded
                } else if entry.path == "/AllSpacesAndDisplays/Idle",
                          let data = legacyAllSpaces,
                          let decoded = WallpaperStore.deserializeChoices(data),
                          !isOurSaver(decoded) {
                    restored = decoded
                }

                guard let validRestored = restored else {
                    missingFailures.append("屏保条目 \(entry.path) 缺少有效备份，无法自动恢复")
                    continue
                }

                var m = WallpaperStore.Mutation(newChoices: validRestored)
                if let lbData = linkedBackups[entry.containerPath],
                   let lb = WallpaperStore.LinkedBackup.deserialize(lbData) {
                    let peerIsOurs = entry.peerChoices.map { StillWallpaper.choicesAreOurs($0) } ?? false
                    if !peerIsOurs {
                        if lb.mirroredSide == WallpaperStore.Kind.desktop.rawValue,
                           let peer = entry.peerChoices,
                           WallpaperStore.choicesEqual(peer, lb.mirroredChoices) {
                            m.newPeerChoices = lb.originalPeerChoices
                            m.newContainerType = lb.originalType
                        } else if lb.mirroredSide == WallpaperStore.Kind.idle.rawValue,
                                  let peer = entry.peerChoices,
                                  WallpaperStore.choicesEqual(validRestored, lb.mirroredChoices),
                                  WallpaperStore.choicesEqual(peer, lb.originalPrimaryChoices) {
                            // 当时桌面先解除了联动并把 Linked 镜像到了 Idle，如今桌面也已恢复原样，则把 Idle 与 Type 一并还原
                            m.newChoices = lb.originalPeerChoices
                            m.newContainerType = lb.originalType
                        }
                        containersToClearLinked.insert(entry.containerPath)
                    }
                }
                mutations[entry.path] = m
            }
            return .success((mutations, missingFailures))
        }

        switch outcome {
        case .notFound:
            // macOS 13 没有 Index.plist，不存在通过本程序写入的 Index.plist 屏保条目
            return RestoreResult(ok: true, failures: [])
        case .unsupported(let reason):
            return RestoreResult(ok: false, failures: ["系统壁纸配置格式不受支持（\(reason)），已保留屏保备份"])
        case .failed(let reason):
            return RestoreResult(ok: false, failures: ["恢复系统屏保失败（\(reason)），已保留屏保备份"])
        case .cancelled:
            return RestoreResult(ok: false, failures: ["系统屏保恢复被中止，已保留屏保备份"])
        case .committed(let missingFailures), .noChange(let missingFailures):
            var failures = missingFailures
            switch WallpaperStore.inspect(kind: .idle) {
            case .supported(_, _, let finalEntries):
                for entry in finalEntries where isOurSaver(entry.choices) {
                    let msg = "核对发现屏保条目 \(entry.path) 仍指向本应用屏保插件"
                    if !failures.contains(where: { $0.contains(entry.path) }) {
                        failures.append(msg)
                    }
                }
            case .unsupported(let reason):
                failures.append("恢复后核对失败：\(reason)")
            case .notFound:
                failures.append("恢复后核对失败：Index.plist 不存在")
            }

            if failures.isEmpty {
                for c in containersToClearLinked { linkedBackups.removeValue(forKey: c) }
                _ = WallpaperStore.saveLinkedBackups(linkedBackups)
                d.removeObject(forKey: savedChoicesKey)
                d.removeObject(forKey: legacySavedKey)
                d.synchronize()
                return RestoreResult(ok: true, failures: [])
            }
            return RestoreResult(ok: false, failures: failures)
        }
    }

    private static func runCommand(_ executable: String, _ arguments: [String]) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = arguments
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do {
            try p.run()
        } catch {
            return (-1, error.localizedDescription)
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let output = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return (p.terminationStatus, output)
    }

    // 在暂存副本里更换 loop.mp4、重新签名并 codesign --verify 验证通过后再原子替换，失败时不破坏原插件
    static func syncVideoAsync(_ anim: Animation, completion: @escaping (Result<Void, NSError>) -> Void) {
        videoQueue.async {
            let result = syncVideoOnQueue(anim)
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static func syncVideoOnQueue(_ anim: Animation) -> Result<Void, NSError> {
        guard let src = anim.videoURL, FileManager.default.fileExists(atPath: src.path) else {
            return .failure(makeError("找不到 \(anim.title) 的动画视频文件"))
        }
        let fm = FileManager.default
        guard fm.fileExists(atPath: saverPath) else {
            return .failure(makeError("找不到屏保插件：\(saverPath)"))
        }

        let currentLoop = saverPath + "/Contents/Resources/loop.mp4"
        if fm.fileExists(atPath: currentLoop),
           let a = (try? fm.attributesOfItem(atPath: currentLoop)[.size] as? NSNumber)?.intValue,
           let b = (try? fm.attributesOfItem(atPath: src.path)[.size] as? NSNumber)?.intValue,
           a > 0, a == b, fm.contentsEqual(atPath: src.path, andPath: currentLoop) {
            let (verifyRC, _) = runCommand("/usr/bin/codesign", ["--verify", "--deep", "--strict", saverPath])
            if verifyRC == 0 {
                return .success(())
            }
        }

        let saverURL = URL(fileURLWithPath: saverPath, isDirectory: true)
        let parentDir = saverURL.deletingLastPathComponent()
        let stagingURL = parentDir.appendingPathComponent(".AI Wallpaper.saver.staging-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: stagingURL) }

        do {
            let (copyRC, copyOut) = runCommand("/usr/bin/ditto", [saverPath, stagingURL.path])
            guard copyRC == 0 else {
                return .failure(makeError("复制屏保插件到暂存副本失败：\(copyOut)"))
            }

            let stagingLoop = stagingURL.appendingPathComponent("Contents/Resources/loop.mp4")
            try? fm.removeItem(at: stagingLoop)
            try fm.copyItem(at: src, to: stagingLoop)

            guard let srcSize = (try? fm.attributesOfItem(atPath: src.path)[.size] as? NSNumber)?.intValue,
                  let dstSize = (try? fm.attributesOfItem(atPath: stagingLoop.path)[.size] as? NSNumber)?.intValue,
                  srcSize > 0, srcSize == dstSize else {
                return .failure(makeError("暂存副本中的 loop.mp4 校验失败"))
            }

            let (signRC, signOut) = runCommand("/usr/bin/codesign", ["--force", "--sign", "-", stagingURL.path])
            guard signRC == 0 else {
                return .failure(makeError("屏保插件暂存副本签名失败：\(signOut)"))
            }

            let (verifyRC, verifyOut) = runCommand("/usr/bin/codesign", ["--verify", "--deep", "--strict", stagingURL.path])
            guard verifyRC == 0 else {
                return .failure(makeError("屏保插件暂存副本签名校验失败：\(verifyOut)"))
            }

            _ = try fm.replaceItemAt(saverURL, withItemAt: stagingURL)
            return .success(())
        } catch {
            return .failure(makeError("替换屏保插件失败：\(error.localizedDescription)"))
        }
    }
}

// 从旧版设置域（local.xiaoke.wallpaper）逐键迁移：新域缺哪个键就补哪个键，绝不因为新域已有某一个键就整组跳过
enum LegacyMigration {
    static let legacySuiteName = "local.xiaoke.wallpaper"
    static let doneKey = "migratedFromLegacyV2"

    static func runIfNeeded() {
        let dst = UserDefaults.standard
        if dst.bool(forKey: doneKey) { return }
        guard let src = UserDefaults(suiteName: legacySuiteName) else { return }

        var changed = false

        // 1. 桌面原壁纸（Index.plist Choices 字典）：逐路径补齐且校验非本应用条目
        if let oldChoices = src.dictionary(forKey: StillWallpaper.savedChoicesKey) as? [String: Data] {
            var cur = (dst.dictionary(forKey: StillWallpaper.savedChoicesKey) as? [String: Data]) ?? [:]
            var merged = false
            for (path, data) in oldChoices where cur[path] == nil {
                if let parsed = WallpaperStore.deserializeChoices(data), !StillWallpaper.choicesAreOurs(parsed) {
                    cur[path] = data
                    merged = true
                }
            }
            if merged {
                dst.set(cur, forKey: StillWallpaper.savedChoicesKey)
                changed = true
            }
        }

        // 2. 桌面原壁纸（显示器路径字典）：逐显示器补齐且校验非本应用路径
        if let oldWalls = src.dictionary(forKey: StillWallpaper.savedKey) as? [String: String] {
            var cur = (dst.dictionary(forKey: StillWallpaper.savedKey) as? [String: String]) ?? [:]
            var merged = false
            for (screenID, path) in oldWalls where cur[screenID] == nil {
                if !KnownPaths.isOurWallpaperPath(path) {
                    cur[screenID] = path
                    merged = true
                }
            }
            if merged {
                dst.set(cur, forKey: StillWallpaper.savedKey)
                changed = true
            }
        }

        // 3. 屏保原配置（旧版仅有一份全局 previousIdleChoices）：仅在新域缺失时补齐，并同步补到 originalIdleChoices["/AllSpacesAndDisplays/Idle"]
        if let oldIdle = src.data(forKey: ScreenSaverSwitch.legacySavedKey),
           let parsed = WallpaperStore.deserializeChoices(oldIdle),
           !ScreenSaverSwitch.isOurSaver(parsed) {
            if dst.data(forKey: ScreenSaverSwitch.legacySavedKey) == nil {
                dst.set(oldIdle, forKey: ScreenSaverSwitch.legacySavedKey)
                changed = true
            }
            var curIdleMap = (dst.dictionary(forKey: ScreenSaverSwitch.savedChoicesKey) as? [String: Data]) ?? [:]
            let allSpacesPath = "/AllSpacesAndDisplays/Idle"
            if curIdleMap[allSpacesPath] == nil {
                curIdleMap[allSpacesPath] = oldIdle
                dst.set(curIdleMap, forKey: ScreenSaverSwitch.savedChoicesKey)
                changed = true
            }
        }

        // 4. 动画偏好：逐键补齐
        for prefKey in ["animation", "saverAnimation"] {
            if dst.object(forKey: prefKey) == nil,
               let raw = src.string(forKey: prefKey),
               Animation(rawValue: raw) != nil {
                dst.set(raw, forKey: prefKey)
                changed = true
            }
        }

        dst.set(true, forKey: doneKey)
        if changed {
            dst.synchronize()
        } else {
            dst.synchronize()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var windows: [WallpaperWindow] = []
    var statusItem: NSStatusItem!
    var statusWarningItem: NSMenuItem!
    var enableItem: NSMenuItem!
    var pauseItem: NSMenuItem!
    var saverItem: NSMenuItem!
    var saverAnimItems: [Animation: NSMenuItem] = [:]
    var animItems: [Animation: NSMenuItem] = [:]
    var termSource: DispatchSourceSignal?
    var screensChangedWork: DispatchWorkItem?
    var enabled = true
    var userPaused = false
    var screensAsleep = false
    var isTerminating = false
    var saverBusy = false
    var saverVideoGen: UInt64 = 0
    var currentWarning: String?
    var anim: Animation = Animation(rawValue: UserDefaults.standard.string(forKey: "animation") ?? "") ?? .claude
    // 屏保单独选；没选过就沿用以前「跟桌面一样」的那段
    var saverAnim: Animation = Animation(rawValue: UserDefaults.standard.string(forKey: "saverAnimation")
        ?? UserDefaults.standard.string(forKey: "animation") ?? "") ?? .claude

    func applicationDidFinishLaunching(_ n: Notification) {
        guard Animation.allCases.allSatisfy({ $0.videoURL != nil && $0.frameURL != nil }) else {
            let a = NSAlert()
            a.messageText = "app 里缺动画资源（claude/gpt/gemini/deepseek 的 .mp4 或 .png）"
            a.runModal()
            NSApp.terminate(nil)
            return
        }
        setupStatusItem()
        ScreenSaverSwitch.syncVideoAsync(saverAnim) { [weak self] result in
            if case .failure(let err) = result {
                self?.setWarning("屏保视频同步失败：\(err.localizedDescription)")
            }
        }
        refresh()
        ScreenSaverSwitch.migrateOldNameAsync(shouldContinue: { [weak self] in
            guard let self else { return false }
            return !self.isTerminating
        }) { [weak self] warning in
            if let warning { self?.setWarning(warning) }
        }

        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
        // 被 kill / 关机时也走正常退出，好把系统壁纸换回去
        signal(SIGTERM, SIG_IGN)
        termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        termSource?.setEventHandler { NSApp.terminate(nil) }
        termSource?.resume()

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(sleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(wake), name: NSWorkspace.screensDidWakeNotification, object: nil)
    }

    func applicationWillTerminate(_ n: Notification) {
        isTerminating = true
        screensChangedWork?.cancel()
        screensChangedWork = nil
        tearDown()
        let res = StillWallpaper.restoreSync()
        if !res.ok {
            for msg in res.failures {
                fputs("退出恢复桌面壁纸失败：\(msg)\n", stderr)
            }
        }
    }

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
        statusWarningItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        statusWarningItem.isEnabled = false
        statusWarningItem.isHidden = true
        menu.addItem(statusWarningItem)

        enableItem = NSMenuItem(title: "启用壁纸", action: #selector(toggleEnabled), keyEquivalent: "")
        pauseItem = NSMenuItem(title: "暂停", action: #selector(togglePause), keyEquivalent: "")
        saverItem = NSMenuItem(title: "屏保用动画", action: #selector(toggleSaver), keyEquivalent: "")
        menu.addItem(enableItem)
        menu.addItem(pauseItem)
        menu.addItem(.separator())
        let header = NSMenuItem(title: "桌面动画", action: nil, keyEquivalent: "")
        header.isEnabled = false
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
        let saverHeader = NSMenuItem(title: "屏保动画", action: nil, keyEquivalent: "")
        saverHeader.isEnabled = false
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

    func setWarning(_ message: String?) {
        currentWarning = message
        if let message, !message.isEmpty {
            statusWarningItem.title = "⚠️ 功能受限：\(message)"
            statusWarningItem.isHidden = false
        } else {
            statusWarningItem.title = ""
            statusWarningItem.isHidden = true
        }
    }

    func buildWindows() {
        guard let url = anim.videoURL else { return }
        windows = NSScreen.screens.map { WallpaperWindow(screen: $0, url: url) }
        windows.forEach { $0.orderBack(nil) }
    }

    func tearDown() {
        windows.forEach { $0.shutdown() }
        windows = []
    }

    // 根据开关状态建/拆壁纸窗口，并同步系统壁纸
    func refresh() {
        if enabled && windows.isEmpty {
            buildWindows()
            StillWallpaper.scheduleApply(anim) { [weak self] warning in
                self?.setWarning(warning)
            }
        } else if !enabled && !windows.isEmpty {
            tearDown()
            StillWallpaper.restoreAsync { [weak self] res in
                guard let self else { return }
                if res.ok {
                    self.setWarning(nil)
                } else {
                    let detail = res.failures.joined(separator: "\n")
                    self.setWarning("原壁纸未完全恢复，已保留备份")
                    let alert = NSAlert()
                    alert.messageText = "恢复原桌面壁纸时出现问题"
                    alert.informativeText = detail + "\n\n已保留原壁纸备份，你也可以到「系统设置 → 墙纸」手动选回。"
                    alert.runModal()
                }
            }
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

    @objc func toggleEnabled() {
        enabled.toggle()
        if enabled { userPaused = false }
        refresh()
    }

    @objc func togglePause() {
        userPaused.toggle()
        refresh()
    }

    @objc func pickAnimation(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let a = Animation(rawValue: raw) else { return }
        if a == anim && enabled { return }
        anim = a
        UserDefaults.standard.set(a.rawValue, forKey: "animation")
        if enabled { tearDown() }   // 下面 refresh 会用新视频重建窗口、取消旧写入并换新首帧
        if !enabled {
            enabled = true
            userPaused = false
        }
        refresh()
    }

    // 屏保放哪段：先在暂存插件里换视频、签名并校验，成功后再保存选项并更新菜单
    @objc func pickSaverAnimation(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let a = Animation(rawValue: raw), a != saverAnim else { return }
        saverVideoGen &+= 1
        let gen = saverVideoGen
        ScreenSaverSwitch.syncVideoAsync(a) { [weak self] result in
            guard let self, self.saverVideoGen == gen else { return }
            switch result {
            case .success:
                self.saverAnim = a
                UserDefaults.standard.set(a.rawValue, forKey: "saverAnimation")
                self.refresh()
            case .failure(let err):
                self.refresh()
                let alert = NSAlert()
                alert.messageText = "切换屏保动画失败"
                alert.informativeText = err.localizedDescription + "\n\n已保留原屏保插件不受影响。"
                alert.runModal()
            }
        }
    }

    // 每次点开菜单都现读一次系统设置，在系统设置里手动换过屏保也能对得上，同时反映布局受限状态
    func menuWillOpen(_ menu: NSMenu) {
        let st = ScreenSaverSwitch.status()
        saverItem.state = st.isOn ? .on : .off
        saverItem.isEnabled = st.supported && !saverBusy
        if let w = st.warning {
            setWarning(w)
        } else if currentWarning == nil {
            setWarning(nil)
        }
    }

    @objc func toggleSaver() {
        guard !saverBusy else { return }
        let st = ScreenSaverSwitch.status()
        guard st.supported else {
            let alert = NSAlert()
            alert.messageText = "屏保切换受限"
            alert.informativeText = st.warning ?? "当前系统壁纸配置格式不受支持"
            alert.runModal()
            return
        }
        let targetOn = !st.isOn
        saverBusy = true
        saverItem.isEnabled = false
        ScreenSaverSwitch.setAsync(targetOn) { [weak self] res in
            guard let self else { return }
            self.saverBusy = false
            let latest = ScreenSaverSwitch.status()
            self.saverItem.state = latest.isOn ? .on : .off
            self.saverItem.isEnabled = latest.supported
            if !res.ok {
                let alert = NSAlert()
                alert.messageText = targetOn ? "开启屏保动画失败" : "恢复原屏保时出现问题"
                let detail = res.failures.joined(separator: "\n")
                let hint = targetOn ? "" : "\n\n已保留原屏保备份，你也可以到「系统设置 → 屏幕保护程序」手动选回。"
                alert.informativeText = detail + hint
                alert.runModal()
            } else {
                self.setWarning(latest.warning)
            }
        }
    }

    @objc func quit() { NSApp.terminate(nil) }

    @objc func screensChanged() {
        screensChangedWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isTerminating else { return }
            guard self.enabled else { return }
            self.tearDown()
            self.refresh()
        }
        screensChangedWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    @objc func sleep() { screensAsleep = true; refresh() }
    @objc func wake() { screensAsleep = false; refresh() }
}

LegacyMigration.runIfNeeded()

if CommandLine.arguments.contains("--restore-and-quit") {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    let wallpaperRes = StillWallpaper.restoreSync()
    let saverRes = ScreenSaverSwitch.restoreSync()
    var failures: [String] = []
    if !wallpaperRes.ok {
        failures.append(contentsOf: wallpaperRes.failures.map { "[壁纸] \($0)" })
    }
    if !saverRes.ok {
        failures.append(contentsOf: saverRes.failures.map { "[屏保] \($0)" })
    }
    if failures.isEmpty {
        exit(0)
    } else {
        for msg in failures {
            fputs("恢复失败：\(msg)\n", stderr)
        }
        exit(1)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
