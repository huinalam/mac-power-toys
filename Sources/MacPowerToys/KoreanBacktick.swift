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
final class KoreanBacktick: ObservableObject {
    private let defaults: UserDefaults
    @Published private(set) var enabled: Bool
    @Published private(set) var needsPermission = false
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    @Published private(set) var rightCommandEnabled: Bool
    @Published private(set) var sourceUnavailable = false
    private var rightCommand = RightCommandPress()
    private var inputSources = KoreanEnglishSources()
    private var press = BacktickPress()

    init(defaults: UserDefaults) {
        self.defaults = defaults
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
        rightCommandEnabled = value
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
            needsPermission = true
            return
        }
        tap = port
        source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        needsPermission = false
    }

    func stop() {
        if let tap { CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        rightCommand = RightCommandPress()
        source = nil
        tap = nil
        press = BacktickPress()
        needsPermission = false
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            rightCommand = RightCommandPress()
            press = BacktickPress()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return true
        }
        if rightCommandEnabled {
            switch rightCommand.apply(event, type: type) {
            case .switchLanguage:
                sourceUnavailable = !inputSources.toggle()
                return false
            case .consume: return false
            case .forward: break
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
