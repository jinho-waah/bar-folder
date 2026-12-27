import AppKit
import BarKit
import ServiceManagement
import SwiftUI

/// 폴더를 누르면 아래로 펼쳐지는 내용.
struct PanelView: View {
    /// 안내와 편집 화면의 폭. 폴더를 볼 때는 칸 수를 따라간다.
    static let width: CGFloat = 320
    /// 칸 수를 가장 많이 골랐을 때의 폭.
    static let maximumWidth = ItemGrid.cellWidth * CGFloat(GridSize.largest.columns) + padding * 2
    private static let padding: CGFloat = 10

    @Bindable var engine: Engine
    let folderID: Folder.ID
    let state: PanelState
    let open: OpenItem
    let close: () -> Void

    var body: some View {
        if let index = engine.folders.firstIndex(where: { $0.id == folderID }) {
            if engine.state == .needsPermission {
                ControlGuide().frame(width: Self.width)
            } else if engine.state == .needsSettings {
                SettingsGuide {
                    close()
                    engine.requestSettings()
                }
                .frame(width: Self.width)
            } else if state.isEditing {
                FolderEditor(engine: engine, folder: $engine.folders[index], maximumHeight: state.maximumHeight) {
                    state.isEditing = false
                }
                .frame(width: Self.width)
            } else {
                view(of: engine.folders[index])
            }
        }
    }

    private func view(of folder: Folder) -> some View {
        let contents = FolderContents(of: folder, in: engine)
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(folder.name).font(.headline).lineLimit(1)
                Spacer()
                FolderMenu(engine: engine, folder: folder) { state.isEditing = true }
            }
            .padding(.init(top: 12, leading: 16, bottom: 4, trailing: 12))
            if let problem { Notice(text: problem) }
            if engine.state == .stuck {
                Notice(text: "macOS의 메뉴바가 멈춰 있어 아이콘을 감추거나 꺼내지 못합니다. 다시 시작하면 풀립니다. 1~2초쯤 사라졌다가 돌아옵니다.")
                Button("메뉴바 다시 시작", action: engine.restartMenuBar)
                    .controlSize(.small).frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 16).padding(.bottom, 6)
            }
            if contents.tiles.isEmpty {
                Text(engine.switchedOff.isSuperset(of: folder.apps) ? "아직 비어 있습니다." : "담긴 앱이 모두 꺼져 있습니다.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 20)
            }
            ScrollView {
                VStack(spacing: 4) {
                    ItemGrid(tiles: contents.tiles, size: contents.size, showsPictures: engine.showsPictures, open: open)
                    if !contents.unseen.isEmpty {
                        Divider().padding(.horizontal, 6).padding(.vertical, 4)
                        Text("메뉴바에 보이지 않는 앱").font(.caption).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 6)
                        ItemGrid(
                            tiles: contents.unseen, size: GridSize(columns: contents.size.columns, rows: 1), showsPictures: engine.showsPictures,
                            open: open)
                    }
                }
                .padding(.init(top: 4, leading: Self.padding, bottom: 8, trailing: Self.padding))
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollEdgeEffectHidden(true, for: .all)
            // 막대가 생기면 그 폭만큼 아이콘이 옆으로 밀린다.
            .scrollIndicators(.never)
            .frame(maxHeight: state.maximumHeight - 60)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: contents.width + Self.padding * 2)
    }

    private var problem: String? {
        switch engine.state {
        case .ready, .stuck, .needsPermission, .needsSettings: nil
        case .unsupported: "이 버전의 macOS에서는 메뉴바 아이콘을 감출 수 없습니다. 여기서 여는 것은 됩니다."
        case .iconMissing: "폴더 아이콘이 메뉴바에 없어 아이콘을 감추지 않았습니다. 시스템 설정 ▸ 메뉴 막대에서 Bar Folder를 켜 주세요."
        }
    }
}

private struct Notice: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16).padding(.vertical, 6)
    }
}

/// 폴더 이름 옆의 메뉴.
private struct FolderMenu: View {
    @Bindable var engine: Engine
    let folder: Folder
    let edit: () -> Void
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Menu {
            Button("폴더 편집…", systemImage: "pencil", action: edit)
            Toggle("메뉴바에 있던 모습으로 보기", systemImage: "menubar.rectangle", isOn: picturesShown)
            if engine.showsPictures {
                Button("지금 모습으로 새로 고침", systemImage: "arrow.clockwise") { engine.refreshPictures(in: folder) }
            }
            Toggle("아이콘을 모두 메뉴바에 꺼내 두기", systemImage: "eye", isOn: $engine.isPaused)
            Divider()
            Toggle("로그인할 때 열기", isOn: $opensAtLogin)
            Button("Bar Folder 종료") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis.circle").font(.system(size: 15))
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("폴더 메뉴")
        .onChange(of: opensAtLogin) { _, wanted in
            do { try wanted ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() } catch { NSSound.beep() }
            opensAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private var picturesShown: Binding<Bool> {
        Binding { engine.showsPictures } set: { wanted in
            engine.showsPictures = wanted
            if wanted, !engine.showsPictures { Permission.requestRecording() }
            engine.refreshPictures(in: folder)
        }
    }
}

/// 폴더 이름과 아이콘, 칸 수를 정하고 담을 앱을 고른다.
private struct FolderEditor: View {
    @Bindable var engine: Engine
    @Binding var folder: Folder
    let maximumHeight: CGFloat
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                TextField("폴더 이름", text: $folder.name).textFieldStyle(.roundedBorder)
                Button("완료", action: done).keyboardShortcut(.defaultAction)
            }
            .padding(.init(top: 12, leading: 16, bottom: 8, trailing: 16))
            SymbolPicker(symbol: $folder.symbol)
            title("펼쳤을 때 크기").padding(.bottom, 4)
            SizePicker(size: $folder.size, contents: FolderContents(of: folder, in: engine))
            title("담을 앱")
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(engine.choices) { app in
                        AppRow(
                            app: app, isInside: folder.apps.contains(app.id),
                            others: engine.folders.filter { $0.id != folder.id && $0.apps.contains(app.id) }.map(\.name)
                        ) { folder.toggle(app.id) }
                    }
                }
                .padding(.horizontal, 10)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollEdgeEffectHidden(true, for: .all)
            .frame(maxHeight: maximumHeight - 550)
            .fixedSize(horizontal: false, vertical: true)
            Button("찾는 앱이 없으면 메뉴 막대 설정에서 켜 주세요") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension")!)
            }
            .buttonStyle(.link).font(.caption).padding(.horizontal, 16).padding(.top, 6)
            HStack {
                Button("새 폴더", systemImage: "plus") {
                    engine.folders.append(Folder(name: "폴더 \(engine.folders.count + 1)", symbol: "tray.full"))
                }
                Spacer()
                if engine.folders.count > 1 {
                    Button("이 폴더 삭제", systemImage: "trash", role: .destructive) { engine.folders.removeAll { $0.id == folder.id } }
                }
            }
            .controlSize(.small)
            .padding(.init(top: 10, leading: 16, bottom: 14, trailing: 16))
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).padding(.init(top: 12, leading: 16, bottom: 2, trailing: 16))
    }
}

/// 펼쳤을 때의 칸 수 고르기. 가리킨 칸까지가 폴더의 크기이고, 아이콘이 놓일 칸은 더 진하다.
private struct SizePicker: View {
    @Binding var size: GridSize?
    let contents: FolderContents
    @State private var pointed: GridSize?

    /// 가리키는 동안에는 고르면 어떻게 될지 미리 보인다.
    private var shown: GridSize { pointed?.holding(contents.count) ?? contents.size }

    var body: some View {
        HStack(spacing: 18) {
            VStack(spacing: 0) {
                ForEach(1...GridSize.largest.rows, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(1...GridSize.largest.columns, id: \.self) { cell(GridSize(columns: $0, rows: row)) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(name(shown)).font(.title3).monospacedDigit()
                Toggle("자동으로 맞추기", isOn: Binding { size == nil } set: { size = $0 ? nil : contents.automatic })
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 8))
        .padding(.horizontal, 16)
    }

    private func cell(_ corner: GridSize) -> some View {
        let isInside = corner.columns <= shown.columns && corner.rows <= shown.rows
        let isFilled = isInside && (corner.rows - 1) * shown.columns + corner.columns <= contents.count
        return RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(isInside ? AnyShapeStyle(.tint.opacity(isFilled ? 1 : 0.35)) : AnyShapeStyle(.primary.opacity(0.12)))
            .padding(1.5).frame(width: 18, height: 18)
            .overlay {
                ClickArea(label: name(corner.holding(contents.count))) { isPointed in
                    if isPointed { pointed = corner } else if pointed == corner { pointed = nil }
                } onClick: { _ in
                    size = corner
                }
            }
    }

    private func name(_ size: GridSize) -> String { "가로 \(size.columns) × 세로 \(size.rows)" }
}

/// 폴더 아이콘 고르기. 위에서 묶음을 누르면 그 안의 아이콘이 아래에 모두 보인다.
private struct SymbolPicker: View {
    @Binding var symbol: String
    @State private var shown: SymbolGroup

    init(symbol: Binding<String>) {
        _symbol = symbol
        shown = Folder.symbolGroups.first { $0.symbols.contains(symbol.wrappedValue) } ?? Folder.symbolGroups[0]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 0) {
                ForEach(Folder.symbolGroups) { group in
                    let isShown = group.id == shown.id
                    Button { shown = group } label: {
                        Image(systemName: group.symbols[0]).font(.system(size: 11)).frame(maxWidth: .infinity).frame(height: 22)
                            .foregroundStyle(isShown ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help(group.name)
                    .accessibilityLabel(group.name)
                    .accessibilityAddTraits(isShown ? .isSelected : [])
                }
            }
            Divider()
            Text(shown.name).font(.caption).foregroundStyle(.secondary).padding(.leading, 4)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 9), spacing: 4) {
                ForEach(shown.symbols, id: \.self) { name in
                    Button { symbol = name } label: {
                        Image(systemName: name).font(.system(size: 14)).frame(width: 28, height: 26)
                            .background(symbol == name ? Color.accentColor.opacity(0.25) : .clear, in: .rect(cornerRadius: 6))
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(symbol == name ? .isSelected : [])
                }
            }
        }
        .padding(6)
        .background(.primary.opacity(0.05), in: .rect(cornerRadius: 8))
        .padding(.horizontal, 16)
    }
}

private struct AppRow: View {
    let app: BarApp
    let isInside: Bool
    /// 이 앱이 담긴 다른 폴더의 이름.
    let others: [String]
    let toggle: () -> Void

    /// 담아도 지금은 폴더에 보이지 않는 까닭.
    private var absence: [String] { app.items.isEmpty ? [app.isRunning ? "지금 아이콘 없음" : "실행 중 아님"] : [] }

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Image(systemName: isInside ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isInside ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary)).font(.system(size: 15))
                Image(nsImage: app.icon).resizable().frame(width: 20, height: 20)
                Text(app.name).lineLimit(1)
                Spacer()
                Text((others + absence).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 6).frame(height: 28).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isInside ? .isSelected : [])
    }
}

/// 권한을 주는 방법. macOS 27.3에서는 앱을 직접 추가해야 한다.
private struct ControlGuide: View {
    var body: some View {
        Guide(
            title: "권한을 허용해 주세요 (1/2)",
            text: "폴더 속 아이콘을 찾고 대신 누르려면 필요합니다. 허용하기 전에는 아무 아이콘도 감추지 않습니다.",
            steps: [
                "아래 버튼으로 시스템 설정을 엽니다.", "목록 아래의 + 를 누르고 Bar Folder를 고릅니다.",
                "‘시스템 보호 기능 오버라이드’를 고릅니다. ‘앱 선택’으로는 되지 않습니다.",
            ],
            button: "시스템 설정 열기", action: Permission.requestControl)
    }
}

/// 메뉴 막대 설정이 저장된 폴더를 허용받는 방법.
private struct SettingsGuide: View {
    let request: () -> Void

    var body: some View {
        Guide(
            title: "메뉴 막대 설정을 허용해 주세요 (2/2)",
            text: "담긴 아이콘을 감추려면 시스템 설정 ▸ 메뉴 막대의 설정이 필요합니다. 그 설정이 든 폴더를 한 번만 허용하면 됩니다. 앱마다 있는 스위치는 건드리지 않습니다.",
            steps: ["아래 버튼을 누르면 그 폴더가 열린 창이 뜹니다.", "폴더를 바꾸지 말고 ‘허용’을 누릅니다."],
            button: "폴더 허용하기…", action: request)
    }
}

private struct Guide: View {
    let title: String, text: String, steps: [String], button: String
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            Text(text).foregroundStyle(.secondary)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 5, verticalSpacing: 6) {
                ForEach(steps.indices, id: \.self) { n in
                    GridRow {
                        Text("\(n + 1).")
                        Text(steps[n])
                    }
                }
            }
            Button(button, action: action).buttonStyle(.borderedProminent).frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.callout).fixedSize(horizontal: false, vertical: true).padding(16)
    }
}
