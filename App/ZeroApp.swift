import SwiftUI
import SwiftData

@main
@MainActor
struct ZeroApp: App {
    @UIApplicationDelegateAdaptor(WakeDelegate.self) private var delegate
    private let library: Library?
    private let downloads: Downloads?
    private let failure: String?
    @State private var discovery = Discovery()
    @AppStorage("appearance") private var appearance = "system"
    @Environment(\.scenePhase) private var phase

    init() {
        do {
            try FileManager.default.createDirectory(at: Paths.root, withIntermediateDirectories: true)
            let config: ModelConfiguration
            #if DEBUG
            let testing = ProcessInfo.processInfo.arguments.contains("-UITests")
            if testing, let value = ProcessInfo.processInfo.environment["ZERO_TEST_STORE"],
               let identifier = UUID(uuidString: value) {
                config = ModelConfiguration("UITest-" + identifier.uuidString)
            } else {
                config = ModelConfiguration(isStoredInMemoryOnly: testing)
            }
            #else
            config = ModelConfiguration()
            #endif
            let store = Library(container: try ModelContainer(for: Game.self, configurations: config))
            library = store
            downloads = Downloads(library: store)
            failure = nil
        } catch {
            failure = error.localizedDescription
            library = nil
            downloads = nil
        }
    }

    var body: some Scene {
        WindowGroup {
            if let library, let downloads {
                Home()
                    .preferredColorScheme(appearance == "dark" ? .dark : appearance == "light" ? .light : nil)
                    .modelContainer(library.container)
                    .environment(library)
                    .environment(downloads)
                    .environment(discovery)
                    .onChange(of: phase) { _, next in
                        if next == .active { downloads.updateActivities() }
                    }
                    .task {
                        if !ProcessInfo.processInfo.arguments.contains("-UITests") { await discovery.refresh() }
                    }
            } else {
                ContentUnavailableView("无法打开游戏库", systemImage: "externaldrive.badge.exclamationmark",
                                       description: Text(failure ?? "请检查设备剩余空间"))
            }
        }
    }
}

enum SectionTab: Hashable { case library, discover, downloads, settings }

struct Home: View {
    @Environment(Library.self) private var library
    @State private var tab = SectionTab.library

    var body: some View {
        TabView(selection: $tab) {
            LibraryScreen()
                .tabItem { Label("游戏库", systemImage: "books.vertical.fill") }
                .tag(SectionTab.library)
            DiscoverScreen(tab: $tab)
                .tabItem { Label("发现", systemImage: "safari.fill") }
                .tag(SectionTab.discover)
            DownloadScreen()
                .tabItem { Label("下载", systemImage: "arrow.down.circle.fill") }
                .tag(SectionTab.downloads)
            SettingsScreen()
                .tabItem { Label("设置", systemImage: "gearshape.fill") }
                .tag(SectionTab.settings)
        }
        .alert("零七二一", isPresented: Binding(get: { library.message != nil }, set: {
            if !$0 { library.message = nil }
        })) { Button("好") { library.message = nil } } message: { Text(library.message ?? "") }
    }
}
