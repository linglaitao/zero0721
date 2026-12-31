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

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            let layout = wide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
            layout {
                controls(wide: wide)
                SuikaViewport(session: session)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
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

    private func controls(wide: Bool) -> some View {
        let layout = wide ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Button("退出", systemImage: "xmark") {
                stop()
                dismiss()
            }
                .floatingAction().accessibilityIdentifier("exit")
            Spacer()
            Button("快速存档", systemImage: "square.and.arrow.down") {
                feedback = session.checkpoint(restore: false)
            }.floatingAction().accessibilityIdentifier("s2-save").disabled(!running)
            Button("读取快存", systemImage: "clock.arrow.circlepath") {
                feedback = session.checkpoint(restore: true)
            }.floatingAction().accessibilityIdentifier("s2-load").disabled(!running)
        }
        .controlSize(.large)
        .labelStyle(.iconOnly)
        .padding(8)
        .frame(width: wide ? 68 : nil, height: wide ? nil : 64)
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
