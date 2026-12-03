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

        setupPlayerIfNeeded()

        // 收到系统屏保即将停止的通知时，只停止并释放本插件的播放资源，不结束宿主进程
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(willStop),
            name: NSNotification.Name("com.apple.screensaver.willstop"), object: nil)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        animationTimeInterval = 1.0
        setupPlayerIfNeeded()
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(willStop),
            name: NSNotification.Name("com.apple.screensaver.willstop"), object: nil)
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
        teardownPlayback()
    }

    private func setupPlayerIfNeeded() {
        guard player == nil else { return }
        let bundle = Bundle(for: AIWallpaperSaverView.self)
        guard let url = bundle.url(forResource: "loop", withExtension: "mp4") else { return }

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

    private func teardownPlayback() {
        player?.pause()
        looper?.disableLooping()
        looper = nil
        player?.removeAllItems()
        playerLayer?.player = nil
        playerLayer?.removeFromSuperlayer()
        playerLayer = nil
        player = nil
    }

    override func startAnimation() {
        super.startAnimation()
        setupPlayerIfNeeded()
        player?.play()
    }

    override func stopAnimation() {
        super.stopAnimation()
        player?.pause()
    }

    override func animateOneFrame() {}

    @objc private func willStop() {
        // 停止并释放本插件的播放器与图层资源（不调用 exit(0)，避免误杀宿主进程）
        if Thread.isMainThread {
            teardownPlayback()
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.teardownPlayback()
            }
        }
    }

    override var hasConfigureSheet: Bool { false }
    override var configureSheet: NSWindow? { nil }
}
