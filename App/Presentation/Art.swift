import SwiftUI
import ImageIO

enum Sample {
    static var archive: URL? { Bundle.main.url(forResource: "July", withExtension: "zip") }
    static var image: URL? { Bundle.main.url(forResource: "coast", withExtension: "png") }
    static var checksum: String? {
        guard let file = Bundle.main.url(forResource: "July", withExtension: "sha256") else { return nil }
        return try? String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension View {
    @ViewBuilder
    func mainAction() -> some View {
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glassProminent).controlSize(.large)
        } else {
            self.buttonStyle(.borderedProminent).controlSize(.large).buttonBorderShape(.capsule)
        }
    }

    @ViewBuilder
    func floatingAction() -> some View {
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glass)
        } else {
            self.buttonStyle(.bordered).buttonBorderShape(.capsule)
        }
    }
}

struct Artwork: View {
    let url: URL?
    var title = ""
    var maxPixel = 780
    var fit = false
    var onReady: (() -> Void)? = nil
    @State private var bitmap: CGImage?

    var body: some View {
        Color.clear.overlay {
            if let bitmap {
                Image(decorative: bitmap, scale: 1)
                    .resizable().aspectRatio(contentMode: fit ? .fit : .fill)
            } else {
                let hue = Double((title.utf8.reduce(0) { ($0 + Int($1)) % 360 })) / 360
                ZStack {
                    LinearGradient(colors: [Color(hue: hue, saturation: 0.48, brightness: 0.63),
                                             Color(hue: hue, saturation: 0.7, brightness: 0.27)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "water.waves").font(.largeTitle).foregroundStyle(.white.opacity(0.27))
                    Text(String(title.prefix(1))).font(.largeTitle.bold()).fontDesign(.serif)
                        .foregroundStyle(.white).offset(y: -20)
                }
            }
        }
        .clipped()
        .accessibilityHidden(true)
        .task(id: url) {
            bitmap = nil
            guard let url else { return }
            let limit = maxPixel
            let decoded = await Task.detached(priority: .utility) { () -> CGImage? in
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: limit,
                    kCGImageSourceShouldCacheImmediately: true
                ]
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            }.value
            if !Task.isCancelled {
                bitmap = decoded
                if decoded != nil { onReady?() }
            }
        }
    }
}

struct Feature: View {
    let cover: URL?
    let eyebrow: String
    let name: String
    let action: String
    let perform: () -> Void
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        Button(action: perform) {
            ZStack(alignment: .bottomLeading) {
                Artwork(url: cover, title: name, maxPixel: 1400)
                LinearGradient(stops: [.init(color: .clear, location: 0.15), .init(color: .black.opacity(0.83), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 6) {
                    Text(eyebrow).font(.caption.bold()).tracking(2)
                    Text(name).font(.system(.title, design: .serif, weight: .bold)).lineLimit(2)
                    Label(action, systemImage: "play.fill").font(.subheadline.bold())
                }
                .foregroundStyle(.white)
                .padding(20)
            }
            .frame(minHeight: size.isAccessibilitySize ? 370 : 244)
            .clipShape(.rect(cornerRadius: 22))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
