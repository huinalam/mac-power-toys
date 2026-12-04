import AppKit
import Testing
@testable import MacPowerToys

struct ClipboardTests {
    @Test func fileReferencesSurvivePayloadEvictionAndRestart() throws {
        let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let archive = try ClipboardArchive(directory: dir, budget: 100, itemLimit: 60)
        let original = dir.appending(path: "original.mov")
        try Data([1]).write(to: original)
        try archive.append(kind: .file, title: "original.mov", path: original.path)
        try archive.append(kind: .image, title: "first", fileExtension: "png", data: Data(count: 50))
        let first = archive.entries[0]
        try archive.append(kind: .image, title: "second", data: Data(count: 45))
        try archive.append(kind: .image, title: "too big", data: Data(count: 61))
        let loaded = try ClipboardArchive(directory: dir)
        #expect(loaded.entries.map(\.storedBytes) == [0, 45, 0, 0])
        #expect(loaded.entries.first?.omitted == true)
        #expect(!FileManager.default.fileExists(atPath: dir.appending(path: first.filename).path))
        #expect(try Data(contentsOf: original) == Data([1]))
    }

    @Test func pinProtectsPayloadAndEntryUntilReleased() throws {
        let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let archive = try ClipboardArchive(directory: dir, budget: 100, entryLimit: 2)
        let data = Data(repeating: 1, count: 50)
        try archive.append(kind: .image, title: "keep", data: data)
        let kept = archive.entries[0]
        try archive.togglePin(kept.id)
        try archive.append(kind: .image, title: "discard", data: data)
        try archive.append(kind: .text, title: "new", data: Data([2]))
        let restored = try ClipboardArchive(directory: dir, budget: 100, entryLimit: 2)
        #expect(restored.entries.last?.isPinned == true)
        #expect(try Data(contentsOf: dir.appending(path: kept.filename)) == data)
        try restored.togglePin(kept.id)
        try restored.append(kind: .text, title: "newest", data: Data([3]))
        #expect(!restored.entries.contains { $0.id == kept.id })
    }

    @Test func initialSelectionPrefersFirstVisibleUnpinnedEntry() {
        func entry(_ title: String, pinned: Bool) -> ClipboardEntry {
            ClipboardEntry(id: UUID(), kind: .text, title: title, date: Date(), fileExtension: nil,
                           originalBytes: nil, storedBytes: 0, pinned: pinned, omitted: false)
        }
        let favorite = entry("favorite", pinned: true)
        let latest = entry("latest", pinned: false)
        let older = entry("older", pinned: false)
        let entries = [favorite, latest, older]
        let groups = ClipboardGroups(entries, query: "")
        #expect(groups.pinned.map(\.id) == [favorite.id])
        #expect(groups.recent.map(\.id) == [latest.id, older.id])
        #expect(groups.visible(expanded: false).first?.id == latest.id)
        #expect(groups.visible(expanded: true).first?.id == favorite.id)
        #expect(groups.upwardRevealTarget(selection: latest.id) == favorite.id)
        #expect(groups.upwardRevealTarget(selection: older.id) == nil)
        #expect(ClipboardGroups(entries, query: "fav").visible(expanded: false).first?.id == favorite.id)
        #expect(ClipboardGroups([older, favorite, latest], query: "E").visible(expanded: false).map(\.id) == [older.id, favorite.id, latest.id])
        #expect(ClipboardGroups(entries, query: "old").visible(expanded: false).first?.id == older.id)
        #expect(ClipboardGroups(entries, query: "missing").visible(expanded: true).isEmpty)
    }

    @MainActor @Test func deletionKeepsSelectionNearTheDeletedVisibleRow() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        let rows = [a, b, c, d]
        let select = ClipboardHistoryView.selectionAfterDeleting
        #expect(select(c, c, rows) == d)
        #expect(select(d, d, rows) == c)
        #expect(select(b, c, rows) == c)
        #expect(select(c, c, [c]) == nil)
    }

    @Test func deletionPreservesPinsAndExternalFiles() throws {
        let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let archive = try ClipboardArchive(directory: dir)
        try archive.append(kind: .text, title: "clip", data: Data([1]))
        let clip = archive.entries[0]
        let payload = dir.appending(path: clip.filename)
        try archive.togglePin(clip.id)
        try archive.delete(clip.id)
        #expect(archive.entries.first?.isPinned == true)
        #expect(FileManager.default.fileExists(atPath: payload.path))
        try archive.togglePin(clip.id)
        try archive.delete(clip.id)
        #expect(!FileManager.default.fileExists(atPath: payload.path))
        let original = dir.appending(path: "original.mov")
        try Data([2]).write(to: original)
        try archive.append(kind: .file, title: "original.mov", path: original.path)
        try archive.delete(archive.entries[0].id)
        #expect(try ClipboardArchive(directory: dir).entries.isEmpty)
        #expect(try Data(contentsOf: original) == Data([2]))
    }

    @Test func restoreWritesFullPayloadAndSkipsRecapture() async throws {
        let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let archive = try ClipboardArchive(directory: dir)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let body = String(repeating: "긴 텍스트 ", count: 200)
        try archive.append(kind: .text, title: "preview", data: Data(body.utf8))
        let worker = ClipboardCapture(directory: dir, initialChange: board.changeCount)
        _ = try await worker.poll(board.name)
        let version = try await worker.restore(archive.entries[0], to: board.name)
        #expect(board.changeCount == version)
        #expect(board.string(forType: .string) == body)
        #expect(try await worker.poll(board.name) == nil)
        let image = Data([1, 2, 3])
        try archive.append(kind: .image, title: "legacy", fileExtension: "png", data: image)
        _ = try await worker.restore(archive.entries[0], to: board.name)
        #expect(board.data(forType: .png) == image)
        let file = dir.appending(path: "example.mov")
        try image.write(to: file)
        try archive.append(kind: .file, title: "movie", path: file.path)
        _ = try await worker.restore(archive.entries[0], to: board.name)
        #expect(board.string(forType: .fileURL) == file.absoluteString)
    }

    @Test func capturesMultipleItemsOncePerChange() async throws {
        let dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let worker = ClipboardCapture(directory: dir, initialChange: board.changeCount)
        let text = NSPasteboardItem()
        text.setString("a\nb", forType: .string)
        let image = NSPasteboardItem()
        image.setData(Data([1, 2, 3]), forType: .png)
        board.clearContents()
        #expect(board.writeObjects([text, image]))
        let snapshot = try await worker.poll(board.name)
        let entries = try #require(snapshot)
        #expect(entries.map(\.kind) == [.image, .text])
        #expect(try await worker.poll(board.name) == nil)
    }
}
