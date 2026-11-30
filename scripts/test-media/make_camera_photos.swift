// Test "camera" photos (#332): taken on a camera not linked to a phone, so a date in their EXIF
// but no GPS. Twelve over two days in May 2024, some with Californian road signs on them.
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func make(_ lines: [String], date: Date, to path: String) {
    let size = NSSize(width: 1200, height: 800)
    let image = NSImage(size: size)
    image.lockFocus()
    NSColor(calibratedRed: 0.55, green: 0.75, blue: 0.92, alpha: 1).setFill()
    NSRect(origin: .zero, size: size).fill()
    NSColor(calibratedRed: 0.1, green: 0.45, blue: 0.25, alpha: 1).setFill()
    NSRect(x: 300, y: 250, width: 600, height: 330).fill()
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.boldSystemFont(ofSize: 56), .foregroundColor: NSColor.white,
    ]
    for (index, line) in lines.enumerated() {
        (line as NSString).draw(at: NSPoint(x: 340, y: 480 - CGFloat(index) * 90), withAttributes: attributes)
    }
    image.unlockFocus()
    guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let cg = rep.cgImage else { return }
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
    let stamp = formatter.string(from: date)
    let properties: [CFString: Any] = [
        kCGImagePropertyExifDictionary: [
            kCGImagePropertyExifDateTimeOriginal: stamp, kCGImagePropertyExifDateTimeDigitized: stamp,
        ],
        kCGImagePropertyTIFFDictionary: [
            kCGImagePropertyTIFFDateTime: stamp, kCGImagePropertyTIFFMake: "SONY", kCGImagePropertyTIFFModel: "ILCE-7M4",
        ],
    ]
    let url = URL(fileURLWithPath: path) as CFURL
    guard let destination = CGImageDestinationCreateWithURL(url, UTType.jpeg.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(destination, cg, properties as CFDictionary)
    CGImageDestinationFinalize(destination)
}

let dir = CommandLine.arguments[1]
let start = ISO8601DateFormatter().date(from: "2024-05-14T10:00:00Z")!
let signs: [[String]] = [
    ["PACIFIC COAST", "HIGHWAY 1"],
    ["WELCOME TO", "CALIFORNIA"],
    ["SANTA MONICA", "PIER"],
    ["BIG SUR", "NEXT 90 MILES"],
]
for index in 0 ..< 12 {
    let date = start.addingTimeInterval(Double(index) * 3 * 3600)
    make(signs[index % signs.count], date: date, to: "\(dir)/camera-\(index).jpg")
}

print("wrote 12 camera photos to", dir)
