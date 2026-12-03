// AI Wallpaper 屏保：系统屏幕保护程序插件（.saver），装进 ~/Library/Screen Savers 后，
// 系统设置的屏保列表里会多一个「AI Wallpaper」，原有的屏保一个不少。
// 画面是菜单里「屏保动画」选的那段（跟桌面分开选，app 会把它拷成 loop.mp4），静音循环。
//
// Copyright (C) 2026 wynneceles
// 本程序以 GNU GPL v3 发布，见仓库根目录 LICENSE。
// This program is free software under the GNU General Public License v3.

import ScreenSaver
import AVFoundation

@objc(AIWallpaperSaverView)
final class AIWallpaperSaverView: ScreenSaverView {
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var playerLayer: AVPlayerLayer?

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        animationTimeInterval = 1.0

        let bundle = Bundle(for: AIWallpaperSaverView.self)
        if let url = bundle.url(forResource: "loop", withExtension: "mp4") {
            let p = AVQueuePlayer()
            p.isMuted = true
            looper = AVPlayerLooper(player: p, templateItem: AVPlayerItem(url: url))
            let l = AVPlayerLayer(player: p)
            l.videoGravity = .resizeAspectFill
            l.frame = bounds
            l.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            layer?.addSublayer(l)
            player = p
            playerLayer = l
        }

        // 新系统的屏保宿主有时不会好好结束旧实例，收到「屏保要停了」就自己收摊，免得后台偷偷播放费电
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(willStop),
            name: NSNotification.Name("com.apple.screensaver.willstop"), object: nil)
    }

    required init?(coder: NSCoder) { super.init(coder: coder) }

    override func startAnimation() {
        super.startAnimation()
        player?.play()
    }

    override func stopAnimation() {
        super.stopAnimation()
        player?.pause()
    }

    override func animateOneFrame() {}

    @objc private func willStop() {
        player?.pause()
        // 不是预览小窗的话，宿主进程留着也没用，直接退出最干净
        if !isPreview { exit(0) }
    }

    override var hasConfigureSheet: Bool { false }
    override var configureSheet: NSWindow? { nil }
}
