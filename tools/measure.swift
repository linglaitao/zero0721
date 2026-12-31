// Inspect actual XCResult PNGs with the macOS SDK, without modifying the images.
import Foundation
import CoreGraphics
import ImageIO

var colors = [[Double]]()
for path in CommandLine.arguments.dropFirst() {
    let url = URL(fileURLWithPath: path)
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8,
              bytesPerRow: 400, space: space,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
          let pixels = context.data?.assumingMemoryBound(to: UInt8.self)
    else { fatalError("Unreadable screenshot " + path) }
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: 100, height: 100))
    var sums = [0, 0, 0]
    for y in 42..<58 {
        for x in 42..<58 {
            for i in 0..<3 { sums[i] += Int(pixels[(y * 100 + x) * 4 + i]) }
        }
    }
    colors.append(sums.map { Double($0) / 256 })
}
FileHandle.standardOutput.write(try JSONEncoder().encode(colors))
