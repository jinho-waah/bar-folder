import AppKit
import os
import Testing
@testable import BarKit

/// 디스크에 남지 않는 설정. 테스트는 동시에 돌기도 하므로 저마다 하나씩 쓴다.
private final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    private var values: [String: Any] = [:]
    override func object(forKey key: String) -> Any? { values[key] }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func removeObject(forKey key: String) { values[key] = nil }
    override func synchronize() -> Bool { true }
}

@Suite struct 폴더 {
    @Test func 한_앱을_여러_폴더에_담는다() {
        var folders = [Folder(name: "가", apps: ["a", "b"]), Folder(name: "나", apps: ["c"])]
        folders[1].toggle("a")
        #expect(folders.map(\.apps) == [["a", "b"], ["c", "a"]])
        folders[0].toggle("a")
        #expect(folders.map(\.apps) == [["b"], ["c", "a"]], "다른 폴더에 담긴 것은 그대로 둔다")
    }

    @Test func 저장했다가_되살린다() {
        let defaults = MemoryDefaults()
        var folders = [Folder(name: "업무", symbol: "bolt", apps: ["a"]), Folder(name: "자동")]
        folders[0].size = GridSize(columns: 4, rows: 1)
        FolderStore(defaults: defaults).save(folders)
        #expect(FolderStore(defaults: defaults).load() == folders)
    }

    @Test func 칸_수가_없던_때에_저장한_폴더도_되살린다() {
        let defaults = MemoryDefaults()
        defaults.set(Data(#"[{"id":"ED4995AD-21A2-4ED5-9C31-2ED90104AA03","name":"AI","symbol":"star","apps":["a","b"]}]"#.utf8), forKey: "folders")
        let folders = FolderStore(defaults: defaults).load()
        #expect(folders.map(\.apps) == [["a", "b"]])
        #expect(folders.first?.size == nil)
    }
}

@Suite struct 칸_수 {
    @Test func 정하지_않으면_아이콘_수에_맞춘다() {
        #expect((0...7).map { GridSize.automaticColumns(for: $0, isRoomy: false) } == [1, 1, 2, 3, 2, 3, 3, 3])
        #expect(GridSize.automaticColumns(for: 4, isRoomy: true) == 3, "넓은 아이콘이 있으면 양옆이 비지 않게 셋씩 놓는다")
    }

    @Test func 고른_칸이_모자라면_줄을_보탠다() {
        let size = GridSize(columns: 3, rows: 2)
        #expect([0, 4, 6].map(size.holding) == [size, size, size], "빈칸이 남아도 고른 크기 그대로다")
        #expect(size.holding(7) == GridSize(columns: 3, rows: 3))
        #expect(GridSize(columns: 1, rows: 1).holding(4) == GridSize(columns: 1, rows: 4))
    }

    @Test func 엉뚱한_값이_저장되어_있어도_펼쳐진다() {
        #expect(GridSize(columns: 0, rows: -1).holding(2) == GridSize(columns: 1, rows: 2))
        #expect(GridSize(columns: 99, rows: 1).holding(2) == GridSize(columns: GridSize.largest.columns, rows: 1))
    }
}

@Suite struct 폴더_아이콘 {
    @Test(arguments: Folder.symbolGroups) func 모두_실제로_있고_겹치지_않는다(_ group: SymbolGroup) {
        #expect(group.symbols.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil } == [])
        #expect(Set(group.symbols).count == group.symbols.count)
        #expect(group.symbols.count == 45, "묶음마다 아홉 개씩 다섯 줄이어야 바꿔 눌러도 화면이 들썩이지 않는다")
    }
}

@MainActor @Suite final class 감추기 {
    typealias Place = SwitchList.Place
    /// macOS가 저장하는 모양의 가짜 목록. 진짜 설정은 건드리지 않는다.
    nonisolated(unsafe) var data = Data()
    nonisolated(unsafe) var writes = 0
    /// 앱이 켜져 있는 곳. 적지 않은 앱은 응용 프로그램 폴더에 있다.
    nonisolated(unsafe) var places: [String: [Place]] = [:]
    let defaults: UserDefaults = MemoryDefaults()
    static let old = URL(filePath: "/old/app")

    init() {
        data = Self.list([("a", true, ["a"]), ("b", true, ["b"]), ("꺼둔앱", false, ["꺼둔앱"]), ("본체", true, ["본체", "도우미"]), ("옮긴앱", true, []),
            (Hider.own, true, [Hider.own])])
        change { $0.move(.binary(Self.old), to: "옮긴앱") }
    }

    static func list(_ rows: [(name: String, isOn: Bool, apps: [String])]) -> Data {
        let list = rows.flatMap { row -> [[String: Any]] in
            let app = ["bundle": ["_0": row.name]]
            return [app, ["location": app, "isAllowed": row.isOn, "menuItemLocations": row.apps.map { ["bundle": ["_0": $0]] }, "새 값": 7]]
        }
        return try! PropertyListSerialization.data(fromPropertyList: list, format: .binary, options: 0)
    }

    func hider() -> Hider {
        Hider(
            store: SwitchStore(
                read: { self.data }, write: { (self.data, self.writes) = ($0, self.writes + 1) }, places: { self.places[$0] ?? [.bundle($0)] },
                owner: { $0 == "도우미" ? "본체" : $0 }),
            defaults: defaults)
    }

    /// 사용자나 macOS가 목록을 고친다.
    func change(_ edit: (inout SwitchList) -> Void) {
        var list = SwitchList(data)!
        edit(&list)
        data = list.data!
    }

    func under(_ name: String) -> Set<Place> { SwitchList(data)!.places(under: name) }
    /// 감춰진 아이콘.
    var shelved: Set<Place> { under(Hider.shelf) }
    /// 꺼져 있는 앱별 스위치.
    var off: Set<String> { Set(["a", "b", "꺼둔앱", "본체", "옮긴앱"].filter { SwitchList(data)![$0] == false }) }

    @Test func 앱의_스위치는_그대로_두고_아이콘만_감춘다() {
        let hider = hider()
        #expect(hider.hide(["a"]) == ["a"])
        #expect(shelved == [.bundle("a")])
        #expect(under("a") == [], "두 스위치를 함께 따르면 앱이 다시 켜질 때 나타난다")
        #expect(SwitchList(data)![Hider.shelf] == false)
        #expect(hider.hide(["b"]) == ["b"])
        #expect(shelved == [.bundle("b")])
        #expect(hider.hide([]) == [])
        #expect(shelved == [] && under("a") == [.bundle("a")] && under("b") == [.bundle("b")])
        #expect(off == ["꺼둔앱"])
    }

    @Test func 담긴_앱의_스위치를_사용자가_움직여도_그대로_둔다() {
        let hider = hider()
        _ = hider.hide(["a", "b"])
        #expect(hider.off(among: ["a", "b"]) == [])
        change { $0["a"] = false }
        #expect(hider.off(among: ["a", "b"]) == ["a"])
        #expect(hider.hide(["a", "b"]) == [])
        change { $0["a"] = true }
        #expect(hider.off(among: ["a", "b"]) == [])
        #expect(hider.hide(["a", "b"]) == [], "켜도 메뉴바에 나오지 않고 폴더에 남는다")
        #expect(writes == 1)
        change { $0["b"] = false }
        _ = hider.hide([])
        #expect(off == ["b", "꺼둔앱"], "끈 것은 끝난 뒤에도 꺼져 있다")
        #expect(under("b") == [.bundle("b")])
    }

    @Test func 꺼_둔_앱을_담아도_켜지_않는다() {
        let hider = hider()
        #expect(hider.hide(["꺼둔앱", "a"]) == ["a"], "본래 보이지 않던 것은 새로 감춘 것이 아니다")
        #expect(hider.off(among: ["꺼둔앱", "a"]) == ["꺼둔앱"])
        #expect(hider.hidden(among: ["꺼둔앱", "a", "b"]) == ["꺼둔앱", "a"])
        _ = hider.hide([])
        #expect(off == ["꺼둔앱"])
        #expect(under("꺼둔앱") == [.bundle("꺼둔앱")])
    }

    @Test func 갑자기_끝나도_다음에_되돌린다() {
        _ = hider().hide(["a", "도우미"])
        #expect(hider().hide(["a", "도우미"]) == [], "이미 감춰져 있다")
        _ = hider().hide([])
        #expect(shelved == [])
        #expect(under("a") == [.bundle("a")] && under("본체") == [.bundle("본체"), .bundle("도우미")])
    }

    @Test func 누른_앱만_잠깐_나온다() {
        let hider = hider()
        _ = hider.hide(["a", "b"])
        _ = hider.hide(["a", "b"], except: ["a"])
        #expect(shelved == [.bundle("b")] && under("a") == [.bundle("a")])
        #expect(hider.hidden(among: ["a", "b"]) == ["b"])
        #expect(hider.hide(["a", "b"]) == ["a"])
    }

    @Test func 도우미_앱은_따로_감추지만_스위치는_본래_앱과_함께_쓴다() {
        let hider = hider()
        #expect(hider.hide(["도우미"]) == ["도우미"])
        #expect(under("본체") == [.bundle("본체")], "본래 앱의 아이콘은 그대로 보인다")
        change { $0["본체"] = false }
        #expect(hider.off(among: ["본체", "도우미", "a"]) == ["본체", "도우미"])
    }

    @Test func 옮긴_앱은_지금_있는_곳으로_감춘다() {
        #expect(hider().hide(["옮긴앱"]) == ["옮긴앱"])
        #expect(shelved == [.bundle("옮긴앱")] && under("옮긴앱") == [.binary(Self.old)])
        _ = hider().hide([])
        #expect(under("옮긴앱") == [.binary(Self.old), .bundle("옮긴앱")])
        let rows = try! PropertyListSerialization.propertyList(from: data, format: nil) as! [[String: Any]]
        #expect(rows[9]["새 값"] as? Int == 7, "모르는 값은 그대로 둔다")
    }

    @Test func 여러_곳에서_켜진_앱은_모두_감춘다() {
        places["a"] = [.bundle("a"), .binary(Self.old)]
        #expect(hider().hide(["a"]) == ["a"])
        #expect(shelved == [.bundle("a"), .binary(Self.old)])
    }

    @Test func macOS가_모아_둔_스위치를_지우면_다시_만든다() {
        let hider = hider()
        _ = hider.hide(["a", "도우미"])
        let rows = try! PropertyListSerialization.propertyList(from: data, format: nil) as! [[String: Any]]
        data = try! PropertyListSerialization.data(fromPropertyList: rows.dropLast(2) as NSArray, format: .binary, options: 0)
        #expect(hider.hidden(among: ["a", "도우미"]) == [])
        #expect(hider.hide(["a", "도우미"]) == ["a", "도우미"])
        _ = hider.hide([])
        #expect(under("본체") == [.bundle("본체"), .bundle("도우미")])
    }

    /// 모아 둔 스위치의 앱이 Bar Folder 안에 들어 있으면 macOS가 시스템 설정을 열 때 이렇게 한다.
    func mergeShelf() {
        change { list in shelved.forEach { list.move($0, to: Hider.own) } }
        let rows = try! PropertyListSerialization.propertyList(from: data, format: nil) as! [[String: Any]]
        data = try! PropertyListSerialization.data(fromPropertyList: rows.dropLast(2) as NSArray, format: .binary, options: 0)
    }

    @Test func 모아_둔_스위치가_Bar_Folder의_것에_합쳐져도_본래_스위치를_잊지_않는다() {
        let hider = hider()
        _ = hider.hide(["a", "도우미", "꺼둔앱"])
        mergeShelf()
        #expect(under(Hider.own) == [.bundle(Hider.own), .bundle("a"), .bundle("도우미"), .bundle("꺼둔앱")])
        #expect(hider.off(among: ["a", "도우미", "꺼둔앱"]) == ["꺼둔앱"])
        _ = hider.hide(["a", "도우미", "꺼둔앱"])
        #expect(shelved == [.bundle("a"), .bundle("도우미"), .bundle("꺼둔앱")])
        change { $0["a"] = false }
        #expect(hider.off(among: ["a", "도우미", "꺼둔앱"]) == ["a", "꺼둔앱"], "담긴 앱을 끈 것을 여전히 알아챈다")
        _ = hider.hide([])
        #expect(under("a") == [.bundle("a")] && under("본체") == [.bundle("본체"), .bundle("도우미")] && under(Hider.own) == [.bundle(Hider.own)])
    }

    @Test(arguments: [true, false]) func 예전_판이_잘못_적어_둔_스위치를_바로잡는다(wasRunning: Bool) {
        // 합쳐진 것을 본래 스위치로 알고 적어 두었다. 앱을 끝냈으면 아이콘도 그리로 돌아가 있다.
        _ = hider().hide(["a", "도우미", "꺼둔앱"])
        let saved = defaults.object(forKey: "homes") as! [[String: Any]]
        defaults.set(saved.map { $0.merging(["switch": Hider.own]) { $1 } }, forKey: "homes")
        if !wasRunning { mergeShelf() }
        let hider = hider()
        #expect(hider.off(among: ["a", "도우미", "꺼둔앱"]) == ["꺼둔앱"])
        _ = hider.hide(["a", "도우미", "꺼둔앱"])
        _ = hider.hide([])
        #expect(under("a") == [.bundle("a")] && under("꺼둔앱") == [.bundle("꺼둔앱")])
        #expect(under("본체") == [.bundle("본체"), .bundle("도우미")] && under(Hider.own) == [.bundle(Hider.own)])
        #expect(off == ["꺼둔앱"])
    }

    @Test func 켜_둔_앱은_실행_중이_아니어도_안다() {
        change { $0.move(.binary(URL(filePath: "/System/Applications/Calculator.app/Contents/MacOS/Calculator")), to: "b") }
        let hider = hider()
        #expect(hider.on() == ["a", "b", "본체", "도우미", "com.apple.calculator"], "끈 앱과 Bar Folder는 없고, 자리만 적힌 앱은 번들 ID를 찾아 준다")
        change { $0["a"] = false }
        #expect(hider.on() == ["b", "본체", "도우미", "com.apple.calculator"])
    }

    @Test func 폴더_아이콘의_스위치를_끈_것을_안다() {
        let hider = hider()
        #expect(!hider.isOwnOff)
        change { $0[Hider.own] = false }
        #expect(hider.isOwnOff)
    }

    @Test func 앱을_품고_있는_앱을_찾는다() {
        let helper = URL(filePath: "/Applications/Orca.app/Contents/Resources/Orca Menu Bar.app/Contents/MacOS/막대")
        #expect(helper.enclosingApps.map(\.path) == ["/Applications/Orca.app", "/Applications/Orca.app/Contents/Resources/Orca Menu Bar.app"])
        #expect(URL(filePath: "/usr/bin/true").enclosingApps == [])
    }

    @Test func 다른_앱_안에_든_앱도_제_이름과_제_그림으로_나타낸다() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        func make(_ path: String, _ info: [String: String]) throws -> URL {
            let app = folder.appending(path: path, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: app.appending(path: "Contents"), withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: app.appending(path: "Contents/Info.plist"))
            return app
        }
        let outer = try make("겉.app", ["CFBundleIdentifier": "test.outer", "CFBundleName": "겉", "CFBundleIconFile": "AppIcon"])
        let dot = try make("겉.app/Contents/Resources/점.app", ["CFBundleIdentifier": "test.dot", "CFBundleDisplayName": "겉 점", "CFBundleName": "Dot", "CFBundleIconName": "AppIcon"])
        let helper = try make("겉.app/Contents/Library/도우미.app", ["CFBundleIdentifier": "test.helper"])

        let own = try #require(BarApp.face(of: dot))
        #expect(own.name == "겉 점", "품고 있는 앱과 함께 담아도 이름으로 가릴 수 있다")
        #expect(own.icon.path == dot.path)
        let whole = try #require(BarApp.face(of: outer))
        #expect(whole.name == "겉" && whole.icon.path == outer.path)
        let borrowed = try #require(BarApp.face(of: helper))
        #expect(borrowed.name == "겉" && borrowed.icon.path == outer.path, "제 이름도 제 그림도 없으면 품고 있는 앱의 것을 쓴다")
        #expect(BarApp.face(of: URL(filePath: "/System/Library/CoreServices/Finder.app")) == nil)
    }

    @Test func 스위치가_없는_앱은_생긴_뒤에_감춘다() {
        let hider = hider()
        #expect(hider.hide(["새앱"]) == [])
        #expect(writes == 0)
        change { $0.add("새앱"); $0["새앱"] = true; $0.move(.bundle("새앱"), to: "새앱") }
        #expect(hider.hide(["새앱"]) == ["새앱"])
    }

    @Test func 모아_둔_스위치를_켜면_모두_나온다() {
        let hider = hider()
        #expect(hider.movedShelf() == nil)
        _ = hider.hide(["a", "b"])
        #expect(hider.movedShelf() == nil, "아직 Bar Folder가 둔 그대로다")
        change { $0[Hider.shelf] = true }
        #expect(hider.movedShelf() == true)
        #expect(hider.hidden(among: ["a", "b"]) == [])
        #expect(hider.hide(["a", "b"], isShelfOn: true) == [])
        #expect(hider.movedShelf() == nil && writes == 1, "사용자가 켠 대로 둔다")
        #expect(hider.hide(["a", "b"]) == ["a", "b"])
    }

    @Test func 예전_판이_꺼_둔_스위치는_도로_켠다() {
        change { $0["a"] = false }
        defaults.set(["a"], forKey: "turnedOff")
        _ = hider().hide(["a"])
        #expect(off == ["꺼둔앱"])
        #expect(shelved == [.bundle("a")])
        change { $0["a"] = false }
        _ = hider().hide([])
        #expect(off == ["a", "꺼둔앱"], "그 뒤로 끈 것은 사용자가 끈 것이다")
    }

    @Test func 바꿀_것이_없으면_쓰지_않는다() {
        let hider = hider()
        _ = hider.hide([])
        #expect(writes == 0)
        _ = hider.hide(["a"])
        _ = hider.hide(["a"])
        #expect(writes == 1)
    }

    @Test func 모르는_모양이면_아무것도_하지_않는다() {
        for wrong in [[["a": 1]], [["bundle": ["_0": "a"]], ["isAllowed": "yes", "menuItemLocations": []]]] as [[[String: Any]]] {
            data = try! PropertyListSerialization.data(fromPropertyList: wrong, format: .binary, options: 0)
            let before = data
            #expect(hider().hide(["a"]) == nil)
            #expect(data == before)
        }
    }
}

@Suite struct 알림 {
    /// 직접 닫을 때까지 떠 있는 알림과, 저절로 사라지는 배너.
    func alert(_ app: String) -> News.Note { News.Note(app: app, stays: true) }
    func banner(_ app: String) -> News.Note { News.Note(app: app, stays: false) }

    @Test func 떠_있는_알림의_점은_알림을_닫아야_사라진다() {
        var news = News()
        news.update(["1": alert("a"), "2": alert("b")])
        #expect(news.apps == ["a", "b"])
        news.looked(at: ["a"])
        news.update(["1": alert("a"), "2": alert("b")], front: "a")
        #expect(news.apps == ["a", "b"], "그 앱을 쓰고 있어도 알림이 떠 있으면 점도 있다")
        news.update(["2": alert("b")])
        #expect(news.apps == ["b"])
    }

    @Test func 저절로_사라진_배너의_점은_들여다볼_때까지_남는다() {
        var news = News()
        news.update(["1": banner("a"), "2": banner("b")])
        news.update([:])
        #expect(news.apps == ["a", "b"])
        news.looked(at: ["a", "c"])
        #expect(news.apps == ["b"], "누르거나 쓴 앱의 점만 사라진다")
        news.lookedAtAll()
        #expect(news.apps == [], "알림 센터를 열면 모두 본 것이다")
    }

    @Test func 배너가_떠_있을_때_본_앱은_놓친_것이_아니다() {
        var news = News()
        news.update(["1": banner("쓰는 앱"), "2": banner("눌러 본 앱"), "3": banner("못 본 앱")], front: "쓰는 앱")
        news.looked(at: ["눌러 본 앱"])
        #expect(news.apps.count == 3, "떠 있는 동안에는 모두 보인다")
        news.update([:], front: "쓰는 앱")
        #expect(news.apps == ["못 본 앱"])
        news.update(["4": banner("눌러 본 앱")])
        news.update([:])
        #expect(news.apps == ["못 본 앱", "눌러 본 앱"], "새로 온 것은 다시 센다")
    }

    @Test func 화면이_잠긴_사이에_사라진_알림은_닫은_것이_아니다() {
        var news = News()
        news.update(["1": alert("사라진 앱"), "2": alert("다시 뜬 앱"), "3": alert("눌러 본 앱"), "4": alert("쓰는 앱")])
        news.looked(at: ["눌러 본 앱"])
        news.update(["5": alert("다시 뜬 앱")], front: "쓰는 앱", afterLock: true)
        #expect(news.apps == ["사라진 앱", "다시 뜬 앱"])
        news.update([:])
        #expect(news.apps == ["사라진 앱"], "다시 뜬 알림을 닫으면 그 점은 사라진다")
        news.looked(at: ["사라진 앱"])
        #expect(news.apps == [])
    }

    @Test func Dock_배지의_점은_배지와_함께_사라진다() {
        var news = News()
        news.badged = ["a"]
        news.looked(at: ["a"])
        #expect(news.apps == ["a"], "보기만 해서는 배지가 없어지지 않는다")
        news.badged = []
        #expect(news.apps == [])
    }

    @Test func 앱_안에_든_앱이_담겨_있으면_바깥_앱의_알림도_그_앱의_것이다() {
        let homes = Homes(apps: [
            "/A/Orca.app/Contents/Resources/Orca Menu Bar.app": "막대", "/A/ChatGPT.app": "본체", "/A/ChatGPT.app/Contents/Resources/Spot.app": "도우미",
        ])
        #expect(homes.app(at: "/A/Orca.app") == "막대")
        #expect(homes.app(at: "/A/ChatGPT.app") == "본체", "바로 그 앱이 담겨 있으면 그 앱의 것이다")
        #expect(homes.app(at: "/A/ChatGPT.app/Contents/Resources/Spot.app") == "도우미")
        #expect(homes.app(at: "/A/Orca Agents.app") == nil, "이름만 비슷한 앱")
    }

    @Test func 설명_앞의_이름으로_앱을_알아본다() {
        let names = ["ChatGPT": "본체", "ChatGPT Dot": "도우미", "AI Usage": "사용량", "Claude": "클로드"]
        #expect(Banners.owner(of: "AI Usage, 한도가 찼습니다, 지금", among: names) == "사용량")
        #expect(Banners.owner(of: "Claude 답변이 끝났습니다, 지금", among: names) == "클로드", "하나만 뜬 배너는 이름과 제목을 붙여 적는다")
        #expect(Banners.owner(of: "ChatGPT Dot, 안녕", among: names) == "도우미")
        #expect(Banners.owner(of: "ChatGPT, 안녕", among: names) == "본체")
        #expect(Banners.owner(of: "Claudette, 안녕", among: names) == nil, "이름의 일부만 같은 앱")
        #expect(Banners.owner(of: "메일 Claude, 안녕", among: names) == nil, "제목에 이름이 나오는 다른 앱")
    }
}

@Suite struct 메뉴바_읽기 {
    func item(_ pid: pid_t, active: Bool = true, omitted: Bool = false, window: Int = 0) -> DrawnItem {
        DrawnItem(pid: pid, frame: .zero, bar: .zero, isActive: active, isOmitted: omitted, window: window)
    }

    @Test func 지금_화면에_그려진_앱만_보이는_것으로_친다() {
        let items = [item(1), item(2, omitted: true), item(3, active: false, window: 1)]
        #expect(MenuBar.visible(items) == [1])
        #expect(MenuBar.visible([item(1, active: false)]) == nil, "쓰는 화면을 모르면 보이지 않는다고 하지 않는다")
    }

    @Test func 화면마다_그려진_사본은_한_번만_센다() {
        let items = [item(1), item(1), item(1, active: false, window: 1), item(1, active: false, window: 1), item(2, omitted: true)]
        #expect(MenuBar.counts(items) == [1: 2, 2: 1])
    }

    @Test func 오래_읽히지_않으면_드물게_다시_읽는다() {
        let delays = [0, 5, 10, 20, 60, 600].map { Engine.retryDelay(after: .seconds($0)) }
        #expect(delays == [2, 2, 2, 4, 12, 30].map { Duration.seconds($0) }, "처음 10초는 전처럼 2초마다, 아무리 오래되어도 30초마다는 본다")
    }
}

@MainActor @Suite struct 화면_잠금 {
    @MainActor final class Seen {
        var changes: [Bool] = []
        var isBack = false
    }

    /// 물어도 늘 잠겨 있다고 하고, 직접 물어보는 일은 없다시피 한 잠금.
    func lock(_ seen: Seen? = nil) -> ScreenLock {
        ScreenLock(reads: { true }, pace: .seconds(60)...(.seconds(60))) { seen?.changes.append($0) }
    }

    /// 길어도 3초 기다린다.
    func wait(_ isDone: () -> Bool) async {
        for _ in 0..<600 where !isDone() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test(.timeLimit(.minutes(1))) func 잠겨_있지_않으면_기다리지_않는다() async {
        let lock = lock()
        await lock.untilUnlocked()
        #expect(!lock.isLocked)
    }

    @Test(.timeLimit(.minutes(1))) func 풀릴_때까지_기다린다() async {
        let seen = Seen()
        let lock = lock(seen)
        lock.hear(true)
        lock.hear(true)
        let waiter = Task {
            await lock.untilUnlocked()
            seen.isBack = true
        }
        try? await Task.sleep(for: .milliseconds(60))
        #expect(!seen.isBack && lock.isLocked)
        lock.hear(false)
        await waiter.value
        #expect(seen.isBack && seen.changes == [true, false], "같은 상태를 거듭 알려도 한 번만 전한다")
    }

    @Test(.timeLimit(.minutes(1))) func 기다리던_일을_그만두면_바로_돌아온다() async {
        let lock = lock()
        lock.hear(true)
        let waiter = Task { await lock.untilUnlocked() }
        try? await Task.sleep(for: .milliseconds(30))
        waiter.cancel()
        await waiter.value
        #expect(lock.isLocked, "풀려서 돌아온 것이 아니다")
        let late = Task { await lock.untilUnlocked() }
        late.cancel()
        await late.value
    }

    @Test(.timeLimit(.minutes(1))) func 풀렸다는_알림을_놓쳐도_직접_물어_알아챈다() async {
        let isReallyLocked = OSAllocatedUnfairLock(initialState: true)
        let seen = Seen()
        let lock = ScreenLock(reads: { isReallyLocked.withLock { $0 } }, pace: .milliseconds(10)...(.milliseconds(40))) { seen.changes.append($0) }
        lock.hear(true)
        let waiter = Task { await lock.untilUnlocked() }
        try? await Task.sleep(for: .milliseconds(150))
        #expect(lock.isLocked && seen.changes == [true], "잠겨 있는 동안에는 그대로다")
        isReallyLocked.withLock { $0 = false }
        await waiter.value
        #expect(!lock.isLocked && seen.changes == [true, false])
    }

    /// 다른 앱이 듣지 않는 이름으로 알림을 보내, 알림이 실제로 이 앱까지 오는지 본다.
    @Test(.timeLimit(.minutes(1))) func macOS가_보내는_알림을_듣는다() async {
        let names = (locked: "local.barfolder.tests.locked.\(UUID())", unlocked: "local.barfolder.tests.unlocked.\(UUID())")
        let seen = Seen()
        let lock = ScreenLock(reads: { false }, pace: .seconds(60)...(.seconds(60)), names: names) { seen.changes.append($0) }
        lock.listen()
        #expect(!lock.isLocked && seen.changes.isEmpty)
        let center = DistributedNotificationCenter.default()
        center.postNotificationName(.init(names.locked), object: nil, userInfo: nil, deliverImmediately: true)
        await wait { lock.isLocked }
        #expect(lock.isLocked)
        let waiter = Task {
            await lock.untilUnlocked()
            seen.isBack = true
        }
        center.postNotificationName(.init(names.unlocked), object: nil, userInfo: nil, deliverImmediately: true)
        await wait { seen.isBack }
        #expect(seen.isBack && !lock.isLocked && seen.changes == [true, false])
        waiter.cancel()
    }

    @Test func 풀렸다는_알림은_풀린_줄_알고_있었어도_전한다() {
        let seen = Seen()
        let lock = lock(seen)
        lock.hear(false)
        #expect(seen.changes == [false], "잠겼다는 알림을 놓쳤어도 풀린 뒤에 할 일은 한다")
        lock.hear(true)
        lock.hear(true)
        lock.hear(false)
        #expect(seen.changes == [false, true, false])
    }

    @Test func 읽는_사이에_알림이_왔으면_읽어_안_것을_버린다() {
        let seen = Seen()
        let lock = lock(seen)
        lock.hear(true)
        let asked = lock.heard
        lock.hear(false)
        lock.noteLocked(askedAt: asked)
        #expect(!lock.isLocked, "풀리기 전에 읽은 것이다")
        lock.noteLocked(askedAt: lock.heard)
        lock.noteLocked(askedAt: lock.heard)
        #expect(lock.isLocked && seen.changes == [true, false, true], "잠겼다는 알림을 놓쳤으면 읽은 것으로 바로잡는다")
    }

    @Test(.timeLimit(.minutes(1))) func 읽어서_안_잠금은_곧_다시_물어_확인한다() async {
        let isReallyLocked = OSAllocatedUnfairLock(initialState: false)
        let lock = ScreenLock(reads: { isReallyLocked.withLock { $0 } }, pace: .milliseconds(10)...(.seconds(60)))
        lock.noteLocked(askedAt: lock.heard)
        #expect(lock.isLocked)
        await lock.untilUnlocked()
        #expect(!lock.isLocked, "잘못 읽은 것이면 60초가 아니라 곧 바로잡힌다")
    }

    @Test(.timeLimit(.minutes(1))) func 다시_잠기면_앞서_묻던_것은_그만둔다() async {
        let asked = OSAllocatedUnfairLock(initialState: 0)
        let seen = Seen()
        let lock = ScreenLock(reads: { asked.withLock { $0 += 1 }; return true }, pace: .milliseconds(10)...(.milliseconds(10))) { seen.changes.append($0) }
        for _ in 0..<5 {
            lock.hear(true)
            lock.hear(false)
        }
        lock.hear(true)
        let before = asked.withLock { $0 }
        try? await Task.sleep(for: .milliseconds(200))
        let rate = asked.withLock { $0 } - before
        #expect(rate >= 1 && rate < 40, "묻는 일이 하나만 남아 있다 (\(rate)번)")
        #expect(lock.isLocked && seen.changes.count == 11)
    }
}

@Suite @MainActor struct 앱이_남긴_그림 {
    let root = URL.temporaryDirectory.appending(path: UUID().uuidString)

    /// 어두운 화면용으로 그린, 너비가 `width`pt인 막대. 둘레는 비어 있다.
    func draw(_ width: Int, for app: String) throws {
        let canvas = CGContext(data: nil, width: 200, height: 48, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        canvas.setFillColor(CGColor(gray: 1, alpha: 1))
        canvas.fill([CGRect(x: 20, y: 18, width: width * 2, height: 12)])
        let folder = root.appending(path: app)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try NSBitmapImageRep(cgImage: canvas.makeImage()!).representation(using: .png, properties: [:])!.write(to: folder.appending(path: "menubar.png"), options: .atomic)
    }

    func wait(_ isDone: () -> Bool) async {
        for _ in 0..<100 where !isDone() { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func 바뀔_때마다_바로_보여_준다() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        var seen: [CGSize] = []
        let live = LivePictures(root: root) { app, picture, drawn in
            #expect(app == "a" && picture.isLight && picture.title == nil && abs(drawn.timeIntervalSinceNow) < 5)
            seen.append(picture.size)
        }
        try draw(30, for: "a")
        try draw(70, for: "b")
        live.follow(["a", "없는앱"])
        #expect(seen == [CGSize(width: 30, height: 6)], "담긴 앱의 그림만, 빈 둘레를 잘라 바로 보여 준다")
        try draw(50, for: "a")
        await wait { seen.last?.width == 50 }
        #expect(seen.last == CGSize(width: 50, height: 6))
        live.follow([])
        let count = seen.count
        try draw(60, for: "a")
        try await Task.sleep(for: .milliseconds(200))
        #expect(seen.count == count, "폴더에서 뺀 앱은 더 보지 않는다")
    }

    @Test func 화면이_잠긴_동안에는_읽지_않고_풀리면_한_번_읽는다() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        var seen: [CGFloat] = []
        let live = LivePictures(root: root) { _, picture, _ in seen.append(picture.size.width) }
        try draw(30, for: "a")
        live.follow(["a"])
        #expect(seen == [30])
        live.lockChanged(true)
        try draw(40, for: "a")
        try draw(50, for: "a")
        try await Task.sleep(for: .milliseconds(200))
        live.follow(["a"])
        #expect(seen == [30], "잠긴 동안에는 아무도 보지 못하므로, 바뀌어도 다시 불려도 읽지 않는다")
        live.lockChanged(false)
        #expect(seen == [30, 50], "풀리면 지금 모습을 한 번 읽는다")
        try draw(60, for: "a")
        await wait { seen.last == 60 }
        try await Task.sleep(for: .milliseconds(100))
        #expect(seen == [30, 50, 60], "풀린 뒤에는 다시 바로 따라가고, 한 번 바뀐 그림은 한 번만 읽는다")

        // 잠긴 채로 켜졌을 때.
        var later: [CGFloat] = []
        let started = LivePictures(root: root) { _, picture, _ in later.append(picture.size.width) }
        started.lockChanged(true)
        started.follow(["a"])
        #expect(later == [])
        started.lockChanged(false)
        #expect(later == [60])
    }

    @Test func 그림이_나중에_생기거나_폴더가_새로_만들어져도_따라간다() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        var seen: [CGFloat] = []
        let live = LivePictures(root: root) { _, picture, _ in seen.append(picture.size.width) }
        live.follow(["a"])
        #expect(seen == [])
        try draw(30, for: "a")
        live.follow(["a"])
        #expect(seen == [30])
        try FileManager.default.removeItem(at: root.appending(path: "a"))
        try await Task.sleep(for: .milliseconds(100))
        try draw(40, for: "a")
        live.follow(["a"])
        #expect(seen.last == 40)
        try draw(45, for: "a")
        await wait { seen.last == 45 }
        #expect(seen.last == 45)
    }
}

@Suite struct 아이콘_그림 {
    /// 가로 10, 세로 8. 가운데에 흰 네모, 그 옆에 빨간 점.
    func sample() -> CGImage {
        let context = CGContext(
            data: nil, width: 10, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 2, y: 2, width: 4, height: 4))
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 6, y: 2, width: 1, height: 4))
        return context.makeImage()!
    }

    func color(_ pixels: Pixels, _ x: Int, _ y: Int) -> [UInt8] {
        let i = (y * pixels.width + x) * 4
        return Array(pixels.bytes[i..<i + 4])
    }

    @Test func 글자가_바뀐_아이콘에는_옛_모습을_붙이지_않는다() {
        let old = Picture(png: Data(), size: .zero, title: "26일", isLight: true)
        func app(_ title: String?) -> BarApp {
            BarApp(id: "a", pid: 1, name: "가", icon: NSImage(), items: [BarItem(app: "a", pid: 1, index: 0, title: title)])
        }
        #expect(app("26일").showing([old]).items[0].picture == old)
        #expect(app("27일").showing([old]).items[0].picture == nil)
        let live = Picture(png: Data(), size: .zero, title: nil, isLight: true)
        #expect(app("27일").showing([live]).items[0].picture == live, "앱이 스스로 남긴 그림은 글자가 달라도 지금 모습이다")
        #expect(app(nil).showing([old]).items[0].picture == old, "생략되어 글자를 알 수 없으면 마지막 모습을 쓴다")
        #expect(app(nil).showing([old]).showing([]).items[0].picture == nil, "새로 붙이면 전에 붙인 것은 남지 않는다")
    }

    @Test func 그려진_영역만_찾는다() throws {
        #expect(try #require(Pixels(sample())).inkBounds == CGRect(x: 2, y: 2, width: 5, height: 4))
    }

    @Test func 그릴_때마다_그림을_다시_풀지_않는다() throws {
        let pixels = try #require(Pixels(sample()))
        let picture = try #require(Picture(pixels, title: ""))
        #expect(picture.isLight)
        let onDark = try #require(picture.image(onDark: true)), onLight = try #require(picture.image(onDark: false))
        #expect(onDark === picture.image(onDark: true) && onLight === picture.image(onDark: false))
        #expect(onDark !== onLight)
        // 흰 네모는 밝은 화면에서 검게 보이고, 빨간 점은 그대로다.
        let shown = try #require(onLight.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap(Pixels.init))
        #expect(color(shown, 1, 1) == [0, 0, 0, 255] && color(shown, 4, 1) == [255, 0, 0, 255])
        let same = Picture(png: picture.png, size: picture.size, title: "다른 글자", isLight: picture.isLight)
        #expect(same.image(onDark: true) === onDark, "같은 그림이면 어느 아이콘의 것이든 함께 쓴다")
    }

    @Test func 흑백만_뒤집고_색은_그대로_둔다() throws {
        let pixels = try #require(Pixels(sample()))
        #expect(pixels.isLight)
        let inverted = pixels.invertingGrays()
        #expect(color(inverted, 3, 3) == [0, 0, 0, 255])
        #expect(color(inverted, 6, 3) == [255, 0, 0, 255])
        #expect(color(inverted, 0, 0) == [0, 0, 0, 0])
        #expect(!inverted.isLight)
    }
}

@Suite struct 아이콘에서_뜬_창 {
    /// 화면 위쪽에서 `y`만큼 떨어진 창.
    func window(_ id: CGWindowID, pid: pid_t = 1, layer: Int = 0, y: CGFloat = 32, width: CGFloat = 300) -> ScreenWindow {
        let screen = CGDisplayBounds(CGMainDisplayID())
        return ScreenWindow(id: id, pid: pid, layer: layer, frame: CGRect(x: screen.minX + 100, y: screen.minY + y, width: width, height: 200))
    }

    @Test func 누른_뒤에_그_앱이_띄운_것만_센다() {
        let popups = Popups(of: 1, windows: [window(1)])
        #expect(popups.open(among: [window(1), window(2, pid: 9)]).isEmpty, "원래 있던 창과 다른 앱의 창은 아니다")
        #expect(popups.open(among: [window(1), window(3)]).map(\.id) == [3])
    }

    @Test func 앱의_본래_창은_세지_않는다() {
        let popups = Popups(of: 1, windows: [])
        #expect(popups.open(among: [window(2, y: 300)]).isEmpty, "화면 가운데에 열린 창")
        #expect(popups.open(among: [window(3, width: 1200)]).isEmpty, "메뉴바에 붙었어도 큰 창")
        #expect(popups.open(among: [window(4, layer: 101, y: 300)]).map(\.id) == [4], "메뉴처럼 떠 있는 창은 어디 있든 센다")
    }
}
