import AppKit

/// 앱이 아이콘 아래에 띄운 메뉴와 창. 닫혔는지, 사용자가 그 안을 눌렀는지 알아보는 데 쓴다.
struct Popups {
    private let pid: pid_t
    /// 누르기 전부터 떠 있던 창.
    private let old: Set<CGWindowID>

    init(of pid: pid_t, windows: [ScreenWindow] = ScreenWindow.onScreen()) {
        self.pid = pid
        old = Set(windows.filter { $0.pid == pid }.map(\.id))
    }

    /// 누른 뒤에 뜬 것들. 앱의 본래 창이 함께 열리기도 하므로 아이콘에 딸린 것만 고른다.
    func open(among windows: [ScreenWindow] = ScreenWindow.onScreen()) -> [ScreenWindow] {
        windows.filter { window in
            window.pid == pid && !old.contains(window.id) && window.frame.width > 20 && window.frame.height > 20
                && (window.layer > 0 || window.hangsFromMenuBar)
        }
    }
}

extension ScreenWindow {
    /// 메뉴바 바로 아래에 붙어 뜬 크지 않은 창인지. 보통 창과 같은 높이로 팝오버를 띄우는 앱이 있다.
    var hangsFromMenuBar: Bool {
        var (id, count) = (CGDirectDisplayID(), UInt32())
        CGGetDisplaysWithPoint(CGPoint(x: frame.midX, y: frame.minY + 1), 1, &id, &count)
        return count > 0 && frame.width < 700 && frame.minY - CGDisplayBounds(id).minY < 60
    }
}

public enum MouseButton: Sendable { case left, right }

enum Mouse {
    /// 메뉴바의 한 점을 커서를 잠깐 옮겨 진짜로 누르고, 커서를 제자리에 되돌린다. 메뉴바가 나오지 않으면 누르지 않고 거짓을 돌려준다.
    ///
    /// 접근성 API로 누르면 Tauri 앱처럼 마우스 이벤트만 받는 앱이 반응하지 않는다. 진짜 클릭은 모든 앱에 통한다.
    static func click(menuBar point: CGPoint, _ button: MouseButton) -> Bool {
        let source = CGEventSource(stateID: .hidSystemState)
        source?.localEventsSuppressionInterval = 0
        func post(_ type: CGEventType, _ point: CGPoint, _ side: CGMouseButton = .left) {
            let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: side)
            event?.setIntegerValueField(.mouseEventClickState, value: type == .mouseMoved ? 0 : 1)
            event?.post(tap: .cghidEventTap)
        }
        let cursor = CGEvent(source: nil)?.location
        defer { cursor.map { _ = CGWarpMouseCursorPosition($0) } }
        if !MenuBar.isUncovered(point) {
            // 전체 화면 앱을 쓰는 동안에는 커서가 화면 맨 위에 닿아야 메뉴바가 내려온다.
            post(.mouseMoved, CGPoint(x: point.x, y: point.y.rounded(.down) - 15))
            guard poll(for: 1.5, every: 30_000, { MenuBar.isUncovered(point) ? true : nil }) != nil else { return false }
            usleep(250_000)
        }
        let (down, up, side): (CGEventType, CGEventType, CGMouseButton) =
            button == .left ? (.leftMouseDown, .leftMouseUp, .left) : (.rightMouseDown, .rightMouseUp, .right)
        post(down, point, side)
        usleep(20_000)
        post(up, point, side)
        usleep(5_000)
        return true
    }
}
