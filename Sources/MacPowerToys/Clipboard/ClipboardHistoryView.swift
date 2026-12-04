import AppKit
import ImageIO
import QuickLook
import SwiftUI

actor ClipboardThumbnails {
    static let shared = ClipboardThumbnails()
    private let cache = NSCache<NSURL, CGImage>()
    private let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .global())
    init() {
        cache.totalCostLimit = 32 * 1024 * 1024
        pressure.setEventHandler { [weak cache] in cache?.removeAllObjects() }
        pressure.resume()
    }

    func thumbnail(_ url: URL) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        if let image = cache.object(forKey: url as NSURL) { return image }
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 144,
                kCGImageSourceCreateThumbnailWithTransform: true
              ] as CFDictionary) else { return nil }
        cache.setObject(image, forKey: url as NSURL, cost: image.bytesPerRow * image.height)
        return image
    }
}

@MainActor
final class ClipboardHistory: ObservableObject {
    let directory = URL.applicationSupportDirectory.appending(path: "MacPowerToys/Clipboard")
    @Published var entries: [ClipboardEntry] = []
    @Published var issue: String?
    private var monitor: Task<Void, Never>?

    private lazy var worker = ClipboardCapture(directory: directory, initialChange: NSPasteboard.general.changeCount)

    func delete(_ id: UUID) {
        Task {
            do { entries = try await worker.delete(id) }
            catch { issue = error.localizedDescription }
        }
    }

    func togglePin(_ id: UUID) {
        Task {
            do { entries = try await worker.togglePin(id) }
            catch { issue = error.localizedDescription }
        }
    }

    func restore(_ entry: ClipboardEntry) async throws -> Int {
        try await worker.restore(entry)
    }

    func start() {
        monitor = Task {
            while !Task.isCancelled {
                do {
                    if let snapshot = try await worker.poll() { entries = snapshot; issue = nil }
                } catch { issue = error.localizedDescription }
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            }
        }
    }

    func stop() { monitor?.cancel() }
}

struct ClipboardHistoryView: View {
    @ObservedObject var history: ClipboardHistory
    let paste: (ClipboardEntry) -> Void
    @State private var preview: URL?
    @State private var query = ""
    @State private var pinsExpanded = false
    @State private var selection: UUID?
    private enum Focus { case search, list }
    @FocusState private var focus: Focus?

    var body: some View {
        let groups = ClipboardGroups(history.entries, query: query)
        let rows = groups.visible(expanded: pinsExpanded)
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("텍스트 미리보기·파일 이름·경로 검색", text: $query)
                    .textFieldStyle(.plain)
                    .focused($focus, equals: .search)
                    .onSubmit { pasteSelected(in: rows) }
                    .onKeyPress(.downArrow) {
                        guard !rows.isEmpty else { return .ignored }
                        focus = .list
                        return .handled
                    }
                    .onKeyPress(.upArrow) {
                        guard !pinsExpanded, let id = groups.upwardRevealTarget(selection: selection) else {
                            return .ignored
                        }
                        pinsExpanded = true
                        selection = id
                        focus = .list
                        return .handled
                    }
                if !query.isEmpty {
                    Button { query = ""; focus = .search } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).accessibilityLabel("검색어 지우기")
                }
            }.padding(12)
            Divider()
            if let issue = history.issue { Text(issue).foregroundStyle(.red) }
            if groups.pinned.isEmpty && rows.isEmpty {
                ContentUnavailableView(query.isEmpty ? "아직 복사 기록이 없습니다" : "검색 결과가 없습니다",
                                       systemImage: query.isEmpty ? "clipboard" : "magnifyingglass")
            } else {
                ScrollViewReader { proxy in
                    List(selection: $selection) {
                        if !groups.pinned.isEmpty {
                            Button {
                                pinsExpanded.toggle()
                                if !pinsExpanded && groups.pinned.contains(where: { $0.id == selection }) {
                                    selection = groups.recent.first?.id
                                }
                                focus = .list
                            } label: {
                                HStack {
                                    Image(systemName: pinsExpanded ? "chevron.down" : "chevron.right")
                                    Text("고정됨")
                                    Text(groups.pinned.count, format: .number).foregroundStyle(.secondary)
                                    Spacer()
                                }.contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityValue(pinsExpanded ? "펼쳐짐" : "접힘")
                            .selectionDisabled()
                            if pinsExpanded { historyRows(groups.pinned, visible: rows) }
                        }
                        if !groups.recent.isEmpty {
                            Section(groups.isSearching ? "검색 결과" : "최근 기록") { historyRows(groups.recent, visible: rows) }
                        }
                    }
                    .onChange(of: selection, initial: true) { _, id in
                        if let id { proxy.scrollTo(id) }
                    }
                    .focused($focus, equals: .list)
                }
                .onKeyPress(.upArrow) {
                    guard !pinsExpanded, let id = groups.upwardRevealTarget(selection: selection) else {
                        return .ignored
                    }
                    pinsExpanded = true
                    selection = id
                    return .handled
                }
                .onDeleteCommand {
                    guard focus == .list, let entry = rows.first(where: { $0.id == selection }),
                          !entry.isPinned else { return }
                    delete(entry, from: rows)
                }
                .onKeyPress(.return) { pasteSelected(in: rows); return .handled }
                .onKeyPress(.space) {
                    if let entry = rows.first(where: { $0.id == selection }) { open(entry) }
                    return .handled
                }
            }
        }
        .background {
            Button("검색") { focus = .search }
                .keyboardShortcut("f", modifiers: .command).opacity(0).accessibilityHidden(true)
        }
        .onAppear {
            selection = groups.recent.first?.id
            focus = .search
        }
        .onChange(of: query) { selection = groups.recent.first?.id }
        .onChange(of: rows.map(\.id), initial: true) { _, ids in
            if selection.map(ids.contains) != true { selection = groups.recent.first?.id ?? rows.first?.id }
        }
        .frame(minWidth: 420, minHeight: 300)
        .quickLookPreview($preview)
    }

    private func historyRows(_ entries: [ClipboardEntry], visible: [ClipboardEntry]) -> some View {
        ForEach(entries) { entry in
            HStack {
                ClipboardRow(entry: entry, directory: history.directory)
                Spacer()
                Button { open(entry) } label: { Image(systemName: "eye") }
                    .disabled(entry.omitted).help("미리보기")
                Button { history.togglePin(entry.id) } label: {
                    Image(systemName: entry.isPinned ? "pin.fill" : "pin")
                }.help(entry.isPinned ? "고정 해제" : "상단에 고정")
                    .accessibilityLabel(entry.isPinned ? "고정 해제" : "상단에 고정")
                Button { delete(entry, from: visible) } label: { Image(systemName: "trash") }
                    .disabled(entry.isPinned)
                    .accessibilityLabel("기록 삭제")
                    .help(entry.isPinned ? "고정을 해제한 후 삭제할 수 있습니다" : "기록 삭제")
            }.buttonStyle(.borderless)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { open(entry) }
                .tag(entry.id)
                .id(entry.id)
        }
    }

    private func pasteSelected(in rows: [ClipboardEntry]) {
        if let entry = rows.first(where: { $0.id == selection }) { paste(entry) }
    }

    private func delete(_ entry: ClipboardEntry, from rows: [ClipboardEntry]) {
        guard !entry.isPinned else { return }
        selection = Self.selectionAfterDeleting(entry.id, selected: selection, in: rows.map(\.id))
        focus = .list
        history.delete(entry.id)
    }

    static func selectionAfterDeleting(_ deleted: UUID, selected: UUID?, in visible: [UUID]) -> UUID? {
        if let selected, selected != deleted, visible.contains(selected) { return selected }
        guard let index = visible.firstIndex(of: deleted) else { return selected }
        return visible.dropFirst(index + 1).first ?? visible.prefix(index).last
    }

    private func open(_ entry: ClipboardEntry) {
        guard !entry.omitted else { return }
        let url = entry.path.map { URL(fileURLWithPath: $0) }
            ?? history.directory.appendingPathComponent(entry.filename)
        if FileManager.default.fileExists(atPath: url.path) { preview = url }
    }
}

struct ClipboardGroups {
    let isSearching: Bool
    let pinned: [ClipboardEntry]
    let recent: [ClipboardEntry]
    func visible(expanded: Bool) -> [ClipboardEntry] {
        expanded ? pinned + recent : recent
    }

    func upwardRevealTarget(selection: UUID?) -> UUID? {
        guard selection == recent.first?.id else { return nil }
        return pinned.last?.id
    }

    init(_ entries: [ClipboardEntry], query: String) {
        let words = query.split(whereSeparator: { $0.isWhitespace })
        isSearching = !words.isEmpty
        guard isSearching else {
            pinned = entries.filter(\.isPinned)
            recent = entries.filter { !$0.isPinned }
            return
        }
        // The archive inserts each copy at the front. Filtering preserves copy order across pins.
        pinned = []
        recent = entries.filter { entry in
            words.allSatisfy { entry.title.localizedCaseInsensitiveContains(String($0))
                || (entry.path?.localizedCaseInsensitiveContains(String($0)) == true) }
        }
    }
}

private struct ClipboardRow: View {
    let entry: ClipboardEntry
    let directory: URL
    @State private var thumbnail: CGImage?
    @State private var missing = false

    var body: some View {
        HStack {
            Group {
                if let thumbnail {
                    Image(decorative: thumbnail, scale: 2).resizable().scaledToFit()
                } else {
                    Image(systemName: icon).foregroundStyle(.secondary)
                }
            }.frame(width: 55, height: 42)
            VStack(alignment: .leading) {
                Text(entry.title).lineLimit(2)
                HStack {
                    Text(entry.date, format: .dateTime.month().day().hour().minute())
                    if let bytes = entry.originalBytes {
                        Text(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
                    }
                    if entry.omitted { Text("용량 제한으로 원본 미보관") }
                    if missing { Text("원본 없음") }
                }.font(.caption).foregroundStyle(.secondary)
            }
        }
        .task(id: entry.storedBytes) {
            thumbnail = nil
            if let path = entry.path { missing = !FileManager.default.fileExists(atPath: path) }
            guard entry.kind == .image, entry.storedBytes > 0 else { return }
            let image = await ClipboardThumbnails.shared.thumbnail(directory.appendingPathComponent(entry.filename))
            if !Task.isCancelled { thumbnail = image }
        }
        .onDisappear { thumbnail = nil }
    }

    private var icon: String {
        switch entry.kind {
        case .text: "text.alignleft"
        case .file: "doc"
        case .movie: "film"
        case .image: "photo"
        }
    }
}
