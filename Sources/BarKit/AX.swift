import AppKit
import ApplicationServices

/// 다른 앱의 화면 요소를 읽고 누르는 접근성 API의 얇은 껍데기. 좌표는 모두 주 화면 왼쪽 위가 (0, 0)이다.
extension AXUIElement {
    public static func app(_ pid: pid_t) -> AXUIElement { AXUIElementCreateApplication(pid) }

    /// 멈춘 앱에 물었을 때 기다릴 최대 시간. 정하지 않으면 6초다.
    static func limitWaiting(to seconds: Float) { AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), seconds) }

    func value(_ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success ? value : nil
    }

    public func string(_ name: String) -> String? { value(name) as? String }
    public func elements(_ name: String) -> [AXUIElement] { value(name) as? [AXUIElement] ?? [] }

    public func element(_ name: String) -> AXUIElement? {
        guard let value = value(name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    public var children: [AXUIElement] { elements(kAXChildrenAttribute) }
    public var role: String { string(kAXRoleAttribute) ?? "" }

    public var processID: pid_t {
        var pid: pid_t = 0
        AXUIElementGetPid(self, &pid)
        return pid
    }

    public var frame: CGRect? { frameAndChildren(false)?.frame }

    /// 자리와 자식을 한 번에 읽는다. 물어볼 때마다 다른 앱에 다녀오므로 따로 읽는 것보다 훨씬 빠르다.
    func frameAndChildren(_ wantsChildren: Bool = true) -> (frame: CGRect, children: [AXUIElement])? {
        var values: CFArray?
        let names = [kAXPositionAttribute, kAXSizeAttribute] + (wantsChildren ? [kAXChildrenAttribute] : [])
        guard AXUIElementCopyMultipleAttributeValues(self, names as CFArray, [], &values) == .success,
              let values = values as? [AnyObject], values.count == names.count,
              values.prefix(2).allSatisfy({ CFGetTypeID($0) == AXValueGetTypeID() })
        else { return nil }
        var frame = CGRect.zero
        guard AXValueGetValue(values[0] as! AXValue, .cgPoint, &frame.origin),
              AXValueGetValue(values[1] as! AXValue, .cgSize, &frame.size)
        else { return nil }
        return (frame, wantsChildren ? values[2] as? [AXUIElement] ?? [] : [])
    }

    /// 누른 앱이 메뉴를 띄우면 닫힐 때까지 대답하지 않으므로 기다릴 시간을 정한다.
    @discardableResult
    public func press(timeout: Float = 1) -> AXError {
        AXUIElementSetMessagingTimeout(self, timeout)
        defer { AXUIElementSetMessagingTimeout(self, 0) }
        return AXUIElementPerformAction(self, kAXPressAction as CFString)
    }

    public static func at(_ point: CGPoint) -> AXUIElement? {
        var element: AXUIElement?
        AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &element)
        return element
    }
}

/// 다른 프로그램이 보내는 접근성 신호. 붙들고 있는 동안만 듣는다.
@MainActor
final class Signal {
    let pid: pid_t
    private let observer: AXObserver
    private let receive: @MainActor () -> Void

    /// 들을 수 없으면 nil.
    init?(_ name: String, from pid: pid_t, receive: @escaping @MainActor () -> Void) {
        var made: AXObserver?
        AXObserverCreate(pid, { _, _, _, signal in
            guard let signal else { return }
            MainActor.assumeIsolated { Unmanaged<Signal>.fromOpaque(signal).takeUnretainedValue().receive() }
        }, &made)
        guard let made else { return nil }
        (self.pid, observer, self.receive) = (pid, made, receive)
        guard AXObserverAddNotification(made, .app(pid), name as CFString, Unmanaged.passUnretained(self).toOpaque()) == .success else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(made), .commonModes)
    }

    isolated deinit { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
}

/// 다른 앱의 대답을 기다리는 일은 메인 스레드 밖에서 한다.
public func offMain<T>(_ work: @escaping () -> T) async -> T {
    await withCheckedContinuation { done in
        DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: work()) }
    }
}

/// 조건이 맞을 때까지 짧게 되풀이해 확인한다. 메인 스레드에서 부르지 않는다.
func poll<T>(for seconds: TimeInterval, every step: useconds_t = 6_000, _ check: () -> T?) -> T? {
    let end = Date().addingTimeInterval(seconds)
    while true {
        if let found = check() { return found }
        guard Date() < end else { return nil }
        usleep(step)
    }
}
