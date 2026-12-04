import SwiftUI

struct KeyboardSettings: View {
    @ObservedObject var controller: KoreanBacktick
    let store: AppStore

    var body: some View {
        Form {
            Section("키 변환") {
                Toggle("한글 입력 중 ₩ 키로 백틱 입력", isOn: Binding(
                    get: { controller.enabled }, set: controller.setEnabled))
                Toggle("오른쪽 ⌘를 한/영 전용 키로 사용", isOn: Binding(
                    get: { controller.rightCommandEnabled }, set: controller.setRightCommandEnabled))
                if controller.sourceUnavailable {
                    Text("시스템 설정 → 키보드 → 입력 소스에서 한국어와 영어 입력 소스를 확인하세요.").font(.caption)
                }
                if controller.needsPermission {
                    Button("키 변환 다시 시작", action: controller.start)
                }
            }
            PermissionSection(controller: store.windowSwitcher)
        }.formStyle(.grouped)
    }
}
