import Cocoa
import WebKit
import QuartzCore

// =============================================================================
// 配置模型（~/.config/antigravity-splash/config.json，改完即生效无需重编译）
// =============================================================================
struct SplashConfig: Codable {
    var htmlPath: String
    var targetBundleId: String
    var speed: Double
    var finale: Bool
    var sound: Bool
    var fadeOutSeconds: Double
    var windowMode: String      // "matchApp"（默认，跟随反重力窗口大小位置）| "fullscreen"
    var cornerRadius: Double    // 窗口模式下的 macOS 圆角半径，默认 12

    static let configDir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/antigravity-splash")
    static let configFile = configDir.appendingPathComponent("config.json")
    static let stateFile = configDir.appendingPathComponent("window_state.json")
    static let defaultHTMLFile = configDir.appendingPathComponent("splash.html")

    static let `default` = SplashConfig(
        htmlPath: defaultHTMLFile.path,
        targetBundleId: "com.google.antigravity",
        speed: 1.0,
        finale: false,
        sound: false,
        fadeOutSeconds: 0.42,
        windowMode: "matchApp",
        cornerRadius: 12.0
    )

    init(
        htmlPath: String,
        targetBundleId: String,
        speed: Double,
        finale: Bool,
        sound: Bool,
        fadeOutSeconds: Double,
        windowMode: String,
        cornerRadius: Double
    ) {
        self.htmlPath = htmlPath
        self.targetBundleId = targetBundleId
        self.speed = speed
        self.finale = finale
        self.sound = sound
        self.fadeOutSeconds = fadeOutSeconds
        self.windowMode = windowMode
        self.cornerRadius = cornerRadius
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SplashConfig.default
        htmlPath = (try? c.decode(String.self, forKey: .htmlPath)) ?? d.htmlPath
        targetBundleId = (try? c.decode(String.self, forKey: .targetBundleId)) ?? d.targetBundleId
        speed = (try? c.decode(Double.self, forKey: .speed)) ?? d.speed
        finale = (try? c.decode(Bool.self, forKey: .finale)) ?? d.finale
        sound = (try? c.decode(Bool.self, forKey: .sound)) ?? d.sound
        fadeOutSeconds = (try? c.decode(Double.self, forKey: .fadeOutSeconds)) ?? d.fadeOutSeconds
        windowMode = (try? c.decode(String.self, forKey: .windowMode)) ?? d.windowMode
        cornerRadius = (try? c.decode(Double.self, forKey: .cornerRadius)) ?? d.cornerRadius
    }

    static func save(_ cfg: SplashConfig) {
        let fm = FileManager.default
        try? fm.createDirectory(at: configDir, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(cfg) {
            try? data.write(to: configFile)
        }
    }

    static func loadOrCreate() -> SplashConfig {
        let fm = FileManager.default
        if !fm.fileExists(atPath: configFile.path) {
            save(.default)
            return .default
        }
        guard let data = try? Data(contentsOf: configFile),
              var cfg = try? JSONDecoder().decode(SplashConfig.self, from: data) else {
            return .default
        }
        var needsSave = false
        // 自动迁移 ~/Downloads 下的旧路径到 ~/.config/antigravity-splash/splash.html，避免触发 macOS TCC“下载”文件夹权限弹窗
        if cfg.htmlPath.contains("/Downloads/") && fm.fileExists(atPath: defaultHTMLFile.path) {
            cfg.htmlPath = defaultHTMLFile.path
            needsSave = true
        }
        if let raw = String(data: data, encoding: .utf8), !raw.contains("windowMode") {
            needsSave = true
        }
        if needsSave {
            save(cfg)
        }
        return cfg
    }

    func resolveHTMLURL() -> URL? {
        let expanded = (htmlPath as NSString).expandingTildeInPath
        if FileManager.default.fileExists(atPath: expanded) {
            return URL(fileURLWithPath: expanded)
        }
        if let bundled = Bundle.main.url(forResource: "google_antigravity", withExtension: "html") {
            return bundled
        }
        return nil
    }
}

// =============================================================================
// 目标软件窗口几何追踪器（CoreGraphics 零辅助功能权限读取 + 持久化记忆）
// =============================================================================
struct SavedRect: Codable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    var nsRect: NSRect { NSRect(x: x, y: y, width: width, height: height) }
    init(_ r: NSRect) {
        self.x = Double(r.origin.x)
        self.y = Double(r.origin.y)
        self.width = Double(r.size.width)
        self.height = Double(r.size.height)
    }
}

enum TargetWindowTracker {
    /// 查询目标软件当前在屏主窗口的 AppKit 坐标（按面积取最大主窗，过滤弹窗/小条）
    static func queryLiveAppKitFrame(bundleId: String) -> NSRect? {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
        let pids = Set(apps.map { $0.processIdentifier })
        guard !pids.isEmpty else { return nil }

        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return nil
        }

        let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
        var bestRect: NSRect?
        var bestArea: CGFloat = 0

        for w in list {
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
                  let layer = w[kCGWindowLayer as String] as? Int, layer == 0,
                  let b = w[kCGWindowBounds as String] as? [String: Any],
                  let qx = (b["X"] as? NSNumber)?.doubleValue,
                  let qy = (b["Y"] as? NSNumber)?.doubleValue,
                  let qw = (b["Width"] as? NSNumber)?.doubleValue,
                  let qh = (b["Height"] as? NSNumber)?.doubleValue else {
                continue
            }
            guard qw >= 400, qh >= 300 else { continue }
            let area = CGFloat(qw * qh)
            if area > bestArea {
                bestArea = area
                let appKitY = Double(primaryHeight) - qy - qh
                bestRect = NSRect(x: qx, y: appKitY, width: qw, height: qh)
            }
        }
        return bestRect
    }

    static func saveLastFrame(_ rect: NSRect) {
        let fm = FileManager.default
        try? fm.createDirectory(at: SplashConfig.configDir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(SavedRect(rect)) {
            try? data.write(to: SplashConfig.stateFile)
        }
    }

    static func loadLastFrame() -> NSRect? {
        guard let data = try? Data(contentsOf: SplashConfig.stateFile),
              let saved = try? JSONDecoder().decode(SavedRect.self, from: data),
              saved.width >= 400, saved.height >= 300 else {
            return nil
        }
        let rect = saved.nsRect
        let onAnyScreen = NSScreen.screens.contains { $0.frame.intersects(rect) }
        return onAnyScreen ? rect : nil
    }

    static func captureAndRemember(bundleId: String) -> NSRect? {
        if let live = queryLiveAppKitFrame(bundleId: bundleId) {
            saveLastFrame(live)
            return live
        }
        return nil
    }

    static func fallbackWindowFrame() -> NSRect {
        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens[0]
        let vis = screen.visibleFrame
        let w = min(max(960, vis.width * 0.78), vis.width - 40)
        let h = min(max(640, vis.height * 0.80), vis.height - 40)
        return NSRect(
            x: vis.midX - w / 2,
            y: vis.midY - h / 2,
            width: w,
            height: h
        )
    }

    static func isEffectivelyFullscreen(_ rect: NSRect) -> Bool {
        for s in NSScreen.screens {
            if abs(rect.width - s.frame.width) <= 4 && abs(rect.height - s.frame.height) <= 4 {
                return true
            }
        }
        return false
    }
}

// =============================================================================
// 预热常驻 + 毫秒级首帧开屏窗（待机 0% CPU，检测到冷启动立刻亮窗开播）
// =============================================================================
final class SplashWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class SplashOverlayController: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    private var window: SplashWindow?
    private var containerView: NSView?
    private var webView: WKWebView?

    private var loadedHTMLURL: URL?
    private var loadedHTMLMtime: Date?
    private var isStandbyReady = false
    private var pendingStartOnLoad = false

    private var watchdogTimer: Timer?
    private var frameSyncTimer: Timer?
    private var localKeyMonitor: Any?
    private var globalKeyMonitor: Any?

    private var isActiveSession = false
    private var isDismissing = false
    private var teardownOnDismiss = false
    private var activateTargetOnDismiss = true
    private var activeConfig: SplashConfig = .default
    private var onFinished: (() -> Void)?

    private let deepSpaceColor = NSColor(red: 3.0 / 255.0, green: 6.0 / 255.0, blue: 15.0 / 255.0, alpha: 1.0)

    var isShowing: Bool { isActiveSession && !isDismissing }

    private func fileMtime(for url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date
    }

    private func resolveInitialFrame(config: SplashConfig) -> (rect: NSRect, isFull: Bool) {
        if config.windowMode == "fullscreen" {
            let mouseLoc = NSEvent.mouseLocation
            let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) })
                ?? NSScreen.main
                ?? NSScreen.screens[0]
            return (screen.frame, true)
        }
        if let live = TargetWindowTracker.captureAndRemember(bundleId: config.targetBundleId) {
            return (live, TargetWindowTracker.isEffectivelyFullscreen(live))
        }
        if let saved = TargetWindowTracker.loadLastFrame() {
            return (saved, TargetWindowTracker.isEffectivelyFullscreen(saved))
        }
        return (TargetWindowTracker.fallbackWindowFrame(), false)
    }

    private func applyWindowStyling(win: NSWindow, container: NSView, isFull: Bool, radius: Double) {
        if isFull {
            win.level = .screenSaver
            win.isOpaque = true
            win.backgroundColor = deepSpaceColor
            win.hasShadow = false
            container.layer?.cornerRadius = 0
            container.layer?.borderWidth = 0
        } else {
            win.level = .floating
            win.isOpaque = false
            win.backgroundColor = .clear
            win.hasShadow = true
            container.layer?.cornerRadius = CGFloat(max(0, radius))
            container.layer?.masksToBounds = true
            container.layer?.borderWidth = 1.0
            container.layer?.borderColor = NSColor(
                red: 148.0 / 255.0, green: 184.0 / 255.0, blue: 255.0 / 255.0, alpha: 0.13
            ).cgColor
        }
    }

    private func tearDownWebView() {
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "splashDone")
        webView?.stopLoading()
        webView?.removeFromSuperview()
        webView = nil
        containerView = nil
        window?.orderOut(nil)
        window = nil
        loadedHTMLURL = nil
        loadedHTMLMtime = nil
        isStandbyReady = false
        pendingStartOnLoad = false
    }

    private func ensureWebView(config: SplashConfig, htmlURL: URL, autoStart: Bool) {
        let mtime = fileMtime(for: htmlURL)
        if let _ = window, let _ = webView, loadedHTMLURL == htmlURL, loadedHTMLMtime == mtime {
            return
        }

        tearDownWebView()

        let resolved = resolveInitialFrame(config: config)
        let targetRect = resolved.rect

        let win = SplashWindow(
            contentRect: targetRect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        // 严禁 hidesOnDeactivate：确保 Antigravity 冷启动激活时不会把开屏窗藏掉
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        win.hidesOnDeactivate = false
        win.ignoresMouseEvents = false
        win.isReleasedWhenClosed = false
        win.alphaValue = 0.0

        let ucc = WKUserContentController()
        ucc.add(self, name: "splashDone")

        let optsScript = """
        window.__AG_SPLASH_OPTS__ = {
          mode: "splash",
          autoStart: \(autoStart ? "true" : "false"),
          speed: \(String(format: "%.3f", max(0.3, config.speed))),
          finale: \(config.finale ? "true" : "false"),
          sound: \(config.sound ? "true" : "false")
        };
        """
        ucc.addUserScript(WKUserScript(source: optsScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))

        let webCfg = WKWebViewConfiguration()
        webCfg.userContentController = ucc
        webCfg.mediaTypesRequiringUserActionForPlayback = []

        let bounds = NSRect(origin: .zero, size: targetRect.size)
        let container = NSView(frame: bounds)
        container.autoresizingMask = [.width, .height]
        container.wantsLayer = true
        container.layer?.backgroundColor = deepSpaceColor.cgColor

        let wv = WKWebView(frame: bounds, configuration: webCfg)
        wv.autoresizingMask = [.width, .height]
        wv.navigationDelegate = self
        wv.setValue(false, forKey: "drawsBackground")
        wv.wantsLayer = true
        wv.layer?.backgroundColor = deepSpaceColor.cgColor
        container.addSubview(wv)

        win.contentView = container
        applyWindowStyling(win: win, container: container, isFull: resolved.isFull, radius: config.cornerRadius)

        self.window = win
        self.containerView = container
        self.webView = wv
        self.loadedHTMLURL = htmlURL
        self.loadedHTMLMtime = mtime
        self.isStandbyReady = false

        wv.loadFileURL(htmlURL, allowingReadAccessTo: htmlURL.deletingLastPathComponent())
    }

    /// 守护进程启动时后台静默预热隐藏 WKWebView（待机 0% CPU，冷启动 <16ms 出首帧）
    func prewarm(config: SplashConfig) {
        guard !isActiveSession else { return }
        guard let htmlURL = config.resolveHTMLURL() else {
            NSLog("[AntigravitySplash] Prewarm skipped: HTML not found at %@", config.htmlPath)
            return
        }
        self.activeConfig = config
        ensureWebView(config: config, htmlURL: htmlURL, autoStart: false)
        NSLog("[AntigravitySplash] Prewarming hidden standby WebView from %@", htmlURL.path)
    }

    private func triggerJSStart(config: SplashConfig) {
        let js = String(
            format: "window.AntigravitySplash && window.AntigravitySplash.startNow({speed:%.3f,finale:%@,sound:%@});",
            max(0.3, config.speed),
            config.finale ? "true" : "false",
            config.sound ? "true" : "false"
        )
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    func show(config: SplashConfig, activateTargetOnFinish: Bool, teardownAfter: Bool = false, onFinished: (() -> Void)? = nil) {
        guard !isActiveSession else { return }
        guard let htmlURL = config.resolveHTMLURL() else {
            NSLog("[AntigravitySplash] HTML not found at %@", config.htmlPath)
            onFinished?()
            return
        }

        self.activeConfig = config
        self.activateTargetOnDismiss = activateTargetOnFinish
        self.teardownOnDismiss = teardownAfter
        self.onFinished = onFinished
        self.isActiveSession = true
        self.isDismissing = false

        // 守护模式优先复用已预热的 standby WebView；测试模式直接 autoStart 加载
        ensureWebView(config: config, htmlURL: htmlURL, autoStart: teardownAfter)

        guard let win = window, let container = containerView else {
            isActiveSession = false
            onFinished?()
            return
        }

        let resolved = resolveInitialFrame(config: config)
        applyWindowStyling(win: win, container: container, isFull: resolved.isFull, radius: config.cornerRadius)
        win.setFrame(resolved.rect, display: true, animate: false)
        win.alphaValue = 1.0
        win.orderFrontRegardless()

        if !teardownAfter {
            if isStandbyReady {
                pendingStartOnLoad = false
                triggerJSStart(config: config)
            } else {
                pendingStartOnLoad = true
            }
        }

        // 仅在开播最初 0.45 秒内（或窗口跨屏大幅变化 >80px 时）静默对齐，杜绝动画中途微调引起整体晃动
        if config.windowMode != "fullscreen" {
            let syncStartedAt = ProcessInfo.processInfo.systemUptime
            frameSyncTimer?.invalidate()
            frameSyncTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
                guard let self = self, self.isActiveSession, !self.isDismissing,
                      let win = self.window, let container = self.containerView else { return }
                guard let live = TargetWindowTracker.captureAndRemember(bundleId: self.activeConfig.targetBundleId) else { return }
                let cur = win.frame
                let delta = abs(cur.origin.x - live.origin.x) + abs(cur.origin.y - live.origin.y)
                    + abs(cur.width - live.width) + abs(cur.height - live.height)
                let age = ProcessInfo.processInfo.systemUptime - syncStartedAt
                if (age < 0.45 && delta > 2.0) || delta > 80.0 {
                    let nowFull = TargetWindowTracker.isEffectivelyFullscreen(live)
                    self.applyWindowStyling(win: win, container: container, isFull: nowFull, radius: self.activeConfig.cornerRadius)
                    win.setFrame(live, display: true, animate: false)
                }
            }
        }

        // 监听 Esc 秒跳过（本地 + 全局双保险）
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                self?.dismiss(activateTarget: activateTargetOnFinish, fast: true)
                return nil
            }
            return event
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                DispatchQueue.main.async {
                    self?.dismiss(activateTarget: activateTargetOnFinish, fast: true)
                }
            }
        }

        // 安全兜底超时，绝不卡死桌面（与 5.95s 周期表→粒子聚拢→火箭冲天动画时长同步）
        let baseDur = 5.95
        let expected = baseDur / max(0.3, config.speed)
        watchdogTimer?.invalidate()
        watchdogTimer = Timer.scheduledTimer(withTimeInterval: expected + 2.5, repeats: false) { [weak self] _ in
            self?.dismiss(activateTarget: activateTargetOnFinish, fast: false)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isStandbyReady = true
        if pendingStartOnLoad && isActiveSession && !isDismissing {
            pendingStartOnLoad = false
            triggerJSStart(config: activeConfig)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        NSLog("[AntigravitySplash] WebContent process terminated; rebuilding standby WebView.")
        isStandbyReady = false
        if isActiveSession {
            dismiss(activateTarget: activateTargetOnDismiss, fast: true)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self = self, !self.teardownOnDismiss else { return }
            self.tearDownWebView()
            self.prewarm(config: SplashConfig.loadOrCreate())
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "splashDone", isActiveSession else { return }
        let reason = (message.body as? String) ?? "done"
        let isSkip = (reason == "skip")
        dismiss(activateTarget: activateTargetOnDismiss, fast: isSkip)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        NSLog("[AntigravitySplash] Navigation failed: %@", error.localizedDescription)
        isStandbyReady = false
        if isActiveSession {
            dismiss(activateTarget: activateTargetOnDismiss, fast: true)
        }
    }

    func dismiss(activateTarget: Bool, fast: Bool) {
        guard isActiveSession, !isDismissing, let win = window else { return }
        isDismissing = true
        pendingStartOnLoad = false

        watchdogTimer?.invalidate()
        watchdogTimer = nil
        frameSyncTimer?.invalidate()
        frameSyncTimer = nil

        if let m = localKeyMonitor { NSEvent.removeMonitor(m); localKeyMonitor = nil }
        if let m = globalKeyMonitor { NSEvent.removeMonitor(m); globalKeyMonitor = nil }

        // 先在开屏窗正下方激活已就绪的 Antigravity 主窗口，并最后同步一次像素对齐
        if activateTarget {
            let apps = NSRunningApplication.runningApplications(withBundleIdentifier: activeConfig.targetBundleId)
            for app in apps {
                app.activate(options: [.activateAllWindows])
            }
        }
        if activeConfig.windowMode != "fullscreen",
           let live = TargetWindowTracker.captureAndRemember(bundleId: activeConfig.targetBundleId),
           let container = containerView {
            let nowFull = TargetWindowTracker.isEffectivelyFullscreen(live)
            applyWindowStyling(win: win, container: container, isFull: nowFull, radius: activeConfig.cornerRadius)
            win.setFrame(live, display: true, animate: false)
        }

        let settleDelay = fast ? 0.02 : 0.06
        let fadeDur = fast ? 0.14 : max(0.15, activeConfig.fadeOutSeconds)

        DispatchQueue.main.asyncAfter(deadline: .now() + settleDelay) { [weak self] in
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = fadeDur
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                win.animator().alphaValue = 0.0
            }, completionHandler: { [weak self] in
                guard let self = self else { return }
                win.orderOut(nil)
                if self.teardownOnDismiss {
                    self.tearDownWebView()
                } else {
                    // 回到 0% CPU 预热待机，下次冷启动依然 <16ms 瞬时亮窗开播
                    self.webView?.evaluateJavaScript(
                        "window.AntigravitySplash && window.AntigravitySplash.resetStandby();",
                        completionHandler: nil
                    )
                }
                self.isDismissing = false
                self.isActiveSession = false
                let cb = self.onFinished
                self.onFinished = nil
                cb?()
            })
        }
    }
}

// =============================================================================
// 后台守护应用代理：常驻预热 + 窗口几何记忆 + 仅拦截冷启动
// =============================================================================
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let controller = SplashOverlayController()
    private var lastTriggerTime: TimeInterval = 0
    private var isTestMode = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        isTestMode = CommandLine.arguments.contains("--test") || CommandLine.arguments.contains("--preview")

        let cfg = SplashConfig.loadOrCreate()

        // 启动时如果 Antigravity 已开着，立刻记录其窗口位置和大小
        _ = TargetWindowTracker.captureAndRemember(bundleId: cfg.targetBundleId)

        if isTestMode {
            controller.show(config: cfg, activateTargetOnFinish: false, teardownAfter: true) {
                NSApp.terminate(nil)
            }
            return
        }

        // 后台立刻预热隐藏 WKWebView，彻底消灭冷启动等待
        controller.prewarm(config: cfg)

        // 后台静默同步最新官方 Gemini 元素模型（不阻塞开屏首帧，同步完自动更新缓存）
        syncOfficialModelsInBackground()

        let wsCenter = NSWorkspace.shared.notificationCenter
        wsCenter.addObserver(
            self,
            selector: #selector(handleAppLaunch(_:)),
            name: NSWorkspace.willLaunchApplicationNotification,
            object: nil
        )
        wsCenter.addObserver(
            self,
            selector: #selector(handleAppLaunch(_:)),
            name: NSWorkspace.didLaunchApplicationNotification,
            object: nil
        )
        wsCenter.addObserver(
            self,
            selector: #selector(handleAppActivity(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )
        wsCenter.addObserver(
            self,
            selector: #selector(handleAppActivity(_:)),
            name: NSWorkspace.didDeactivateApplicationNotification,
            object: nil
        )

        NSLog("[AntigravitySplash] Daemon active (prewarmed, windowMode=%@), watching %@.", cfg.windowMode, cfg.targetBundleId)
    }

    private func syncOfficialModelsInBackground() {
        let syncScript = SplashConfig.configDir.appendingPathComponent("model-sync.mjs").path
        guard FileManager.default.fileExists(atPath: syncScript) else { return }
        let nodeCandidates = ["/opt/homebrew/bin/node", "/usr/local/bin/node", "/usr/bin/node"]
        guard let nodePath = nodeCandidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: nodePath)
            proc.arguments = [syncScript, "--quiet"]
            proc.standardOutput = Pipe()
            proc.standardError = Pipe()
            do {
                try proc.run()
                proc.waitUntilExit()
                if proc.terminationStatus == 0 {
                    DispatchQueue.main.async {
                        guard let self = self, !self.controller.isShowing else { return }
                        self.controller.prewarm(config: SplashConfig.loadOrCreate())
                    }
                }
            } catch {
                NSLog("[AntigravitySplash] Background model sync skipped: %@", error.localizedDescription)
            }
        }
    }

    @objc private func handleAppActivity(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
            return
        }
        let cfg = SplashConfig.loadOrCreate()
        guard app.bundleIdentifier == cfg.targetBundleId else { return }
        _ = TargetWindowTracker.captureAndRemember(bundleId: cfg.targetBundleId)
    }

    @objc private func handleAppLaunch(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
            return
        }
        let cfg = SplashConfig.loadOrCreate()
        guard app.bundleIdentifier == cfg.targetBundleId else { return }

        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastTriggerTime > 8.0, !controller.isShowing else { return }
        lastTriggerTime = now

        NSLog("[AntigravitySplash] Detected cold launch of %@ (%@)", cfg.targetBundleId, notification.name.rawValue)
        controller.show(config: cfg, activateTargetOnFinish: true, teardownAfter: false)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
