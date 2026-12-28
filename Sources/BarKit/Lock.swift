import AppKit

/// 화면이 잠겨 있는지 따라간다.
///
/// 잠긴 동안에는 접근성 API로 메뉴바도 알림도 읽을 수 없다. 그동안 되풀이해 읽어 봐야 헛일이므로 풀릴 때까지 쉬게 해 준다.
/// 잠기고 풀리는 것은 macOS가 알려 준다. 그 알림을 놓쳤거나 잘못 알았어도 바로잡히도록, 잠긴 줄 아는 동안에는 이따금 직접 물어본다.
@MainActor
final class ScreenLock {
    /// 지금 잠겨 있다고 알고 있는지.
    private(set) var isLocked = false
    /// macOS가 잠금을 알려 온 횟수. 메뉴바를 읽어 안 것이 그사이 온 알림보다 낡았는지 가리는 데 쓴다.
    private(set) var heard = 0
    private let reads: () -> Bool
    private let pace: ClosedRange<Duration>
    private let names: (locked: String, unlocked: String)
    private let onChange: (_ isLocked: Bool) -> Void
    private var listener: Listener?
    private var asking: Task<Void, Never>?
    private var waiting: [UUID: CheckedContinuation<Void, Never>] = [:]

    /// - Parameters:
    ///   - reads: 지금 잠겨 있는지 직접 묻는다. 창을 그리는 프로그램에 한 번 다녀오는데 0.4ms쯤 걸린다.
    ///   - pace: 잠긴 줄 아는 동안 직접 물어보는 간격. 잘못 안 것이면 곧 바로잡히도록 처음에는 짧게, 갈수록 길게 둔다.
    ///   - names: 잠길 때와 풀릴 때 macOS가 모든 앱에 보내는 알림의 이름.
    ///   - onChange: 잠기거나 풀릴 때마다 부른다.
    init(
        reads: @escaping () -> Bool = { MenuBar.isScreenLocked }, pace: ClosedRange<Duration> = .seconds(2)...(.seconds(30)),
        names: (locked: String, unlocked: String) = ("com.apple.screenIsLocked", "com.apple.screenIsUnlocked"),
        onChange: @escaping (_ isLocked: Bool) -> Void = { _ in }
    ) {
        (self.reads, self.pace, self.names, self.onChange) = (reads, pace, names, onChange)
    }

    isolated deinit { asking?.cancel() }

    /// macOS의 알림을 듣기 시작한다. 이미 잠겨 있으면 바로 알린다.
    func listen() {
        listener = Listener(names) { [weak self] in self?.hear($0) }
        set(reads())
    }

    /// macOS가 잠겼다고, 또는 풀렸다고 알려 왔다.
    func hear(_ locked: Bool) {
        heard += 1
        if locked != isLocked {
            // 알림으로 안 것은 믿을 만하다. 잠긴 직후에 물으면 아직 풀려 있다고 할 수도 있으니 느긋하게 묻는다.
            set(locked, askingAfter: pace.upperBound)
        } else if !locked {
            // 잠겼다는 알림을 놓쳤으면 줄곧 풀린 줄 알고 있다. 그래도 풀린 뒤에 할 일은 하게 한다.
            onChange(false)
        }
    }

    /// 메뉴바를 읽다가 화면이 잠겨 있는 것을 알았다. 잠겼다는 알림을 놓쳤을 때 이것으로 바로잡는다.
    ///
    /// 풀린 것은 이렇게 알리지 않는다. 잠긴 직후에는 읽어도 아직 풀려 있다고 나올 수 있어, 방금 온 알림을 뒤집게 된다.
    /// - Parameter heard: 읽기 시작할 때의 `heard`. 읽는 사이에 알림이 왔으면 알림이 더 새것이므로 버린다.
    func noteLocked(askedAt heard: Int) {
        if heard == self.heard { set(true) }
    }

    private func set(_ locked: Bool, askingAfter first: Duration? = nil) {
        guard locked != isLocked else { return }
        isLocked = locked
        asking?.cancel()
        asking = nil
        if locked {
            ask(after: first ?? pace.lowerBound)
        } else {
            let resumed = waiting.values
            waiting = [:]
            resumed.forEach { $0.resume() }
        }
        onChange(locked)
    }

    /// 잠긴 줄 아는 동안 이따금 직접 묻는다. 풀려 있으면 풀린 것으로 적는다.
    private func ask(after first: Duration) {
        asking = Task { [weak self, pace] in
            var wait = first
            while !Task.isCancelled {
                try? await Task.sleep(for: wait, tolerance: wait / 2)
                guard !Task.isCancelled, let self else { return }
                // 여기서 바로 묻는다. 다른 스레드에 맡기면 그 스레드와 이 스레드를 한 번씩 더 깨우게 된다.
                if !self.reads() { return self.set(false) }
                wait = min(wait * 2, pace.upperBound)
            }
        }
    }

    /// 잠겨 있으면 풀릴 때까지 기다린다. 기다리던 일이 취소되면 바로 돌아온다.
    func untilUnlocked() async {
        guard isLocked else { return }
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { waiting[id] = $0 }
        } onCancel: {
            Task { @MainActor in self.waiting.removeValue(forKey: id)?.resume() }
        }
    }
}

/// macOS가 화면을 잠그고 풀 때 보내는 알림을 듣는다. 붙들고 있는 동안만 듣는다.
private final class Listener: NSObject {
    private let receive: @MainActor (_ isLocked: Bool) -> Void

    init(_ names: (locked: String, unlocked: String), receive: @escaping @MainActor (_ isLocked: Bool) -> Void) {
        self.receive = receive
        super.init()
        // 앞에 나와 있지 않은 앱에는 알림을 모아 두었다가 주기도 한다. 메뉴바 앱은 앞에 나올 일이 거의 없으므로 바로 달라고 한다.
        let center = DistributedNotificationCenter.default()
        center.addObserver(self, selector: #selector(locked), name: .init(names.locked), object: nil, suspensionBehavior: .deliverImmediately)
        center.addObserver(self, selector: #selector(unlocked), name: .init(names.unlocked), object: nil, suspensionBehavior: .deliverImmediately)
    }

    deinit { DistributedNotificationCenter.default().removeObserver(self) }

    @objc private func locked() { tell(true) }
    @objc private func unlocked() { tell(false) }

    private func tell(_ isLocked: Bool) {
        DispatchQueue.main.async { [receive] in MainActor.assumeIsolated { receive(isLocked) } }
    }
}
