import AppKit
import BarKit
import SwiftUI

/// 메뉴바의 폴더 아이콘 하나와 그 아래로 펼쳐지는 패널.
@MainActor
final class FolderIcon: NSObject, @preconcurrency NSStatusItemExpandedInterfaceDelegate {
    let id: Folder.ID
    private let engine: Engine
    private let item: NSStatusItem
    /// 새 알림이 있을 때 오른쪽 위에 띄우는 빨간 점. 아이콘은 메뉴바 색을 따라야 하므로 그림에 넣지 않고 위에 얹는다.
    private let dot = NSView()
    private let state = PanelState()
    private var panel: PanelWindow!

    init(id: Folder.ID, engine: Engine) {
        (self.id, self.engine) = (id, engine)
        let name = "folder-\(id.uuidString)"
        // 자리가 모자라면 macOS는 왼쪽 아이콘부터 뺀다. 폴더는 늘 보여야 하므로 처음에 오른쪽 끝에 놓는다.
        // ⌘를 누른 채 끌어 옮기면 그 뒤로는 옮긴 자리를 macOS가 기억한다.
        let position = "NSStatusItem Preferred Position \(name)"
        if UserDefaults.standard.object(forKey: position) == nil { UserDefaults.standard.set(1, forKey: position) }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        super.init()
        item.autosaveName = name
        item.expandedInterfaceDelegate = self
        addDot()
        panel = PanelWindow(state: state) { [unowned self] in
            PanelView(engine: engine, folderID: id, state: state, open: open(_:button:), close: close)
        }
        panel.onClose = { [weak self] in self?.close() }
    }

    private func addDot() {
        guard let button = item.button else { return }
        dot.wantsLayer = true
        dot.layer?.backgroundColor = NSColor.systemRed.cgColor
        dot.layer?.cornerRadius = 3
        dot.isHidden = true
        dot.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(dot)
        NSLayoutConstraint.activate([
            dot.widthAnchor.constraint(equalToConstant: 6), dot.heightAnchor.constraint(equalToConstant: 6),
            dot.centerXAnchor.constraint(equalTo: button.centerXAnchor, constant: 8),
            dot.centerYAnchor.constraint(equalTo: button.centerYAnchor, constant: -7),
        ])
    }

    func update(_ folder: Folder, hasNews: Bool) {
        let image = NSImage(systemSymbolName: folder.symbol, accessibilityDescription: folder.name)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = folder.name
        item.button?.setAccessibilityLabel("\(folder.name) 폴더" + (hasNews ? ", 새 알림" : ""))
        dot.isHidden = !hasNews
        panel.title = folder.name
    }

    func remove() {
        close()
        NSStatusBar.system.removeStatusItem(item)
    }

    // MARK: 펼치고 접기

    func statusItem(_ statusItem: NSStatusItem, didBegin session: NSStatusItemExpandedInterfaceSession) { open() }
    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) { panel.dismiss() }

    func open() {
        engine.endVisit()
        let apps = engine.folders.first { $0.id == id }?.apps ?? []
        state.isEditing = apps.isEmpty
        panel.show(below: item.button)
        Task { await engine.refresh() }
    }

    private func close() {
        if let session = item.expandedInterfaceSession { session.cancel() }
        panel.dismiss()
    }

    /// 폴더를 접고, 누른 아이콘을 메뉴바에 잠깐 꺼내 원래처럼 연다.
    private func open(_ barItem: BarItem, button: MouseButton) {
        close()
        engine.open(barItem, button: button)
    }
}
