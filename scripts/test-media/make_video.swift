// A 3-second test video of a cinema ticket, with a place and a date in its QuickTime metadata.
import AppKit
import AVFoundation
import CoreVideo
import Foundation

let path = CommandLine.arguments[1]
let url = URL(fileURLWithPath: path)
try? FileManager.default.removeItem(at: url)
let width = 1200, height = 800
let lines = ["BFI IMAX WATERLOO", "OPPENHEIMER", "ADMIT ONE", "ROW H  SEAT 9"]

func frame() -> CGImage {
    let image = NSImage(size: NSSize(width: width, height: height))
    image.lockFocus()
    NSColor(calibratedWhite: 0.96, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: width, height: height).fill()
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedSystemFont(ofSize: 54, weight: .bold), .foregroundColor: NSColor.black,
    ]
    for (index, line) in lines.enumerated() {
        (line as NSString).draw(at: NSPoint(x: 60, y: 680 - CGFloat(index) * 110), withAttributes: attributes)
    }
    image.unlockFocus()
    return NSBitmapImageRep(data: image.tiffRepresentation!)!.cgImage!
}

let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
])
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB, kCVPixelBufferWidthKey as String: width,
    kCVPixelBufferHeightKey as String: height,
])
let location = AVMutableMetadataItem()
location.identifier = .quickTimeMetadataLocationISO6709
location.value = "+51.5030-000.1135/" as NSString
location.dataType = kCMMetadataBaseDataType_UTF8 as String
let created = AVMutableMetadataItem()
created.identifier = .quickTimeMetadataCreationDate
let date = Date().addingTimeInterval(-2 * 86400)
created.value = ISO8601DateFormatter().string(from: date) as NSString
created.dataType = kCMMetadataBaseDataType_UTF8 as String
writer.metadata = [location, created]
writer.add(input)
writer.startWriting()
writer.startSession(atSourceTime: .zero)
let picture = frame()
for index in 0 ..< 30 {
    while !input.isReadyForMoreMediaData {
        usleep(1000)
    }
    var buffer: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
    let pixels = buffer!
    CVPixelBufferLockBaseAddress(pixels, [])
    let context = CGContext(
        data: CVPixelBufferGetBaseAddress(pixels), width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: CVPixelBufferGetBytesPerRow(pixels), space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue,
    )!
    context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
    CVPixelBufferUnlockBaseAddress(pixels, [])
    adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: 10))
}

input.markAsFinished()
let done = DispatchSemaphore(value: 0)
writer.finishWriting { done.signal() }
done.wait()
print("wrote", path, writer.status.rawValue, writer.error as Any)
