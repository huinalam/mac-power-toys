import Foundation
import KeyboardShortcuts
import Testing
@testable import MacPowerToys

@Suite(.serialized)
@MainActor
struct AppStoreTests {
    private func isolatedDefaults() -> UserDefaults {
        UserDefaults(suiteName: "MacPowerToysTests.\(UUID().uuidString)")!
    }

    @Test func settingsSurviveRelaunch() throws {
        let defaults = isolatedDefaults()
        let repository = SettingsRepository(defaults: defaults)
        let entry = AppEntry(name: "Safari", bundleIdentifier: "com.apple.Safari", path: "/Applications/Safari.app", isEnabled: false)
        try repository.save([entry])
        #expect(try repository.load() == [entry])
        let store = AppStore(defaults: defaults)
        #expect(store.entries == [entry])
        #expect(!KeyboardShortcuts.isEnabled(for: entry.shortcutName))
        store.setEnabled(true, for: entry)
        #expect(try repository.load().first?.isEnabled == true)
        store.remove(entry)
    }

    @Test func chromeProfilesCoexistWithOriginalShortcutAndPersistIndependently() throws {
        let defaults = isolatedDefaults()
        let repository = SettingsRepository(defaults: defaults)
        let chrome = AppEntry(name: "Chrome", bundleIdentifier: ChromeProfiles.bundleID, path: "/Applications/Google Chrome.app")
        try repository.save([chrome])
        let store = AppStore(defaults: defaults)
        store.addChromeProfile("Work", to: chrome)
        store.addChromeProfile("Personal", to: chrome)
        store.addChromeProfile("Work", to: chrome)
        #expect(try repository.load().map(\.chromeProfile) == [nil, "Work", "Personal"])
        #expect(Set(store.entries.map(\.id)).count == 3)
        store.remove(store.entries[1])
        #expect(try repository.load().map(\.chromeProfile) == [nil, "Personal"])
        for entry in store.entries { store.remove(entry) }
    }

    @Test func groupsExistingProfilesWithoutChangingTheirIDsOrSavedOrder() throws {
        let defaults = isolatedDefaults()
        let chrome = AppEntry(name: "Chrome", bundleIdentifier: ChromeProfiles.bundleID, path: "/Chrome.app")
        let other = AppEntry(name: "Notes", bundleIdentifier: "com.apple.Notes", path: "/Notes.app")
        var profile = AppEntry(name: "Chrome · Work", bundleIdentifier: chrome.bundleIdentifier, path: chrome.path)
        profile.chromeProfile = "Work"
        let repository = SettingsRepository(defaults: defaults)
        try repository.save([chrome, other, profile])
        let store = AppStore(defaults: defaults)
        #expect(store.settingsTab == .apps)
        #expect(store.shortcutGroups.map(\.app) == [chrome, other])
        #expect(store.shortcutGroups.first?.profiles == [profile])
        store.settingsTab = .keyboard
        #expect(try repository.load() == [chrome, other, profile])
        store.remove(chrome)
        #expect(store.shortcutGroups.last?.app == nil)
        #expect(store.shortcutGroups.last?.profiles == [profile])
        let restored = AppStore(defaults: defaults)
        #expect(restored.settingsTab == .keyboard)
        #expect(restored.entries == [other, profile])
        for entry in restored.entries { restored.remove(entry) }
    }

    @Test func duplicateShortcutIsRejectedEvenWhenOtherEntryDisabled() throws {
        let defaults = isolatedDefaults()
        let first = AppEntry(name: "First", bundleIdentifier: "test.first", path: "/missing/first.app", isEnabled: false)
        let second = AppEntry(name: "Second", bundleIdentifier: "test.second", path: "/missing/second.app")
        try SettingsRepository(defaults: defaults).save([first, second])
        let store = AppStore(defaults: defaults)
        let shortcut = KeyboardShortcuts.Shortcut(.k, modifiers: [.command, .option, .control])
        KeyboardShortcuts.setShortcut(shortcut, for: first.shortcutName)
        #expect(store.validate(shortcut) != .allow)
        #expect(store.validate(shortcut, for: first) == .allow)
        #expect(store.validate(shortcut, for: second) != .allow)
        store.remove(first)
        #expect(KeyboardShortcuts.getShortcut(for: first.shortcutName) == nil)
        #expect(store.validate(shortcut, for: second) == .allow)
        store.remove(second)
    }

    @Test func clipboardShortcutSurvivesStoreRecreationAndReservesCombination() {
        let defaults = isolatedDefaults()
        let entry = AppEntry(name: "Test", bundleIdentifier: "test.app", path: "/missing")
        let shortcut = KeyboardShortcuts.Shortcut(.j, modifiers: [.command, .control, .shift])
        let name = AppStore.clipboardShortcut
        let previous = KeyboardShortcuts.getShortcut(for: name)
        defer { KeyboardShortcuts.setShortcut(previous, for: name) }
        KeyboardShortcuts.setShortcut(shortcut, for: name)
        let store = AppStore(defaults: defaults)
        #expect(KeyboardShortcuts.getShortcut(for: name) == shortcut)
        #expect(store.validate(shortcut) == .allow)
        #expect(store.validate(shortcut, for: entry) != .allow)
        KeyboardShortcuts.setShortcut(nil, for: name)
        #expect(store.validate(shortcut, for: entry) == .allow)
    }

    @Test func pausePersistsAndMissingAppReportsFailure() async throws {
        let defaults = isolatedDefaults()
        let store = AppStore(defaults: defaults)
        store.isPaused = true
        #expect(defaults.bool(forKey: "shortcutsPaused"))
        #expect(!KeyboardShortcuts.isEnabled)
        let missing = AppEntry(name: "Missing", bundleIdentifier: "dev.macpowertoys.nonexistent", path: "/missing.app")
        store.launch(missing)
        for _ in 0..<100 where store.launchErrors[missing.id] == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(store.launchErrors[missing.id] != nil)
        store.isPaused = false
    }

    @Test func corruptSettingsArePreserved() {
        let defaults = isolatedDefaults()
        let invalid = Data("invalid".utf8)
        defaults.set(invalid, forKey: SettingsRepository.entriesKey)
        let store = AppStore(defaults: defaults)
        #expect(store.message != nil)
        #expect(store.entries.isEmpty)
        store.remove(AppEntry(name: "Unused", bundleIdentifier: "unused", path: "/unused"))
        #expect(defaults.data(forKey: SettingsRepository.entriesKey) == invalid)
    }
}
