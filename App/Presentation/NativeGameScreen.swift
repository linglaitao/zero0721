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
    @State private var dialHost = EngineSpeedDialHost()
    @State private var engineDialReady = false

    private var dialItems: [SpeedDialItem] {
        switch port {
        case .renios:
            return [
                SpeedDialItem(id: "esc", title: "游戏菜单", symbol: "slider.horizontal.3", accessibilityID: "port-menu"),
                SpeedDialItem(id: "enter", title: "回车", symbol: "return", accessibilityID: "port-enter"),
                SpeedDialItem(id: "space", title: "空格", symbol: "space", accessibilityID: "port-space"),
                SpeedDialItem(id: "exit", title: "退出游戏", symbol: "power", accessibilityID: "port-exit")
            ]
        case .krkr:
            return [
                SpeedDialItem(id: "menu", title: "系统菜单", symbol: "ellipsis", accessibilityID: "krkr-menu"),
                SpeedDialItem(id: "save1", title: "快存槽位 1", symbol: "square.and.arrow.down", accessibilityID: "krkr-save"),
                SpeedDialItem(id: "load1", title: "快读槽位 1", symbol: "clock.arrow.circlepath", accessibilityID: "krkr-load"),
                SpeedDialItem(id: "space", title: "推进文本", symbol: "space", accessibilityID: "krkr-space"),
                SpeedDialItem(id: "exit", title: "退出游戏", symbol: "power", accessibilityID: "krkr-exit")
            ]
        case .yuri:
            return [
                SpeedDialItem(id: "menu", title: "系统菜单", symbol: "ellipsis", accessibilityID: "port-menu"),
                SpeedDialItem(id: "esc", title: "Esc", symbol: "keyboard", accessibilityID: "port-esc"),
                SpeedDialItem(id: "return", title: "回车", symbol: "return", accessibilityID: "port-return"),
                SpeedDialItem(id: "space", title: "空格", symbol: "space", accessibilityID: "port-space"),
                SpeedDialItem(id: "exit", title: "退出游戏", symbol: "power", accessibilityID: "port-exit")
            ]
        default:
            return [SpeedDialItem(id: "exit", title: "退出游戏", symbol: "power", accessibilityID: "port-exit")]
        }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let stage {
                NativeViewport(controller: stage)
                    .accessibilityIdentifier("native-game")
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
        .environment(\.colorScheme, .dark)
        .overlay {
            if port != .krkr || !engineDialReady {
                EdgeSpeedDial(items: dialItems) { command in
                    if command == "exit" {
                        dismiss()
                    } else if stage != nil {
                        self.command(command)
                    }
                }
            }
        }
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
            dialHost.uninstall()
            engineDialReady = false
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
            if port == .krkr { attachEngineDial(controller) }
        } catch { message = error.localizedDescription }
    }

    /// KiriKiri Z renders into its own SDL UIWindow above the SwiftUI window, so the
    /// speed dial is hosted inside that window once it exists; touches outside the dial
    /// fall through to the engine view.
    private func attachEngineDial(_ controller: UIViewController) {
        Task { @MainActor in
            for _ in 0..<80 {
                if let window = ZRStage.overlayWindow(for: controller) {
                    dialHost.install(in: window, items: dialItems) { command in
                        if command == "exit" {
                            dismiss()
                        } else {
                            ZRStage.send(command, to: controller)
                        }
                    }
                    engineDialReady = dialHost.isInstalled
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func account(_ active: Bool) {
        let delta = clock.transition(active: active && started)
        if delta > 0 { game.playedSeconds += delta; library.persist() }
    }
}
