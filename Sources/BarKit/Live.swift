import AppKit

/// 앱이 스스로 남기는 지금 모습을 지켜본다.
///
/// 감춘 아이콘은 macOS가 그리지 않아, 게이지처럼 바뀌는 아이콘도 찍어 둔 사진은 그대로다.
/// 아이콘이 바뀔 때마다 `~/Library/Application Support/<번들 ID>/menubar.png`를 새로 남기는 앱은 그 그림을 바로 보여 준다.
/// 배경 없이 어두운 화면에 맞춰, 점 하나를 0.5pt로 그린 그림이다.
@MainActor
final class LivePictures {
    private let root: URL
    private let show: (_ app: String, _ picture: Picture, _ drawn: Date) -> Void
    private var watches: [String: DispatchSourceFileSystemObject] = [:]

    init(root: URL = .applicationSupportDirectory, show: @escaping (_ app: String, _ picture: Picture, _ drawn: Date) -> Void) {
        (self.root, self.show) = (root, show)
    }

    /// 이 앱들만 지켜본다. 그림을 남긴 적이 없는 앱은 다음에 불릴 때 다시 본다.
    func follow(_ apps: Set<String>) {
        for app in watches.keys where !apps.contains(app) { stop(app) }
        for app in apps where watches[app] == nil && load(app) { watch(app) }
    }

    /// 파일을 통째로 바꿔 쓰므로 파일이 아니라 폴더를 지켜본다.
    private func watch(_ app: String) {
        let folder = Darwin.open(root.appending(path: app).path, O_EVTONLY)
        guard folder >= 0 else { return }
        let watch = DispatchSource.makeFileSystemObjectSource(fileDescriptor: folder, eventMask: [.write, .delete, .rename], queue: .main)
        watch.setEventHandler { [weak self] in
            MainActor.assumeIsolated { if self?.load(app) != true { self?.stop(app) } }
        }
        watch.setCancelHandler { close(folder) }
        watch.activate()
        watches[app] = watch
    }

    private func stop(_ app: String) { watches.removeValue(forKey: app)?.cancel() }

    /// - Returns: 남긴 그림이 있는지.
    private func load(_ app: String) -> Bool {
        let file = root.appending(path: "\(app)/menubar.png")
        guard let drawn = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date else { return false }
        if let data = try? Data(contentsOf: file), let pixels = NSBitmapImageRep(data: data)?.cgImage.flatMap(Pixels.init),
           let picture = Picture(pixels, title: "") {
            show(app, picture, drawn)
        }
        return true
    }
}
