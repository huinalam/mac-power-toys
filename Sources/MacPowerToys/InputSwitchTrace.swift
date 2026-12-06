import AppKit
import Carbon.HIToolbox

@MainActor
final class InputSwitchTrace {
    let pressedAt = Date()
    private let start = ProcessInfo.processInfo.systemUptime
    private var fields: [String: String] = [:]
    private var changes: [String] = []
    private var elapsed: String {
        String(Int((ProcessInfo.processInfo.systemUptime - start) * 1000))
    }

    init() {
        fields["frontmost"] = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "unknown"
        fields["secureInput"] = String(IsSecureEventInputEnabled())
    }

    func released() {
        fields["releaseMs"] = elapsed
    }

    func observeKey(_ event: CGEvent) {
        guard fields["nextKeyMs"] == nil,
              event.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskSecondaryFn]).isEmpty,
              event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else { return }
        // Only the main typing block. Never extract characters or store the key code.
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        guard (0...50).contains(code), code != kVK_Return, code != kVK_Tab else { return }
        fields["nextKeyMs"] = elapsed
        fields["nextLanguage"] = KoreanEnglishSources.currentLanguage() ?? "unknown"
        fields["nextSecureInput"] = String(IsSecureEventInputEnabled())
    }

    func sourceChanged() {
        guard changes.count < 6 else { return }
        let time = elapsed
        changes.append(time + ":" + (KoreanEnglishSources.currentLanguage() ?? "unknown"))
    }

    func sample() {
        fields["sampleMs"] = elapsed
        fields["actual"] = KoreanEnglishSources.currentLanguage() ?? "unknown"
    }

    func summary(_ result: KoreanEnglishSources.Attempt, reason: String) -> [String: String] {
        var record = fields
        record["method"] = result.usedF18 ? "F18" : "TIS"
        record["before"] = result.before ?? "unknown"
        record["target"] = result.target ?? "unknown"
        record["status"] = result.status.map(String.init) ?? "none"
        record["changes"] = changes.joined(separator: ",")
        record["end"] = reason
        record["endMs"] = elapsed
        record["endLanguage"] = KoreanEnglishSources.currentLanguage() ?? "unknown"
        record["outcome"] = result.outcome(actual: fields["actual"], superseded: fields["sampleMs"] == nil && reason == "nextPress")
        return record
    }
}
