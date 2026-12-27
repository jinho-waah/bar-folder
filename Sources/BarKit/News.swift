import AppKit

/// 사용자가 아직 보지 않은 알림이 어느 앱에 있는지.
struct News: Equatable {
    /// 화면에 떠 있는 알림 하나.
    struct Note: Equatable {
        let app: String
        /// 직접 닫을 때까지 떠 있는 알림인지. 아니면 5초쯤 뒤에 저절로 사라지는 배너다.
        let stays: Bool
    }

    /// Dock 아이콘에 배지가 붙은 앱. 배지가 사라지면 함께 사라진다.
    var badged: Set<String> = []
    private(set) var standing: [String: Note] = [:]
    /// 배너가 저절로 사라져서 사용자가 놓쳤을 수 있는 앱. 들여다볼 때까지 적어 둔다.
    private(set) var missed: Set<String> = []
    /// 떠 있는 동안 이미 들여다본 배너.
    private var seen: Set<String> = []

    var apps: Set<String> { badged.union(missed).union(standing.values.map(\.app)) }

    /// - Parameters:
    ///   - notes: 지금 화면에 떠 있는 알림.
    ///   - front: 지금 쓰고 있는 앱. 이 앱의 배너는 사라져도 놓친 것이 아니다.
    ///   - afterLock: 화면이 잠겼다 풀린 뒤 처음 보는 것인지.
    mutating func update(_ notes: [String: Note], front: String? = nil, afterLock: Bool = false) {
        // 직접 닫아야 하는 알림이 사라졌으면 사용자가 닫았거나 앱이 거둔 것이다. 잠긴 사이에 사라졌으면 알림 센터로 들어간 것이다.
        let gone = standing.filter { id, note in notes[id] == nil && (!note.stays || afterLock) && !seen.contains(id) && note.app != front }
        // 잠금이 풀리면서 같은 알림이 다른 이름표를 달고 다시 떴을 수 있다.
        missed.formUnion(Set(gone.values.map(\.app)).subtracting(afterLock ? notes.values.map(\.app) : []))
        standing = notes
        seen.formIntersection(notes.keys)
    }

    /// 앱을 쓰거나 폴더에서 아이콘을 눌러 보았다. 아직 떠 있는 알림의 점은 알림과 함께 사라진다.
    mutating func looked(at apps: some Sequence<String>) {
        let apps = Set(apps)
        missed.subtract(apps)
        seen.formUnion(standing.filter { apps.contains($0.value.app) }.keys)
    }

    /// 알림 센터를 열어 모두 보았다.
    mutating func lookedAtAll() { looked(at: apps) }
}

/// 폴더에 담긴 앱들이 있는 자리.
///
/// 아이콘은 앱 안에 든 다른 앱이 띄우기도 한다. Orca의 아이콘은 Orca 안의 Orca Menu Bar가 띄우지만 알림은 Orca의 이름으로 온다.
struct Homes: Equatable {
    /// 자리마다 번들 ID.
    var apps: [String: String] = [:]

    /// 이 자리에 있는 앱의 일을 대신 나타낼 담긴 앱. 바로 그 앱이 담겨 있으면 그 앱이고, 아니면 한 묶음에 든 앱이다.
    func app(at path: String) -> String? {
        if let app = apps[path] { return app }
        let bundle = Self.bundle(of: path)
        return apps.filter { Self.bundle(of: $0.key) == bundle }.min { $0.key < $1.key }?.value
    }

    /// 앱 안에 든 앱이면 가장 바깥 앱의 자리.
    static func bundle(of path: String) -> String {
        path.range(of: ".app/").map { path[..<$0.lowerBound] + ".app" } ?? path
    }
}

/// 화면 오른쪽 위에 뜨는 알림.
struct Banners {
    static let centerID = "com.apple.notificationcenterui"

    struct Banner {
        /// 앱 이름을 알아보는 데만 쓰고 남기지 않는다.
        let text: String
        let stays: Bool
    }

    /// 알림마다 붙은 이름표와 그 알림.
    var found: [String: Banner] = [:]
    /// 알림이 뜬 것이 아니라 사용자가 알림 센터를 열었는지.
    var isCenterOpen = false

    /// 떠 있는 것이 없으면 nil.
    static func onScreen() -> Banners? {
        guard let pid = MenuBar.pid(of: centerID) else { return nil }
        // 바탕화면 위젯도 이 프로그램의 창이다.
        let windows = AXUIElement.app(pid).elements(kAXWindowsAttribute).filter { $0.string(kAXSubroleAttribute) == kAXSystemDialogSubrole }
        guard !windows.isEmpty else { return nil }
        var banners = Banners()
        func look(_ element: AXUIElement, _ depth: Int) {
            if let kind = element.string(kAXSubroleAttribute), kind.hasPrefix("AXNotificationCenter") {
                guard let id = element.string(kAXIdentifierAttribute), let text = element.string(kAXDescriptionAttribute) else { return }
                banners.found[id] = Banner(text: text, stays: kind.contains("Alert"))
            } else if element.string(kAXIdentifierAttribute) == "widget-editor-button" {
                banners.isCenterOpen = true
            } else if depth < 7 {
                element.children.forEach { look($0, depth + 1) }
            }
        }
        windows.forEach { look($0, 0) }
        return banners
    }

    /// 설명은 앱 이름으로 시작한다. ‘ChatGPT’와 ‘ChatGPT Dot’처럼 겹치면 긴 이름이 맞다.
    /// - Parameter names: 앱 이름과, 그 앱을 가리키는 값.
    static func owner(of text: String, among names: [String: String]) -> String? {
        names.filter { name, _ in
            guard !name.isEmpty, text.hasPrefix(name) else { return false }
            return text.dropFirst(name.count).first.map { !$0.isLetter && !$0.isNumber } ?? true
        }.max { $0.key.count < $1.key.count }?.value
    }
}

/// 폴더에 담긴 앱에 새 알림이 오는지 지켜본다. 화면에 뜨는 알림과 Dock 아이콘의 배지를 본다.
///
/// macOS는 다른 앱에 온 알림을 알려 주지 않는다. 그래서 집중 모드처럼 배너가 뜨지 않을 때는 Dock 배지가 붙는 앱만 알 수 있다.
@MainActor
final class NewsWatch {
    private let onChange: (Set<String>) -> Void
    private var news = News() { didSet { if news.apps != oldValue.apps { onChange(news.apps) } } }
    private var homes = Homes()
    private var badges: Task<Void, Never>?
    private var center: (pid: pid_t, observer: AXObserver)?
    private var looking: Task<Void, Never>?
    /// 떠 있는 알림마다 어느 앱의 것인지. 담기지 않은 앱이면 빈 글자.
    private var owners: [String: String] = [:]
    private var activation: Any?

    init(onChange: @escaping (Set<String>) -> Void) { self.onChange = onChange }

    /// 이 앱들을 지켜본다. 앱이 켜지거나 꺼지면 다시 불러 준다.
    func follow(_ apps: Set<String>) {
        let running = apps.flatMap { id in NSRunningApplication.runningApplications(withBundleIdentifier: id).compactMap(\.path).map { ($0, id) } }
        let new = Homes(apps: Dictionary(running) { first, _ in first })
        if new != homes { (homes, owners) = (new, [:]) }
        // 꺼졌거나 폴더에서 뺀 앱은 눌러 볼 아이콘이 없으므로 점도 남기지 않는다.
        news.looked(at: news.missed.subtracting(homes.apps.values))
        followBadges()
        followBanners(!apps.isEmpty)
        guard activation == nil else { return }
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let path = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.path
            MainActor.assumeIsolated { self?.looked(at: [path.flatMap { self?.homes.app(at: $0) }].compactMap { $0 }) }
        }
    }

    func looked(at apps: [String]) { news.looked(at: apps) }

    // MARK: Dock 배지

    /// 배지가 바뀌었다고 알려 주는 것이 없어 이따금 묻는다. 담긴 앱만 물으므로 한 번에 0.2ms도 걸리지 않는다.
    private func followBadges() {
        badges?.cancel()
        let homes = homes
        guard !homes.apps.isEmpty else { return news.badged = [] }
        badges = Task {
            var icons = await offMain { Self.dockIcons(homes) }
            // 막 켜진 앱은 조금 뒤에 Dock에 나타나므로 한 번 더 찾는다.
            var mustFind = true
            while !Task.isCancelled {
                let labels = await offMain { icons.map { ($0.app, $0.icon.dockBadge) } }
                guard !Task.isCancelled else { return }
                news.badged = Set(labels.filter { $0.1 ?? false }.map(\.0))
                try? await Task.sleep(for: .seconds(5), tolerance: .seconds(3))
                if mustFind || labels.contains(where: { $0.1 == nil }) { icons = await offMain { Self.dockIcons(homes) } }
                mustFind = false
                if icons.isEmpty { return }
            }
        }
    }

    private nonisolated static func dockIcons(_ homes: Homes) -> [(app: String, icon: AXUIElement)] {
        guard let dock = MenuBar.pid(of: "com.apple.dock") else { return [] }
        return AXUIElement.app(dock).children.flatMap(\.children).compactMap { icon in
            (icon.value(kAXURLAttribute) as? URL).flatMap { homes.app(at: $0.standardizedFileURL.path) }.map { ($0, icon) }
        }
    }

    // MARK: 화면에 뜨는 알림

    private func followBanners(_ isNeeded: Bool) {
        guard isNeeded, let pid = MenuBar.pid(of: Banners.centerID), pid != center?.pid else { return }
        if let center { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(center.observer), .commonModes) }
        center = nil
        var made: AXObserver?
        AXObserverCreate(pid, { _, _, _, watch in
            guard let watch else { return }
            MainActor.assumeIsolated { Unmanaged<NewsWatch>.fromOpaque(watch).takeUnretainedValue().look() }
        }, &made)
        guard let made, AXObserverAddNotification(made, .app(pid), kAXWindowCreatedNotification as CFString, Unmanaged.passUnretained(self).toOpaque()) == .success
        else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(made), .commonModes)
        center = (pid, made)
        // 직접 닫을 때까지 남는 알림이 이미 떠 있을 수 있다.
        look()
    }

    /// 알림이 떠 있는 동안 어느 앱의 것인지 본다. 이어서 뜨는 알림은 같은 창에 나타나므로 창이 사라질 때까지 본다.
    func look() {
        guard looking == nil else { return }
        looking = Task {
            for count in 0... {
                var shown = await offMain { Banners.onScreen() }
                // 다른 알림이 끼어들 때 잠깐 비기도 한다. 떠 있던 것이 없어졌으면 한 번 더 본다.
                if news.standing.keys.contains(where: { shown?.found[$0] == nil }) {
                    try? await Task.sleep(for: .seconds(0.5))
                    shown = await offMain { Banners.onScreen() }
                }
                guard !Task.isCancelled else { return }
                // 잠긴 화면에서는 읽히지 않을 뿐 알림을 닫은 것이 아니다. 풀릴 때까지 그대로 둔다.
                if MenuBar.isScreenLocked { break }
                saw(shown ?? Banners())
                // 창이 막 생겼을 때는 아직 비어 있을 수 있다.
                if shown == nil, count > 5 { break }
                try? await Task.sleep(for: .seconds(count < 6 ? 0.5 : 2))
            }
            looking = nil
        }
    }

    /// 화면 잠금이 풀렸다.
    func unlocked() {
        looking?.cancel()
        looking = Task {
            // 막 풀렸을 때는 아직 읽히지 않는다.
            try? await Task.sleep(for: .seconds(3))
            let shown = await offMain { Banners.onScreen() }
            guard !Task.isCancelled else { return }
            looking = nil
            // 그사이 다시 잠겼으면 다음에 풀릴 때 본다.
            guard !MenuBar.isScreenLocked else { return }
            saw(shown ?? Banners(), afterLock: true)
            look()
        }
    }

    private func saw(_ shown: Banners, afterLock: Bool = false) {
        if shown.isCenterOpen { return news.lookedAtAll() }
        // 앱 이름을 모두 묻는 데 10ms쯤 든다. 오래 떠 있는 알림을 볼 때마다 다시 묻지 않는다.
        let new = shown.found.filter { owners[$0.key] == nil }
        if !new.isEmpty {
            let names = names()
            owners.merge(new.mapValues { Banners.owner(of: $0.text, among: names).flatMap(homes.app(at:)) ?? "" }) { $1 }
        }
        owners = owners.filter { shown.found[$0.key] != nil }
        var notes: [String: News.Note] = [:]
        for (id, banner) in shown.found {
            if let app = owners[id], !app.isEmpty { notes[id] = News.Note(app: app, stays: banner.stays) }
        }
        news.update(notes, front: NSWorkspace.shared.frontmostApplication?.path.flatMap(homes.app(at:)), afterLock: afterLock)
    }

    /// 앱 이름과 그 앱이 있는 자리. 이름이 비슷한 다른 앱의 알림을 담긴 앱의 것으로 알지 않도록 켜져 있는 앱을 모두 견준다.
    private func names() -> [String: String] {
        let running = NSWorkspace.shared.runningApplications.compactMap { app in app.localizedName.flatMap { name in app.path.map { (name, $0) } } }
        // 안에 든 앱만 켜져 있어도 알림은 바깥 앱의 이름으로 올 수 있다.
        let outer = homes.apps.keys.map(Homes.bundle).map { (URL(filePath: $0).deletingPathExtension().lastPathComponent, $0) }
        return Dictionary(outer + running) { first, second in homes.apps[first] != nil ? first : second }
    }
}

private extension NSRunningApplication {
    var path: String? { bundleURL?.standardizedFileURL.path }
}

private extension AXUIElement {
    /// Dock 아이콘에 배지가 붙어 있는지. 사라진 아이콘이면 nil.
    var dockBadge: Bool? {
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(self, "AXStatusLabel" as CFString, &value) {
        case .success: return !((value as? String) ?? "").isEmpty
        case .invalidUIElement, .cannotComplete: return nil
        default: return false
        }
    }
}
