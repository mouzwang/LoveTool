import AppKit
import Foundation

guard CommandLine.arguments.count == 4 else {
    fputs("usage: compose_comparison source.png implementation.png output.png\n", stderr)
    exit(2)
}

let sourcePath = CommandLine.arguments[1]
let implementationPath = CommandLine.arguments[2]
let outputPath = CommandLine.arguments[3]

guard let source = NSImage(contentsOfFile: sourcePath),
      let implementation = NSImage(contentsOfFile: implementationPath),
      let sourceRepresentation = source.representations.first else {
    fputs("unable to load input images\n", stderr)
    exit(3)
}

let targetWidth = CGFloat(sourceRepresentation.pixelsWide)
let targetHeight = CGFloat(sourceRepresentation.pixelsHigh)
let labelHeight: CGFloat = 70
let canvasSize = NSSize(width: targetWidth * 2, height: targetHeight + labelHeight)
let canvas = NSImage(size: canvasSize)

canvas.lockFocus()
NSColor.white.setFill()
NSRect(origin: .zero, size: canvasSize).fill()

source.draw(
    in: NSRect(x: 0, y: 0, width: targetWidth, height: targetHeight),
    from: .zero,
    operation: .sourceOver,
    fraction: 1
)
implementation.draw(
    in: NSRect(x: targetWidth, y: 0, width: targetWidth, height: targetHeight),
    from: .zero,
    operation: .sourceOver,
    fraction: 1
)

let attributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 34, weight: .semibold),
    .foregroundColor: NSColor.black
]
NSString(string: "真实 iCost 源图").draw(at: NSPoint(x: 24, y: targetHeight + 16), withAttributes: attributes)
NSString(string: "原生 M1 实现（已归一化）").draw(at: NSPoint(x: targetWidth + 24, y: targetHeight + 16), withAttributes: attributes)

canvas.unlockFocus()

guard let tiff = canvas.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    fputs("unable to encode output image\n", stderr)
    exit(4)
}

try png.write(to: URL(fileURLWithPath: outputPath), options: .atomic)
