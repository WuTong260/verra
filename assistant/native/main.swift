import AppKit
import Foundation
import WebKit

private func detectInitialZh() -> Bool {
    if let env = ProcessInfo.processInfo.environment["VERRA_LANG"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        if env.hasPrefix("zh") { return true }
        if env.hasPrefix("en") { return false }
    }
    if let first = Locale.preferredLanguages.first?.lowercased() {
        return first.hasPrefix("zh")
    }
    return false
}

@MainActor
final class SetupAssistantApp: NSObject, NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    private var window: NSWindow!
    private var webView: WKWebView!
    private var backendProcess: Process?
    private var backendStdinPipe: Pipe?
    private var backendLoaded = false
    private var isAlwaysOnTop = false
    private var isZh = detectInitialZh()
    private var pinButton: NSButton?
    private var pinMenuItem: NSMenuItem?

    private func tr(_ zh: String, _ en: String) -> String {
        isZh ? zh : en
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        setupWindow()
        showLoadingHTML(tr("正在准备澄镜安装助手…", "Preparing Verra Setup Assistant…"))
        startBackend()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        bringWindowToFront()
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if window != nil && !window.isVisible {
            bringWindowToFront()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopBackend()
    }

    func windowWillClose(_ notification: Notification) {
        stopBackend()
    }

    private func bringWindowToFront() {
        guard let window else { return }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func toggleAlwaysOnTop(_ sender: Any?) {
        isAlwaysOnTop.toggle()
        window.level = isAlwaysOnTop ? .floating : .normal
        updatePinUI()
    }

    private func updatePinUI() {
        pinButton?.title = isAlwaysOnTop ? tr("已置顶", "Pinned") : tr("保持置顶", "Keep on Top")
        pinButton?.toolTip = tr(
            "开启后窗口保持在浏览器和系统设置上方，方便对照操作 (⌘T)",
            "Keep this window above your browser and System Settings while following steps (⌘T)"
        )
        pinButton?.sizeToFit()
        if let btn = pinButton, let container = btn.superview {
            container.frame.size.width = btn.frame.width + 20
            btn.frame.origin = NSPoint(x: 8, y: (container.frame.height - btn.frame.height) / 2)
        }
        pinButton?.state = isAlwaysOnTop ? .on : .off
        pinButton?.contentTintColor = isAlwaysOnTop ? NSColor.controlAccentColor : NSColor.secondaryLabelColor
        pinMenuItem?.title = tr("保持窗口置顶", "Keep Window on Top")
        pinMenuItem?.state = isAlwaysOnTop ? .on : .off
        window?.title = tr("澄镜安装助手", "Verra Setup Assistant")
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App menu
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: tr("关于澄镜安装助手", "About Verra Setup Assistant"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: tr("退出澄镜安装助手", "Quit Verra Setup Assistant"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // Edit menu (enables Cmd+C/V/X/A in WKWebView inputs)
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: tr("编辑", "Edit"))
        editMenu.addItem(withTitle: tr("撤销", "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: tr("重做", "Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: tr("剪切", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: tr("拷贝", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: tr("粘贴", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: tr("全选", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        // Window menu
        let winItem = NSMenuItem()
        let winMenu = NSMenu(title: tr("窗口", "Window"))
        let pinItem = NSMenuItem(title: tr("保持窗口置顶", "Keep Window on Top"), action: #selector(toggleAlwaysOnTop(_:)), keyEquivalent: "t")
        pinItem.target = self
        winMenu.addItem(pinItem)
        pinMenuItem = pinItem
        winMenu.addItem(NSMenuItem.separator())
        winMenu.addItem(withTitle: tr("最小化", "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        winMenu.addItem(withTitle: tr("关闭窗口", "Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        winItem.submenu = winMenu
        mainMenu.addItem(winItem)

        NSApp.mainMenu = mainMenu
    }

    private func setupWindow() {
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "verraCopy")
        config.userContentController.add(self, name: "verraClose")
        config.userContentController.add(self, name: "verraLang")

        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.setValue(false, forKey: "drawsBackground")

        let rect = NSRect(x: 0, y: 0, width: 920, height: 640)
        window = NSWindow(
            contentRect: rect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = tr("澄镜安装助手", "Verra Setup Assistant")
        window.isMovable = true
        window.isRestorable = false
        window.collectionBehavior = [.moveToActiveSpace]
        window.minSize = NSSize(width: 860, height: 580)
        window.contentView = webView
        window.delegate = self

        // Native titlebar right-side "Always on top" toggle button
        let accessory = NSTitlebarAccessoryViewController()
        accessory.layoutAttribute = .trailing
        let btn = NSButton(title: tr("保持置顶", "Keep on Top"), target: self, action: #selector(toggleAlwaysOnTop(_:)))
        btn.bezelStyle = .inline
        btn.setButtonType(.pushOnPushOff)
        btn.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        btn.sizeToFit()
        let container = NSView(frame: NSRect(x: 0, y: 0, width: btn.frame.width + 20, height: 28))
        btn.frame.origin = NSPoint(x: 8, y: (container.frame.height - btn.frame.height) / 2)
        container.addSubview(btn)
        accessory.view = container
        window.addTitlebarAccessoryViewController(accessory)
        pinButton = btn
        updatePinUI()

        window.center()
        bringWindowToFront()
    }

    private func showLoadingHTML(_ message: String, isError: Bool = false) {
        let escaped = message
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        let accent = isError ? "#dc2626" : "#0284c7"
        let spinner = isError ? "" : "<div class=\"spin\"></div>"
        let langAttr = isZh ? "zh-CN" : "en"
        let mark = isZh ? "澄" : "V"
        let heading = tr("澄镜 Verra 安装助手", "Verra Setup Assistant")
        let html = """
        <!doctype html>
        <html lang="\(langAttr)"><head><meta charset="utf-8"><style>
        body {
          margin: 0; height: 100vh; display: grid; place-items: center;
          font-family: -apple-system, BlinkMacSystemFont, "PingFang SC", sans-serif;
          background: #f4f7fb; color: #0f172a;
        }
        @media (prefers-color-scheme: dark) {
          body { background: #0b1120; color: #f1f5f9; }
          .box { background: #111827; border-color: #273549; }
        }
        .box {
          width: 440px; max-width: 88vw; padding: 32px; border-radius: 16px;
          background: #fff; border: 1px solid #e2e8f0; text-align: center;
          box-shadow: 0 12px 32px rgba(15,23,42,0.08);
        }
        .logo {
          width: 56px; height: 56px; margin: 0 auto 16px; border-radius: 16px;
          background: linear-gradient(135deg, #0ea5e9, #2563eb);
          color: #fff; font-size: 26px; font-weight: 700; display: grid; place-items: center;
        }
        .spin {
          width: 24px; height: 24px; margin: 16px auto 12px;
          border: 3px solid rgba(2,132,199,0.2); border-top-color: \(accent);
          border-radius: 50%; animation: r 0.8s linear infinite;
        }
        @keyframes r { to { transform: rotate(360deg); } }
        p { margin: 8px 0 0; font-size: 14px; color: \(isError ? "#dc2626" : "#64748b"); line-height: 1.6; }
        </style></head><body><div class="box">
          <div class="logo">\(mark)</div>
          <h2 style="margin:0;font-size:19px;">\(heading)</h2>
          \(spinner)
          <p id="status">\(escaped)</p>
        </div></body></html>
        """
        webView.loadHTMLString(html, baseURL: nil)
    }

    private func resolveLauncherScript() -> URL? {
        let fm = FileManager.default
        let bundleDir = Bundle.main.bundleURL.deletingLastPathComponent()
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("assistant/打开安装助手.command"),
            bundleDir.appendingPathComponent("assistant/打开安装助手.command"),
            bundleDir.deletingLastPathComponent().appendingPathComponent("assistant/打开安装助手.command"),
        ].compactMap { $0 }

        for url in candidates {
            if fm.fileExists(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    private func forwardedArgs() -> [String] {
        let raw = Array(CommandLine.arguments.dropFirst())
        var out: [String] = ["--no-open", "--exit-on-stdin-eof"]
        var i = 0
        while i < raw.count {
            let a = raw[i]
            if a.hasPrefix("-psn_") || a == "-NSDocumentRevisionsDebugMode" {
                i += 1
                continue
            }
            if a == "--no-open" {
                i += 1
                continue
            }
            out.append(a)
            i += 1
        }
        return out
    }

    private func startBackend() {
        guard let launcher = resolveLauncherScript() else {
            showLoadingHTML(
                tr(
                    "未找到安装助手运行文件（assistant/打开安装助手.command），请确认保持发行包完整解压后再打开。",
                    "Assistant launcher not found (assistant/打开安装助手.command). Please extract the entire release bundle before opening."
                ),
                isError: true
            )
            return
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
        proc.arguments = [launcher.path] + forwardedArgs()

        var env = ProcessInfo.processInfo.environment
        let extraPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        if let existing = env["PATH"], !existing.isEmpty {
            env["PATH"] = existing + ":" + extraPath
        } else {
            env["PATH"] = extraPath
        }
        env["VERRA_LANG"] = isZh ? "zh" : "en"
        proc.environment = env

        let pipe = Pipe()
        let stdinPipe = Pipe()
        proc.standardInput = stdinPipe
        proc.standardOutput = pipe
        proc.standardError = pipe
        backendStdinPipe = stdinPipe

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            let lines = chunk.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            Task { @MainActor [weak self] in
                guard let self else { return }
                for line in lines {
                    if let range = line.range(of: "VERRA_ASSISTANT_URL=") {
                        let urlStr = String(line[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                        let sep = urlStr.contains("?") ? "&" : "?"
                        let fullUrlStr = "\(urlStr)\(sep)syslang=\(self.isZh ? "zh" : "en")"
                        if let url = URL(string: fullUrlStr), !self.backendLoaded {
                            self.backendLoaded = true
                            self.webView.load(URLRequest(url: url))
                        }
                    } else if !self.backendLoaded {
                        let clean = line.replacingOccurrences(of: ">>> ", with: "")
                        self.showLoadingHTML(clean)
                    }
                }
            }
        }

        proc.terminationHandler = { [weak self] terminated in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if !self.backendLoaded && terminated.terminationStatus != 0 {
                    self.showLoadingHTML(
                        self.tr(
                            "启动本地向导失败（退出码 \(terminated.terminationStatus)），请检查网络连接后重试。",
                            "Failed to start Setup Assistant (exit code \(terminated.terminationStatus)). Please check your network and retry."
                        ),
                        isError: true
                    )
                }
            }
        }

        do {
            try proc.run()
            backendProcess = proc
        } catch {
            showLoadingHTML(
                tr("无法启动助手后台：\(error.localizedDescription)", "Could not start assistant backend: \(error.localizedDescription)"),
                isError: true
            )
        }
    }

    private func stopBackend() {
        backendStdinPipe?.fileHandleForWriting.closeFile()
        backendStdinPipe = nil
        guard let proc = backendProcess else { return }
        backendProcess = nil
        if proc.isRunning {
            proc.terminate()
        }
    }

    // MARK: - WKNavigationDelegate & WKUIDelegate

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        if let url = navigationAction.request.url, let scheme = url.scheme?.lowercased() {
            if scheme == "http" || scheme == "https" {
                let host = (url.host ?? "").lowercased()
                if host != "127.0.0.1" && host != "localhost" {
                    NSWorkspace.shared.open(url)
                    decisionHandler(.cancel)
                    return
                }
            }
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            NSWorkspace.shared.open(url)
        }
        return nil
    }

    // MARK: - WKScriptMessageHandler (native bridge)

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == "verraCopy", let text = message.body as? String {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        } else if message.name == "verraClose" {
            window.close()
        } else if message.name == "verraLang", let lang = message.body as? String {
            isZh = lang.lowercased().hasPrefix("zh")
            setupMainMenu()
            updatePinUI()
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let delegate = SetupAssistantApp()
    app.delegate = delegate
    app.run()
}
