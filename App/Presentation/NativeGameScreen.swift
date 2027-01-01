import SwiftUI
import UIKit

private struct NativeViewport: UIViewControllerRepresentable {
    let controller: UIViewController

    func makeUIViewController(context: Context) -> UIViewController { controller }
    func updateUIViewController(_ controller: UIViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: UIViewController, coordinator: ()) {
        ZRStage.send("stop", to: controller)
    }
}

struct NativeGameScreen: View {
    let game: Game
    let port: EngineRuntime
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(Library.self) private var library
    @State private var stage: UIViewController?
    @State private var message: String?
    @State private var clock = PlayClock()
    @State private var started = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("退出", systemImage: "xmark") { dismiss() }.accessibilityIdentifier("exit")
                Spacer()
                Text(port.title).font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Button("游戏菜单", systemImage: "ellipsis") { command("menu") }
                    if port == .renios {
                        Button("Esc", systemImage: "keyboard") { command("esc") }
                        Button("回车", systemImage: "return") { command("enter") }
                        Button("空格", systemImage: "space") { command("space") }
                    }
                    if port == .krkr {
                        Button("存入槽位 1", systemImage: "square.and.arrow.down") { command("save1") }
                        Button("读取槽位 1", systemImage: "clock.arrow.circlepath") { command("load1") }
                    }
                    if port == .yuri {
                        Button("Esc", systemImage: "keyboard") { command("esc") }
                        Button("回车", systemImage: "return") { command("return") }
                    }
                } label: {
                    Label("游戏操作", systemImage: "ellipsis")
                }
                .accessibilityIdentifier("port-menu")
                .disabled(stage == nil)
            }
            .labelStyle(.iconOnly).controlSize(.large).buttonStyle(.bordered)
            .padding(.horizontal).padding(.vertical, 4)
            if let stage {
                NativeViewport(controller: stage).accessibilityIdentifier("native-game")
            } else if let message {
                ContentUnavailableView("无法启动", systemImage: "exclamationmark.triangle", description: Text(message))
            } else {
                ContentUnavailableView {
                    Label(game.title, systemImage: "gamecontroller")
                } description: {
                    Text("游戏脚本会在应用内运行，可访问应用数据和网络。请只运行可信来源的游戏。")
                } actions: {
                    Button("运行游戏") { start() }
                        .buttonStyle(.borderedProminent).accessibilityIdentifier("native-run")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        #if DEBUG && targetEnvironment(simulator)
        .task {
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-UITests") && args.contains("-TestPort") { start() }
        }
        #endif
        .onAppear { PlayOrientation.lockLandscape() }
        .onChange(of: phase) { _, next in account(next == .active) }
        .onDisappear {
            account(false)
            command("stop")
            PlayOrientation.restorePortrait()
        }
    }

    private func command(_ key: String) {
        if let stage { ZRStage.send(key, to: stage) }
    }

    private func start() {
        guard !started else { return }
        if let problem = game.launchIssue { message = problem; return }
        do {
            let root = try port.root(for: game.entry, in: game.folder)
            try FileManager.default.createDirectory(at: game.saveURL, withIntermediateDirectories: true)
            guard let controller = ZRStage.open(port.rawValue, root: root.path, saves: game.saveURL.path) else {
                throw AppIssue("无法加载\(port.title)。请检查应用签名是否包含引擎框架。")
            }
            ZRStage.setExitHandler({ dismiss() }, for: controller)
            started = true
            stage = controller
            game.lastPlayed = .now
            game.plays += 1
            account(phase == .active)
            library.persist()
        } catch { message = error.localizedDescription }
    }

    private func account(_ active: Bool) {
        let delta = clock.transition(active: active && started)
        if delta > 0 { game.playedSeconds += delta; library.persist() }
    }
}
