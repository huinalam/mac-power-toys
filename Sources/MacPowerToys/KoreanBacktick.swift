import AppKit
import Carbon.HIToolbox
import Combine

struct BacktickPress {
    private var converted = false
    static let modifiers: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate,
                                          .maskShift, .maskAlphaShift, .maskSecondaryFn]

    mutating func apply(_ event: CGEvent, type: CGEventType, korean: () -> Bool) {
        guard event.getIntegerValueField(.keyboardEventKeycode) == kVK_ANSI_Grave else { return }
        if type == .keyDown, event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
            converted = event.flags.intersection(Self.modifiers).isEmpty && korean()
        }
        if converted && event.flags.intersection(Self.modifiers).isEmpty {
            event.flags.insert(.maskAlternate)
        }
        if type == .keyUp { converted = false }
    }
}

@MainActor
final class KoreanBacktick: NSObject, ObservableObject {
    private let defaults: UserDefaults
    @Published private(set) var enabled: Bool
    @Published private(set) var needsPermission = false
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    @Published private(set) var rightCommandEnabled: Bool
    @Published private(set) var sourceUnavailable = false
    @Published var preferF18: Bool {
        didSet { defaults.set(preferF18, forKey: "rightCommand.preferF18") }
    }
    private var rightCommand = RightCommandPress()
    private var pending: (trace: InputSwitchTrace, result: KoreanEnglishSources.Attempt)?
    private var sampling: Task<Void, Never>?
    private let sourceNotification = Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)
    private var inputSources = KoreanEnglishSources()
    private var press = BacktickPress()

    init(defaults: UserDefaults) {
        self.defaults = defaults
        preferF18 = defaults.object(forKey: "rightCommand.preferF18") as? Bool ?? true
        rightCommandEnabled = defaults.bool(forKey: "rightCommand.toggleInputSource")
        enabled = defaults.bool(forKey: "koreanBacktick.enabled")
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        defaults.set(value, forKey: "koreanBacktick.enabled")
        press = BacktickPress()
        updateTap()
    }

    func setRightCommandEnabled(_ value: Bool) {
        finishTrace("settingChanged")
        rightCommandEnabled = value
        ActivationDiagnostics.shared.recordInput(value ? "enabled" : "disabled")
        defaults.set(value, forKey: "rightCommand.toggleInputSource")
        rightCommand = RightCommandPress()
        sourceUnavailable = false
        updateTap()
    }

    private func updateTap() {
        if enabled || rightCommandEnabled { start() } else { stop() }
    }

    func start() {
        guard enabled || rightCommandEnabled, tap == nil else { return }
        let observed: [CGEventType] = [.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown,
            .leftMouseUp, .rightMouseUp, .otherMouseUp, .leftMouseDragged, .rightMouseDragged,
            .otherMouseDragged, .mouseMoved, .scrollWheel]
        let mask = observed.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: .defaultTap, eventsOfInterest: CGEventMask(mask), callback: { _, type, event, context in
                if let context {
                    let forward = MainActor.assumeIsolated {
                        Unmanaged<KoreanBacktick>.fromOpaque(context).takeUnretainedValue().handle(type, event)
                    }
                    if !forward { return nil }
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            if rightCommandEnabled { ActivationDiagnostics.shared.recordInput("tapFailed") }
            needsPermission = true
            return
        }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(sourceChanged(_:)),
            name: sourceNotification, object: nil, suspensionBehavior: .deliverImmediately)
        tap = port
        source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        if rightCommandEnabled { recordTapState("tapStarted") }
        needsPermission = false
    }

    func stop() {
        finishTrace("stopped")
        DistributedNotificationCenter.default().removeObserver(self, name: sourceNotification, object: nil)
        if let tap { CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        rightCommand = RightCommandPress()
        source = nil
        tap = nil
        press = BacktickPress()
        needsPermission = false
    }

    func recordTapState(_ event: String) {
        ActivationDiagnostics.shared.recordInput(event, fields: [
            "enabled": String(rightCommandEnabled),
            "tapEnabled": String(tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false),
            "rightDown": String(rightCommand.rightDown),
            "trusted": String(AXIsProcessTrusted()),
            "secureInput": String(IsSecureEventInputEnabled())
        ])
    }

    @objc private func sourceChanged(_ notification: Notification) {
        pending?.trace.sourceChanged()
    }

    private func finishTrace(_ reason: String) {
        guard let pending else { return }
        sampling?.cancel()
        sampling = nil
        self.pending = nil
        let fields = pending.trace.summary(pending.result, reason: reason)
        ActivationDiagnostics.shared.recordInput("switch", fields: fields, at: pending.trace.pressedAt)
    }

    private func switchLanguage() {
        finishTrace("nextPress")
        let trace = InputSwitchTrace()
        let result = inputSources.toggle(preferF18: preferF18)
        pending = (trace, result)
        sourceUnavailable = !result.usedF18 && result.status != noErr

        // Keep the 250 ms check, then allow time for typing or a change back.
        sampling = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(250))
                trace.sample()
                try await Task.sleep(for: .milliseconds(1750))
                self?.finishTrace("timeout")
            } catch { return }
        }
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            finishTrace("tapInterrupted")
            rightCommand = RightCommandPress()
            press = BacktickPress()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            if rightCommandEnabled {
                recordTapState(type == .tapDisabledByTimeout ? "tapTimeout" : "tapInterrupted")
            }
            return true
        }
        if rightCommandEnabled {
            let wasDown = rightCommand.rightDown
            switch rightCommand.apply(event, type: type) {
            case .switchLanguage:
                switchLanguage()
                return false
            case .consume:
                if rightCommand.rightDown {
                    ActivationDiagnostics.shared.recordInput("duplicateDown")
                } else if !wasDown {
                    ActivationDiagnostics.shared.recordInput("unpairedRelease")
                } else {
                    pending?.trace.released()
                }
                return false
            case .forward:
                if type == .keyDown { pending?.trace.observeKey(event) }
            }
        }
        guard enabled, type == .keyDown || type == .keyUp else { return true }
        press.apply(event, type: type) {
            guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return false }
            return KoreanEnglishSources.language(source) == "ko"
        }
        return true
    }
}
