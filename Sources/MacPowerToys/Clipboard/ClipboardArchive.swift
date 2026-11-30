import AppKit
import UniformTypeIdentifiers

struct ClipboardEntry: Identifiable, Codable, Sendable {
    enum Kind: String, Codable { case text, image, movie, file }
    let id: UUID
    let kind: Kind
    let title: String
    let date: Date
    let fileExtension: String?
    let originalBytes: Int?
    var filename: String { fileExtension.map { id.uuidString + "." + $0 } ?? id.uuidString }
    var path: String?
    var storedBytes: Int
    var pasteboardType: String?
    var pinned: Bool? // Older indexes have no pin field.
    var isPinned: Bool { pinned == true }
    var omitted: Bool
}

// Only the serial capture worker accesses the archive. The index contains short
// previews; payloads are separate files so opening history never loads them all.
final class ClipboardArchive {
    let directory: URL
    let budget: Int
    let entryLimit: Int
    let itemLimit: Int
    private(set) var entries: [ClipboardEntry]
    private var indexURL: URL { directory.appendingPathComponent("index.json") }

    init(directory: URL, budget: Int = 2_000_000_000, itemLimit: Int = 128_000_000, entryLimit: Int = 4000) throws {
        self.directory = directory
        self.budget = budget
        self.entryLimit = entryLimit
        self.itemLimit = itemLimit
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let index = directory.appendingPathComponent("index.json")
        entries = FileManager.default.fileExists(atPath: index.path)
            ? try JSONDecoder().decode([ClipboardEntry].self, from: Data(contentsOf: index)) : []
        try cleanOrphans()
    }

    func cleanOrphans() throws {
        let live = Set(entries.filter { $0.storedBytes > 0 }.map(\.filename))
        for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        where UUID(uuidString: file.deletingPathExtension().lastPathComponent) != nil && !live.contains(file.lastPathComponent) {
            try FileManager.default.removeItem(at: file)
        }
    }

    func delete(_ id: UUID) throws {
        guard let entry = entries.first(where: { $0.id == id }), !entry.isPinned else { return }
        let next = entries.filter { $0.id != id }
        try JSONEncoder().encode(next).write(to: indexURL, options: .atomic)
        entries = next
        if entry.storedBytes > 0 {
            // Startup orphan cleanup also handles interrupted payload removal.
            let payload = directory.appendingPathComponent(entry.filename)
            if FileManager.default.fileExists(atPath: payload.path) {
                try FileManager.default.removeItem(at: payload)
            }
        }
    }

    func togglePin(_ id: UUID) throws {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        var next = entries
        next[i].pinned = !next[i].isPinned
        try JSONEncoder().encode(next).write(to: indexURL, options: .atomic)
        entries = next
    }

    func append(kind: ClipboardEntry.Kind, title: String, path: String? = nil, originalBytes: Int? = nil, fileExtension: String? = nil, pasteboardType: String? = nil, data: Data? = nil) throws {
        let id = UUID()
        let keep = data.map { !$0.isEmpty && $0.count <= itemLimit } ?? false

        var next = entries
        let newEntry = ClipboardEntry(id: id, kind: kind, title: String(title.prefix(300)), date: Date(),
                                   fileExtension: fileExtension, originalBytes: originalBytes, path: path,
                                   storedBytes: keep ? (data?.count ?? 0) : 0,
                                   pasteboardType: pasteboardType, omitted: !keep && path == nil)
        let payload = directory.appendingPathComponent(newEntry.filename)
        if keep, let data { try data.write(to: payload, options: .atomic) }
        next.insert(newEntry, at: 0)
        let removable = next.reversed().filter { !$0.isPinned }.prefix(max(0, next.count - entryLimit))
        let removedIDs = Set(removable.map(\.id))
        var garbage = removable.filter { $0.storedBytes > 0 }.map(\.filename)
        next.removeAll { removedIDs.contains($0.id) }
        var bytes = next.reduce(0) { $0 + $1.storedBytes }
        if bytes >= budget * 9 / 10 {
            let oldest = next.indices.reversed().filter { !next[$0].isPinned }
            let media = oldest.filter { next[$0].kind == .image || next[$0].kind == .movie }
            for i in media + Array(oldest) where bytes > budget * 3 / 4 && next[i].storedBytes > 0 {
                bytes -= next[i].storedBytes
                next[i].storedBytes = 0
                next[i].omitted = true
                garbage.append(next[i].filename)
            }
        }
        do {
            try JSONEncoder().encode(next).write(to: indexURL, options: .atomic)
        } catch {
            if keep { try? FileManager.default.removeItem(at: payload) }
            throw error
        }
        entries = next
        for filename in garbage { try FileManager.default.removeItem(at: directory.appendingPathComponent(filename)) }
    }
}

actor ClipboardCapture {
    private let directory: URL
    private var archive: ClipboardArchive?
    private var lastChange: Int
    init(directory: URL, initialChange: Int) {
        self.directory = directory
        lastChange = initialChange
    }

    func delete(_ id: UUID) throws -> [ClipboardEntry] {
        guard let archive else { return [] }
        try archive.delete(id)
        return archive.entries
    }

    func togglePin(_ id: UUID) throws -> [ClipboardEntry] {
        if archive == nil { archive = try ClipboardArchive(directory: directory) }
        guard let archive else { return [] }
        try archive.togglePin(id)
        return archive.entries
    }

    func restore(_ entry: ClipboardEntry, to name: NSPasteboard.Name = .general) throws -> Int {
        guard !entry.omitted else { throw CocoaError(.fileNoSuchFile) }
        let item = NSPasteboardItem()
        let prepared: Bool
        if let path = entry.path {
            guard FileManager.default.fileExists(atPath: path) else { throw CocoaError(.fileNoSuchFile) }
            prepared = item.setString(URL(fileURLWithPath: path).absoluteString, forType: .fileURL)
        } else {
            let bytes = try Data(contentsOf: directory.appendingPathComponent(entry.filename), options: .mappedIfSafe)
            if entry.kind == .text, let text = String(data: bytes, encoding: .utf8) {
                prepared = item.setString(text, forType: .string)
            } else if let type = entry.pasteboardType ?? entry.fileExtension.flatMap({ UTType(filenameExtension: $0)?.identifier }) {
                prepared = item.setData(bytes, forType: NSPasteboard.PasteboardType(type))
            } else {
                throw CocoaError(.fileReadUnknown)
            }
        }
        guard prepared else { throw CocoaError(.fileWriteUnknown) }
        let board = NSPasteboard(name: name)
        let ownership = board.clearContents()
        guard board.writeObjects([item]) else { throw CocoaError(.fileWriteUnknown) }
        lastChange = ownership
        return ownership
    }

    func poll(_ name: NSPasteboard.Name = .general) throws -> [ClipboardEntry]? {
        let board = NSPasteboard(name: name)
        let first = archive == nil
        if archive == nil { archive = try ClipboardArchive(directory: directory) }
        guard let archive else { return nil }
        let change = board.changeCount
        guard change != lastChange else { return first ? archive.entries : nil }
        lastChange = change
        if #available(macOS 15.4, *), name == .general, board.accessBehavior == .alwaysDeny {
            throw NSError(domain: "ClipboardHistory", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "시스템 설정에서 Mac Power Toys의 클립보드 읽기를 허용해주세요."
            ])
        }
        for item in board.pasteboardItems ?? [] {
            guard board.changeCount == change else { break }
            try autoreleasepool {
                if let value = item.string(forType: .fileURL), let url = URL(string: value), url.isFileURL {
                    let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
                    try archive.append(kind: .file, title: url.lastPathComponent, path: url.path, originalBytes: size)
                } else if let type = item.types.first(where: { UTType($0.rawValue)?.conforms(to: .movie) == true }) {
                    // NSPasteboardItem has no byte-count preflight for inline movies.
                    try archive.append(kind: .movie, title: UTType(type.rawValue)?.localizedDescription ?? "영상")
                } else if let type = ([NSPasteboard.PasteboardType.png] + item.types).first(where: {
                    item.types.contains($0) && UTType($0.rawValue)?.conforms(to: .image) == true
                }) {
                    try archive.append(kind: .image, title: "복사한 이미지", fileExtension: UTType(type.rawValue)?.preferredFilenameExtension, pasteboardType: type.rawValue, data: item.data(forType: type))
                } else if let value = item.string(forType: .string) ?? item.string(forType: .URL), !value.isEmpty {
                    try archive.append(kind: .text, title: String(value.prefix(300)), fileExtension: "txt",
                                       data: value.utf8.count <= archive.itemLimit ? Data(value.utf8) : nil)
                }
            }
        }
        return archive.entries
    }
}
