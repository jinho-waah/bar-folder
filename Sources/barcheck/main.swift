// macOS를 업데이트한 뒤 어떤 기능이 아직 되는지 터미널에서 확인하는 도구.
//
//     swift run barcheck list                 아이콘을 가진 앱
//     swift run barcheck shoot <폴더>          아이콘 모습을 PNG로 저장
//
// 터미널에 '시스템 및 앱 보호 기능 오버라이드'(와 shoot는 화면 기록)가 허용되어 있어야 한다.
import AppKit
@testable import BarKit

setbuf(stdout, nil)
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let arguments = Array(CommandLine.arguments.dropFirst())
let began = Date()

func log(_ text: String) { print(String(format: "%6.0fms  ", Date().timeIntervalSince(began) * 1000) + text) }

func pid(_ id: String) -> pid_t {
    guard let pid = MenuBar.pid(of: id) else { fatalError("\(id)가 실행 중이 아닙니다.") }
    return pid
}

@MainActor
func run() async {
    print("권한: 다른 앱 제어 \(Permission.controlsApps), 화면 기록 \(Permission.recordsScreen)")
    switch arguments.first {
    case "shoot":
        let folder = URL(fileURLWithPath: arguments[1])
        let active = MenuBar.visible(MenuBar.drawn()) ?? []
        let shots = await BarCamera.shoot(active, patience: 2)
        log("지금 화면에 보이는 앱 \(active.count)개 중 \(shots.count)개를 찍었습니다.")
        for (pid, pictures) in shots {
            let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "\(pid)"
            for (index, picture) in pictures.enumerated() {
                for dark in [false, true] {
                    let image = picture.image(onDark: dark)!
                    let data = NSBitmapImageRep(cgImage: image.cgImage(forProposedRect: nil, context: nil, hints: nil)!).representation(using: .png, properties: [:])!
                    try! data.write(to: folder.appending(path: "\(name)-\(index)-\(dark ? "dark" : "light").png"))
                }
                log("\(name)[\(index)] \(picture.size.width)×\(picture.size.height) 글자 '\(picture.title)' 밝은 아이콘 \(picture.isLight)")
            }
        }
    default:
        let looked = Date()
        let drawn = MenuBar.drawn()
        log("메뉴바에 그려진 아이콘 \(drawn.count)개를 읽는 데 \(Int(Date().timeIntervalSince(looked) * 1000))ms")
        let engine = Engine(defaults: UserDefaults(suiteName: "local.barfolder.check")!)
        AXUIElement.limitWaiting(to: 1)
        let start = Date()
        await engine.refresh()
        log("앱 \(engine.apps.count)개를 찾는 데 \(Int(Date().timeIntervalSince(start) * 1000))ms")
        for app in engine.apps {
            let unseen = engine.unseen.contains { $0.id == app.id } ? "  ← 지금 화면에 안 보임" : ""
            print("  \(app.name)  \(app.id)  아이콘 \(app.items.count)개\(unseen)")
        }
    }
}

Task { @MainActor in
    await run()
    exit(0)
}
app.run()
