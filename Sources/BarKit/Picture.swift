import AppKit
import ScreenCaptureKit

/// 메뉴바에 그려져 있던 아이콘의 모습. 감춘 뒤에는 macOS가 그리지 않으므로 마지막으로 본 모습이다.
public struct Picture: Codable, Equatable, Sendable {
    public let png: Data
    /// 점 단위 크기.
    public let size: CGSize
    /// 그때 적혀 있던 글자. 지금 글자와 다르면 이 그림은 옛것이다.
    public let title: String
    /// 어두운 배경에 맞춘 밝은 아이콘인지.
    public let isLight: Bool

    /// 그림에 찍힌 점은 0.5pt이다.
    static let scale: CGFloat = 2

    init(png: Data, size: CGSize, title: String, isLight: Bool) {
        (self.png, self.size, self.title, self.isLight) = (png, size, title, isLight)
    }

    /// 무언가 그려진 부분만 잘라 담는다. 비어 있으면 nil.
    init?(_ pixels: Pixels, title: String) {
        guard let ink = pixels.inkBounds, let trimmed = pixels.image?.cropping(to: ink),
              let png = NSBitmapImageRep(cgImage: trimmed).representation(using: .png, properties: [:])
        else { return nil }
        self.init(png: png, size: CGSize(width: ink.width / Self.scale, height: ink.height / Self.scale), title: title, isLight: pixels.isLight)
    }

    /// 밝은 화면에서는 어둡게, 어두운 화면에서는 밝게. 색이 있는 부분은 그대로 둔다.
    public func image(onDark dark: Bool) -> NSImage? {
        guard let image = NSBitmapImageRep(data: png)?.cgImage else { return nil }
        let shown = dark == isLight ? image : Pixels(image)?.invertingGrays().image
        return shown.map { NSImage(cgImage: $0, size: size) }
    }
}

public enum BarCamera {
    /// 한 번 찍은 메뉴바.
    private struct Shot {
        /// 모든 아이콘의 자리. 하나라도 옮겨 갔으면 나머지도 밀리는 중일 수 있다.
        let layout: [DrawnItem]
        /// 찍으려는 앱의 아이콘들.
        let icons: [pid_t: [Pixels]]
        let taken = Date.now
        /// 자리가 이렇게 된 때.
        var since = Date.now
    }

    /// 지금 메뉴바에 온전히 그려져 있는 아이콘들의 모습. 앱마다 왼쪽부터 차례로 담는다.
    ///
    /// 다른 앱의 아이콘은 지금 쓰는 화면에만 제대로 그려지므로 그 화면의 메뉴바만 찍는다.
    ///
    /// 아이콘이 밀리거나 서서히 나타나는 동안에는 macOS가 알려 주는 자리와 그려진 자리가 달라 옆 아이콘이 섞인다.
    /// 그래서 잇달아 찍어 그대로인 것만 쓴다. 스스로 움직이는 아이콘은 자리가 1초 넘게 그대로면 멈춘 것으로 본다.
    /// - Parameter patience: 모두 멈출 때까지 기다릴 시간. 0이면 두 번만 찍어 본다.
    public static func shoot(_ pids: Set<pid_t>, patience: TimeInterval) async -> [pid_t: [Picture]] {
        guard Permission.recordsScreen else { return [:] }
        let end = Date.now + patience
        var still: [pid_t: [Pixels]] = [:]
        var last = await take(pids)
        while let shot = last, !Set(shot.icons.keys).isSubset(of: still.keys) {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, var next = await take(pids) else { break }
            if next.layout == shot.layout {
                next.since = shot.since
                let hasSettled = shot.taken.timeIntervalSince(shot.since) > 1
                for (pid, icons) in shot.icons where hasSettled || next.icons[pid] == icons { still[pid] = icons }
            }
            last = next
            if Date.now >= end { break }
        }
        return await offMain { [still] in
            Dictionary(uniqueKeysWithValues: still.map { pid, icons in
                let titles = MenuBar.items(of: pid).map(MenuBar.title)
                return (pid, icons.enumerated().compactMap { Picture($1, title: titles.indices.contains($0) ? titles[$0] : "") })
            })
        }
    }

    private static func take(_ pids: Set<pid_t>) async -> Shot? {
        let layout = await offMain { MenuBar.drawn(activeOnly: true) }
        let wanted = layout.filter { pids.contains($0.pid) && !$0.isOmitted }.sorted { $0.frame.minX < $1.frame.minX }
        guard let bar = wanted.first?.bar, let image = await capture(bar) else { return nil }
        return await offMain {
            var icons: [pid_t: [Pixels]] = [:]
            for item in wanted {
                let area = item.frame.offsetBy(dx: -bar.minX, dy: -bar.minY)
                    .applying(CGAffineTransform(scaleX: Picture.scale, y: Picture.scale)).integral
                if let pixels = image.cropping(to: area).flatMap(Pixels.init) { icons[item.pid, default: []].append(pixels) }
            }
            return Shot(layout: layout, icons: icons)
        }
    }

    /// 메뉴바 창 하나만 찍어 배경 없이 아이콘만 얻는다. 전체 화면 앱에 가려 있어도 찍힌다.
    private static func capture(_ bar: CGRect) async -> CGImage? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let window = content.windows.first(where: { window in
                  // 화면에 보이는 메뉴바 창은 주인이 적혀 있지 않아 제목으로 찾는다.
                  window.title == "Menubar" && window.windowLayer == 24 && window.frame.origin == bar.origin
                      && window.frame.width == bar.width
              })
        else { return nil }
        // SCStreamConfiguration으로 찍으면 그림 한 장에도 소리 장치까지 열린다.
        let configuration = SCScreenshotConfiguration()
        configuration.width = Int(bar.width * Picture.scale)
        configuration.height = Int(window.frame.height * Picture.scale)
        configuration.showsCursor = false
        configuration.ignoreShadows = true
        return try? await SCScreenshotManager.captureScreenshot(
            contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: configuration).sdrImage
    }
}

/// 아이콘 그림의 점들. RGBA, 알파가 곱해진 값.
struct Pixels: Equatable {
    let width: Int, height: Int
    private(set) var bytes: [UInt8]

    init?(_ image: CGImage) {
        (width, height) = (image.width, image.height)
        bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard Self.context(&bytes, width, height, { $0.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height)) }) != nil
        else { return nil }
    }

    var image: CGImage? {
        var bytes = bytes
        return Self.context(&bytes, width, height) { $0.makeImage() } ?? nil
    }

    private static func context<T>(_ bytes: inout [UInt8], _ width: Int, _ height: Int, _ body: (CGContext) -> T) -> T? {
        bytes.withUnsafeMutableBytes { buffer in
            CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ).map(body)
        }
    }

    /// 무언가 그려진 영역. 비어 있으면 nil.
    var inkBounds: CGRect? {
        var (left, right, top, bottom) = (width, -1, height, -1)
        for y in 0..<height {
            for x in 0..<width where bytes[(y * width + x) * 4 + 3] > 24 {
                (left, right, top, bottom) = (min(left, x), max(right, x), min(top, y), max(bottom, y))
            }
        }
        guard right - left > 2, bottom - top > 2 else { return nil }
        return CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
    }

    private func isGray(_ i: Int) -> Bool {
        let (r, g, b, a) = (Int(bytes[i]), Int(bytes[i + 1]), Int(bytes[i + 2]), Int(bytes[i + 3]))
        return max(r, g, b) - min(r, g, b) <= max(8, a / 8)
    }

    /// 무채색 점의 평균 밝기로, 어두운 배경용으로 그려졌는지 가린다.
    var isLight: Bool {
        var (light, alpha) = (0, 0)
        for i in stride(from: 0, to: bytes.count, by: 4) where bytes[i + 3] > 24 && isGray(i) {
            (light, alpha) = (light + Int(bytes[i]), alpha + Int(bytes[i + 3]))
        }
        return light * 2 >= alpha
    }

    func invertingGrays() -> Pixels {
        var copy = self
        for i in stride(from: 0, to: bytes.count, by: 4) where isGray(i) {
            for c in i..<i + 3 { copy.bytes[c] = bytes[i + 3] - min(bytes[c], bytes[i + 3]) }
        }
        return copy
    }
}

/// 찍어 둔 아이콘 모습을 앱마다 파일 하나로 보관한다.
public struct PictureStore {
    private let folder: URL

    public init(folder: URL) { self.folder = folder }

    public static var standard: PictureStore {
        PictureStore(folder: .applicationSupportDirectory.appending(path: "Bar Folder/Icons"))
    }

    private func file(_ app: String) -> URL { folder.appending(path: app.replacingOccurrences(of: "/", with: "_") + ".json") }

    public func load(_ app: String) -> [Picture] {
        (try? JSONDecoder().decode([Picture].self, from: Data(contentsOf: file(app)))) ?? []
    }

    /// 마지막으로 담은 때.
    func date(_ app: String) -> Date {
        (try? FileManager.default.attributesOfItem(atPath: file(app).path))?[.modificationDate] as? Date ?? .distantPast
    }

    public func save(_ pictures: [Picture], of app: String) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(pictures).write(to: file(app))
    }
}
