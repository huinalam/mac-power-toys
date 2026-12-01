import Carbon.HIToolbox
import CoreGraphics
import Foundation
import IOKit.hidsystem

struct RightCommandPress {
    private var rightDown = false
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

    mutating func toggle() -> Bool {
        guard let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return false }
        let language = Self.language(current)
        if let language, let id = identifier(current) { preferred[language] = id }
        let target = language == "ko" ? "en" : "ko"
        let filter = [kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource as Any,
                      kTISPropertyInputSourceIsSelectCapable: true] as CFDictionary
        let available = TISCreateInputSourceList(filter, false).takeRetainedValue() as NSArray
        let sources = available.map { $0 as! TISInputSource }.filter { Self.language($0) == target }
        let choice = sources.first { identifier($0) == preferred[target] } ?? sources.first
        guard let choice else { return false }
        return TISSelectInputSource(choice) == noErr
    }
}
