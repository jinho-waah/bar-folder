import AppKit
import BarKit
import Observation

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let engine = Engine()
    private var icons: [FolderIcon] = []
    private var endSignals: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        if engine.folders.isEmpty { engine.folders = [Folder(name: "폴더")] }
        followFolders()
        engine.start()
        // 밖에서 끝내라고 해도 아이콘을 되돌리고 끝낸다.
        for number in [SIGTERM, SIGINT, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { MainActor.assumeIsolated { NSApp.terminate(nil) } }
            source.resume()
            endSignals.append(source)
        }
        // 처음 켰거나 권한이 없으면 무엇을 해야 하는지 바로 보여 준다.
        if engine.state != .ready || engine.folders.allSatisfy(\.apps.isEmpty) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.icons.first?.open() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) { engine.stop() }

    /// 앱을 다시 열면 폴더를 펼친다. 폴더 아이콘이 가려져 있을 때 닿을 수 있는 길이다.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        icons.first?.open()
        return false
    }

    /// 폴더를 만들거나 지우거나 고치면, 또 알림이 오면 메뉴바 아이콘도 따라 바꾼다.
    private func followFolders() {
        let (folders, news) = withObservationTracking { (engine.folders, engine.news) } onChange: { [weak self] in
            Task { @MainActor in self?.followFolders() }
        }
        icons.filter { icon in !folders.contains { $0.id == icon.id } }.forEach { $0.remove() }
        icons = folders.map { folder in
            let icon = icons.first { $0.id == folder.id } ?? FolderIcon(id: folder.id, engine: engine)
            icon.update(folder, hasNews: !news.isDisjoint(with: folder.apps))
            return icon
        }
    }
}
