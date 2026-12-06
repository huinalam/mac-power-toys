import Carbon.HIToolbox
import CoreGraphics
import Testing
@testable import MacPowerToys

struct RightCommandTests {
    @Test func f18RequiresEnabledUnmodifiedSystemShortcut() {
        func matches(_ code: Int, _ flags: CGEventFlags, enabled: Bool = true) -> Bool {
            F18Switch.matches(["enabled": enabled, "value": ["parameters": [65535, code, Int(flags.rawValue)]]])
        }
        #expect(matches(kVK_F18, .maskSecondaryFn))
        #expect(!matches(kVK_F18, .maskCommand))
        #expect(!matches(kVK_F18, [], enabled: false))
        #expect(!matches(kVK_Space, .maskControl))
        #expect(!F18Switch.matches(nil))
        let posted = KoreanEnglishSources.Attempt(before: "en", target: "ko", status: nil, usedF18: true)
        #expect(posted.outcome(actual: "en", superseded: false) == "mismatch")
    }

    @MainActor @Test func traceOnlySamplesFirstTypingKeyAndBoundsNotifications() throws {
        let trace = InputSwitchTrace()
        let attempt = KoreanEnglishSources.Attempt(before: "ko", target: "en", status: 0)
        trace.observeKey(try event(kVK_ANSI_C, .maskCommand))
        trace.observeKey(try event(kVK_Return, []))
        #expect(trace.summary(attempt, reason: "nextPress")["nextKeyMs"] == nil)
        trace.observeKey(try event(kVK_ANSI_A, []))
        let first = trace.summary(attempt, reason: "nextPress")
        #expect(first["nextKeyMs"] != nil)
        trace.observeKey(try event(kVK_ANSI_B, []))
        trace.released()
        for _ in 0..<10 { trace.sourceChanged() }
        let final = trace.summary(attempt, reason: "nextPress")
        #expect(final["nextKeyMs"] == first["nextKeyMs"])
        #expect(final["releaseMs"] != nil)
        #expect(final["changes"]?.split(separator: ",").count == 6)
        #expect(final["outcome"] == "superseded")
    }

    @Test func distinguishesSelectionErrorsFromDelayedSourceChanges() {
        typealias Attempt = KoreanEnglishSources.Attempt
        let success = Attempt(before: "ko", target: "en", status: 0)
        #expect(success.outcome(actual: "en", superseded: false) == "matched")
        #expect(success.outcome(actual: "ko", superseded: false) == "mismatch")
        #expect(success.outcome(actual: nil, superseded: true) == "superseded")
        let failed = Attempt(before: "ko", target: "en", status: -1)
        #expect(failed.outcome(actual: "ko", superseded: true) == "rejected")
        let missing = Attempt(before: "ko", target: "en", status: nil)
        #expect(missing.outcome(actual: "ko", superseded: false) == "noTargetSource")
    }

    private func event(_ code: Int, _ flags: CGEventFlags) throws -> CGEvent {
        let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true))
        event.flags = flags
        return event
    }

    @Test func switchesOnceOnPressAndRemovesOnlyRightCommand() throws {
        var key = RightCommandPress()
        let flags: CGEventFlags = [.maskCommand, RightCommandPress.rightFlag, .maskShift]
        let down = try event(kVK_RightCommand, flags)
        #expect(key.apply(down, type: .flagsChanged) == .switchLanguage)
        #expect(key.apply(down, type: .flagsChanged) == .consume)
        for type: CGEventType in [.keyDown, .keyUp, .leftMouseDown, .scrollWheel] {
            let next = try event(kVK_ANSI_C, flags)
            #expect(key.apply(next, type: type) == .forward)
            #expect(next.flags == .maskShift)
        }
        let up = try event(kVK_RightCommand, [])
        #expect(key.apply(up, type: .flagsChanged) == .consume)
        #expect(key.apply(down, type: .flagsChanged) == .switchLanguage)
    }

    @Test func leftCommandStillWorksAcrossRightRelease() throws {
        var key = RightCommandPress()
        let left: CGEventFlags = [.maskCommand, RightCommandPress.leftFlag]
        let both = left.union(RightCommandPress.rightFlag)
        let down = try event(kVK_RightCommand, both)
        #expect(key.apply(down, type: .flagsChanged) == .switchLanguage)
        let chord = try event(kVK_ANSI_C, both)
        #expect(key.apply(chord, type: .keyDown) == .forward)
        #expect(chord.flags == left)
        let up = try event(kVK_RightCommand, left)
        #expect(key.apply(up, type: .flagsChanged) == .consume)
        #expect(key.apply(chord, type: .keyDown) == .forward)
        #expect(chord.flags == left)
    }
}
