import Carbon.HIToolbox
import CoreGraphics
import Foundation
import IOKit.hidsystem

struct RightCommandPress {
    private(set) var rightDown = false
    static let rightFlag = CGEventFlags(rawValue: UInt64(NX_DEVICERCMDKEYMASK))
    static let leftFlag = CGEventFlags(rawValue: UInt64(NX_DEVICELCMDKEYMASK))

    enum Action { case forward, consume, switchLanguage }

    mutating func apply(_ event: CGEvent, type: CGEventType) -> Action {
        let flags = event.flags
        let left = flags.contains(Self.leftFlag)
        let right = flags.contains(Self.rightFlag)
        if type == .flagsChanged, event.getIntegerValueField(.keyboardEventKeycode) == kVK_RightCommand {
            let down = right || (!left && flags.contains(.maskCommand))
            defer { rightDown = down }
            return down && !rightDown ? .switchLanguage : .consume
        }
        if right || rightDown {
            var forwarded = flags
            forwarded.remove(Self.rightFlag)
            if !left { forwarded.remove(.maskCommand) }
            if forwarded != flags { event.flags = forwarded }
        }
        return .forward
    }
}

enum F18Switch {
    static var configured: Bool {
        let shortcuts = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString,
                                                   "com.apple.symbolichotkeys" as CFString) as? [String: Any]
        return matches(shortcuts?["60"] as? [String: Any])
    }

    static func matches(_ shortcut: [String: Any]?) -> Bool {
        guard shortcut?["enabled"] as? Bool == true,
              let value = shortcut?["value"] as? [String: Any],
              let params = value["parameters"] as? [Int], params.count == 3,
              params[1] == kVK_F18 else { return false }
        return params[2] == 0 || params[2] == Int(CGEventFlags.maskSecondaryFn.rawValue)
    }

    static func post() -> Bool {
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_F18), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_F18), keyDown: false)
        else { return false }
        down.flags = .maskSecondaryFn
        up.flags = .maskSecondaryFn
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }
}

@MainActor
struct KoreanEnglishSources {
    private var preferred: [String: String] = [:]

    static func language(_ source: TISInputSource) -> String? {
        guard let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages) else { return nil }
        let languages = Unmanaged<CFArray>.fromOpaque(raw).takeUnretainedValue() as NSArray
        return (languages.firstObject as? String)?.components(separatedBy: "-").first
    }

    private func identifier(_ source: TISInputSource) -> String? {
        guard let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
        return Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
    }

    struct Attempt {
        let before: String?
        let target: String?
        let status: OSStatus?
        var usedF18 = false

        func outcome(actual: String?, superseded: Bool) -> String {
            guard let target else { return "noCurrentSource" }
            if !usedF18 {
                guard let status else { return "noTargetSource" }
                guard status == noErr else { return "rejected" }
            }
            if superseded { return "superseded" }
            guard let actual else { return "unknown" }
            return actual == target ? "matched" : "mismatch"
        }
    }

    static func currentLanguage() -> String? {
        guard let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return nil }
        return language(current)
    }

    mutating func toggle(preferF18: Bool) -> Attempt {
        guard let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
            return Attempt(before: nil, target: nil, status: nil)
        }
        let language = Self.language(current)
        if let language, let id = identifier(current) { preferred[language] = id }
        let target = language == "ko" ? "en" : "ko"
        if preferF18 && F18Switch.configured && F18Switch.post() {
            return Attempt(before: language, target: target, status: nil, usedF18: true)
        }
        let filter = [kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource as Any,
                      kTISPropertyInputSourceIsSelectCapable: true] as CFDictionary
        let available = TISCreateInputSourceList(filter, false).takeRetainedValue() as NSArray
        let sources = available.map { $0 as! TISInputSource }.filter { Self.language($0) == target }
        let choice = sources.first { identifier($0) == preferred[target] } ?? sources.first
        return Attempt(before: language, target: target, status: choice.map { TISSelectInputSource($0) })
    }
}
