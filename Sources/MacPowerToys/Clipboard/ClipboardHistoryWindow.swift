import AppKit
import Carbon.HIToolbox
import Quartz

final class ClipboardHistoryWindow: NSPanel {
    private var closeShortcut: Any?

    override var canBecomeKey: Bool { true }

    func present() {
        if isMiniaturized { deminiaturize(nil) }
        if NSApp.isHidden { NSApp.unhide(nil) }
        level = .floating
        orderFrontRegardless()
        makeKeyAndOrderFront(nil)
    }

    override func close() {
        super.close()
        // Keep the window for reopening, but release history rows and their images.
        contentView = nil
    }

    override func becomeKey() {
        super.becomeKey()
        guard closeShortcut == nil else { return }
        closeShortcut = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isKeyWindow, event.window === self,
                  Self.isCloseShortcut(event) else { return event }
            if event.keyCode == kVK_Escape, QLPreviewPanel.sharedPreviewPanelExists(),
               QLPreviewPanel.shared()?.isVisible == true { return event }
            self.performClose(nil)
            return nil
        }
    }

    override func resignKey() {
        if let closeShortcut { NSEvent.removeMonitor(closeShortcut) }
        closeShortcut = nil
        super.resignKey()
        level = .normal
    }

    static func isCloseShortcut(_ event: NSEvent) -> Bool {
        let modifiers: NSEvent.ModifierFlags = [.command, .control, .option, .shift]
        let pressed = event.modifierFlags.intersection(modifiers)
        if event.keyCode == kVK_Escape { return pressed.isEmpty }
        guard pressed == .command else { return false }
        let key = event.characters(byApplyingModifiers: .command)?.lowercased()
        if key == "w" { return true }
        // Some input sources report a composed character even with Command held.
        return event.keyCode == 13 && (key?.utf8.allSatisfy { $0 < 128 } != true)
    }
}
