import Carbon.HIToolbox
import CoreGraphics
import Testing
@testable import MacPowerToys

struct RightCommandTests {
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
