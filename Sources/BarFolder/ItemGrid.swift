import AppKit
import BarKit
import SwiftUI

typealias OpenItem = (BarItem, MouseButton) -> Void

/// 폴더에 보일 아이콘 하나.
struct Tile: Identifiable {
    let item: BarItem
    let name: String
    let icon: NSImage
    /// 메뉴바에 있던 모습. 없으면 앱 아이콘으로 보인다.
    let picture: BarKit.Picture?
    let hasNews: Bool

    var id: String { item.id }
    /// 게이지처럼 한 칸에 들어가지 않는 아이콘인지.
    var isWide: Bool { (picture?.size.width ?? 0) > ItemGrid.cellWidth - 12 }

    static func all(_ apps: [BarApp], showsPictures: Bool, news: Set<String> = []) -> [Tile] {
        apps.flatMap { app in
            app.items.map { item in
                // 아이콘이 여럿인 앱은 메뉴바에 놓인 차례로 번호를 붙인다.
                Tile(
                    item: item, name: app.items.count > 1 ? "\(app.name) \(item.index + 1)" : app.name, icon: app.icon,
                    picture: showsPictures ? item.picture : nil, hasNews: news.contains(app.id))
            }
        }
    }
}

/// 폴더를 펼쳤을 때 보일 아이콘과 그것을 놓을 칸 수.
struct FolderContents {
    let tiles: [Tile]
    /// 담지 않았어도 자리가 모자라 메뉴바에 보이지 않는 아이콘. 첫 폴더에서 열 수 있게 한다.
    let unseen: [Tile]
    /// 칸에 놓일 아이콘의 수. 넓은 아이콘은 따로 한 줄씩 차지하므로 세지 않는다.
    let count: Int
    /// 아이콘 수에 맞춘 칸 수.
    let automatic: GridSize
    let size: GridSize
    let width: CGFloat

    @MainActor init(of folder: Folder, in engine: Engine) {
        let showsPictures = engine.showsPictures
        let apps = folder.apps.compactMap { id in engine.apps.first { $0.id == id } }.filter { !engine.switchedOff.contains($0.id) }
        tiles = Tile.all(apps, showsPictures: showsPictures, news: engine.news)
        unseen = folder.id == engine.folders.first?.id ? Tile.all(engine.unseen, showsPictures: showsPictures) : []
        count = tiles.count { !$0.isWide }
        let isRoomy = (tiles + unseen).contains(where: \.isWide)
        let columns = GridSize.automaticColumns(for: max(count, unseen.count { !$0.isWide }), isRoomy: isRoomy)
        automatic = GridSize(columns: columns, rows: 1).holding(count)
        size = (folder.size ?? automatic).holding(count)
        width = ItemGrid.cellWidth * CGFloat(max(size.columns, isRoomy ? 3 : 2))
    }
}

/// 아이콘을 모두 같은 크기의 칸에 늘어놓는다. 한 칸에 들어가지 않는 넓은 아이콘은 그 아래에 한 줄씩 차지한다.
struct ItemGrid: View {
    static let cellWidth: CGFloat = 96

    let tiles: [Tile]
    /// 아이콘이 모자라 빈 줄이 남아도 이만큼은 자리를 둔다.
    let size: GridSize
    /// 메뉴바에 있던 모습으로 보일지. 아니면 앱 아이콘으로 보인다.
    let showsPictures: Bool
    let open: OpenItem

    private var iconHeight: CGFloat { showsPictures ? 24 : 40 }

    var body: some View {
        let (narrow, wide) = (tiles.filter { !$0.isWide }, tiles.filter(\.isWide))
        VStack(spacing: 0) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: size.columns), spacing: 0) {
                ForEach(narrow, content: view)
            }
            ForEach(wide, content: view)
        }
        .frame(minHeight: narrow.isEmpty ? 0 : TileView.height(iconHeight) * CGFloat(size.rows + wide.count), alignment: .top)
    }

    private func view(_ tile: Tile) -> some View {
        TileView(tile: tile, iconHeight: iconHeight) { open(tile.item, $0) }
    }
}

private struct TileView: View {
    static func height(_ iconHeight: CGFloat) -> CGFloat { iconHeight + 36 }

    let tile: Tile
    let iconHeight: CGFloat
    let open: (MouseButton) -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 6) {
            symbol
                .overlay(alignment: .topTrailing) {
                    // 앱 아이콘은 둘레에 여백이 있어 그만큼 안쪽에 붙인다.
                    if tile.hasNews { Circle().fill(.red).frame(width: 7, height: 7).offset(x: tile.picture == nil ? 0 : 4, y: tile.picture == nil ? 1 : -3) }
                }
                .frame(height: iconHeight)
            Text(tile.name).font(.system(size: 11)).lineLimit(1)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity).frame(height: Self.height(iconHeight))
        .background(.primary.opacity(isHovered ? 0.1 : 0), in: .rect(cornerRadius: 10, style: .continuous))
        .overlay { ClickArea(label: tile.hasNews ? "\(tile.name), 새 알림" : tile.name, onHover: { isHovered = $0 }, onClick: open) }
    }

    @ViewBuilder private var symbol: some View {
        if let picture = tile.picture, let image = picture.image(onDark: scheme == .dark) {
            Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: picture.size.width, maxHeight: picture.size.height)
        } else {
            Image(nsImage: tile.icon).resizable().frame(width: iconHeight, height: iconHeight)
        }
    }
}

/// 왼쪽과 오른쪽 클릭을 구별하는 투명한 버튼.
struct ClickArea: NSViewRepresentable {
    let label: String
    let onHover: (Bool) -> Void
    let onClick: (MouseButton) -> Void

    func makeNSView(context: Context) -> ClickView { ClickView() }

    func updateNSView(_ view: ClickView, context: Context) {
        (view.onHover, view.onClick) = (onHover, onClick)
        view.setAccessibilityLabel(label)
        view.toolTip = label
    }
}

final class ClickView: NSView {
    var onHover: ((Bool) -> Void)?
    var onClick: ((MouseButton) -> Void)?

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { click(event, .left) }
    override func rightMouseUp(with event: NSEvent) { click(event, .right) }
    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }

    private func click(_ event: NSEvent, _ button: MouseButton) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?(button) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityPerformPress() -> Bool {
        onClick?(.left)
        return true
    }
}
