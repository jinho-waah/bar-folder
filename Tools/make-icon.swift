// 앱 아이콘을 그린다. 메뉴바의 폴더에서 패널이 아래로 내려오고, 그 안에 아이콘들이 모여 있다.
//
//     swift Tools/make-icon.swift
//
// Resources/AppIcon.icns를 새로 만든다.
import AppKit

func color(_ hex: Int, _ alpha: Double = 1) -> CGColor {
    CGColor(
        srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255,
        alpha: alpha)
}

func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

/// macOS 아이콘과 같은, 모서리가 부드럽게 이어지는 사각형.
func tile(_ rect: CGRect) -> CGPath {
    let path = CGMutablePath()
    let (a, b, n) = (rect.width / 2, rect.height / 2, 5.0)
    for step in 0..<720 {
        let t = Double(step) / 720 * 2 * .pi
        let point = CGPoint(
            x: rect.midX + a * copysign(pow(abs(cos(t)), 2 / n), cos(t)),
            y: rect.midY + b * copysign(pow(abs(sin(t)), 2 / n), sin(t)))
        step == 0 ? path.move(to: point) : path.addLine(to: point)
    }
    path.closeSubpath()
    return path
}

func draw(_ size: Int) -> CGImage {
    let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    let body = tile(CGRect(x: 100, y: 100, width: 824, height: 824))

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.35))
    context.addPath(body)
    context.setFillColor(color(0x1B3A6B))
    context.fillPath()
    context.restoreGState()

    context.addPath(body)
    context.clip()
    let gradient = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [color(0x4F8DF7), color(0x1C3F94)] as CFArray,
        locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    // 메뉴바와, 거기 남은 폴더 하나.
    context.setFillColor(color(0xFFFFFF, 0.22))
    context.fill(CGRect(x: 100, y: 756, width: 824, height: 168))
    let folder = CGMutablePath()
    folder.addPath(rounded(CGRect(x: 432, y: 782, width: 160, height: 100), 20))
    folder.addPath(rounded(CGRect(x: 432, y: 842, width: 78, height: 58), 18))
    context.addPath(folder)
    context.setFillColor(color(0xFFFFFF))
    context.fillPath()

    // 아래로 내려온 패널.
    let panel = CGRect(x: 232, y: 214, width: 560, height: 500)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: color(0x0A1B45, 0.5))
    context.addPath(rounded(panel, 84))
    context.setFillColor(color(0xFFFFFF, 0.96))
    context.fillPath()
    context.restoreGState()
    let icons = [0xFF9F43, 0x34C38F, 0x5B8DEF, 0xF2647A, 0x8E7CF0, 0x3BB7D9]
    for (index, hex) in icons.enumerated() {
        let (column, row) = (CGFloat(index % 3), CGFloat(index / 3))
        context.addPath(rounded(CGRect(x: 296 + column * 154, y: 492 - row * 178, width: 124, height: 124), 36))
        context.setFillColor(color(hex))
        context.fillPath()
    }
    return context.makeImage()!
}

let resources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources")
let set = FileManager.default.temporaryDirectory.appending(path: "BarFolder.iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try NSBitmapImageRep(cgImage: draw(points * scale)).representation(using: .png, properties: [:])!
            .write(to: set.appending(path: name))
    }
}
let tool = Process()
tool.executableURL = URL(filePath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", resources.appending(path: "AppIcon.icns").path]
try tool.run()
tool.waitUntilExit()
try FileManager.default.removeItem(at: set)
