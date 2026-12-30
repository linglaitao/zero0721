import SwiftUI

struct CoverFlow: View {
    let games: [Game]
    let open: (Game) -> Void
    @Environment(Library.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @GestureState private var drag: CGFloat = 0

    private var index: Int { games.firstIndex { $0.key == library.selected } ?? 0 }

    var body: some View {
        GeometryReader { geo in
            if !games.isEmpty {
                let height = max(96, geo.size.height - 72)
                let width = height * 0.72
                let step = width * 0.9
                let offset = reduced ? 0 : max(-1, min(1, drag / step))
                let current = games[index]
                let cards = games.enumerated().filter { abs($0.offset - index) <= 4 }
                ZStack {
                    if !opaque {
                        Artwork(url: current.cover, title: current.title, maxPixel: 128)
                            .blur(radius: 48).opacity(0.20).ignoresSafeArea()
                    }
                    VStack(spacing: 8) {
                        ZStack {
                            ForEach(cards, id: \.element.key) { position, game in
                                let distance = CGFloat(position - index) + offset
                                let amount = min(1, abs(distance))
                                Button {
                                    if index == position { open(game) } else { choose(position) }
                                } label: {
                                    Artwork(url: game.cover, title: game.title)
                                        .frame(width: width, height: height)
                                        .overlay(Color.black.opacity(amount * 0.35))
                                        .clipShape(.rect(cornerRadius: 14))
                                        .shadow(color: .black.opacity(0.22), radius: 12, y: 8)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(game.title)
                                .accessibilityIdentifier(index == position ? "center" : "side-\(position)")
                                .scaleEffect(1 - amount * 0.18)
                                .rotation3DEffect(.degrees(reduced ? 0 : Double(max(-1, min(1, distance))) * -54),
                                                  axis: (x: 0, y: 1, z: 0), perspective: 0.72)
                                .offset(x: step * (distance * 0.55 + max(-1, min(1, distance)) * 0.45))
                                .zIndex(5 - Double(abs(distance)))
                            }
                        }
                        .frame(maxWidth: .infinity).frame(height: height)
                        .contentShape(.rect)
                        .simultaneousGesture(DragGesture(minimumDistance: 12)
                            .updating($drag) { value, state, _ in state = value.translation.width }
                            .onEnded { value in
                                let travel = value.predictedEndTranslation.width
                                if abs(travel) > step * 0.2 { choose(index + (travel < 0 ? 1 : -1)) }
                            })
                        HStack(spacing: 12) {
                            Button("上一部", systemImage: "chevron.left") { choose(index - 1) }
                                .frame(minWidth: 44, minHeight: 44).disabled(index == 0)
                            VStack(spacing: 2) {
                                Text(current.title).font(.headline).lineLimit(1)
                                Text("\(index + 1) / \(games.count)   ·   \(current.status)")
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
                .accessibilityAdjustableAction { direction in
                    choose(index + (direction == .increment ? 1 : -1))
                }
            }
        }
    }

    private func choose(_ position: Int) {
        guard games.indices.contains(position) else { return }
        withAnimation(reduced ? nil : .spring(duration: 0.4, bounce: 0.16)) {
            library.selected = games[position].key
        }
    }
}
