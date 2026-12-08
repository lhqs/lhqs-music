#!/usr/bin/env swift
import AppKit
import Foundation

// 极简朴素风格的 App 图标生成器。
// 用法:
//   swift scripts/generate-icon.swift <output-icns-path> [--variant paper|ink|bars]
//   swift scripts/generate-icon.swift --preview <dir>   (输出所有变体的 512px PNG 预览)

enum IconVariant: String, CaseIterable {
    case paper  // 暖纸白底 + 墨色音符
    case ink    // 炭黑底 + 纸白音符
    case bars   // 暖纸白底 + 墨色声波条

    var background: NSColor {
        switch self {
        case .paper, .bars: return NSColor(calibratedRed: 0.956, green: 0.945, blue: 0.918, alpha: 1) // #F4F1EA
        case .ink: return NSColor(calibratedRed: 0.153, green: 0.153, blue: 0.169, alpha: 1)          // #27272B
        }
    }

    var foreground: NSColor {
        switch self {
        case .paper, .bars: return NSColor(calibratedRed: 0.118, green: 0.118, blue: 0.129, alpha: 1) // #1E1E21
        case .ink: return NSColor(calibratedRed: 0.956, green: 0.945, blue: 0.918, alpha: 1)          // #F4F1EA
        }
    }
}

func parseVariant(_ args: [String]) -> IconVariant {
    if let index = args.firstIndex(of: "--variant"), index + 1 < args.count,
       let variant = IconVariant(rawValue: args[index + 1]) {
        return variant
    }
    return .paper
}

func renderIcon(size: Int, variant: IconVariant) -> NSImage {
    let cgSize = CGSize(width: size, height: size)
    let image = NSImage(size: cgSize)
    image.lockFocus()
    defer { image.unlockFocus() }

    guard let ctx = NSGraphicsContext.current?.cgContext else { return image }

    let inset = CGFloat(size) * 0.08
    let rect = CGRect(x: inset, y: inset, width: CGFloat(size) - inset * 2, height: CGFloat(size) - inset * 2)
    let radius = rect.width * 0.225
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // 纯色底，不做渐变，保持朴素
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    variant.background.setFill()
    ctx.fill(rect)
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()

    variant.foreground.setFill()
    switch variant {
    case .paper, .ink:
        // 单色音符（SF Symbols music.note），居中绘制
        let symbolSize = CGFloat(size) * 0.44
        let config = NSImage.SymbolConfiguration(pointSize: symbolSize, weight: .medium)
        if let symbol = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)?
            .withSymbolConfiguration(config) {
            let tinted = NSImage(size: symbol.size)
            tinted.lockFocus()
            variant.foreground.set()
            let symRect = NSRect(origin: .zero, size: symbol.size)
            symbol.draw(in: symRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            symRect.fill(using: .sourceAtop)
            tinted.unlockFocus()

            let drawRect = NSRect(
                x: (CGFloat(size) - symbol.size.width) / 2.0,
                y: (CGFloat(size) - symbol.size.height) / 2.0,
                width: symbol.size.width,
                height: symbol.size.height
            )
            tinted.draw(in: drawRect)
        }

    case .bars:
        // 极简声波条：5 根圆角竖条，中心最高
        let body = rect.width
        let heights: [CGFloat] = [0.30, 0.52, 0.72, 0.46, 0.28]
        let barWidth = body * 0.075
        let gap = body * 0.062
        let totalWidth = barWidth * CGFloat(heights.count) + gap * CGFloat(heights.count - 1)
        let centerX = rect.midX
        let centerY = rect.midY
        for (index, ratio) in heights.enumerated() {
            let height = body * ratio
            let x = centerX - totalWidth / 2.0 + CGFloat(index) * (barWidth + gap)
            let barRect = CGRect(x: x, y: centerY - height / 2.0, width: barWidth, height: height)
            NSBezierPath(roundedRect: barRect, xRadius: barWidth / 2.0, yRadius: barWidth / 2.0).fill()
        }
    }

    ctx.restoreGState()
    return image
}

func savePNG(_ image: NSImage, to url: URL) throws {
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 1)
    }
    try png.write(to: url)
}

let args = CommandLine.arguments

// 预览模式: --preview <dir>
if let index = args.firstIndex(of: "--preview"), index + 1 < args.count {
    let dir = URL(fileURLWithPath: args[index + 1], isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for variant in IconVariant.allCases {
        let image = renderIcon(size: 512, variant: variant)
        try savePNG(image, to: dir.appendingPathComponent("icon-\(variant.rawValue).png"))
    }
    print("Previews written to \(dir.path)")
    exit(0)
}

guard let output = args.dropFirst().first(where: { !$0.hasPrefix("--") }) else {
    fputs("Usage: generate-icon.swift <output-icns-path> [--variant paper|ink|bars]\n", stderr)
    exit(1)
}
let outputIcnsURL = URL(fileURLWithPath: output)
let variant = parseVariant(args)

let tempDir = FileManager.default.temporaryDirectory
    .appendingPathComponent("lhqs-iconset-\(UUID().uuidString)", isDirectory: true)
let iconsetURL = tempDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tempDir) }

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (name, px) in specs {
    try savePNG(renderIcon(size: px, variant: variant), to: iconsetURL.appendingPathComponent(name))
}

try FileManager.default.createDirectory(at: outputIcnsURL.deletingLastPathComponent(), withIntermediateDirectories: true)

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconsetURL.path, "-o", outputIcnsURL.path]
try proc.run()
proc.waitUntilExit()
if proc.terminationStatus != 0 {
    exit(proc.terminationStatus)
}
print("Generated \(outputIcnsURL.path) [variant: \(variant.rawValue)]")
