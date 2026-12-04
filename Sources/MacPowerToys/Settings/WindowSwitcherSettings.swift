import SwiftUI

struct WindowSwitcherSettings: View {
    @ObservedObject var controller: WindowSwitcherController
    let setEnabled: (Bool) -> Void

    var body: some View {
        Form {
            Section {
                Toggle("⌥Tab 창 전환기", isOn: Binding(get: { controller.enabled }, set: setEnabled))
            } footer: {
                Text("현재 화면에 열린 창을 앱 아이콘과 제목으로 구분합니다.")
            }
            Section("창 선택") {
                LabeledContent("다음 창", value: "⌥Tab")
                LabeledContent("이전 창", value: "⇧⌥Tab")
                LabeledContent("목록 이동", value: "방향키")
                LabeledContent("선택 확정", value: "Option 놓기 또는 Enter")
                LabeledContent("취소", value: "Esc")
            }
            PermissionSection(controller: controller)
        }.formStyle(.grouped)
    }
}
