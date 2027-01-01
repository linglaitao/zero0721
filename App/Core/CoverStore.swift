import CoreGraphics
import Foundation
import UIKit

/// Persists a game's cover inside its installed folder so library, detail and
/// CoverFlow views can render it offline without re-querying metadata services.
enum CoverStore {
    static let localFileName = ".zero-cover.jpg"

    static func localURL(for game: Game) -> URL? {
        try? Paths.member(localFileName, in: game.resourceRoot)
    }

    static func hasLocalCover(_ game: Game) -> Bool {
        guard !game.coverPath.isEmpty, let url = game.cover else { return false }
        var directory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &directory)
        return exists && !directory.boolValue
    }

    @discardableResult
    static func save(_ image: CGImage, for game: Game) -> Bool {
        guard let target = localURL(for: game),
              let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.88) else { return false }
        do {
            try data.write(to: target, options: .atomic)
            game.coverPath = localFileName
            return true
        } catch {
            return false
        }
    }
}
