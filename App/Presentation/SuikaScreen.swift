import SwiftUI
import UIKit

/// Only hosts the engine's own native viewport. No scene or dialogue rendering here.
private struct SuikaViewport: UIViewRepresentable {
    let session: S2Session
    func makeUIView(context: Context) -> UIView { session.viewport }
    func updateUIView(_ view: UIView, context: Context) {}
}

struct SuikaScreen: View {
    let game: Game
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(Library.self) private var library
    @State private var session = S2Session()
    @State private var clock = PlayClock()
    @State private var running = false
    @State private var feedback = ""
    @State private var finish: String?

    private let dialItems = [
        SpeedDialItem(id: "s2-save", title: "快速存档", symbol: "square.and.arrow.down", accessibilityID: "s2-save"),
        SpeedDialItem(id: "s2-load", title: "读取快存", symbol: "clock.arrow.circlepath", accessibilityID: "s2-load"),
        SpeedDialItem(id: "exit", title: "退出游戏", symbol: "power", accessibilityID: "exit")
    ]

    var body: some View {
        GeometryReader { geo in
            ZStack {
                SuikaViewport(session: session)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .overlay(alignment: .bottom) {
                if !feedback.isEmpty {
                    Text(feedback)
                        .font(.callout.weight(.medium))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(.regularMaterial, in: .capsule)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("suika-notice")
                        .padding(.bottom, 8)
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .background(Color.black.ignoresSafeArea())
        .edgeSpeedDial(items: dialItems) { command in
            switch command {
            case "exit":
                stop()
                dismiss()
            case "s2-save" where running:
                feedback = session.checkpoint(restore: false)
            case "s2-load" where running:
                feedback = session.checkpoint(restore: true)
            default:
                break
            }
        }
        .task {
            guard !running else { return }
            session.ended = { message in
                account(false)
                running = false
                finish = message
            }
            if let error = session.begin(root: game.resourceRoot, saves: game.saveURL) {
                finish = error
                return
            }
            running = true
            game.plays += 1
            game.lastPlayed = .now
            library.persist()
            update(phase)
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                account(phase == .active)
            }
        }
        .task(id: feedback) {
            guard !feedback.isEmpty else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            feedback = ""
        }
        .onChange(of: phase) { _, next in update(next) }
        .onDisappear { stop() }
        .alert("Suika2", isPresented: Binding(get: { finish != nil }, set: { if !$0 { finish = nil } })) {
            Button("返回") { dismiss() }
        } message: { Text(finish ?? "") }
    }

    private func stop() {
        account(false)
        running = false
        session.shutdown()
    }

    private func update(_ next: ScenePhase) {
        guard running else { return }
        session.suspend(next != .active)
        account(next == .active)
    }

    private func account(_ active: Bool) {
        let delta = clock.transition(active: active && running)
        guard delta > 0 else { return }
        game.playedSeconds += delta
        library.persist()
    }
}
