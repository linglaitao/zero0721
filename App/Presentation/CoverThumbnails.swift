import CoreGraphics
import Foundation
import ImageIO

/// Decode a bounded, display-ready image off the main actor. View tasks own request cancellation.
actor CoverThumbnails {
    static let shared = CoverThumbnails()
    private let session: URLSession
    private let cache = NSCache<NSURL, CGImage>()

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.httpMaximumConnectionsPerHost = 3
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        config.urlCache = nil
        session = URLSession(configuration: config)
        cache.countLimit = 40
        cache.totalCostLimit = 20 * 1024 * 1024
    }

    func load(_ url: URL) async -> CGImage? {
        guard !Task.isCancelled, url.scheme == "https", url.host != nil else { return nil }
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        guard let (data, response) = try? await session.data(from: url),
              !Task.isCancelled, let http = response as? HTTPURLResponse,
              http.statusCode == 200, http.url?.scheme == "https", data.count <= 8 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 540,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              !Task.isCancelled else { return nil }
        cache.setObject(image, forKey: url as NSURL, cost: image.bytesPerRow * image.height)
        return image
    }
}
