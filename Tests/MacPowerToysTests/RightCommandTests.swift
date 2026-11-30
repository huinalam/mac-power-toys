import Carbon.HIToolbox
import CoreGraphics
import Testing
@testable import MacPowerToys

struct RightCommandTests {
    @Test func releaseOfEarlierLetterDoesNotCancelTapButNewChordDoes() {
        var key = RightCommandPress()
        func feed(_ type: CGEventType, _ code: Int, _ flags: CGEventFlags) -> Bool {
            key.shouldSwitch(type: type, code: Int64(code), flags: flags)
        }
        #expect(!feed(.keyDown, kVK_ANSI_A, []))
        #expect(!feed(.flagsChanged, kVK_RightCommand, .maskCommand))
        #expect(!feed(.keyUp, kVK_ANSI_A, .maskCommand))
        #expect(feed(.flagsChanged, kVK_RightCommand, []))

        #expect(!feed(.flagsChanged, kVK_RightCommand, .maskCommand))
        #expect(!feed(.keyDown, kVK_ANSI_C, .maskCommand))
        #expect(!feed(.keyUp, kVK_ANSI_C, .maskCommand))
        #expect(!feed(.flagsChanged, kVK_RightCommand, []))
    }

    @Test func onlyStandaloneRightCommandReleaseSwitches() {
        var key = RightCommandPress()
        func right(_ flags: CGEventFlags) -> Bool {
            key.shouldSwitch(type: .flagsChanged, code: Int64(kVK_RightCommand), flags: flags)
        }
        #expect(!right([]))
        #expect(!right(.maskCommand))
        #expect(right([]))
        #expect(!right([]))
        for event: CGEventType in [.keyDown, .leftMouseDown, .flagsChanged, .scrollWheel] {
            #expect(!right(.maskCommand))
            let switched = key.shouldSwitch(type: event, code: 0, flags: .maskCommand)
            #expect(!switched)
            #expect(!right([]))
        }
        #expect(!right([.maskCommand, .maskShift]))
        #expect(!right([]))
    }
}
