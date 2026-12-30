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
    private var statusItem: NSStatusItem!
    private var statusMenu: NSMenu?
    private var loginItem: NSMenuItem?
    private var shortcutItem: NSMenuItem!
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

    private func installStatusMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: L("超强截图"))
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: L("开始截图"), action: #selector(beginCapture), keyEquivalent: "")
        menu.addItem(.separator())
        shortcutItem = menu.addItem(withTitle: "", action: #selector(showShortcut), keyEquivalent: "")
        menu.addItem(withTitle: L("Translation Settings…"), action: #selector(showTranslationSettings), keyEquivalent: "")
        if #available(macOS 13, *) {
            loginItem = menu.addItem(withTitle: L("开机自动启动"), action: #selector(toggleLoginItem), keyEquivalent: "")
        }
        menu.addItem(withTitle: L("检查系统权限…"), action: #selector(checkPermissions), keyEquivalent: "")
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let versionItem = menu.addItem(withTitle: LF("版本 %@", version), action: nil, keyEquivalent: "")
        versionItem.isEnabled = false
        let updateItem = menu.addItem(withTitle: L("检查更新…"), action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: L("关于超强截图…"), action: #selector(showAbout), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: L("退出超强截图"), action: #selector(quit), keyEquivalent: "")
        for item in menu.items { item.target = self }
        updateItem.target = updaterController
        statusMenu = menu
        configureStatusMenuButton()
        updateShortcutTitle()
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
        updateShortcutTitle()
        if #available(macOS 13, *) { refreshLoginItem() }
    }

    @available(macOS 13, *)
    private func refreshLoginItem() {
        let action = LoginAction(status: SMAppService.mainApp.status)
        loginItem?.state = action == .disable ? .on : .off
        loginItem?.title = action == .requestApproval ? L("开机自动启动（需批准）…") : L("开机自动启动")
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

    private func updateShortcutTitle() {
        shortcutItem?.title = LF("设置快捷键…  %@", coordinator.shortcut.title)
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
