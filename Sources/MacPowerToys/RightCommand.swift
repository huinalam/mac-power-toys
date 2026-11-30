import Carbon.HIToolbox
import CoreGraphics
import Foundation
import IOKit.hidsystem

struct RightCommandPress {
    private var pending = false

    mutating func shouldSwitch(type: CGEventType, code: Int64, flags: CGEventFlags) -> Bool {
        // A key pressed before Command may be released during the tap.
        // A real Command chord has already cancelled pending on keyDown.
        if type == .keyUp { return false }
        guard type == .flagsChanged, code == kVK_RightCommand else {
            pending = false
            return false
        }
        if flags.contains(.maskCommand) {
            let otherModifiers: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskSecondaryFn]
            pending = flags.intersection(otherModifiers).isEmpty &&
                flags.rawValue & UInt64(NX_DEVICELCMDKEYMASK) == 0
            return false
        }
        defer { pending = false }
        return pending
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
