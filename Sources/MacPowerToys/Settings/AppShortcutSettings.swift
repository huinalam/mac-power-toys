import AppKit
import KeyboardShortcuts
import SwiftUI

struct AppShortcutSettings: View {
    @ObservedObject var store: AppStore

    @State private var profileSource: AppEntry?
    @State private var profileNames: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Label("앱 단축키", systemImage: "command.square.fill")
                        .font(.title2.bold())
                    Text("단축키 한 번으로 앱을 실행하거나 앞으로 가져오세요.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: { store.addApplications() }) {
                    Label("앱 추가", systemImage: "plus")
                }
                .keyboardShortcut("o")
            }
            .padding(24)

            Divider()
            if store.entries.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "app.badge.checkmark").font(.system(size: 44)).foregroundStyle(.secondary)
                    Text("자주 쓰는 앱부터 추가하세요").font(.headline)
                    Text("앱을 선택하고 단축키를 입력하면 바로 사용할 수 있습니다.")
                        .foregroundStyle(.secondary)
                    Button("앱 선택…", action: { store.addApplications() }).buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(store.shortcutGroups) { group in
                            if let app = group.app {
                                appRow(app)
                            } else {
                                Label("Google Chrome", systemImage: "globe")
                                    .font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 24).padding(.vertical, 10)
                            }
                            ForEach(group.profiles) { profile in
                                appRow(profile).padding(.leading, 38)
                            }
                            Divider().padding(.leading, 76)
                        }
                    }.padding(.vertical, 8)
                }
            }
        }
        .sheet(item: $profileSource) { chrome in
            VStack(alignment: .leading, spacing: 14) {
                Text("Chrome 프로필 추가").font(.headline)
                if Set(profileNames).count != profileNames.count {
                    Text("이름이 같은 프로필은 Chrome에서 이름을 구분한 뒤 추가하세요.").font(.caption)
                }
                ScrollView {
                    VStack(alignment: .leading) {
                        ForEach(Array(profileNames.enumerated()), id: \.offset) { _, name in
                            Button(name) {
                                store.addChromeProfile(name, to: chrome)
                                profileSource = nil
                            }
                            .disabled(store.entries.contains { $0.chromeProfile == name } || profileNames.filter { $0 == name }.count > 1)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                Button("닫기") { profileSource = nil }.keyboardShortcut(.cancelAction)
            }.padding(20).frame(width: 320, height: 280)
        }
    }

    private func appRow(_ entry: AppEntry) -> some View {
        HStack(spacing: 14) {
            if entry.chromeProfile != nil {
                Image(systemName: "person.crop.circle").font(.title2).foregroundStyle(.secondary)
                    .frame(width: 36)
            } else {
                Image(nsImage: NSWorkspace.shared.icon(forFile: store.resolvedURL(for: entry)?.path ?? entry.path))
                    .resizable().frame(width: 36, height: 36)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.chromeProfile ?? entry.name).font(.headline)
                if entry.bundleIdentifier == ChromeProfiles.bundleID, entry.chromeProfile == nil {
                    Button("프로필 추가…") {
                        Task {
                            guard let chrome = NSRunningApplication.runningApplications(withBundleIdentifier: ChromeProfiles.bundleID).first else {
                                store.message = "Chrome을 열고 다시 시도해주세요."
                                return
                            }
                            let pid = chrome.processIdentifier
                            do {
                                profileNames = try await Task.detached { try ChromeProfiles.names(pid: pid) }.value
                                profileSource = entry
                            } catch { store.message = error.localizedDescription }
                        }
                    }.font(.caption)
                }
                if let error = store.launchErrors[entry.id] {
                    Text(error).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                } else if entry.chromeProfile == nil {
                    Text(entry.bundleIdentifier).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 10)
            KeyboardShortcuts.Recorder(for: entry.shortcutName) { _ in
                store.shortcutChanged(for: entry)
            }
            .shortcutValidation { store.validate($0, for: entry) }
            .frame(width: 150)
            .accessibilityLabel("\(entry.name) 단축키")
            Toggle("활성화", isOn: Binding(
                get: { entry.isEnabled }, set: { store.setEnabled($0, for: entry) }
            )).labelsHidden().help("이 앱의 단축키 활성화")
            Button { store.launch(entry) } label: { Image(systemName: "play.fill") }
                .help("\(entry.name) 실행 또는 전환").accessibilityLabel("\(entry.name) 실행")
            Button(role: .destructive) { store.remove(entry) } label: { Image(systemName: "trash") }
                .help("목록에서 제거").accessibilityLabel("\(entry.name) 제거")
        }
        .padding(.horizontal, 24).padding(.vertical, entry.chromeProfile == nil ? 12 : 7)
    }
}
