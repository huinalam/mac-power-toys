import AppKit
import ApplicationServices

enum ChromeProfiles {
    static let bundleID = "com.google.Chrome"

    enum Failure: LocalizedError {
        case permission, unavailable, missing, ambiguous
        var errorDescription: String? {
            switch self {
            case .permission: "Chrome 프로필을 선택하려면 시스템 설정에서 Mac Power Toys에 손쉬운 사용 권한을 허용하세요."
            case .unavailable: "Chrome의 프로필 메뉴를 읽지 못했습니다. 일반 Chrome 창을 연 뒤 다시 시도해주세요."
            case .missing: "Chrome에서 이 프로필을 찾을 수 없습니다. 이름이 바뀌었다면 프로필 항목을 다시 추가해주세요."
            case .ambiguous: "Chrome에 이름이 같은 프로필이 있습니다. Chrome에서 서로 다른 이름을 지정해주세요."
            }
        }
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value)
        return value as? [AXUIElement] ?? []
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return value as? String
    }

    // Chrome exposes the same action identifier in each menu language.
    private static func items(pid: pid_t) throws -> [(String, AXUIElement)] {
        guard AXIsProcessTrusted() else { throw Failure.permission }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        var bar: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXMenuBarAttribute as CFString, &bar) == .success,
              let bar, CFGetTypeID(bar) == AXUIElementGetTypeID() else { throw Failure.unavailable }
        for heading in children(bar as! AXUIElement) {
            guard let menu = children(heading).first else { continue }
            let profiles = children(menu).compactMap { item -> (String, AXUIElement)? in
                guard string(item, kAXIdentifierAttribute) == "switchToProfileFromMenu:",
                      let name = string(item, kAXTitleAttribute), !name.isEmpty else { return nil }
                return (name, item)
            }
            if !profiles.isEmpty { return profiles }
        }
        throw Failure.unavailable
    }

    static func names(pid: pid_t) throws -> [String] { try items(pid: pid).map { $0.0 } }

    @MainActor
    static func open(_ profile: String, running: NSRunningApplication?, url: URL?) async throws {
        guard AXIsProcessTrusted() else { throw Failure.permission }
        let app: NSRunningApplication
        if let running { app = running }
        else {
            guard let url else { throw CocoaError(.fileNoSuchFile) }
            app = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
        let pid = app.processIdentifier
        let coldStart = running == nil
        app.activate()
        try await Task.detached {
            for attempt in 0..<12 {
                do { try select(profile, pid: pid); return }
                catch Failure.unavailable where coldStart && attempt < 11 {
                    try await Task.sleep(for: .milliseconds(250))
                }
            }
        }.value
    }

    static func select(_ name: String, pid: pid_t) throws {
        let matches = try items(pid: pid).filter { $0.0 == name }
        guard let match = matches.first else { throw Failure.missing }
        guard matches.count == 1 else { throw Failure.ambiguous }
        guard AXUIElementPerformAction(match.1, kAXPressAction as CFString) == .success else {
            throw Failure.unavailable
        }
    }
}
