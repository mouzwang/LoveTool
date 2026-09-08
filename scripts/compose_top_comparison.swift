import AppKit
import Foundation

guard CommandLine.arguments.count == 4 else { exit(2) }

let sourcePath = CommandLine.arguments[1]
let implementationPath = CommandLine.arguments[2]
let outputPath = CommandLine.arguments[3]

guard let source = NSImage(contentsOfFile: sourcePath),
      let implementation = NSImage(contentsOfFile: implementationPath),
      let representation = source.representations.first else { exit(3) }

let width = CGFloat(representation.pixelsWide)
let imageHeight = CGFloat(representation.pixelsHigh)
let focusHeight: CGFloat = 1_050
let labelHeight: CGFloat = 70
let canvas = NSImage(size: NSSize(width: width * 2, height: focusHeight + labelHeight))
let sourceRect = NSRect(x: 0, y: imageHeight - focusHeight, width: width, height: focusHeight)

canvas.lockFocus()
NSColor.white.setFill()
NSRect(x: 0, y: 0, width: width * 2, height: focusHeight + labelHeight).fill()
source.draw(in: NSRect(x: 0, y: 0, width: width, height: focusHeight), from: sourceRect, operation: .sourceOver, fraction: 1)
implementation.draw(in: NSRect(x: width, y: 0, width: width, height: focusHeight), from: sourceRect, operation: .sourceOver, fraction: 1)
let attributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 34, weight: .semibold),
    .foregroundColor: NSColor.black
]
NSString(string: "真实 iCost 顶部").draw(at: NSPoint(x: 24, y: focusHeight + 16), withAttributes: attributes)
NSString(string: "原生 M1 顶部").draw(at: NSPoint(x: width + 24, y: focusHeight + 16), withAttributes: attributes)
canvas.unlockFocus()

guard let data = canvas.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: data),
      let png = bitmap.representation(using: .png, properties: [:]) else { exit(4) }
try png.write(to: URL(fileURLWithPath: outputPath), options: .atomic)
