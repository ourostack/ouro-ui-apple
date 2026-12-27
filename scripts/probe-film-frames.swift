import AVFoundation
import AppKit
// Contact sheets of the frames that differ from the one before, each with its time in the film.
let film = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1])), out = CommandLine.arguments[2]
let track = try await film.loadTracks(withMediaType: .video)[0]
let reader = try AVAssetReader(asset: film)
let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
reader.add(output); reader.startReading()
let context = CIContext()
var last: [UInt8] = [], tiles: [(CGImage, Double)] = [], sheet = 0, seen = 0
func flush() {
    guard !tiles.isEmpty else { return }
    let w = 300, h = Int(300.0 * Double(tiles[0].0.height) / Double(tiles[0].0.width)), columns = 6, rows = (tiles.count + 5) / 6
    let page = CGContext(data: nil, width: w * columns, height: (h + 24) * rows, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    page.setFillColor(.white); page.fill(CGRect(x: 0, y: 0, width: page.width, height: page.height))
    NSGraphicsContext.current = NSGraphicsContext(cgContext: page, flipped: false)
    for (i, tile) in tiles.enumerated() {
        let x = (i % columns) * w, y = page.height - (i / columns + 1) * (h + 24)
        page.draw(tile.0, in: CGRect(x: x + 2, y: y, width: w - 4, height: h))
        NSString(string: String(format: "%.3f s", tile.1)).draw(at: CGPoint(x: x + 6, y: y + h + 3), withAttributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.black])
    }
    let data = NSBitmapImageRep(cgImage: page.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.7])!
    try! data.write(to: URL(fileURLWithPath: String(format: "%@/frames-%03d-at-%.1fs.jpg", out, sheet, tiles[0].1)))
    sheet += 1; tiles = []
}
while let sample = output.copyNextSampleBuffer() {
    guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
    seen += 1
    let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
    let picture = CIImage(cvPixelBuffer: buffer), scale = 600 / picture.extent.width
    guard let image = context.createCGImage(picture.transformed(by: .init(scaleX: scale, y: scale)), from: CGRect(x: 0, y: 0, width: 600, height: (picture.extent.height * scale).rounded(.down))) else { continue }
    var small = [UInt8](repeating: 0, count: 60 * 90)
    small.withUnsafeMutableBytes { bytes in
        let c = CGContext(data: bytes.baseAddress, width: 60, height: 90, bitsPerComponent: 8, bytesPerRow: 60, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
        c.draw(image, in: CGRect(x: 0, y: 0, width: 60, height: 90))
    }
    let changed = last.isEmpty || zip(small, last).contains { abs(Int($0) - Int($1)) > 6 }
    if changed { tiles.append((image, time)); last = small }
    if tiles.count == 24 { flush() }
}
flush()
print("\(seen) frames in the film, \(sheet) contact sheets")
