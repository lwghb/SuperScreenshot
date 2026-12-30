import AppKit
import Testing
@testable import SuperScreenshot

@MainActor
struct StatusMenuTests {
    @Test func groupsAndLabels() {
        let items = AppDelegate.makeStatusMenu()
        var titles = ["开始截图", "快捷启动", "", "快捷键设置…", "Translation Settings…", "检查系统权限"]
        if #available(macOS 13, *) { titles.append("开机自动启动") }
        titles += ["", "检查更新", "关于超强截图", "", "退出超强截图"]
        #expect(items.menu.items.map { $0.isSeparatorItem ? "" : $0.title } == titles.map { L($0) })
        #expect(items.menu.items.filter { !$0.isSeparatorItem }.allSatisfy { $0.image != nil && $0.action != nil })
    }

    @Test func launcherCheckmarkFollowsEnablement() {
        let items = AppDelegate.makeStatusMenu()
        #expect(items.launcher === items.menu.item(at: 1))
        #expect(items.launcher.state == .off)
        AppDelegate.updateLauncherItem(items.launcher, enabled: true)
        #expect(items.launcher.state == .on)
        AppDelegate.updateLauncherItem(items.launcher, enabled: false)
        #expect(items.launcher.state == .off)
    }

    @Test func captureShortcutFollowsSettings() {
        let items = AppDelegate.makeStatusMenu()
        AppDelegate.updateCaptureItem(items.capture, shortcut: .defaultShortcut)
        #expect(items.capture.keyEquivalent == "2")
        #expect(items.capture.keyEquivalentModifierMask == [.command, .shift])
        let space = CaptureShortcut(keyCode: 49, modifiersRaw: NSEvent.ModifierFlags.option.rawValue, keyLabel: "空格")
        AppDelegate.updateCaptureItem(items.capture, shortcut: space)
        #expect(items.capture.keyEquivalent == " ")
        #expect(items.capture.keyEquivalentModifierMask == .option)
    }
}
