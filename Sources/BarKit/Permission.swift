import AppKit
import ApplicationServices
import ScreenCaptureKit

/// 앱에 필요한 권한들.
public enum Permission {
    /// 다른 앱의 아이콘을 읽고 누르는 권한. 모든 앱에 대해 허용되어야 쓸 수 있다.
    ///
    /// macOS 27.3부터는 몇몇 앱만 골라 허용해도 `AXIsProcessTrusted()`가 참이라서, 모든 앱인지 따로 묻는다.
    public static var controlsApps: Bool { trusted(prompt: false) }

    /// 시스템 설정에서 허용하는 곳을 연다. 아직 허용되지 않았으면 macOS의 안내 창도 뜬다.
    public static func requestControl() {
        _ = trusted(prompt: true)
        open("Privacy_Accessibility")
    }

    private static func trusted(prompt: Bool) -> Bool {
        var options: [CFString: Any] = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): prompt]
        if #available(macOS 27.3, *) {
            options[kAXTrustedCheckOptionTargetBundleIdentifier] = kAXTrustedCheckTargetAllApplications
        }
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    /// 메뉴바에 그려진 아이콘 그림을 가져오는 권한. 없으면 앱 아이콘으로 보인다.
    public static var recordsScreen: Bool { CGPreflightScreenCaptureAccess() }

    public static func requestRecording() {
        if !CGRequestScreenCaptureAccess() { open("Privacy_ScreenCapture") }
    }

    private static func open(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }

    // MARK: 메뉴 막대 설정

    /// 메뉴 막대에 어느 앱의 아이콘을 보일지 저장되는 폴더. macOS가 지키는 곳이라 사용자가 한 번 골라 주어야 열 수 있다.
    static let settingsFolder = URL.libraryDirectory
        .appending(path: "Group Containers/group.com.apple.controlcenter/Library/Preferences", directoryHint: .isDirectory)
    private static let bookmark = "menuBarSettings"

    /// 전에 허용받은 폴더를 다시 연다. 앱이 켜져 있는 동안 열어 둔다.
    static func opensSettings(_ defaults: UserDefaults) -> Bool {
        var isStale = false
        guard let data = defaults.data(forKey: bookmark),
              let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI], bookmarkDataIsStale: &isStale),
              isSettingsFolder(url)
        else { return false }
        return url.startAccessingSecurityScopedResource()
    }

    /// 폴더를 고르는 창을 띄운다. 허용받았으면 참.
    @MainActor static func requestSettings(_ defaults: UserDefaults) -> Bool {
        let panel = NSOpenPanel()
        panel.message = "담긴 앱의 아이콘을 메뉴 막대에서 감출 수 있게 합니다. 폴더를 바꾸지 말고 ‘허용’을 눌러 주세요."
        panel.prompt = "허용"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = settingsFolder
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url, isSettingsFolder(url),
              let data = try? url.bookmarkData(options: .withSecurityScope)
        else { return false }
        defaults.set(data, forKey: bookmark)
        return opensSettings(defaults)
    }

    private static func isSettingsFolder(_ url: URL) -> Bool { url.standardizedFileURL.path == settingsFolder.standardizedFileURL.path }
}
