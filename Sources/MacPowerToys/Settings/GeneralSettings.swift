import ServiceManagement
import SwiftUI

struct GeneralSettings: View {
    @ObservedObject var store: AppStore
    @State private var markedAt: Date?

    var body: some View {
        Form {
            Section("시작 및 실행") {
                Toggle("로그인 시 실행", isOn: Binding(get: { store.loginEnabled }, set: store.setLoginEnabled))
                if store.loginNeedsApproval {
                    Button("시스템 설정에서 로그인 항목 승인") { SMAppService.openSystemSettingsLoginItems() }
                }
                Toggle("단축키 일시 정지", isOn: $store.isPaused)
            }
            PermissionSection(controller: store.windowSwitcher)
            Section("진단") {
                HStack {
                    Button("진단 로그 폴더 열기…") { NSWorkspace.shared.open(ActivationDiagnostics.directory) }
                    Button("메뉴 막대 문제 시점 기록") {
                        ActivationDiagnostics.shared.markIssue()
                        markedAt = Date()
                    }
                    if let markedAt { Text(markedAt, style: .time).foregroundStyle(.secondary) }
                }
            }
            Section("정보") {
                HStack {
                    Text("Mac Power Toys")
                    if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
                        Text(version).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Link("GitHub 저장소", destination: URL(string: "https://github.com/huinalam/mac-power-toys")!)
                }
            }
        }.formStyle(.grouped)
    }
}
