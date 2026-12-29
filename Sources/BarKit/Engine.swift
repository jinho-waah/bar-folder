import AppKit
import Observation

/// 메뉴바에 아이콘을 둔 앱.
public struct BarApp: Identifiable, Equatable {
    /// 번들 ID.
    public let id: String
    public let pid: pid_t
    public let name: String
    public let icon: NSImage
    public internal(set) var items: [BarItem]

    /// 지금 켜져 있는지.
    public var isRunning: Bool { pid > 0 }

    public static func == (a: BarApp, b: BarApp) -> Bool { (a.id, a.pid, a.name, a.items) == (b.id, b.pid, b.name, b.items) }

    init(id: String, pid: pid_t, name: String, icon: NSImage, items: [BarItem]) {
        (self.id, self.pid, self.name, self.icon, self.items) = (id, pid, name, icon, items)
    }

    /// 지금은 아이콘이 없는 앱. 켜져서 아이콘이 생겼을 때와 같은 이름과 그림으로 나타낸다. 설치되어 있지 않으면 nil.
    init?(idle id: String) {
        guard let face = URL.app(id).flatMap(Self.face) else { return nil }
        self.init(
            id: id, pid: NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.processIdentifier ?? 0,
            name: face.name, icon: NSWorkspace.shared.icon(forFile: face.icon.path), items: [])
    }

    /// 꺼져 있는 앱을 나타낼 이름과, 그림을 가져올 앱. macOS에 딸린 앱이면 nil.
    ///
    /// 다른 앱 안에 든 앱도 제 이름과 제 그림으로 나타낸다. 품고 있는 앱의 것을 쓰면 둘을 함께 담았을 때 가릴 수 없다(ChatGPT와 그 안의 ChatGPT Dot).
    /// 제 이름이나 제 그림이 없는 도우미만 품고 있는 앱의 것을 빌린다.
    /// - Parameter app: 그 앱이 있는 곳.
    static func face(of app: URL) -> (name: String, icon: URL)? {
        guard let outer = app.enclosingApps.first, !outer.path.hasPrefix("/System/Library/"), Bundle(url: outer) != nil else { return nil }
        let own = Bundle(url: app)
        func name(_ bundle: Bundle?) -> String? {
            ["CFBundleDisplayName", "CFBundleName"].lazy.compactMap { bundle?.object(forInfoDictionaryKey: $0) as? String }.first { !$0.isEmpty }
        }
        let hasIcon = ["CFBundleIconFile", "CFBundleIconName"].contains { own?.object(forInfoDictionaryKey: $0) != nil }
        return (name(own) ?? name(Bundle(url: outer)) ?? outer.deletingPathExtension().lastPathComponent, hasIcon ? app : outer)
    }

    /// 찍어 둔 모습을 아이콘마다 붙인다. 적힌 글자가 그 뒤로 바뀌었으면 옛 모습이므로 붙이지 않는다.
    /// 앱이 스스로 남긴 그림은 늘 지금 모습이므로 글자를 견주지 않는다.
    func showing(_ pictures: [Picture]) -> BarApp {
        var copy = self
        for n in items.indices {
            let last = pictures.indices.contains(n) ? pictures[n] : nil
            copy.items[n].picture = items[n].title == nil || last?.title == nil || last?.title == items[n].title ? last : nil
        }
        return copy
    }
}

/// 앱의 메뉴바 아이콘 하나.
public struct BarItem: Identifiable, Equatable {
    public var id: String { "\(app)#\(index)" }
    public let app: String
    public let pid: pid_t
    /// 한 앱에 아이콘이 여럿이면 몇 번째인지.
    public let index: Int
    /// 적혀 있던 글자. 감추거나 자리가 모자라 생략된 아이콘은 알 수 없을 때가 있다.
    let title: String?
    /// 메뉴바에 있던 모습.
    public internal(set) var picture: Picture?
}

/// 폴더 구성을 메뉴바에 반영하고, 폴더 속 아이콘을 열어 준다.
@MainActor
@Observable
public final class Engine {
    public enum State: Equatable {
        case ready, needsPermission
        /// 메뉴 막대 설정이 있는 폴더를 아직 허용받지 못했다.
        case needsSettings
        /// macOS가 메뉴 막대 설정을 저장하는 방식이 달라졌다.
        case unsupported
        /// 폴더 아이콘이 메뉴바에 없다. 이때 감추면 아이콘에 닿을 길이 없어지므로 감추지 않는다.
        case iconMissing
        /// 메뉴바가 설정을 따르지 않는다. 메뉴바를 다시 시작하면 풀린다.
        case stuck
    }

    public private(set) var state = Permission.controlsApps ? State.ready : .needsPermission
    /// 아이콘을 가진 앱. 폴더에 담긴 앱과 그렇지 않은 앱이 모두 들어 있다.
    public private(set) var apps: [BarApp] = []
    /// 담지 않았지만 자리가 모자라 지금 화면에 보이지 않는 앱.
    public var unseen: [BarApp] { apps.filter { unseenPIDs.contains($0.pid) } }
    private var unseenPIDs: Set<pid_t> = []
    /// 폴더에 담을 수 있는 앱. 사용자가 시스템 설정 ▸ 메뉴 막대에서 켜 둔 앱은 모두 있고, 끈 앱은 없다.
    public var choices: [BarApp] {
        (apps.filter { !switchedOff.contains($0.id) } + idle).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    /// 켜 두었지만 지금은 아이콘이 없는 앱. 미리 담아 두면 켜질 때 폴더에 나타난다.
    private var idle: [BarApp] = []
    /// 사용자가 시스템 설정 ▸ 메뉴 막대에서 꺼 둔 앱. 폴더에 담겨 있어도 보이지 않는다.
    public private(set) var switchedOff: Set<String> = [] {
        didSet { if switchedOff != oldValue { followApps() } }
    }
    public var folders: [Folder] {
        didSet {
            guard folders != oldValue else { return }
            store.save(folders)
            // 이름이나 아이콘만 바꾼 것이면 메뉴바를 다시 살필 일이 없다.
            guard grouped != Set(oldValue.flatMap(\.apps)) else { return }
            followApps()
            setNeedsApply()
        }
    }
    /// 폴더에 담긴 앱 가운데 아직 보지 않은 알림이 있는 앱.
    public private(set) var news: Set<String> = []
    /// 감춘 아이콘을 모두 메뉴바에 꺼내 둔다. 시스템 설정의 ‘Bar Folder에 담긴 앱’ 스위치와 같은 것이다.
    public var isPaused = false { didSet { setNeedsApply() } }
    /// 폴더 속 아이콘을 앱 아이콘 대신 메뉴바에 있던 모습으로 보인다. 화면 기록 권한이 있어야 한다.
    public var showsPictures: Bool {
        get { wantsPictures && recordsScreen }
        set { wantsPictures = newValue }
    }
    private var wantsPictures: Bool { didSet { defaults.set(wantsPictures, forKey: "showsPictures") } }
    /// 물어보는 데 몇 ms가 걸려, 폴더를 그릴 때마다 묻지 않고 `refresh`에서 한 번만 묻는다.
    private var recordsScreen = Permission.recordsScreen

    @ObservationIgnored private let hider: Hider
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let store: FolderStore
    @ObservationIgnored private let pictures: PictureStore
    @ObservationIgnored private lazy var newsWatch = NewsWatch { [weak self] in self?.news = $0 }
    @ObservationIgnored private lazy var livePictures = LivePictures { [weak self] app, picture, drawn in
        // 그 뒤에 메뉴바에서 찍은 것이 있으면 그것이 지금 모습이다.
        if let self, drawn > pictures.date(app) { keep([picture], of: app) }
    }
    @ObservationIgnored private var opensSettings = false {
        didSet { if opensSettings, following == nil { following = hider.follow { [weak self] in self?.switchesChanged() } } }
    }
    @ObservationIgnored private var following: Any?
    /// 폴더에서 눌러 잠깐 메뉴바에 나와 있는 앱과, 그 아이콘에서 뜬 것들.
    @ObservationIgnored private var visitors: Set<String> = []
    /// 꺼낸 아이콘에 자리를 내주려고 담지 않은 아이콘까지 잠시 감췄는지.
    @ObservationIgnored private var isClearing = false
    @ObservationIgnored private var popups: Popups?
    @ObservationIgnored private var visit: Task<Void, Never>?
    @ObservationIgnored private var applying: Task<Void, Never>?
    @ObservationIgnored private var mustApplyAgain = false
    /// 메뉴바의 배치가 바뀔 때마다 오는 신호.
    @ObservationIgnored private var barSignal: Signal?
    @ObservationIgnored private var checking: Task<Void, Never>?
    @ObservationIgnored private var mustCheckAgain = false
    /// 마지막으로 무언가를 감춘 때.
    @ObservationIgnored private var hiddenAt = Date.distantPast
    /// 감추면서 난 자리에 생략되었던 아이콘이 다시 보일 수 있는지.
    @ObservationIgnored private var hasMadeRoom = false
    /// 감췄는데도 나와 있어서, 다시 감추려고 잠깐 빼놓은 앱.
    @ObservationIgnored private var strays: Set<String> = []
    /// 모습을 몰라서 꺼내 본 앱. 아이콘이 없는 앱일 수도 있으므로 한 번만 꺼내 본다.
    @ObservationIgnored private var triedToPhotograph: Set<pid_t> = []
    /// 여러 번 다시 감춰도 들어가지 않은 앱. 다시 켜질 때까지 그대로 둔다.
    @ObservationIgnored private var stubborn: Set<pid_t> = []
    @ObservationIgnored private var permissionWait: Task<Void, Never>?
    @ObservationIgnored private var observers: [Any] = []
    @ObservationIgnored private lazy var lock = ScreenLock(onChange: { [weak self] in self?.lockChanged($0) })
    /// 메뉴바가 읽히기를 기다리고 있으면 그 기다림. 살필 일이 새로 생기면 그만두게 한다.
    @ObservationIgnored private var barWait: Task<Void, Never>?
    /// 잠기지 않았는데도 메뉴바가 읽히지 않기 시작한 때.
    @ObservationIgnored private var unreadSince: ContinuousClock.Instant?
    /// 이때부터 메뉴바를 읽어 본다. 잠금이 풀린 뒤 1초 남짓은 아직 읽히지 않는다.
    @ObservationIgnored private var barReadable = ContinuousClock.now

    public init(defaults: UserDefaults = .standard, pictures: PictureStore = .standard) {
        self.defaults = defaults
        store = FolderStore(defaults: defaults)
        hider = Hider(defaults: defaults)
        self.pictures = pictures
        wantsPictures = defaults.object(forKey: "showsPictures") as? Bool ?? true
        folders = store.load()
    }

    public func start() {
        AXUIElement.limitWaiting(to: 0.5)
        opensSettings = Permission.opensSettings(defaults)
        if state == .ready, !opensSettings { state = .needsSettings }
        Hider.registerShelf()
        observe()
        setNeedsApply()
        Task { await refresh() }
    }

    /// 끝나기 전에 모두 되돌린다. 감춘 것은 앱이 끝나도 그대로 남기 때문이다.
    public func stop() {
        // 되돌린 것을 스스로 보고 다시 감추지 않게 한다.
        following = nil
        giveBack()
    }

    private func giveBack() {
        if opensSettings { _ = hider.hide([]) }
    }

    /// 메뉴 막대 설정을 열게 해 달라고 묻는다.
    public func requestSettings() {
        opensSettings = Permission.requestSettings(defaults)
        setNeedsApply()
    }

    /// 어느 앱에 어떤 아이콘이 있는지 다시 읽는다.
    public func refresh() async {
        guard Permission.controlsApps else { return setNeedsApply() }
        let grouped = grouped
        let known = Dictionary(apps.map { ($0.id, $0.items.count) }) { first, _ in first }.filter { grouped.contains($0.key) }
        let (found, seen, records) = await offMain { [pictures] in
            // 화면을 옮겨 가는 동안에는 잠깐 어느 메뉴바도 쓰는 것으로 나오지 않는다.
            let drawn = poll(for: 0.5, every: 50_000) { () -> [DrawnItem]? in
                let drawn = MenuBar.drawn()
                return drawn.contains(where: \.isActive) ? drawn : nil
            } ?? MenuBar.drawn()
            // 감춰 둔 아이콘은 앱도 메뉴바도 모른다고 하기도 한다. 담긴 앱은 켜져 있으면 아이콘이 있는 것으로 본다.
            let found = Self.scan(drawn) { id in grouped.contains(id) ? known[id] ?? max(1, pictures.load(id).count) : 0 }
            return (found.map { $0.showing(pictures.load($0.id)) }, MenuBar.visible(drawn), Permission.recordsScreen)
        }
        recordsScreen = records
        let sorted = found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        // 바뀐 것이 없으면 폴더들을 다시 그리지 않게 한다.
        if sorted != apps { apps = sorted }
        lookAtSwitches()
        followApps()
        checkHidden()
        if state != .ready { setNeedsApply() }
        guard let seen else { return }
        // 사용자가 직접 꺼 둔 아이콘은 보이지 않는 게 맞다.
        unseenPIDs = Set(apps.filter { !grouped.contains($0.id) && !seen.contains($0.pid) && !switchedOff.contains($0.id) }.map(\.pid))
    }

    // MARK: 열기

    /// 아이콘을 메뉴바에 잠깐 꺼내 눌러 준다. 메뉴나 창은 원래 자리에 원래대로 뜬다.
    ///
    /// 뜬 것이 닫히거나 사용자가 다른 곳을 누르면 아이콘을 다시 감춘다. 이어서 다른 아이콘을 열면 앞의 것은 바로 들어간다.
    public func open(_ item: BarItem, button: MouseButton = .left) {
        startVisit { [self] in
            visitors = [item.app]
            arrange()
            let didOpen = await withRoom(for: item) { icon in
                let popups = Popups(of: item.pid)
                guard await offMain({ Mouse.click(menuBar: CGPoint(x: icon.midX, y: icon.midY), button) }) else { return false }
                newsWatch.looked(at: [item.app])
                self.popups = popups
                // 나온 김에 지금 모습을 찍어 둔다. 그사이 들어갔으면 버린다.
                let shot = Task { _ = await photograph([item.app]) }
                await stay(icon, popups)
                shot.cancel()
                return true
            }
            await putBack()
            if !didOpen, !Task.isCancelled { NSSound.beep() }
        }
    }

    /// 꺼내 둔 아이콘이 있으면 들여보낸다.
    public func endVisit() {
        if !visitors.isEmpty { startVisit(putBack) }
    }

    /// 하던 일을 그만두게 하고, 정리가 끝나면 새 일을 시작한다.
    private func startVisit(_ work: @escaping @MainActor () async -> Void) {
        let previous = visit
        previous?.cancel()
        visit = Task {
            await previous?.value
            if !Task.isCancelled { await work() }
        }
    }

    /// 꺼낸 아이콘이 제자리를 잡으면 이어서 한다.
    ///
    /// 자리가 모자라면 그동안 macOS의 « 단추로 앱 메뉴 위까지 펼친다. 그래도 모자라면 담지 않은 아이콘까지 잠시 감춘다.
    private func withRoom(for item: BarItem, _ work: (CGRect) async -> Bool) async -> Bool {
        if let icon = await offMain({ MenuBar.settledIcon(of: item.pid, item.index) }) { return Task.isCancelled ? false : await work(icon) }
        if !Task.isCancelled, await offMain({ MenuBar.unfold(true) }) {
            let icon = await offMain { MenuBar.settledIcon(of: item.pid, item.index, overMenus: true) }
            let isDone = if let icon, !Task.isCancelled { await work(icon) } else { false }
            _ = await offMain { MenuBar.unfold(false) }
            if icon != nil { return isDone }
        }
        guard !Task.isCancelled else { return false }
        let before = await drawnPIDs()
        isClearing = true
        arrange()
        // 다른 아이콘이 물러나는 데 1초쯤 걸린다.
        let icon = await offMain { MenuBar.settledIcon(of: item.pid, item.index, within: 2.5) }
        guard !Task.isCancelled else { return false }
        if let icon { return await work(icon) }
        // 하나도 비키지 않았으면 자리가 아니라 메뉴바가 문제다.
        if state == .ready, await before.isSubset(of: drawnPIDs()) { state = .stuck }
        return false
    }

    /// 볼일이 끝날 때까지 기다린다.
    private func stay(_ icon: CGRect, _ popups: Popups) async {
        var clickedElsewhere = false
        let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            guard let point = event.cgEvent?.location, !icon.insetBy(dx: 0, dy: -8).contains(point),
                  !popups.open().contains(where: { $0.frame.contains(point) })
            else { return }
            clickedElsewhere = true
        }
        defer { monitor.map(NSEvent.removeMonitor) }
        let began = Date.now
        var hasOpened = false
        while !Task.isCancelled, !clickedElsewhere {
            let isOpen = await offMain { !popups.open().isEmpty }
            // 누르면 켜지고 꺼지기만 하는 아이콘은 바뀐 모습을 볼 수 있게 잠시 둔다.
            if !isOpen, hasOpened || began.timeIntervalSinceNow < -4 { return }
            hasOpened = hasOpened || isOpen
            try? await Task.sleep(for: .milliseconds(80))
        }
    }

    /// 꺼냈던 아이콘을 다시 감춘다. 그사이 다른 아이콘을 열었으면 그쪽에 맡긴다.
    ///
    /// 창이 닫히는 도중에 감추면 앱이 아직 열려 있는 줄 알고 다음 클릭부터 무시하기도 한다. 그래서 닫히기를 잠시 기다린다.
    private func putBack() async {
        guard !Task.isCancelled else { return }
        if let popups { _ = await offMain { poll(for: 1, every: 30_000) { popups.open().isEmpty ? true : nil } } }
        (visitors, popups, isClearing) = ([], nil, false)
        arrange()
    }

    // MARK: 모습

    /// 폴더 속 아이콘을 잠깐 메뉴바에 꺼내 지금 모습을 찍는다.
    public func refreshPictures(in folder: Folder) {
        let members = Set(folder.apps).subtracting(switchedOff)
        let items = apps.filter { members.contains($0.id) }.compactMap(\.items.first)
        if showsPictures { startVisit { await self.bringOut(items, makesRoom: true) } }
    }

    /// 모습을 모르는 아이콘을 잠깐 메뉴바에 꺼내 찍는다. 스스로 하는 일이라 자리를 내려고 다른 아이콘을 치우지는 않는다.
    private func photographUnknown() {
        guard showsPictures, !isPaused, visitors.isEmpty else { return }
        let unknown = Self.running(grouped.subtracting(hider.off(among: grouped))).filter { app, pid in
            pictures.load(app).isEmpty && !triedToPhotograph.contains(pid)
        }
        guard !unknown.isEmpty else { return }
        triedToPhotograph.formUnion(unknown.values)
        startVisit { await self.bringOut(unknown.map { BarItem(app: $0, pid: $1, index: 0, title: nil) }, makesRoom: false) }
    }

    /// 한꺼번에 꺼내 찍고, 자리가 모자라 나오지 못한 것은 다시 꺼내 찍는다.
    private func bringOut(_ items: [BarItem], makesRoom: Bool) async {
        var left = items
        while let first = left.first, !Task.isCancelled {
            visitors = Set(left.map(\.app))
            arrange()
            var taken: Set<String> = []
            if makesRoom {
                _ = await withRoom(for: first) { _ in
                    taken = await photograph(visitors)
                    return true
                }
            } else if await offMain({ MenuBar.settledIcon(of: first.pid, first.index) }) != nil {
                taken = await photograph(visitors)
            }
            // 맨 앞의 것은 찍지 못했어도 또 꺼내지 않는다.
            left.removeAll { $0.app == first.app || taken.contains($0.app) }
        }
        await putBack()
    }

    /// 지금 메뉴바에 보이는 모습을 찍어 둔다. 기다려도 아이콘이 멈추지 않으면 전에 찍은 것을 그대로 쓴다.
    /// - Returns: 찍은 앱.
    private func photograph(_ members: Set<String>) async -> Set<String> {
        guard showsPictures, !members.isEmpty else { return [] }
        let pids = Self.running(members)
        let shots = await BarCamera.shoot(Set(pids.values))
        guard !Task.isCancelled else { return [] }
        let taken = pids.filter { shots[$0.value] != nil }
        for (id, pid) in taken { keep(shots[pid] ?? [], of: id) }
        return Set(taken.keys)
    }

    private func keep(_ shot: [Picture], of app: String) {
        pictures.save(shot, of: app)
        if let n = apps.firstIndex(where: { $0.id == app }) { apps[n] = apps[n].showing(shot) }
    }

    private static func running(_ apps: Set<String>) -> [String: pid_t] {
        let pids = NSWorkspace.shared.runningApplications.compactMap { app in
            app.bundleIdentifier.flatMap { apps.contains($0) ? ($0, app.processIdentifier) : nil }
        }
        return Dictionary(pids) { first, _ in first }
    }

    // MARK: 감추기

    private func setNeedsApply() {
        guard applying == nil else {
            mustApplyAgain = true
            // 메뉴바가 읽히기를 기다리던 중이면 바로 다시 본다.
            barWait?.cancel()
            return
        }
        applying = Task {
            repeat {
                mustApplyAgain = false
                await apply()
            } while mustApplyAgain
            applying = nil
        }
    }

    /// 감춰도 되는지 살피고, 모습을 모르는 아이콘은 찍어 둔 뒤 감춘다.
    private func apply() async {
        guard Permission.controlsApps else {
            giveBack()
            waitForPermission()
            return state = .needsPermission
        }
        guard opensSettings else { return state = .needsSettings }
        guard !hider.isOwnOff else {
            giveBack()
            return state = .iconMissing
        }
        if barReadable > .now { try? await Task.sleep(until: barReadable, clock: .continuous) }
        let heard = lock.heard
        let bar = await offMain { () -> (isDrawn: Bool?, isLocked: Bool) in
            let isDrawn = MenuBar.waitForOwnIcon(3)
            return (isDrawn, isDrawn == nil && MenuBar.isScreenLocked)
        }
        if bar.isLocked { lock.noteLocked(askedAt: heard) }
        guard let isDrawn = bar.isDrawn else {
            // 화면이 잠겨 메뉴바가 읽히지 않는다. 감춘 것은 그대로 두고, 읽힐 때 다시 본다.
            if !mustApplyAgain { await untilBarMayBeRead() }
            return mustApplyAgain = true
        }
        unreadSince = nil
        guard isDrawn else {
            giveBack()
            return state = .iconMissing
        }
        if state != .stuck { state = .ready }
        followBar()
        if !isPaused {
            // 찍으려면 메뉴바가 가라앉기를 기다려야 한다. 모습을 아는 아이콘은 바로 감춘다.
            _ = await photograph(grouped.subtracting(hider.hidden(among: grouped)).filter { pictures.load($0).isEmpty })
        }
        arrange()
        photographUnknown()
    }

    /// 메뉴바가 읽히지 않을 때, 다시 읽어 볼 만할 때까지 기다린다. 그사이 살필 일이 새로 생기면 바로 돌아온다.
    ///
    /// 잠겨 있으면 풀릴 때까지는 읽히지 않으므로 그때까지 쉰다. 2초마다 읽어 보던 때에는 잠긴 내내 헛돌았다.
    /// 다른 까닭이면(메뉴바가 다시 켜지는 중이거나 막 풀린 뒤) 곧 읽히므로 자주 보다가, 그래도 안 되면 드물게 본다.
    private func untilBarMayBeRead() async {
        let pause = Task {
            if lock.isLocked {
                unreadSince = nil
                await lock.untilUnlocked()
            } else {
                let since = unreadSince ?? .now
                unreadSince = since
                try? await Task.sleep(for: Self.retryDelay(after: .now - since))
            }
        }
        barWait = pause
        await pause.value
        barWait = nil
    }

    /// 잠기지 않았는데도 메뉴바가 읽히지 않을 때 다음에 읽어 보기까지 둘 사이. 10초까지는 2초마다, 그 뒤로는 30초까지 늘린다.
    /// - Parameter unread: 읽히지 않은 지 얼마나 되었는지. 살필 일이 몰려 여러 번 읽었다고 더 늘리지 않도록 횟수가 아니라 시간으로 정한다.
    nonisolated static func retryDelay(after unread: Duration) -> Duration {
        min(.seconds(30), max(.seconds(2), unread / 5))
    }

    private var grouped: Set<String> { Set(folders.flatMap(\.apps)) }

    /// 지금 있어야 할 대로 감추고 꺼낸다. 바로 끝나는 일이라 언제 불러도 된다.
    private func arrange() {
        guard state == .ready || state == .stuck else { return }
        // 모두 꺼내 둔 동안에는 손님을 따로 꺼낼 일이 없다.
        let showsAll = isPaused && !isClearing
        guard let new = hider.hide(toHide, except: showsAll ? [] : visitors.union(strays), isShelfOn: showsAll) else { return state = .unsupported }
        guard !new.isEmpty else { return }
        (hiddenAt, hasMadeRoom) = (.now, true)
        checkHidden()
    }

    private var toHide: Set<String> { grouped.union(isClearing ? apps.map(\.id) : []) }

    /// 감춘 아이콘이 정말 들어갔는지 보고, 나와 있으면 다시 감춘다.
    ///
    /// macOS는 앱이 켜질 때 그 앱의 스위치만 보고 아이콘을 띄운다. 그래서 감춰 둔 앱도 다시 켜지면 나온다. 목록에서 뺐다가 다시 넣어야 들어간다.
    /// 거듭해도 하나도 들어가지 않으면 메뉴바가 설정을 따르지 않는 것이다.
    private func checkHidden() {
        guard checking == nil else { return mustCheckAgain = true }
        checking = Task {
            var tries = 0
            repeat {
                // 배치가 바뀌면 신호가 화면마다 하나씩 잇달아 온다.
                try? await Task.sleep(for: .milliseconds(100))
                // 감춘 아이콘은 0.8초쯤 뒤에 사라진다.
                while hiddenAt.timeIntervalSinceNow > -1.5 { try? await Task.sleep(for: .milliseconds(200)) }
                mustCheckAgain = false
                let drawn = await drawnPIDs()
                let hidden = Self.running(hider.hidden(among: toHide)).filter { !stubborn.contains($0.value) }
                let out = hidden.filter { drawn.contains($0.value) }
                // 화면이 잠겨 읽히지 않거나 그사이 또 감췄으면 지금 본 것으로는 알 수 없다.
                guard !drawn.isEmpty, state == .ready || state == .stuck, hiddenAt.timeIntervalSinceNow < -1.5 else { continue }
                if out.isEmpty {
                    tries = 0
                    if state == .stuck, !hidden.isEmpty { state = .ready }
                    if hasMadeRoom {
                        hasMadeRoom = false
                        if !unseenPIDs.isEmpty { await refresh() }
                    }
                } else if tries < 3 {
                    tries += 1
                    strays = Set(out.keys)
                    arrange()
                    // 바로 다시 넣으면 macOS가 바뀐 줄 모른다.
                    try? await Task.sleep(for: .milliseconds(100))
                    strays = []
                    arrange()
                    mustCheckAgain = true
                } else {
                    if out.count == hidden.count { state = .stuck }
                    stubborn.formUnion(out.values)
                }
            } while mustCheckAgain
            checking = nil
        }
    }

    /// 지금 메뉴바에 아이콘이 놓인 앱들.
    private func drawnPIDs() async -> Set<pid_t> { await offMain { Set(MenuBar.drawn().map(\.pid)) } }

    /// 메뉴바를 다시 시작한다. 1~2초 동안 메뉴바가 사라지므로 사용자가 누를 때만 한다.
    public func restartMenuBar() {
        guard MenuBar.restart() else { return NSSound.beep() }
        state = .ready
    }

    // MARK: 바뀐 상황 따라가기

    /// 권한이 없으면 생길 때까지 기다렸다가 이어서 한다.
    private func waitForPermission() {
        guard permissionWait == nil else { return }
        permissionWait = Task {
            while !Permission.controlsApps { try? await Task.sleep(for: .seconds(1.5)) }
            permissionWait = nil
            await refresh()
            setNeedsApply()
        }
    }

    /// 메뉴바가 다시 켜지면 감춘 아이콘도 모두 새로 띄운다.
    private func followBar() {
        guard let agent = MenuBar.pid(of: MenuBar.agentID), agent != barSignal?.pid else { return }
        barSignal = Signal(kAXLayoutChangedNotification, from: agent) { [weak self] in self?.checkHidden() }
        stubborn = []
        checkHidden()
    }

    private func observe() {
        // 메뉴바 앱은 대부분 Dock에 없는 앱이라 실행·종료 알림이 오지 않는다. 실행 중인 앱 목록을 직접 지켜본다.
        observers.append(NSWorkspace.shared.observe(\.runningApplications, options: [.old, .new]) { [weak self] _, change in
            let changed = Set(change.oldValue ?? []).symmetricDifference(change.newValue ?? []).compactMap(\.bundleIdentifier)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.launchedOrQuit(changed) } }
        })
        // 화면이 바뀌면 폴더 아이콘이 밀려났을 수 있다.
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.setNeedsApply() } })
        lock.listen()
    }

    /// 잠긴 동안에는 메뉴바도 알림도 읽히지 않고, 폴더를 볼 사람도 없다. 그동안은 쉬고, 풀리면 그사이 바뀐 것을 본다.
    private func lockChanged(_ isLocked: Bool) {
        newsWatch.lockChanged(isLocked)
        livePictures.lockChanged(isLocked)
        guard !isLocked else { return }
        barReadable = .now + .seconds(1.5)
        // 메뉴바가 읽히기를 기다리던 중이면 드문드문 보던 것을 그만두고 곧 다시 본다.
        barWait?.cancel()
        Task { await refresh() }
    }

    /// 담긴 앱이 켜지면 다른 자리로 옮겨 갔을 수 있으므로 다시 맞춘다.
    private func launchedOrQuit(_ changed: [String]) {
        if changed.contains(Banners.centerID) { followApps() }
        if changed.contains(MenuBar.agentID) { followBar() }
        guard !grouped.isDisjoint(with: changed) else { return }
        setNeedsApply()
        Task { await refresh() }
    }

    /// 스위치가 바뀌었다. 사용자가 시스템 설정에서 움직였거나, macOS가 새로 뜬 아이콘을 적었다.
    private func switchesChanged() {
        if let isOn = hider.movedShelf() { isPaused = isOn }
        lookAtSwitches()
        // 폴더 아이콘이 꺼졌으면 감춘 것을 꺼내 놓고, 다시 켜졌으면 도로 감춘다.
        if hider.isOwnOff == (state == .iconMissing) { arrange() } else { setNeedsApply() }
    }

    private func lookAtSwitches() {
        guard opensSettings else { return }
        switchedOff = hider.off(among: grouped.union(apps.map(\.id)))
        let absent = hider.on().union(grouped).subtracting(switchedOff).subtracting(apps.map(\.id)).compactMap(BarApp.init(idle:)).sorted { $0.id < $1.id }
        if absent != idle { idle = absent }
    }

    /// 폴더에 보이는 앱의 알림과 지금 모습을 지켜본다.
    private func followApps() {
        let shown = grouped.subtracting(switchedOff)
        newsWatch.follow(shown)
        livePictures.follow(shown)
    }

    // MARK: 아이콘 찾기

    /// 아이콘을 물어볼 만한 앱. 이름과 그림은 느리므로 아이콘이 있는 앱만 나중에 읽는다.
    private struct Candidate: @unchecked Sendable {
        let app: NSRunningApplication
        let id: String
        var pid: pid_t { app.processIdentifier }

        init?(_ app: NSRunningApplication) {
            // macOS가 직접 띄우는 표시(개인정보 표시기 등)는 감추지 않는다. 시스템 설정에서 다룬다.
            guard let id = app.bundleIdentifier, app.processIdentifier != getpid(), !app.isTerminated,
                  let path = app.bundleURL?.path, !path.hasPrefix("/System/Library/")
            else { return nil }
            (self.app, self.id) = (app, id)
        }
    }

    /// - Parameter expected: 물어도 아이콘이 없다고 할 때, 그래도 있다고 볼 아이콘의 수.
    private nonisolated static func scan(_ drawn: [DrawnItem], expected: (String) -> Int) -> [BarApp] {
        let running = NSWorkspace.shared.runningApplications.compactMap(Candidate.init)
        // 멈춘 앱 하나가 전체를 붙잡지 않도록 한꺼번에 묻는다.
        var titles = [[String?]](repeating: [], count: running.count)
        titles.withUnsafeMutableBufferPointer { buffer in
            nonisolated(unsafe) let buffer = buffer
            DispatchQueue.concurrentPerform(iterations: running.count) { n in
                buffer[n] = MenuBar.items(of: running[n].pid).map(MenuBar.title)
            }
        }
        // 지금 화면에 자리가 없어 생략된 아이콘은 앱에 물어도 없다고 한다. 메뉴바 쪽 목록에는 남아 있다.
        let counts = MenuBar.counts(drawn)
        return zip(running, titles).compactMap { app, known in
            let titles = known.isEmpty ? [String?](repeating: nil, count: counts[app.pid] ?? expected(app.id)) : known
            guard !titles.isEmpty else { return nil }
            return BarApp(
                id: app.id, pid: app.pid, name: app.app.localizedName ?? app.id,
                icon: app.app.icon ?? NSImage(named: NSImage.applicationIconName)!,
                items: titles.enumerated().map { BarItem(app: app.id, pid: app.pid, index: $0, title: $1) })
        }
    }
}
