# Mac Power Toys

English | [한국어](docs/README.ko.md)

A native macOS menu bar utility built with SwiftUI and AppKit, inspired by Microsoft PowerToys. It provides app shortcuts inspired by [Thor](https://github.com/gbammc/Thor), an optional icon-and-title window switcher, searchable clipboard history, and Korean keyboard controls.

<img src="docs/screenshots/app-shortcuts.png" width="700" alt="Five settings tabs with personal and work shortcuts grouped under Google Chrome">

**Early development preview.** An intermittent menu bar disappearance during shortcut switching is still under investigation. See [known issues](docs/KNOWN_ISSUES.md). This is an independent project, not an official Microsoft or Apple product.

## Install or update

Requires macOS 14 or later, an internet connection, and full Xcode with Swift 6.2 or later. Open Xcode once to finish setup. Run this in Terminal without `sudo`.

```sh
curl -fsSL https://raw.githubusercontent.com/huinalam/mac-power-toys/main/install.sh | bash
```

The [installer](install.sh) downloads the latest `main` branch, builds and signs it locally, then opens `~/Applications/Mac Power Toys.app`. Quit any copies running from other locations first. To update, run the same command again. The installer replaces the app after the build succeeds and keeps your shortcuts and clipboard history.

Open **설정… → 일반** from the menu bar to check Accessibility access. Window switching, Chrome profiles, keyboard remapping and automatic paste need this permission. After an ad-hoc update you may need to remove the previous entry and add the installed app again in **System Settings → Privacy & Security → Accessibility**.

## Uninstall

Turn off **로그인 시 실행** (Start at login) if enabled, then run the [uninstaller](uninstall.sh).

```sh
curl -fsSL https://raw.githubusercontent.com/huinalam/mac-power-toys/main/uninstall.sh | bash
```

This quits and removes only `~/Applications/Mac Power Toys.app`. Preferences and clipboard history remain available for a future installation.

## Features

- Add applications and record a global shortcut for each one.
- Launch stopped apps or bring running apps to the foreground.
- Prevent duplicate shortcuts within the app, including disabled entries.
- Enable shortcuts individually or pause all shortcuts.
- Keep settings across launches and optionally start at login.
- Use Option-Tab to choose individual windows by app icon and title, without thumbnails.
- Inspect small, local diagnostic logs to help investigate switching issues.

The current settings UI is in Korean; shortcut recorder text follows the dependency's localization.

## Requirements

- Deployment target: macOS 14 or later.
- Build tools: full Xcode with Swift 6.2 or later. Command Line Tools alone lack required SwiftUI macro plugins.
- Network access for the first dependency download.

Manual development checks have been performed on macOS 27.0.1 / Apple Silicon. This is not a claim that all supported OS versions and Intel Macs have been manually verified.

## Build and run from a checkout

```sh
git clone https://github.com/huinalam/mac-power-toys.git
cd mac-power-toys
./scripts/build-app.sh
open "dist/Mac Power Toys.app"
```

The script builds a Universal app with a local ad-hoc signature by default. For persistent local development signing, create an Apple Development identity in Xcode, then save its 40-character hash from `security find-identity -v -p codesigning` on one line in `~/Library/Application Support/MacPowerToys/signing-identity` (create the parent directory if needed). Builds then use that identity and fail if it is unavailable. Grant Accessibility access once after switching from ad-hoc signing. It does **not** perform Developer ID signing or notarization. This initial publication distributes source, not a release binary.

Scripts use the selected Xcode, or discover an installation under `/Applications` if Command Line Tools are selected. Set `DEVELOPER_DIR` to explicitly choose an installation. They do not change the system-wide Xcode selection. The packaging script currently uses SwiftPM's Xcode build system; newer toolchains may print a deprecation warning for that option.

Enable start at login from the installed copy to keep its path stable. You can also open `Package.swift` in Xcode for editing.

## Use

Open **설정…** (⌘,) from the menu bar. The window remembers the last tab you used. Choose **앱 단축키** (App shortcuts), **창 전환** (Window switching), **클립보드** (Clipboard), **키보드** (Keyboard), or **일반** (General). General includes login, pause, Accessibility, and diagnostics.

1. In **앱 단축키**, choose **앱 추가** (Add app).
2. Click the shortcut recorder beside the app and press a key combination.
3. Press the shortcut to launch or switch immediately on key-down; releasing modifiers is not required.
4. Close settings; the app stays in the menu bar. Use the ⌘ icon to reopen settings, pause shortcuts, or quit.

While an open request is in flight, a new request replaces the previous pending target. Open requests are serialized; an already-submitted system operation cannot be cancelled. Caps Lock does not block switching.

For **Google Chrome**, open a normal browser window and choose **프로필 추가…** (Add profile) on its settings row. Select a profile, then record its shortcut in the indented row under Chrome. Removing the main Chrome shortcut keeps the profile shortcuts. This uses Chrome’s Profiles menu and requires Accessibility permission. Give profiles distinct names and add the shortcut entry again after renaming a profile.

The play button tests launching even when shortcuts are paused. Removing an entry does not delete the actual application. An already-active app is left unchanged. Settings are stored locally in UserDefaults.

Activation uses `NSWorkspace.openApplication`. The target app may open a new window in response to a reopen event. App shortcuts select an application, while the optional window switcher selects a specific window with Accessibility permission. Forced Space movement and guaranteed restoration of minimized windows are not implemented. App shortcuts alone do not require Accessibility permission; Input Monitoring and Screen Recording are not requested. Conflicts with every other application's shortcuts cannot be detected.

## Option-Tab window switcher

Enable **⌥Tab 창 전환기** under **설정… → 창 전환**, then use **권한 요청** (Request permission) to grant Accessibility access in System Settings. Return to settings and click **다시 확인** (Check again). Install the app in a stable location before granting access; rebuilding an ad-hoc signed app can require renewed permission.

<img src="docs/screenshots/window-switcher.png" width="580" alt="Option-Tab switcher with two Notes windows and the shopping list selected">

- Hold Option and press Tab to show the list and select the next window.
- Continue pressing Tab, or Shift-Tab to move backwards.
- Release Option (or press Enter) to switch to the selected window; Escape cancels.
- Arrow keys also move the selection. The overlay does not activate the utility itself.
- App shortcuts retain their immediate key-down behavior. Global pause also pauses the window switcher.
- Option-Tab and Shift-Option-Tab are reserved while the feature is enabled. Existing app shortcut conflicts must be resolved first; nothing is silently overwritten. Other window-switcher utilities using these keys should be disabled or configured differently.

The first version lists standard windows and dialogs matched to on-screen, normal-layer windows across the current visible displays. Hidden apps, minimized windows, other Spaces, and special utility windows are outside the supported scope. Public APIs do not expose a universal mapping between Accessibility windows and WindowServer IDs: this implementation matches process and bounds, so unusual or identical-geometry windows can be omitted or ambiguous. Recent focus history is kept in memory; unobserved windows fall back to front-to-back order. A slow app may be omitted after the bounded enumeration pass. See [known issues](docs/KNOWN_ISSUES.md).

This feature uses public Accessibility and CoreGraphics metadata APIs. It does not capture screen images, request screen recording, or use AltTab source/private APIs. Window titles exist in memory for display and are not added to diagnostic logs.

## Clipboard history

Copy text, URLs, images, or files while the app is running. Choose **클립보드 기록…** in the menu bar or record a global shortcut beside **클립보드 기록 보기** under **설정… → 클립보드**. The panel opens with the newest unpinned item selected. Start typing to search immediately. Matching pinned and unpinned items appear together, newest copy first. Press Return to paste the top match or use ↓ to browse the results.

<img src="docs/screenshots/clipboard-history.png" width="590" alt="Clipboard search field above an expanded pinned note and recent text and image entries">

| Action | Control |
| --- | --- |
| Search text previews (first 300 characters), filenames, and paths | ⌘F |
| Move through results | ↑ / ↓ |
| Restore the selection to the clipboard and paste into the previous app | Return |
| Preview an item | Space, double-click, or the eye button |
| Close the panel | ⌘W or Esc (dismisses an open preview first) |
| Delete an unpinned item | Delete in the list or the trash button |

Use the pin button to keep an item across launches and automatic cleanup. The pinned group starts collapsed. Click its header or press ↑ at the first recent item to expand it. To delete a pinned item, unpin it first. Automatic paste needs Accessibility permission; if permission is missing, the restored item is available for manual paste with ⌘V.

History is stored locally in `~/Library/Application Support/MacPowerToys/Clipboard/`. Text and copied images are stored separately from their list previews. Finder files, including videos, are stored by reference and need the original file for preview or paste. Inline video without a file reference is listed without its payload. The archive targets 4,000 entries, limits individual payloads to 128 MB, and starts trimming at 1.8 GB toward 1.5 GB, prioritizing old unpinned media. Thumbnails are loaded on demand with a 32 MiB cache budget. The archive can contain sensitive copied content; it is separate from the diagnostic log.

## Korean input

Enable either option under **설정… → 키보드**. Grant Mac Power Toys Accessibility access in System Settings so it can modify keyboard events. If another remapper handles the same keys, turn off the overlapping rules.

- **한글 입력 중 ₩ 키로 백틱 입력** — With a Korean input source active, pressing the ₩ key alone types a backtick. Modifier combinations such as ⇧ + ₩ and ⌘ + ₩ pass through unchanged.
- **오른쪽 ⌘를 한/영 전용 키로 사용** — Press right Command to switch immediately between enabled Korean and English input sources. Add both languages in macOS Keyboard settings. While enabled, use left Command for shortcuts such as ⌘C.

When **F18 시스템 단축키 우선 사용** is on and macOS assigns F18 to “Select the previous input source”, right Command sends F18. This switches between the last two input sources. Turn this option off to select Korean and English directly. The app also uses direct selection if the F18 binding is unavailable.

## Korean input diagnostics

If right Command fails, use **설정 → 키보드 → 한/영 전환 문제 시점 기록** to mark the time. Open **진단 로그 폴더 열기…** and check `activation.jsonl` around `input.userMarker`. Each `input.switch` includes the initial and requested languages, macOS status and observed language after about 250 ms. A newer request during that interval is marked `superseded`. These records exclude typed text and share the activation log’s retention limits.

A single summary is written at the next press or after about two seconds. It records the foreground app ID, Secure Input state, right Command release time, up to six input-source notification times and the first ordinary typing key’s timing and language. Times are milliseconds from handling the press. Notification delivery and the sampled input source do not establish which character an app received. No typed characters or key codes are stored.

## Diagnostics and privacy

Diagnostic records stay in `~/Library/Logs/MacPowerToys/activation.jsonl`. The app does not upload them or send analytics.

- Retention: 24 hours and a maximum of 256 KiB, deleting oldest records first.
- Cleanup: on startup, on writes, and every 15 minutes while running; expired records are removed on the next launch if the app was stopped.
- Contents: timestamps, app bundle IDs/PIDs, activation and menu bar state, modifier flags, and error codes. No window titles, document contents, typed characters, or full app paths are recorded.
- Diagnostic events are not duplicated into the system log; file-write failures can be logged there.

Under **설정… → 일반 → 진단**, use **진단 로그 폴더 열기…** (Open diagnostic log folder) to inspect logs and **메뉴 막대 문제 시점 기록** (Mark menu bar issue) after an occurrence. The marker reflects when you clicked it, not necessarily when the symptom began. Review and redact app identifiers before attaching excerpts to a public issue. See [diagnostic interpretation](docs/README.ko.md#앱-전환-진단-로그).

## Development

```sh
./scripts/test.sh
./scripts/build-app.sh
```

- `AppStore`: app registration, shortcut handlers, launching, login items.
- `AppEntry` / `SettingsRepository`: app identity and settings persistence.
- `SettingsView`: SwiftUI settings interface.
- `AppDelegate`: menu bar and settings window lifecycle.
- `ActivationDiagnostics`: bounded local diagnostic recording.
- `WindowSwitcherController` / `WindowSelection`: optional switcher session, keyboard navigation, and focus history.
- `WindowAccess`: bounded Accessibility queries on a serial worker queue and exact-window raise requests.

Read [CONTRIBUTING.md](CONTRIBUTING.md) for test coverage and the manual verification checklist. Commit `Package.resolved` to keep dependency resolution reproducible.

## License and credits

[MIT](LICENSE). [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) supplies shortcut registration and recording under its own MIT license. See [third-party notices](THIRD_PARTY_NOTICES.md). Thor inspired the interaction; no Thor source code is included.
