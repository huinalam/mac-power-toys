import Carbon.HIToolbox
import CoreGraphics
import Testing
@testable import MacPowerToys

struct BacktickTests {
    private func key(_ code: Int, _ flags: CGEventFlags, down: Bool = true) throws -> CGEvent {
        let event = try #require(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: down))
        event.flags = flags
        return event
    }

    @Test func koreanBareGravePairsDownRepeatAndUp() throws {
        var press = BacktickPress()
        for (type, repeated) in [(CGEventType.keyDown, false), (.keyDown, true), (.keyUp, false)] {
            let event = try key(kVK_ANSI_Grave, [], down: type == .keyDown)
            event.setIntegerValueField(.keyboardEventAutorepeat, value: repeated ? 1 : 0)
            press.apply(event, type: type) { type == .keyDown && !repeated }
            #expect(event.flags == .maskAlternate)
            #expect(event.getIntegerValueField(.keyboardEventKeycode) == kVK_ANSI_Grave)
        }
    }

    @Test func englishOtherKeysAndModifiedKoreanKeepTheirFlags() throws {
        var press = BacktickPress()
        for (code, flags, korean): (Int, CGEventFlags, Bool) in [
            (kVK_ANSI_Grave, [], false), (kVK_ANSI_A, [], true),
            (kVK_ANSI_Grave, .maskCommand, true), (kVK_ANSI_Grave, .maskShift, true),
            (kVK_ANSI_Grave, .maskControl, true), (kVK_ANSI_Grave, .maskAlternate, true),
            (kVK_ANSI_Grave, .maskSecondaryFn, true), (kVK_ANSI_Grave, .maskAlphaShift, true),
            (kVK_ANSI_Grave, [.maskShift, .maskCommand], true)
        ] {
            for type in [CGEventType.keyDown, .keyUp] {
                let event = try key(code, flags, down: type == .keyDown)
                press.apply(event, type: type) { korean }
                #expect(event.flags == flags)
                #expect(event.getIntegerValueField(.keyboardEventKeycode) == code)
            }
        }
    }
}
