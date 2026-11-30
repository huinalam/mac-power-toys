import Carbon.HIToolbox
import CoreGraphics
import Testing
@testable import MacPowerToys

struct RightCommandTests {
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
