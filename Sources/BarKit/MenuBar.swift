import AppKit

/// 메뉴바에 놓인 아이콘 하나.
public struct DrawnItem: Equatable, Sendable {
    public let pid: pid_t
    public let frame: CGRect
    /// 이 아이콘이 놓인 메뉴바 전체. 화면마다 하나씩 있다.
    public let bar: CGRect
    /// 지금 쓰고 있는 화면의 메뉴바인지. 다른 화면의 메뉴바에는 흐린 사본이 그려진다.
    public let isActive: Bool
    /// 자리가 모자라 생략되었는지. macOS는 들어가지 않는 아이콘과 그 왼쪽 아이콘을 모두 « 단추 자리에 겹쳐 놓고 그리지 않는다.
    let isOmitted: Bool
    /// 몇 번째 메뉴바인지. 같은 화면이라도 데스크탑마다 메뉴바가 따로 있다.
    let window: Int
}

/// macOS 27의 메뉴바 읽기. 아이콘마다 창이 있던 예전과 달리 MenuBarAgent가 화면당 창 하나에 모두 그린다.
public enum MenuBar {
    public static let agentID = "com.apple.MenuBarAgent"
    /// 생략된 아이콘을 보여 주는 « 단추. 펼친 동안에는 뒤에 -expanded가 붙는다.
    private static let overflowID = "menu-bar-overflow-indicator"

    static func pid(of bundleID: String) -> pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier
    }

    /// 화면에 놓인 다른 앱들의 아이콘. 시스템 아이콘은 뺀다.
    /// - Parameter activeOnly: 지금 쓰는 화면의 메뉴바만 읽는다. 되풀이해 확인할 때 빠르다.
    public static func drawn(activeOnly: Bool = false) -> [DrawnItem] {
        guard let agent = pid(of: agentID) else { return [] }
        var silent: Set<pid_t> = []
        return AXUIElement.app(agent).elements(kAXWindowsAttribute).enumerated().flatMap { index, window -> [DrawnItem] in
            guard let bar = window.frameAndChildren() else { return [] }
            var isActive: Bool?
            var overflow = CGRect.null
            var icons: [(pid: pid_t, frame: CGRect)] = []
            for slot in bar.children {
                guard let (frame, content) = slot.frameAndChildren() else { continue }
                guard let owner = content.first else {
                    if slot.string(kAXIdentifierAttribute) == overflowID { overflow = frame.insetBy(dx: 4, dy: 4) }
                    continue
                }
                guard owner.processID != agent else { continue }
                // 한 메뉴바의 아이콘은 모두 같으므로 하나만 물어본다. 멈춘 앱은 대답하지 않으므로 그때는 다음 아이콘에 묻는다.
                if isActive == nil, !silent.contains(owner.processID) {
                    let role = owner.role
                    if role.isEmpty { silent.insert(owner.processID) } else { isActive = role == kAXButtonRole }
                }
                if activeOnly, isActive == false { return [] }
                icons.append((owner.processID, frame))
            }
            return icons.map { icon in
                DrawnItem(
                    pid: icon.pid, frame: icon.frame, bar: bar.frame, isActive: isActive ?? false,
                    isOmitted: icon.frame.intersects(overflow), window: index)
            }
        }
    }

    /// 앱이 가진 아이콘들. 숨겨진 뒤에도 앱은 마지막 자리를 그대로 알려 준다.
    public static func items(of pid: pid_t) -> [AXUIElement] {
        AXUIElement.app(pid).element("AXExtrasMenuBar")?.children ?? []
    }

    /// 아이콘에 적힌 글자. 그림만 있는 아이콘이면 비어 있다.
    public static func title(of item: AXUIElement) -> String {
        (item.string(kAXTitleAttribute) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 앱마다 아이콘이 몇 개인지. 화면마다 따로 그려지므로 가장 많이 보이는 화면의 수다.
    static func counts(_ drawn: [DrawnItem]) -> [pid_t: Int] {
        Dictionary(grouping: drawn, by: \.pid).mapValues { items in
            Dictionary(grouping: items, by: \.window).values.map(\.count).max() ?? 0
        }
    }

    /// 화면이 잠겨 있는지. 잠긴 동안에는 접근성 API로 메뉴바도 알림도 읽을 수 없다.
    static var isScreenLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    /// 폴더 아이콘이 메뉴바에 놓일 때까지 기다린다. 메뉴바가 읽히지 않아 알 수 없으면 바로 nil.
    static func waitForOwnIcon(_ seconds: TimeInterval) -> Bool? {
        let end = Date().addingTimeInterval(seconds)
        while true {
            let icons = isScreenLocked ? [] : drawn()
            if icons.isEmpty { return nil }
            if icons.contains(where: { $0.pid == getpid() }) { return true }
            guard Date() < end else { return false }
            usleep(50_000)
        }
    }

    /// 지금 쓰는 화면의 메뉴바에 실제로 보이는 앱들. 어느 화면을 쓰는지 알 수 없으면 nil.
    static func visible(_ drawn: [DrawnItem]) -> Set<pid_t>? {
        let active = drawn.filter(\.isActive)
        return active.isEmpty ? nil : Set(active.filter { !$0.isOmitted }.map(\.pid))
    }

    /// 지금 쓰는 화면의 메뉴바에 다시 나타난, 이 앱의 `index`번째 아이콘의 자리. 자리가 없어 생략되었으면 nil.
    ///
    /// 제자리에 멈출 때까지 기다린다. 움직이는 동안 누르면 창이 엉뚱한 곳에 뜬다.
    /// - Parameters:
    ///   - overMenus: « 단추로 앱 메뉴 위까지 펼쳐 놓았는지.
    ///   - patience: 자리가 날 때까지 기다릴 시간. 정하지 않으면 자리가 없는 것을 알자마자 그만둔다.
    static func settledIcon(of pid: pid_t, _ index: Int, overMenus: Bool = false, within patience: TimeInterval? = nil) -> CGRect? {
        let began = Date.now
        var last: DrawnItem?
        let settled = poll(for: patience ?? 1, every: 30_000) { () -> DrawnItem?? in
            let icons = drawn(activeOnly: true)
            let own = icons.filter { $0.pid == pid }.sorted { $0.frame.minX < $1.frame.minX }
            guard own.indices.contains(index) else {
                // 자리가 없으면 목록에 아예 나오지 않기도 한다. 이미 꽉 찬 메뉴바면 오래 기다리지 않는다.
                return patience == nil && icons.contains(where: \.isOmitted) && began.timeIntervalSinceNow < -0.3 ? .some(nil) : nil
            }
            let now = own[index]
            defer { last = now }
            // 자리가 모자라면 macOS는 앱 메뉴 위에 잠깐 놓았다가 생략한다. 그때까지 기다린다.
            guard now == last, now.isOmitted != overMenus || now.frame.minX >= appMenusEnd(on: now.bar) else { return nil }
            return now.isOmitted && patience != nil ? nil : now
        }
        guard let icon = settled ?? nil, !icon.isOmitted else { return nil }
        return icon.frame
    }

    /// 앞에 있는 앱의 메뉴가 이 메뉴바에서 끝나는 자리.
    private static func appMenusEnd(on bar: CGRect) -> CGFloat {
        guard let app = NSWorkspace.shared.menuBarOwningApplication?.processIdentifier,
              let menu = AXUIElement.app(app).element(kAXMenuBarAttribute)?.children.last?.frame, bar.intersects(menu)
        else { return bar.minX }
        return menu.maxX
    }

    /// macOS의 « 단추로, 생략된 아이콘을 앱 메뉴 위까지 펼치거나 도로 접는다.
    static func unfold(_ wanted: Bool) -> Bool {
        guard let agent = pid(of: agentID), let index = drawn(activeOnly: true).first?.window else { return false }
        let bars = AXUIElement.app(agent).elements(kAXWindowsAttribute)
        guard bars.indices.contains(index), let button = bars[index].children.lazy.compactMap({ slot in
            slot.string(kAXIdentifierAttribute).flatMap { $0.hasPrefix(overflowID) ? (slot, $0 != overflowID) : nil }
        }).first else { return false }
        return button.1 == wanted || button.0.press() == .success
    }

    /// 메뉴바를 그리는 프로그램을 끝낸다. macOS가 바로 다시 띄운다.
    static func restart() -> Bool { pid(of: agentID).map { kill($0, SIGTERM) == 0 } ?? false }

    /// 그 자리에 정말 메뉴바가 있는지. 전체 화면 앱을 쓰는 동안에는 메뉴바가 숨어 있어, 누르면 그 앱이 눌린다.
    static func isUncovered(_ point: CGPoint) -> Bool {
        guard let owner = AXUIElement.at(point)?.processID else { return false }
        return owner == pid(of: agentID) || drawn(activeOnly: true).contains { $0.pid == owner && $0.frame.contains(point) }
    }
}

/// 화면에 떠 있는 창 하나.
public struct ScreenWindow: Equatable, Sendable {
    public let id: CGWindowID
    public let pid: pid_t
    public let layer: Int
    public let frame: CGRect

    public static func onScreen() -> [ScreenWindow] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds)
            else { return nil }
            return ScreenWindow(id: id, pid: pid, layer: info[kCGWindowLayer as String] as? Int ?? 0, frame: frame)
        }
    }
}
