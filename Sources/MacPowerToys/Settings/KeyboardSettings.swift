import SwiftUI

struct KeyboardSettings: View {
    @ObservedObject var controller: KoreanBacktick
    let store: AppStore
    @State private var markedAt: Date?

    var body: some View {
        Form {
            Section("키 변환") {
                Toggle("한글 입력 중 ₩ 키로 백틱 입력", isOn: Binding(
                    get: { controller.enabled }, set: controller.setEnabled))
                Toggle("오른쪽 ⌘를 한/영 전용 키로 사용", isOn: Binding(
                    get: { controller.rightCommandEnabled }, set: controller.setRightCommandEnabled))
                if controller.rightCommandEnabled {
                    Toggle("F18 시스템 단축키 우선 사용", isOn: $controller.preferF18)
                    Text("macOS의 ‘이전 입력 소스 선택’이 F18이면 해당 단축키를 사용합니다. 옵션을 끄거나 F18이 설정되지 않은 경우 입력 소스를 직접 전환합니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if controller.sourceUnavailable {
                    Text("시스템 설정 → 키보드 → 입력 소스에서 한국어와 영어 입력 소스를 확인하세요.").font(.caption)
                }
                if controller.needsPermission {
                    Button("키 변환 다시 시작", action: controller.start)
                }
            }
            PermissionSection(controller: store.windowSwitcher)
            Section {
                HStack {
                    Button("한/영 전환 문제 시점 기록") {
                        controller.recordTapState("userMarker")
                        markedAt = Date()
                    }
                    Button("진단 로그 폴더 열기…") { NSWorkspace.shared.open(ActivationDiagnostics.directory) }
                    if let markedAt { Text(markedAt, style: .time).foregroundStyle(.secondary) }
                }
            } header: {
                Text("한/영 전환 진단")
            } footer: {
                Text("전환이 안 되면 바로 시점을 기록하세요. 입력한 글자는 저장하지 않습니다. 로그는 최대 24시간, 256 KiB까지 보관합니다.")
            }
        }.formStyle(.grouped)
    }
}
