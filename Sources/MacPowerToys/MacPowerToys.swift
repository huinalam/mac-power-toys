import AppKit
import Combine
import KeyboardShortcuts
import SwiftUI

@main
struct MacPowerToys {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = AppStore()
    private let clipboard = ClipboardHistory()
    private var pasteTarget: NSRunningApplication?
    private let pasteWindowAccess = WindowAccess()
    private var previousWindow: Task<String?, Never>?
    private var pasteRequest: UUID?
    private var clipboardWindow: ClipboardHistoryWindow?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var subscription: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "command.square", accessibilityDescription: "Mac Power Toys")
        item.button?.toolTip = "Mac Power Toys"
        statusItem = item
        ActivationDiagnostics.shared.statusItemVisible = { [weak self] in self?.statusItem?.isVisible ?? false }
        ActivationDiagnostics.shared.start()
        store.windowSwitcher.onMessage = { [weak self] message in
            self?.store.message = message
            self?.showSettings()
        }
        store.koreanBacktick.start()
        store.windowSwitcher.start()
        clipboard.start()
        KeyboardShortcuts.onKeyDown(for: AppStore.clipboardShortcut) { [weak self] in
            guard let self, !self.store.isPaused else { return }
            self.store.windowSwitcher.cancel()
            self.showClipboard()
        }
        updateMenu()
        subscription = store.objectWillChange.sink { [weak self] _ in
            Task { @MainActor in self?.updateMenu() }
        }
        if !UserDefaults.standard.bool(forKey: "hasLaunched") {
            showSettings()
            UserDefaults.standard.set(true, forKey: "hasLaunched")
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func updateMenu() {
        let menu = NSMenu()
        let title = NSMenuItem(title: "Mac Power Toys", action: nil, keyEquivalent: "")
        menu.addItem(title)
        menu.addItem(.separator())
        menu.addItem(item("클립보드 기록…", action: #selector(showClipboard)))
        menu.addItem(item("앱 단축키 설정…", action: #selector(showSettings), key: ","))
        let pause = item("단축키 일시 정지", action: #selector(togglePause))
        pause.state = store.isPaused ? .on : .off
        menu.addItem(pause)
        if !store.launchErrors.isEmpty {
            menu.addItem(item("앱 실행 오류 확인…", action: #selector(showSettings)))
        }
        menu.addItem(.separator())
        menu.addItem(item("메뉴 막대 문제 시점 기록", action: #selector(markIssue)))
        menu.addItem(item("진단 로그 폴더 열기…", action: #selector(openDiagnostics)))
        menu.addItem(.separator())
        menu.addItem(item("Mac Power Toys 종료", action: #selector(quit), key: "q"))
        statusItem?.menu = menu
    }

    private func item(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func showClipboard() {
        // Let the status menu finish tracking before asking for keyboard focus.
        DispatchQueue.main.async { [weak self] in self?.presentClipboard() }
    }

    private func presentClipboard() {
        pasteTarget = NSWorkspace.shared.frontmostApplication
        previousWindow = pasteTarget.map { app in
            Task { await pasteWindowAccess.focusedID(pid: app.processIdentifier) }
        }
        pasteRequest = nil
        let window = clipboardWindow ?? ClipboardHistoryWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 460),
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
        if clipboardWindow == nil {
            window.isReleasedWhenClosed = false
            window.isFloatingPanel = true
            window.becomesKeyOnlyIfNeeded = false
            window.hidesOnDeactivate = false
            window.title = "클립보드 기록"
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            window.center()
            clipboardWindow = window
        }
        window.contentView = NSHostingView(rootView: ClipboardHistoryView(history: clipboard, paste: { [weak self] in self?.paste($0) }))
        window.present()
    }

    private func paste(_ entry: ClipboardEntry) {
        guard pasteRequest == nil, let window = clipboardWindow else { return }
        guard !entry.omitted else {
            clipboard.issue = "원본이 보관되지 않아 붙여넣을 수 없습니다."
            return
        }
        let request = UUID()
        pasteRequest = request
        let target = pasteTarget
        let originalWindow = previousWindow
        Task {
            defer { if pasteRequest == request { pasteRequest = nil } }
            do {
                let change = try await clipboard.restore(entry)
                guard pasteRequest == request, window.isKeyWindow, window.isVisible else { return }
                guard let target, !target.isTerminated,
                      target == NSWorkspace.shared.frontmostApplication else {
                    clipboard.issue = "클립보드에 복사했습니다. 붙여넣을 창에서 ⌘V를 누르세요."
                    return
                }
                guard CGPreflightPostEventAccess() else {
                    clipboard.issue = "클립보드에 복사했습니다. 자동 붙여넣기를 사용하려면 시스템 설정에서 손쉬운 사용 권한을 허용하세요."
                    return
                }
                let expectedWindow = await originalWindow?.value
                if let expectedWindow,
                   await pasteWindowAccess.focusedID(pid: target.processIdentifier) != expectedWindow {
                    clipboard.issue = "이전에 사용하던 창이 바뀌었습니다. 원하는 창에서 ⌘V를 누르세요."
                    return
                }
                guard pasteRequest == request, window.isKeyWindow else { return }
                clipboard.issue = nil
                window.performClose(nil)
                // Give the nonactivating panel time to return keyboard focus.
                try await Task.sleep(for: .milliseconds(80))
                if let expectedWindow,
                   await pasteWindowAccess.focusedID(pid: target.processIdentifier) != expectedWindow { return }
                guard pasteRequest == request, !window.isVisible, !target.isTerminated,
                      target == NSWorkspace.shared.frontmostApplication,
                      NSPasteboard.general.changeCount == change,
                      let down = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: true),
                      let up = CGEvent(keyboardEventSource: nil, virtualKey: 9, keyDown: false) else { return }
                down.flags = .maskCommand
                up.flags = .maskCommand
                down.postToPid(target.processIdentifier)
                up.postToPid(target.processIdentifier)
            } catch { clipboard.issue = error.localizedDescription }
        }
    }

    @objc private func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 780, height: 520),
                styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
            )
            window.title = "Mac Power Toys — 앱 바로 전환"
            window.contentView = NSHostingView(rootView: SettingsView(store: store))
            window.isReleasedWhenClosed = false
            window.setFrameAutosaveName("AppShortcutsSettings")
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        KeyboardShortcuts.removeHandler(for: AppStore.clipboardShortcut)
        clipboard.stop()
        store.koreanBacktick.stop()
        store.windowSwitcher.stop()
        ActivationDiagnostics.shared.stop()
    }

    @objc private func markIssue() { ActivationDiagnostics.shared.markIssue() }
    @objc private func openDiagnostics() { NSWorkspace.shared.open(ActivationDiagnostics.directory) }

    @objc private func togglePause() { store.isPaused.toggle() }
    @objc private func quit() { NSApp.terminate(nil) }
}
