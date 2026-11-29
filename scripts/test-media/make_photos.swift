// Draws test "photos" (a boarding pass, a cinema ticket) with GPS and a date in their EXIF.
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func make(_ lines: [String], lat: Double, lon: Double, daysAgo: Double, to path: String) {
    let size = NSSize(width: 1200, height: 800)
    let image = NSImage(size: size)
    image.lockFocus()
    NSColor(calibratedWhite: 0.96, alpha: 1).setFill()
    NSRect(origin: .zero, size: size).fill()
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 54, weight: .bold),
        .foregroundColor: NSColor.black,
    ]
    for (index, line) in lines.enumerated() {
        (line as NSString).draw(at: NSPoint(x: 60, y: 680 - CGFloat(index) * 110), withAttributes: attributes)
    }
    image.unlockFocus()
    guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let cg = rep.cgImage else { return }
    let date = Date().addingTimeInterval(-daysAgo * 86400)
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
    let stamp = formatter.string(from: date)
    let properties: [CFString: Any] = [
        kCGImagePropertyGPSDictionary: [
            kCGImagePropertyGPSLatitude: abs(lat), kCGImagePropertyGPSLatitudeRef: lat >= 0 ? "N" : "S",
            kCGImagePropertyGPSLongitude: abs(lon), kCGImagePropertyGPSLongitudeRef: lon >= 0 ? "E" : "W",
        ],
        kCGImagePropertyExifDictionary: [
            kCGImagePropertyExifDateTimeOriginal: stamp, kCGImagePropertyExifDateTimeDigitized: stamp,
        ],
        kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFDateTime: stamp],
    ]
    let url = URL(fileURLWithPath: path) as CFURL
    guard let destination = CGImageDestinationCreateWithURL(url, UTType.jpeg.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(destination, cg, properties as CFDictionary)
    CGImageDestinationFinalize(destination)
    print("wrote", path)
}

let dir = CommandLine.arguments[1]
make(
    ["BOARDING PASS", "LONDON LHR TO TOKYO HND", "FLIGHT BA 0007", "GATE B32  SEAT 14A"],
    lat: 51.4700,
    lon: -0.4543,
    daysAgo: 3,
    to: dir + "/boarding.jpg",
)
make(
    ["ODEON LEICESTER SQUARE", "PERFECT DAYS", "SCREEN 3", "ROW F  SEAT 12"],
    lat: 51.5103,
    lon: -0.1301,
    daysAgo: 5,
    to: dir + "/cinema.jpg",
)
make(
    ["A STREET SIGN", "MIND THE GAP"],
    lat: 51.5246,
    lon: -0.1080,
    daysAgo: 7,
    to: dir + "/street.jpg",
)
