import AppKit
import Observation
import SwiftUI

@MainActor
@Observable
final class PanelState {
    /// 패널이 놓인 화면에 맞춘 최대 높이.
    var maximumHeight: CGFloat = 800
    var isEditing = false
    /// 창의 왼쪽 끝에서 폴더 아이콘 가운데까지의 거리.
    var iconX: CGFloat = 0
    /// 창 안에서 실제로 그려진 패널의 자리. 왼쪽 위에서부터 잰다.
    @ObservationIgnored var frame = CGRect.zero
}

/// 폴더 아이콘 아래에 뜨는 패널. DimSum의 패널과 같은 방식이다.
///
/// 창을 투명하게 화면 높이와 가장 넓은 폴더의 폭만큼 고정해 두고 안쪽 패널만 늘였다 줄인다. 투명한 부분의 클릭은 아래 앱으로 넘어간다.
@MainActor
final class PanelWindow: NSPanel {
    /// 그림자가 잘리지 않도록 패널 둘레에 두는 여백.
    fileprivate static let margin: CGFloat = 24
    fileprivate static let width = PanelView.maximumWidth + margin * 2
    private static let gap: CGFloat = 6

    /// 바깥이나 폴더 아이콘을 누르거나 Esc를 눌러 닫아야 할 때 불린다.
    var onClose: (() -> Void)?
    private let state: PanelState
    private var clickMonitor: Any?
    private var following: Task<Void, Never>?
    /// 폴더 아이콘의 자리와 화면.
    private var anchor = NSRect.zero
    private var area = NSScreen.main

    init<Content: View>(state: PanelState, @ViewBuilder content: () -> Content) {
        self.state = state
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 800),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingView(rootView: PanelChrome(state: state, content: content()))
        host.sizingOptions = []
        contentView = host
    }

    // 폴더 이름을 입력하려면 키보드를 받아야 한다.
    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) { onClose?() }

    override func sendEvent(_ event: NSEvent) {
        // 그림자가 드리운 여백은 완전히 투명하지 않아 클릭이 이 창으로 온다. 바깥을 누른 것으로 본다.
        if event.type == .leftMouseDown || event.type == .rightMouseDown, !panelFrame.contains(event.locationInWindow) {
            onClose?()
            return
        }
        super.sendEvent(event)
    }

    func show(below button: NSStatusBarButton?) {
        locate(button)
        place()
        follow(button)
        guard clickMonitor == nil else { return makeKey() }
        alphaValue = 0
        makeKeyAndOrderFront(nil)
        fade(to: 1)
        // 첫 입력 칸이 저절로 선택되지 않게 한다.
        makeFirstResponder(nil)
        // 폴더 아이콘을 다시 누른 것도 여기로 온다. macOS는 펼쳐진 아이콘을 또 눌러도 접으라고 알려 주지 않는다.
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.onClose?() }
        }
    }

    func dismiss() {
        guard let monitor = clickMonitor else { return }
        NSEvent.removeMonitor(monitor)
        clickMonitor = nil
        fade(to: 0) { [weak self] in
            if self?.clickMonitor == nil { self?.orderOut(nil) }
        }
    }

    /// 꺼내 두었던 아이콘이 들어가면서 폴더 아이콘이 밀리면 패널도 따라간다. 막 펼쳤을 때만 있는 일이다.
    private func follow(_ button: NSStatusBarButton?) {
        following?.cancel()
        following = Task {
            for _ in 0..<30 {
                try? await Task.sleep(for: .milliseconds(50))
                guard !Task.isCancelled, clickMonitor != nil, !state.isEditing else { return }
                let (old, screen) = (anchor, area)
                locate(button)
                // 다른 화면의 앱으로 넘어간 것이면 곧 접힌다. 그 화면으로 따라가지 않는다.
                guard area == screen else { return }
                if anchor != old { place() }
            }
        }
    }

    /// 폴더 아이콘이 있는 자리. 자리가 모자라 아이콘이 가려져 있으면 마우스가 있는 화면의 오른쪽 위로 한다.
    private func locate(_ button: NSStatusBarButton?) {
        let mouse = NSEvent.mouseLocation
        let current = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let button, let window = button.window {
            let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
            if let screen = NSScreen.screens.first(where: { $0.frame.intersects(frame) }), frame.width > 4 {
                (anchor, area) = (frame, screen)
                return
            }
        }
        guard let current else { return }
        (anchor, area) = (NSRect(x: current.frame.maxX - 200, y: current.visibleFrame.maxY, width: 30, height: 30), current)
    }

    /// 창 안에서 패널이 실제로 보이는 영역.
    private var panelFrame: NSRect {
        NSRect(x: state.frame.minX, y: frame.height - state.frame.maxY, width: state.frame.width, height: state.frame.height)
    }

    /// 창을 아이콘 가운데에 맞추되 그림자를 뺀 부분이 화면 밖으로 나가지 않게 놓는다.
    private func place() {
        guard let visible = area?.visibleFrame else { return }
        let top = min(anchor.minY, visible.maxY) - Self.gap
        let left = min(max(anchor.midX - Self.width / 2, visible.minX - Self.margin + 8), visible.maxX + Self.margin - 8 - Self.width)
        let height = top - visible.minY
        state.maximumHeight = height - Self.margin
        state.iconX = anchor.midX - left
        setFrame(NSRect(x: left, y: visible.minY, width: Self.width, height: height), display: true)
    }

    private func fade(to alpha: CGFloat, then done: (@MainActor () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            animator().alphaValue = alpha
        } completionHandler: { MainActor.assumeIsolated { done?() } }
    }
}

private struct PanelChrome<Content: View>: View {
    let state: PanelState
    let content: Content

    var body: some View {
        let (iconX, margin, width) = (state.iconX, PanelWindow.margin, PanelWindow.width)
        content
            .background { Backdrop() }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { state.frame = $0 }
            // 패널도 아이콘 가운데에 맞추되 창 밖으로 나가지 않게 놓는다.
            .alignmentGuide(.leading) { -min(max(iconX - $0.width / 2, margin), width - margin - $0.width) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// 패널의 배경, 둥근 테두리, 그림자.
private struct Backdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> BackdropView { BackdropView() }
    func updateNSView(_ view: BackdropView, context: Context) {}
}

private final class BackdropView: NSView {
    static let radius: CGFloat = 14
    private let effect = NSVisualEffectView()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.shadowOpacity = 0.28
        layer?.shadowRadius = 10
        layer?.shadowOffset = CGSize(width: 0, height: -4)
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = Self.radius
        effect.layer?.cornerCurve = .continuous
        effect.layer?.masksToBounds = true
        effect.layer?.borderWidth = 0.5
        addSubview(effect)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        effect.frame = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.shadowPath = CGPath(
            roundedRect: bounds, cornerWidth: min(Self.radius, bounds.width / 2),
            cornerHeight: min(Self.radius, bounds.height / 2), transform: nil)
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            effect.layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.16).cgColor
        }
    }
}
