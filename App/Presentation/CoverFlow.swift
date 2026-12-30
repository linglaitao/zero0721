import SwiftUI

// SwiftUI port of ashishgogula/coverflow 0b28b27 (MIT, see CoverFlow-LICENSE).
// Interpolate the relative index itself so the rotation and depth curves also run during snapping.
private struct CoverTransform: AnimatableModifier {
    var position: CGFloat
    let gap: CGFloat
    let spacing: CGFloat
    let reduced: Bool
    var animatableData: CGFloat {
        get { position }
        set { position = newValue }
    }

    func body(content: Content) -> some View {
        let distance = abs(position)
        let x = min(1, distance) * gap + max(0, distance - 1) * spacing
        let angle = reduced ? 0.0 : -50.0 * Double(max(-1, min(1, position * 2)))
        let z = reduced ? CGFloat.zero : -min(200, distance * 400)
        let scale = 1000 / (1000 - z)
        content
            .brightness(-Double(min(0.5, distance)) * 0.58)
            .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.46)
            .scaleEffect(scale)
            .offset(x: (position < 0 ? -x : x) * scale)
    }
}

struct CoverFlow: View {
    let games: [Game]
    let open: (Game) -> Void
    @Environment(Library.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @GestureState private var drag: CGFloat = 0
    @State private var loaded = Set<UUID>()

    private var index: Int { games.firstIndex { $0.key == library.selected } ?? 0 }

    var body: some View {
        GeometryReader { geo in
            if !games.isEmpty {
                let height = max(96, (geo.size.height - 58) * 0.84)
                let width = height * 0.72
                let step = min(geo.size.width * 0.32, height * 0.96)
                let offset = reduced ? 0 : max(CGFloat(index + 1 - games.count), min(CGFloat(index), drag / (step * 0.8)))
                let current = games[index]
                let cards = games.enumerated().filter { abs(CGFloat($0.offset - index) + offset) <= 6 }
                ZStack {
                    if !opaque {
                        Artwork(url: current.cover, title: current.title, maxPixel: 128)
                            .blur(radius: 48).opacity(0.20).ignoresSafeArea()
                    }
                    VStack(spacing: 8) {
                        ZStack {
                            ForEach(cards, id: \.element.key) { position, game in
                                let distance = CGFloat(position - index) + offset
                                let cover = Artwork(url: game.cover, title: game.title, onReady: { _ = loaded.insert(game.key) })
                                    .frame(width: width, height: height)
                                    .clipShape(.rect(cornerRadius: 10))
                                cover
                                    .shadow(color: .black.opacity(0.26), radius: 10, y: 6)
                                    .overlay(alignment: .bottom) {
                                        if !opaque {
                                            cover.scaleEffect(x: 1, y: -1)
                                                .mask(LinearGradient(colors: [.white.opacity(0.38), .clear], startPoint: .top,
                                                                     endPoint: UnitPoint(x: 0.5, y: 0.18)))
                                                .offset(y: height + 3)
                                                .accessibilityHidden(true)
                                        }
                                    }
                                    .modifier(CoverTransform(position: distance, gap: step, spacing: step * 0.4, reduced: reduced))
                                    .zIndex(1000 - Double(abs(distance)) * 10)
                            }
                        }
                        .frame(maxWidth: .infinity).frame(height: height)
                        .overlay {
                            // A single hit surface keeps a card's tap from swallowing the start of a pan.
                            Color.clear.contentShape(.rect)
                                .gesture(dragOrSelect(in: geo.size.width, step: step, width: width))
                                .accessibilityElement(children: .ignore)
                                .accessibilityIdentifier("center")
                                .accessibilityLabel(current.title)
                                .accessibilityValue(loaded.contains(current.key) ? "封面已载入" : "默认封面")
                                .accessibilityAddTraits(.isButton)
                                .accessibilityAction { open(current) }
                                .accessibilityAdjustableAction { direction in
                                    choose(index + (direction == .increment ? 1 : -1))
                                }
                        }
                        Spacer().frame(height: height * 0.07)
                        HStack(spacing: 12) {
                            Button("上一部", systemImage: "chevron.left") { choose(index - 1) }
                                .frame(minWidth: 44, minHeight: 44).disabled(index == 0)
                            VStack(spacing: 2) {
                                Text(current.title).font(.headline).lineLimit(1)
                                Text("\(index + 1) / \(games.count)   ·   \(current.playtime)")
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                    .accessibilityIdentifier("position")
                            }.frame(maxWidth: 280)
                            Button("下一部", systemImage: "chevron.right") { choose(index + 1) }
                                .frame(minWidth: 44, minHeight: 44).disabled(index + 1 == games.count)
                        }.labelStyle(.iconOnly)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .sensoryFeedback(.selection, trigger: current.key)
                .onAppear { library.selected = current.key }
            }
        }
    }

    private func dragOrSelect(in span: CGFloat, step: CGFloat, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($drag) { value, state, _ in state = value.translation.width }
            .onEnded { (value: DragGesture.Value) in
                finishDrag(value, span: span, step: step, width: width)
            }
    }

    private func finishDrag(_ value: DragGesture.Value, span: CGFloat, step: CGFloat, width: CGFloat) {
        guard step > 0, !games.isEmpty else { return }
        let dx = value.translation.width
        let dy = value.translation.height
        if abs(dx) < 10 && abs(dy) < 10 {
            let x = value.startLocation.x - span / 2
            if abs(x) < width / 2 {
                open(games[index])
                return
            }
            let distance: CGFloat = abs(x) * 1.2 / step
            let position: CGFloat = 1 + (distance - 1) / 0.4
            let count = max(1, Int(position.rounded()))
            choose(index + (x < 0 ? -count : count))
        } else if abs(dx) > abs(dy) {
            let displacement: CGFloat = dx / (step * 0.8)
            let momentum: CGFloat = value.velocity.width * 0.002
            let projected = CGFloat(index) - displacement - momentum
            choose(Int(projected.rounded()))
        }
    }

    private func choose(_ position: Int) {
        guard !games.isEmpty else { return }
        let target = min(games.count - 1, max(0, position))
        withAnimation(reduced ? nil : .interpolatingSpring(mass: 1, stiffness: 150, damping: 30, initialVelocity: 0)) {
            library.selected = games[target].key
        }
    }
}
