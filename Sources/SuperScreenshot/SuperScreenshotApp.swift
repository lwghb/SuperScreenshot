import AppKit
import Foundation
import Sparkle
import ServiceManagement

@available(macOS 13, *)
enum LoginAction {
    case enable, disable, requestApproval

    init(status: SMAppService.Status) {
        switch status {
        case .enabled: self = .disable
        case .requiresApproval: self = .requestApproval
        case .notRegistered, .notFound: self = .enable
        @unknown default: self = .requestApproval
        }
    }
}

@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let coordinator = CaptureCoordinator()
    private let launcher = QuickLauncher()
    private let deepSeek = DeepSeekWindow()
    private var statusItem: NSStatusItem!
    private var statusMenu: NSMenu?
    private var loginItem: NSMenuItem?
    private var launcherItem: NSMenuItem!
    private var captureItem: NSMenuItem!
    private var permissionItem: NSMenuItem!
    private var aboutWindowController: AboutWindowController?
    private var translationSettingsController: ScreenshotTranslationSettingsController?
    private let updaterController = SPUStandardUpdaterController(
        startingUpdater: true,
        updaterDelegate: nil,
        userDriverDelegate: nil
    )

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        launcher.canShow = { [weak self] in self?.coordinator.allowsLauncher == true }
        coordinator.prepareLauncherSnapshot = { [weak self] in self?.launcher.prepareForSnapshot() ?? [] }
        coordinator.didFreezeLauncher = { [weak self] in self?.launcher.hide() }
        launcher.captureRequested = { [weak self] in self?.coordinator.beginSelection() }
        coordinator.onImageCopied = { [weak self] in self?.launcher.didCopyScreenshot($0) }
        launcher.captureShortcut = { [weak self] in self?.coordinator.shortcut ?? .defaultShortcut }
        launcher.suspendCaptureKey = { [weak self] in self?.coordinator.suspendCaptureKey($0) }
        coordinator.launcherShortcut = { [weak self] in self?.launcher.customKey }
        coordinator.editingShortcutChanged = { [weak self] in self?.launcher.suspendShortcut($0) }
        launcher.askDeepSeek = { [weak self] in self?.deepSeek.show($0) }
        deepSeek.configure = { [weak self] in self?.showTranslationSettings() }
        launcher.start()
        installStatusMenu()
        coordinator.installHotKeyMonitor { [weak self] in
            guard let self else { return }
            if self.coordinator.isRecordingOrStarting {
                if #available(macOS 13.0, *) { self.coordinator.toggleScreenRecording() }
            } else {
                self.coordinator.beginSelection()
            }
            self.statusMenu?.cancelTrackingWithoutAnimation()
        }
        coordinator.onRecordingStateChanged = { [weak self] recording in
            self?.updateStatusItem(recording: recording)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        launcher.stop()
    }

    @objc private func openLauncher() { launcher.toggle() }

    private func installStatusMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: L("超强截图"))
        let items = Self.makeStatusMenu()
        let menu = items.menu
        menu.delegate = self
        for item in menu.items where !item.isSeparatorItem { item.target = self }
        items.update.target = updaterController
        launcherItem = items.launcher
        captureItem = items.capture
        permissionItem = items.permission
        loginItem = items.login
        statusMenu = menu
        configureStatusMenuButton()
    }

    static func makeStatusMenu() -> (menu: NSMenu, capture: NSMenuItem, launcher: NSMenuItem, permission: NSMenuItem,
                                     login: NSMenuItem?, update: NSMenuItem) {
        let menu = NSMenu()
        menu.minimumWidth = 220
        @discardableResult
        func add(_ title: String, _ symbol: String, _ action: Selector) -> NSMenuItem {
            let item = menu.addItem(withTitle: L(title), action: action, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))
            return item
        }

        let capture = add("开始截图", "viewfinder", #selector(beginCapture))
        let launcher = add("快捷启动", "magnifyingglass", #selector(openLauncher))
        menu.addItem(.separator())
        add("快捷键设置…", "keyboard", #selector(showShortcut))
        add("Translation Settings…", "character.bubble", #selector(showTranslationSettings))
        let permission = add("检查系统权限", "shield", #selector(checkPermissions))
        var login: NSMenuItem?
        if #available(macOS 13, *) {
            login = add("开机自动启动", "power", #selector(toggleLoginItem))
        }
        menu.addItem(.separator())
        let update = add("检查更新", "arrow.triangle.2.circlepath", #selector(SPUStandardUpdaterController.checkForUpdates(_:)))
        add("关于超强截图", "info.circle", #selector(showAbout))
        menu.addItem(.separator())
        add("退出超强截图", "rectangle.portrait.and.arrow.right", #selector(quit))
        return (menu, capture, launcher, permission, login, update)
    }

    private func updateStatusItem(recording: Bool) {
        guard let button = statusItem.button else { return }
        if recording {
            button.image = recordingStopImage()
            button.contentTintColor = nil
            button.toolTip = L("结束录屏")
            button.target = self
            button.action = #selector(stopRecordingFromStatusItem)
            button.sendAction(on: [.leftMouseUp])
            startRecordingIndicatorPulse()
        } else {
            button.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: L("超强截图"))
            button.contentTintColor = nil
            button.toolTip = L("超强截图")
            configureStatusMenuButton()
            button.layer?.removeAnimation(forKey: "recordingPulse")
            button.alphaValue = 1
        }
    }

    private func configureStatusMenuButton() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(openStatusMenu)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    @objc private func openStatusMenu() {
        guard let button = statusItem.button else { return }
        let bottom = button.isFlipped ? button.bounds.maxY : button.bounds.minY
        statusMenu?.popUp(positioning: nil, at: CGPoint(x: button.bounds.minX, y: bottom), in: button)
    }

    private func startRecordingIndicatorPulse() {
        guard let button = statusItem.button else { return }
        button.wantsLayer = true
        button.layer?.removeAnimation(forKey: "recordingPulse")
        button.alphaValue = 1
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = 1
        animation.toValue = 0.38
        animation.duration = 0.75
        animation.autoreverses = true
        animation.repeatCount = .infinity
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        button.layer?.add(animation, forKey: "recordingPulse")
    }

    private func recordingStopImage() -> NSImage {
        let image = NSImage(size: CGSize(width: 22, height: 22))
        image.lockFocus()
        let circle = NSRect(x: 1, y: 1, width: 20, height: 20)
        NSColor.systemRed.setFill()
        NSBezierPath(ovalIn: circle).fill()
        NSColor.white.withAlphaComponent(0.9).setStroke()
        let outline = NSBezierPath(ovalIn: circle.insetBy(dx: 0.75, dy: 0.75))
        outline.lineWidth = 1.5
        outline.stroke()
        NSColor.white.setFill()
        NSBezierPath(roundedRect: NSRect(x: 7, y: 7, width: 8, height: 8), xRadius: 1.5, yRadius: 1.5).fill()
        image.unlockFocus()
        image.isTemplate = false
        return image
    }

    func menuWillOpen(_ menu: NSMenu) {
        Self.updateCaptureItem(captureItem, shortcut: coordinator.shortcut)
        Self.updateLauncherItem(launcherItem, enabled: launcher.enabled)
        permissionItem.state = CGPreflightScreenCaptureAccess() ? .on : .off
        if #available(macOS 13, *) { refreshLoginItem() }
    }

    @available(macOS 13, *)
    private func refreshLoginItem() {
        let action = LoginAction(status: SMAppService.mainApp.status)
        loginItem?.state = action == .disable ? .on : .off
        loginItem?.title = action == .requestApproval ? L("开机自动启动（需批准）") : L("开机自动启动")
    }

    @available(macOS 13, *)
    @objc private func toggleLoginItem() {
        let service = SMAppService.mainApp
        defer { refreshLoginItem() }
        do {
            switch LoginAction(status: service.status) {
            case .disable: try service.unregister()
            case .enable: try service.register()
            case .requestApproval:
                SMAppService.openSystemSettingsLoginItems()
                return
            }
            if service.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = L("无法更改开机自动启动设置")
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: L("打开系统设置"))
            alert.addButton(withTitle: L("取消"))
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn {
                SMAppService.openSystemSettingsLoginItems()
            }
        }
    }

    static func updateLauncherItem(_ item: NSMenuItem, enabled: Bool) {
        item.state = enabled ? .on : .off
    }

    static func updateCaptureItem(_ item: NSMenuItem, shortcut: CaptureShortcut) {
        // AppKit uses control characters for special keys, not the recorder's display labels.
        let special: [UInt16: String] = [
            36: "\r", 48: "\t", 49: " ", 51: "\u{8}", 115: "\u{F729}", 116: "\u{F72C}",
            117: "\u{F728}", 119: "\u{F72B}", 121: "\u{F72D}", 123: "\u{F702}",
            124: "\u{F703}", 125: "\u{F701}", 126: "\u{F700}"
        ]
        let key = special[shortcut.keyCode] ?? shortcut.keyLabel.lowercased()
        let fits = key.utf16.count == 1
        item.title = fits ? L("开始截图") : L("开始截图") + "  " + shortcut.title
        item.keyEquivalent = fits ? key : ""
        item.keyEquivalentModifierMask = NSEvent.ModifierFlags(rawValue: shortcut.modifiersRaw)
    }

    @objc private func beginCapture() { coordinator.beginSelection() }
    @objc private func stopRecordingFromStatusItem() {
        if #available(macOS 13.0, *) { coordinator.toggleScreenRecording() }
    }
    @objc private func showTranslationSettings() {
        if translationSettingsController == nil {
            translationSettingsController = ScreenshotTranslationSettingsController()
        }
        translationSettingsController?.showWindow(nil)
    }

    @objc private func showShortcut() { coordinator.showShortcutSettings() }
    @objc private func checkPermissions() { coordinator.requestPermissions() }
    @objc private func showAbout() {
        if aboutWindowController == nil { aboutWindowController = AboutWindowController() }
        NSApp.activate(ignoringOtherApps: true)
        aboutWindowController?.showWindow(nil)
        aboutWindowController?.window?.makeKeyAndOrderFront(nil)
    }
    @objc private func quit() { NSApp.terminate(nil) }
}
