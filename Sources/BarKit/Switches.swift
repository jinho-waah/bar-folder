import AppKit

/// 시스템 설정 ▸ 메뉴 막대에 있는 스위치의 목록. 스위치마다 어느 아이콘이 그것을 따르는지 적혀 있다.
///
/// macOS가 공개하지 않은 형식이다. 앱과 그 앱의 설정이 번갈아 놓여 있다. 모르는 모양이면 읽지 않아 고칠 일도 없게 한다.
struct SwitchList {
    /// 아이콘을 띄운 프로그램이 있는 곳. macOS는 이것으로 아이콘을 알아본다.
    struct Place: Hashable {
        fileprivate let value: NSDictionary

        static func bundle(_ id: String) -> Place { Place(value: ["bundle": ["_0": id]]) }
        /// 응용 프로그램 폴더 밖에 있는 앱은 번들 ID 대신 실행 파일의 자리로 알아본다.
        static func binary(_ url: URL) -> Place { Place(value: ["adhocBinary": ["_0": ["relative": url.absoluteString]]]) }

        /// 이 아이콘을 띄우는 앱의 번들 ID.
        var app: String? {
            if let bundle = value["bundle"] as? NSDictionary { return bundle["_0"] as? String }
            let binary = (value.value(forKeyPath: "adhocBinary._0.relative") as? String).flatMap(URL.init(string:))
            return binary?.enclosingApps.last.flatMap(Bundle.init(url:))?.bundleIdentifier
        }
    }

    private struct Row {
        let app: [String: Any]
        var setting: [String: Any]

        var name: String? { (app["bundle"] as? [String: Any])?["_0"] as? String }
        var places: [NSDictionary] {
            get { setting["menuItemLocations"] as? [NSDictionary] ?? [] }
            set { setting["menuItemLocations"] = newValue }
        }
    }

    private var rows: [Row]
    private(set) var isChanged = false

    init?(_ data: Data) {
        guard let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]],
              list.count.isMultiple(of: 2)
        else { return nil }
        rows = stride(from: 0, to: list.count, by: 2).map { Row(app: list[$0], setting: list[$0 + 1]) }
        guard rows.allSatisfy({ $0.setting["isAllowed"] is Bool && $0.setting["menuItemLocations"] is [NSDictionary] }) else { return nil }
    }

    var data: Data? {
        try? PropertyListSerialization.data(fromPropertyList: rows.flatMap { [$0.app, $0.setting] }, format: .binary, options: 0)
    }

    /// 스위치가 켜져 있는지. 이름은 앱의 번들 ID다. 그런 스위치가 없으면 nil.
    subscript(name: String) -> Bool? {
        get { rows.first { $0.name == name }?.setting["isAllowed"] as? Bool }
        set {
            guard let newValue, let n = rows.firstIndex(where: { $0.name == name }), self[name] != newValue else { return }
            rows[n].setting["isAllowed"] = newValue
            isChanged = true
        }
    }

    /// 꺼진 스위치를 새로 만든다.
    mutating func add(_ name: String) {
        let app = ["bundle": ["_0": name]]
        rows.append(Row(app: app, setting: ["location": app, "isAllowed": false, "menuItemLocations": [NSDictionary]()]))
        isChanged = true
    }

    /// 이 아이콘이 따르는 스위치. 도우미 앱이 띄운 아이콘은 본래 앱의 스위치를 따른다.
    func name(for place: Place) -> String? { rows.first { $0.places.contains(place.value) }?.name }

    func places(under name: String) -> Set<Place> { Set((rows.first { $0.name == name }?.places ?? []).map(Place.init)) }

    /// 켜진 스위치를 따르는 아이콘들.
    var placesOn: [Place] { rows.filter { $0.setting["isAllowed"] as? Bool == true }.flatMap(\.places).map(Place.init) }

    /// 이 아이콘이 스위치 하나만 따르게 한다. 두 곳에 적혀 있으면 앱이 다시 켜질 때 어느 쪽을 따를지 알 수 없다.
    ///
    /// - Parameter name: 없는 스위치이면 아무것도 따르지 않는다. macOS는 그런 아이콘을 보여 주고, 앱이 다시 켜질 때 알맞은 스위치에 적는다.
    mutating func move(_ place: Place, to name: String?) {
        for n in rows.indices {
            let isHere = rows[n].places.contains(place.value), belongs = name != nil && rows[n].name == name
            guard isHere != belongs else { continue }
            if belongs { rows[n].places.append(place.value) } else { rows[n].places.removeAll { $0 == place.value } }
            isChanged = true
        }
    }
}

/// 스위치 목록이 있는 곳. 시험할 때는 진짜 설정 대신 다른 것을 넣는다.
struct SwitchStore {
    var read: () -> Data?
    var write: (Data) -> Void
    /// 앱의 아이콘이 나오는 곳. 같은 앱이 여러 곳에서 켜져 있으면 모두.
    var places: (String) -> [SwitchList.Place]
    /// 이 앱을 안에 품고 있는 앱. 그런 앱이 없으면 자기 자신. macOS는 도우미 앱의 아이콘을 품고 있는 앱의 스위치에 적는다.
    var owner: (String) -> String? = { $0 }
    /// 누가 바꾸든 목록이 바뀔 때마다 부른다. 돌려준 것을 붙들고 있는 동안만 이어진다.
    var follow: (@escaping @MainActor () -> Void) -> Any? = { _ in nil }

    /// macOS의 설정. 파일을 직접 고치지 않고 설정을 맡은 서비스에 건네야 메뉴바가 바로 따라온다.
    static let system = SwitchStore {
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? Data
    } write: { data in
        CFPreferencesSetValue(key, data as CFData, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
    } places: { id in
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: id).compactMap { app in place(of: id, app.bundleURL, app.executableURL) }
        // 꺼져 있으면 설치된 곳을 본다. 미리 감춰 두면 켜질 때 메뉴바에 잠깐 나타나지 않는다.
        guard running.isEmpty, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return running }
        return [place(of: id, url, Bundle(url: url)?.executableURL)].compactMap { $0 }
    } owner: { id in
        URL.app(id)?.enclosingApps.first.flatMap(Bundle.init(url:))?.bundleIdentifier
    } follow: { onChange in
        guard let list = UserDefaults(suiteName: domain as String) else { return nil }
        // Bar Folder가 바꾸는 도중에도 불린다. 하던 일을 마친 뒤에 보도록 미룬다.
        let observer = list.observe(\.trackedApplications) { _, _ in DispatchQueue.main.async { MainActor.assumeIsolated(onChange) } }
        return (list, observer)
    }

    private static func place(of id: String, _ bundle: URL?, _ binary: URL?) -> SwitchList.Place? {
        guard let path = bundle?.path, let binary else { return nil }
        return path.hasPrefix("/Applications/") || path.hasPrefix("/System/") ? .bundle(id) : .binary(binary)
    }

    private static let key = "trackedApplications" as CFString
    /// macOS가 부르는 대로 `.plist`를 붙이지 않는다. 다르게 적으면 서비스가 다른 파일로 안다.
    private static let domain = Permission.settingsFolder.appending(path: "group.com.apple.controlcenter").path as CFString
}

extension URL {
    /// 이 앱이 있는 곳. 켜져 있으면 켜진 것을, 아니면 설치된 것을 본다.
    static func app(_ id: String) -> URL? {
        NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
    }

    /// 이 자리를 품고 있는 앱들. 바깥쪽부터 놓인다.
    var enclosingApps: [URL] {
        pathComponents.indices.filter { pathComponents[$0].hasSuffix(".app") }
            .map { URL(filePath: NSString.path(withComponents: Array(pathComponents[...$0]))) }
    }
}

extension UserDefaults {
    /// 바뀐 것을 알려면 설정에 적힌 이름과 같아야 한다.
    @objc dynamic var trackedApplications: Data? { data(forKey: "trackedApplications") }
}

/// 폴더에 담긴 앱의 아이콘을 메뉴바에서 감춘다.
///
/// 앱마다 있는 스위치는 사용자의 것이라 건드리지 않는다. 대신 꺼 둔 스위치를 하나 따로 만들고, 감출 아이콘이 그것을 따르게 한다.
/// 이렇게 해 둔 것은 Bar Folder가 끝나도 남는다. 그래서 아이콘이 본래 따르던 스위치를 적어 두고, 끝나기 전에 모두 되돌린다.
@MainActor
final class Hider {
    /// 시스템 설정에 ‘Bar Folder에 담긴 앱’으로 보이는 스위치.
    static let shelf = "local.barfolder.shelf"
    /// 폴더 아이콘의 스위치.
    static let own = "local.barfolder"

    /// 그 이름과 아이콘을 가진 앱을 macOS에 알린다. 앱을 모르면 macOS는 시스템 설정을 열 때 스위치를 지운다.
    /// Bar Folder 안에 든 앱이면 스위치를 Bar Folder의 것에 합쳐 버려 감춘 것이 모두 나온다. 그래서 밖에 꺼내 둔다.
    static func registerShelf() {
        guard let source = Bundle.main.url(forResource: "Shelf", withExtension: nil) else { return }
        let files = FileManager.default
        let app = URL.applicationSupportDirectory.appending(path: "Bar Folder/Bar Folder에 담긴 앱.app", directoryHint: .isDirectory)
        let isNew = !files.contentsEqual(atPath: source.path, andPath: app.path)
        if isNew {
            try? files.removeItem(at: app)
            try? files.createDirectory(at: app.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? files.copyItem(at: source, to: app)
        }
        // 바뀌지 않았으면 macOS가 알고 있는지만 본다. 그때도 새로 읽게 하면 켤 때마다 macOS가 단축어 색인을 다시 만드느라 몇 초씩 일한다.
        LSRegisterURL(app as CFURL, isNew)
    }

    private let store: SwitchStore
    private let defaults: UserDefaults
    /// 감춘 아이콘이 본래 따르던 스위치. 갑자기 끝났어도 다음에 켜졌을 때 되돌릴 수 있다.
    private var homes: [SwitchList.Place: String] {
        didSet {
            defaults.set(homes.map { ["place": $0.key.value, "switch": $0.value] as [String: Any] }, forKey: "homes")
            defaults.synchronize()
        }
    }
    /// 감춘 것을 모아 둔 스위치를 마지막으로 어떻게 두었는지.
    private var wasShelfOn: Bool?

    init(store: SwitchStore = .system, defaults: UserDefaults) {
        (self.store, self.defaults) = (store, defaults)
        let saved = (defaults.object(forKey: "homes") as? [[String: Any]] ?? []).compactMap { entry in
            (entry["place"] as? NSDictionary).flatMap { place in (entry["switch"] as? String).map { (SwitchList.Place(value: place), $0) } }
        }
        homes = Dictionary(saved) { first, _ in first }
    }

    /// 이 앱들의 아이콘만 감추고, 전에 감춘 나머지는 되돌린다.
    ///
    /// - Parameters:
    ///   - visitors: 담겨 있어도 지금은 보여야 하는 앱.
    ///   - isShelfOn: 모아 둔 스위치를 켜서, 감춘 것을 한꺼번에 보이게 할지.
    /// - Returns: 새로 감춘 앱. 목록을 읽지 못해 아무것도 하지 않았으면 nil.
    func hide(_ apps: Set<String>, except visitors: Set<String> = [], isShelfOn: Bool = false) -> Set<String>? {
        // macOS도 같은 목록을 고친다. 읽고 나서 쓰기까지 다른 일을 끼워 넣지 않는다.
        guard var list = list else { return nil }
        let wanted = Dictionary(apps.subtracting(visitors).flatMap { app in store.places(app).map { ($0, app) } }) { first, _ in first }
        let before = list.places(under: Self.shelf)
        let hiddenBefore = list[Self.shelf] == false ? before : []

        for place in before where wanted[place] == nil { list.move(place, to: home(of: place, place.app, in: list)) }
        var homes = homes
        for (place, app) in wanted where !before.contains(place) {
            // 스위치가 없는 앱은 아직 아이콘을 띄운 적이 없다. macOS가 스위치를 만들면 다시 불린다.
            guard let home = home(of: place, app, in: list) else { continue }
            homes[place] = home
            if list[Self.shelf] == nil { list.add(Self.shelf) }
            list.move(place, to: Self.shelf)
        }
        list[Self.shelf] = isShelfOn
        wasShelfOn = isShelfOn
        // 예전 판은 앱마다 있는 스위치를 대신 껐다. 그때 갑자기 끝났으면 꺼진 채로 남아 있다.
        let leftOff = defaults.stringArray(forKey: "turnedOff")
        for name in leftOff ?? [] { list[name] = true }

        let shelved = list.places(under: Self.shelf)
        if list.isChanged, let data = list.data {
            // 쓰다가 끝나도 되돌릴 수 있도록 먼저 적어 둔다.
            if homes != self.homes { self.homes = homes }
            store.write(data)
            homes = homes.filter { shelved.contains($0.key) }
            if homes != self.homes { self.homes = homes }
        }
        if leftOff != nil { defaults.removeObject(forKey: "turnedOff") }
        let new = (isShelfOn ? [] : shelved).subtracting(hiddenBefore)
        return Set(new.filter { homes[$0].map { list[$0] != false } ?? true }.compactMap { wanted[$0] })
    }

    /// 누가 바꾸든 스위치가 바뀔 때마다 부른다.
    func follow(_ onChange: @escaping @MainActor () -> Void) -> Any? { store.follow(onChange) }

    /// 감춘 것을 모아 둔 스위치를 사용자가 시스템 설정에서 직접 움직였으면, 움직인 대로의 값.
    func movedShelf() -> Bool? {
        guard let wasShelfOn, let isOn = list?[Self.shelf], isOn != wasShelfOn else { return nil }
        return isOn
    }

    /// 사용자가 시스템 설정에서 스위치를 꺼 둔 앱.
    func off(among apps: Set<String>) -> Set<String> {
        guard let list else { return [] }
        return apps.filter { app in store.places(app).contains { place in home(of: place, app, in: list).map { list[$0] == false } ?? false } }
    }

    /// 사용자가 시스템 설정에서 스위치를 켜 둔 앱. 지금 실행 중이 아니어도 들어 있다.
    func on() -> Set<String> { Set((list?.placesOn ?? []).compactMap(\.app)).subtracting([Self.own]) }

    /// 사용자가 폴더 아이콘의 스위치를 껐는지.
    var isOwnOff: Bool { list?[Self.own] == false }

    /// 지금 메뉴바에 나오지 않을 앱. Bar Folder가 감춘 것과 사용자가 꺼 둔 것을 모두 센다.
    func hidden(among apps: Set<String>) -> Set<String> {
        guard let list else { return [] }
        return apps.filter { app in store.places(app).contains { place in list.name(for: place).map { list[$0] == false } ?? false } }
    }

    /// 이 아이콘이 본래 따르는 스위치. 아직 없으면 nil.
    ///
    /// 감춘 것의 스위치가 Bar Folder의 것에 합쳐진 적이 있으면 목록에도, 적어 둔 것에도 Bar Folder로 나온다. 그것은 본래 스위치가 아니다.
    private func home(of place: SwitchList.Place, _ app: String?, in list: SwitchList) -> String? {
        func isReal(_ name: String) -> Bool { name != Self.shelf && name != Self.own && list[name] != nil }
        return [list.name(for: place), homes[place], app].compactMap { $0 }.first(where: isReal) ?? app.flatMap(store.owner).flatMap { isReal($0) ? $0 : nil }
    }

    private var list: SwitchList? { store.read().flatMap(SwitchList.init) }
}
