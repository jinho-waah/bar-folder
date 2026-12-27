import Foundation

/// 메뉴바 앱을 담는 폴더 하나. 메뉴바에는 이 폴더의 아이콘만 남는다.
public struct Folder: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var name: String
    /// SF Symbol 이름.
    public var symbol = "folder"
    /// 담긴 앱의 번들 ID. macOS가 앱 단위로만 감출 수 있어 아이콘이 아니라 앱을 담는다. 한 앱이 여러 폴더에 담겨도 된다.
    public var apps: [String] = []
    /// 펼쳤을 때의 칸 수. 정하지 않았으면 아이콘 수에 맞춘다.
    public var size: GridSize?

    public init(name: String, symbol: String = "folder", apps: [String] = []) {
        (self.name, self.symbol, self.apps) = (name, symbol, apps)
    }

    /// 담겨 있으면 빼고, 없으면 담는다.
    public mutating func toggle(_ app: String) {
        if apps.contains(app) { apps.removeAll { $0 == app } } else { apps.append(app) }
    }
}

/// 폴더를 펼쳤을 때 아이콘을 놓는 칸의 수.
public struct GridSize: Codable, Equatable, Sendable {
    /// 고를 수 있는 가장 큰 크기.
    public static let largest = GridSize(columns: 6, rows: 5)

    public var columns: Int
    public var rows: Int

    public init(columns: Int, rows: Int) { (self.columns, self.rows) = (columns, rows) }

    /// 칸 수를 정하지 않았을 때 한 줄에 놓을 아이콘의 수. 셋씩 놓되, 넷이면 하나만 남지 않게 둘씩 놓는다.
    /// - Parameter isRoomy: 넓은 아이콘이 있어 패널이 어차피 세 칸 폭인지. 그러면 넷이어도 셋씩 놓아야 양옆이 비지 않는다.
    public static func automaticColumns(for count: Int, isRoomy: Bool) -> Int {
        count == 4 && !isRoomy ? 2 : min(3, max(1, count))
    }

    /// 아이콘이 모두 들어가도록 모자란 줄을 보탠 크기. 칸이 모자란다고 아이콘을 숨기지 않는다.
    public func holding(_ count: Int) -> GridSize {
        let columns = min(max(1, columns), Self.largest.columns)
        return GridSize(columns: columns, rows: max(1, rows, (count + columns - 1) / columns))
    }
}

/// 폴더 구성을 저장하고 되살린다.
public struct FolderStore {
    private let defaults: UserDefaults
    private static let key = "folders"

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func load() -> [Folder] {
        guard let data = defaults.data(forKey: Self.key) else { return [] }
        return (try? JSONDecoder().decode([Folder].self, from: data)) ?? []
    }

    public func save(_ folders: [Folder]) {
        defaults.set(try? JSONEncoder().encode(folders), forKey: Self.key)
    }
}
