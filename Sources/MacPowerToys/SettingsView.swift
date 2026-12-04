import SwiftUI

enum SettingsTab: String {
    case apps, windows, clipboard, keyboard, general
}

struct SettingsView: View {
    @ObservedObject var store: AppStore

    var body: some View {
        VStack(spacing: 0) {
            if store.isPaused {
                Label("단축키 일시 정지 중", systemImage: "pause.circle.fill")
                    .foregroundStyle(.orange).padding(.top, 8)
            }
            TabView(selection: $store.settingsTab) {
                AppShortcutSettings(store: store)
                    .tabItem { Label("앱 단축키", systemImage: "command.square") }.tag(SettingsTab.apps)
                WindowSwitcherSettings(controller: store.windowSwitcher, setEnabled: store.setWindowSwitcherEnabled)
                    .tabItem { Label("창 전환", systemImage: "macwindow.on.rectangle") }.tag(SettingsTab.windows)
                ClipboardSettings(store: store)
                    .tabItem { Label("클립보드", systemImage: "clipboard") }.tag(SettingsTab.clipboard)
                KeyboardSettings(controller: store.koreanBacktick, store: store)
                    .tabItem { Label("키보드", systemImage: "keyboard") }.tag(SettingsTab.keyboard)
                GeneralSettings(store: store)
                    .tabItem { Label("일반", systemImage: "gearshape") }.tag(SettingsTab.general)
            }.padding(14)
        }
        .frame(minWidth: 680, minHeight: 440)
        .alert("확인이 필요합니다", isPresented: Binding(
            get: { store.message != nil }, set: { if !$0 { store.message = nil } }
        )) {
            Button("확인") { store.message = nil }
        } message: { Text(store.message ?? "") }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            store.koreanBacktick.start()
            store.refreshLoginStatus()
            store.windowSwitcher.refreshPermission()
        }
    }
}

struct PermissionSection: View {
    @ObservedObject var controller: WindowSwitcherController

    var body: some View {
        Section("손쉬운 사용") {
            HStack {
                Label(controller.trusted ? "권한 허용됨" : "권한 필요",
                      systemImage: controller.trusted ? "checkmark.circle" : "exclamationmark.circle")
                Spacer()
                if !controller.trusted {
                    Button("권한 요청", action: controller.requestPermission)
                    Button("다시 확인", action: controller.refreshPermission)
                }
                Button("시스템 설정", action: controller.openPermissionSettings)
            }
        }
    }
}
