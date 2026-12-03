// 由 build.sh 编译成独立测试程序，只读写临时 Index.plist。
import Foundation

func runRestoreTests() throws {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: dir) }
    let url = dir.appendingPathComponent("Index.plist")
    let desktop = "/AllSpacesAndDisplays/Desktop", idle = "/AllSpacesAndDisplays/Idle"
    let both: [Kind: Store.Action] = [.desktop: .restore, .idle: .restore]
    let space = "B3E23D4A-AAC8-4872-A427-B549B47733EB"
    func image(_ url: URL) throws -> Choices {
        try Store.choice("image", ["type": "imageFile", "url": ["relative": url.absoluteString]])
    }
    let old = try image(Store.library.appendingPathComponent("Application Support/壁纸/claude.png"))
    let new = try image(Store.frames.appendingPathComponent("gemini.png"))
    let original = try image(dir.appendingPathComponent("user.jpg"))
    let manual = try image(dir.appendingPathComponent("manual.jpg"))
    let saver = try Store.choice("screen-saver", ["module": ["relative": Store.saver.absoluteString]])
    let userSaver = try Store.choice("screen-saver", ["module": ["relative": "file:///User.saver"]])
    let defaultSaver = try Store.choice("default", [:])
    func legacySaver(_ name: String) throws -> Choices {
        let url = Store.library.appendingPathComponent("Screen Savers/\(name).saver")
        return try Store.choice("screen-saver", ["module": ["relative": url.absoluteString]])
    }
    func section(_ list: Choices, _ stamp: Int = 1) -> Plist {
        ["Content": ["Choices": list, "Shuffle": false], "LastSet": stamp]
    }
    func index(_ global: Plist, _ template: Plist) -> Plist {
        ["AllSpacesAndDisplays": global, "SystemDefault": template]
    }
    func run(_ root: Plist, _ backups: Plist = [:], actions: [Kind: Store.Action] = both,
             uninstall: Bool = true, concurrent: Plist? = nil, failDock: Bool = false, onReload: ((URL) throws -> Void)? = nil) throws
        -> (root: Plist, records: Plist, reloads: [String], saves: Int, error: String?) {
        let snapshot = try Store.encode(root)
        try (concurrent.map(Store.encode) ?? snapshot).write(to: url)
        var records = backups, reloads = [String](), saves = 0, failure: String?
        do {
            try Store.updateIndex(actions, uninstalling: uninstall, before: snapshot, at: url, backups: backups,
                                  save: { records = $0; saves += 1 }, reload: { process in
                reloads.append(process)
                if failDock && process == "Dock" { throw Problem("模拟 Dock 已退出") }
                if reloads.count == 1 { try onReload?(url) }
            })
        } catch { failure = error.localizedDescription }
        let result = try Store.decode(Data(contentsOf: url)) as! Plist
        return (result, records, reloads, saves, failure)
    }
    func equal(_ value: Any?, _ expected: Plist) -> Bool { (value as? NSDictionary)?.isEqual(to: expected) == true }
    func check(_ ok: Bool, _ message: String) throws { if !ok { throw Problem(message) } }
    var tests = [(String, () throws -> Void)]()
    func test(_ name: String, _ body: @escaping () throws -> Void) { tests.append((name, body)) }
    var desktopReloads = ["WallpaperAgent"]
    if #available(macOS 26, *) { desktopReloads.append("Dock") }
    for (name, frame) in [("旧版首帧", old), ("新版首帧", new)] {
        test(name) {
            let g = ["Desktop": section(frame), "Idle": section(saver)]
            let t = ["Desktop": section(frame, 7), "Idle": section(saver, 8)]
            let records = [desktop: try Store.encode(section(original, 3)), idle: try Store.encode(userSaver)]
            let r = try run(index(g, t), records)
            try check(r.error == nil && r.records.isEmpty && r.reloads == desktopReloads, "卸载恢复或重载次数有误")
            let expected = index(["Desktop": section(original, 3), "Idle": section(userSaver)],
                                 ["Desktop": section(original, 7), "Idle": section(userSaver, 8)])
            try check(equal(r.root, expected), "原图、屏保或模板元数据有误")
            let retry = try run(r.root)
            try check(retry.error == nil && retry.saves == 0 && retry.reloads.isEmpty, "重复卸载核对产生了写入")
        }
    }
    test("Dock 重载失败不影响恢复和清备份") {
        let records = [desktop: try Store.encode(section(original, 3)), idle: try Store.encode(userSaver)]
        let r = try run(index(["Desktop": section(new), "Idle": section(saver)], ["Desktop": section(new, 7), "Idle": section(saver, 8)]),
                        records, failDock: true)
        try check(r.error == nil && r.records.isEmpty, "Dock 失败导致恢复报错或备份未清：\(r.error ?? "")")
    }
    let clean = ["Desktop": section(manual), "Idle": section(userSaver)]
    let orphan = "/Displays/" + space + "/Desktop"
    let orphanRecord = [orphan: try Store.encode(original)]
    test("旧版仅备份全局屏保，卸载恢复五个位置") {
        let display = "43428D87-9924-441F-97F4-046254503A73"
        func layout(_ list: Choices) -> Plist {
            func node(_ stamp: Int) -> Plist { ["Idle": section(list, stamp), "Desktop": section(original)] }
            return ["AllSpacesAndDisplays": node(0), "Displays": [display: node(1)],
                    "Spaces": ["": ["Default": node(2), "Displays": [display: node(3)]],
                               space: ["Default": node(4), "Displays": [display: node(5)]]],
                    "SystemDefault": node(6)]
        }
        // previousIdleChoices 迁移后仅在全局 Idle 路径留下一份 Choices 备份。
        let r = try run(layout(legacySaver("壁纸")), [idle: try Store.encode(defaultSaver)])
        try check(r.error == nil && r.records.isEmpty && r.reloads == ["WallpaperAgent"] &&
                  equal(r.root, layout(defaultSaver)), "五处局部屏保、全局屏保或模板未恢复为 default")
    }
    test("局部屏保备份优先，无效备份采用全局手选屏保") {
        let display = try legacySaver("小克壁纸")
        var root = index(clean, [:])
        root["Displays"] = [space: ["Idle": section(display, 6)]]
        let path = "/Displays/\(space)/Idle"
        let saved = section(defaultSaver, 9)
        for (backup, expected) in [(try Store.encode(saved), saved), (Data(), section(userSaver, 6))] {
            let r = try run(root, [path: backup], actions: [.idle: .restore], uninstall: false)
            try check(r.error == nil && r.records.isEmpty && equal(r.root["Displays"], [space: ["Idle": expected]]),
                      "未按优先级恢复局部屏保或清理备份")
        }
    }
    test("局部恢复拒绝无来源、混合屏保及无备份桌面") {
        for (global, local, kind) in [(["Desktop": section(original)], section(saver), Kind.idle),
                                      (clean, section(saver + userSaver), .idle), (clean, section(old), .desktop)] {
            var root = index(global, [:])
            root["Displays"] = [space: [kind.rawValue: local]]
            let r = try run(root)
            try check(r.error?.contains("/Displays/\(space)") == true && equal(r.root, root) &&
                      r.saves == 0 && r.reloads.isEmpty, "不可恢复的位置被改写或卸载误通过")
        }
    }
    let folder = try Store.choice("image", ["type": "folder", "url": ["relative": Store.frames.appendingPathComponent("gemini.png").absoluteString]])
    for (name, template) in [
        ("混合轮播", ["Desktop": section(old + manual)]),
        ("屏保混合", ["Idle": section(saver + userSaver)]),
        ("未知布局", ["Linked": section(new)]),
        ("未知图片配置", ["Desktop": section(folder)]),
        ("附带用户文件", ["Desktop": section([new[0].merging(["Files": ["file:///user.jpg"]]) { _, v in v }])])
    ] {
        test(name) {
            let root = index(clean, template), r = try run(root, orphanRecord)
            try check(r.error?.contains("/SystemDefault") == true, "残余引用未阻止卸载")
            try check(equal(r.root, root) && equal(r.records, orphanRecord) && r.saves == 0 && r.reloads.isEmpty,
                      "混合或未知模板、孤儿备份被改写")
        }
    }
    test("无引用") {
        let root = index(clean, ["Desktop": section(original + manual, 9)])
        let r = try run(root)
        try check(r.error == nil && equal(r.root, root) && r.saves == 0 && r.reloads.isEmpty, "干净模板应直接通过")
    }
    test("仅模板残留与孤儿备份") {
        let root = index(clean, ["Desktop": section(new, 8)])
        let r = try run(root, orphanRecord)
        try check(r.error == nil && r.records.isEmpty && r.reloads == desktopReloads &&
                  equal(r.root, index(clean, ["Desktop": section(manual, 8)])), "模板单独写入或孤儿清理失败")
    }
    test("全局手动选择优先") {
        var root = index(clean, ["Desktop": section(new)])
        root["Spaces"] = [space: ["Default": ["Desktop": section(old)]]]
        let records = ["/Spaces/\(space)/Default/Desktop": try Store.encode(original)]
        let r = try run(root, records)
        try check(r.error == nil && equal(r.root["SystemDefault"], ["Desktop": section(manual)]), "未采用全局手选壁纸")
    }
    test("恢复后的空间来源") {
        var root = index(["Idle": section(userSaver)], ["Desktop": section(new)])
        root["Spaces"] = [space: ["Default": ["Desktop": section(old)]]]
        let records = ["/Spaces/\(space)/Default/Desktop": try Store.encode(original)]
        let r = try run(root, records)
        try check(r.error == nil && equal(r.root["SystemDefault"], ["Desktop": section(original)]), "未采用空间原图")
    }
    test("恢复后的显示器来源") {
        var root = index(["Idle": section(userSaver)], ["Desktop": section(old)])
        root["Displays"] = [space: ["Desktop": section(new)]]
        let r = try run(root, [orphan: try Store.encode(original)])
        try check(r.error == nil && equal(r.root["SystemDefault"], ["Desktop": section(original)]), "未采用显示器原图")
    }
    test("屏保缺少全局来源") {
        var root = index(["Desktop": section(original)], ["Idle": section(saver)])
        root["Spaces"] = [space: ["Default": ["Idle": section(userSaver)]]]
        let r = try run(root)
        try check(r.error?.contains("/SystemDefault/Idle") == true && equal(r.root, root) && r.reloads.isEmpty,
                  "不应将局部屏保用作全局来源")
    }
    test("无安全来源") {
        let root = index(["Idle": section(userSaver)], ["Desktop": section(new)])
        let r = try run(root)
        try check(r.error?.contains("/SystemDefault/Desktop") == true && equal(r.root, root) && r.reloads.isEmpty,
                  "无来源时应保留模板并阻止卸载")
    }
    test("仅恢复屏保") {
        let root = index(clean, ["Desktop": section(new), "Idle": section(saver)])
        let r = try run(root, actions: [.idle: .restore], uninstall: false)
        try check(r.error == nil && r.reloads == ["WallpaperAgent"] &&
                  equal(r.root["SystemDefault"], ["Desktop": section(new), "Idle": section(userSaver)]), "屏保恢复越界")
    }
    test("启用和迁移跳过模板") {
        let template = ["Desktop": section(old), "Idle": section(saver)]
        let r = try run(index(clean, template), actions: [.desktop: .apply(new), .idle: .migrate(saver)], uninstall: false)
        try check(r.error == nil && Set(r.records.keys) == [desktop] && equal(r.root["SystemDefault"], template),
                  "启用或迁移改写、备份了模板")
    }
    test("并发写前比对") {
        let root = index(clean, ["Desktop": section(new)]), external = index(clean, ["Desktop": section(original)])
        let r = try run(root, concurrent: external)
        try check(r.error?.contains("中止写入") == true && equal(r.root, external) && r.saves == 0 && r.reloads.isEmpty,
                  "覆盖了并发改动")
    }
    for changedChoices in [false, true] {
        test(changedChoices ? "写后首帧回流" : "写后仅时间戳变化") {
            let root = index(["Desktop": section(old)], ["Desktop": section(new)])
            let records = [desktop: try Store.encode(original)]
            let r = try run(root, records, onReload: { url in
                var fresh = try Store.decode(Data(contentsOf: url)) as! Plist
                fresh["SystemDefault"] = ["Desktop": section(changedChoices ? new : original, 99)]
                try Store.encode(fresh).write(to: url)
            })
            if changedChoices {
                try check(r.error?.contains("/SystemDefault/Desktop") == true && equal(r.records, records),
                          "首帧回流后卸载误通过或备份丢失")
            } else { try check(r.error == nil && r.records.isEmpty, "时间戳变化导致误报") }
        }
    }
    var failures = 0
    for (name, test) in tests {
        do { try test() } catch { failures += 1; fputs("\(name)：\(error.localizedDescription)\n", stderr) }
    }
    print("恢复与卸载离线检查：\(tests.count - failures) 通过，\(failures) 失败")
    if failures > 0 { exit(1) }
}
