import KeyboardShortcuts
import SwiftUI

struct ClipboardSettings: View {
    @ObservedObject var store: AppStore

    var body: some View {
        Form {
            Section {
                LabeledContent("클립보드 기록 보기") {
                    KeyboardShortcuts.Recorder(for: AppStore.clipboardShortcut)
                        .shortcutValidation { store.validate($0) }
                        .frame(width: 150)
                        .accessibilityLabel("클립보드 기록 보기 단축키")
                }
            }
            Section {
                LabeledContent("검색", value: "바로 입력 또는 ⌘F")
                LabeledContent("목록 이동", value: "↑ ↓")
                LabeledContent("이전 앱에 붙여넣기", value: "Enter")
                LabeledContent("미리보기", value: "Space")
                LabeledContent("고정하지 않은 항목 삭제", value: "Delete")
                LabeledContent("창 닫기", value: "Esc 또는 ⌘W")
            } header: {
                Text("기록 창에서")
            } footer: {
                Text("이전 앱에 자동으로 붙여넣으려면 손쉬운 사용 권한이 필요합니다.")
            }
            PermissionSection(controller: store.windowSwitcher)
        }.formStyle(.grouped)
    }
}
