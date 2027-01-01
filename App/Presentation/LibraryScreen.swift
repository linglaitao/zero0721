import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct LibraryScreen: View {
    @Environment(Library.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @Query(sort: \Game.imported, order: .reverse) private var games: [Game]
    @AppStorage("useRows") private var useRows = false
    @State private var search = ""
    @State private var filter = "全部"
    @State private var importing = false
    @State private var detail: Game?
    @State private var pendingLaunch: Game?
    @State private var playing: Game?
    @State private var testing = false
    @State private var removal: Game?

    private var visible: [Game] {
        let results = games.filter { game in
            let hasText = search.isEmpty || game.title.localizedStandardContains(search) ||
                game.studio.localizedStandardContains(search)
            let accepted: Bool
            switch filter {
            case "全部": accepted = true
            case "收藏": accepted = game.favorite
            case "最近": accepted = game.lastPlayed != nil
            case "可运行": accepted = game.launchIssue == nil
            default: accepted = game.category == filter
            }
            return hasText && accepted
        }
        return filter == "最近" ? results.sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) } : results
    }

    var body: some View {
        GeometryReader { geometry in
            let landscape = geometry.size.width > geometry.size.height && !visible.isEmpty
            NavigationStack {
                Group {
                    if landscape {
                        CoverFlow(games: visible, open: show)
                    } else {
                        portrait
                    }
                }
                .navigationTitle("游戏库")
                .toolbar(landscape ? .hidden : .visible, for: .navigationBar)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Menu {
                            Button(useRows ? "封面网格" : "切换列表", systemImage: useRows ? "square.grid.2x2" : "list.bullet") {
                                useRows.toggle()
                            }
                            Picker("显示", selection: $filter) {
                                ForEach(["全部", "最近", "收藏", "可运行"], id: \.self) { Text($0).tag($0) }
                                Section("分类") {
                                    ForEach(Set(games.map(\.category)).sorted(), id: \.self) { Text($0).tag($0) }
                                }
                            }
                        } label: { Label("显示与筛选", systemImage: "line.3.horizontal.decrease") }
                        Button("导入游戏", systemImage: "plus") { importing = true }
                            .accessibilityIdentifier("import")
                    }
                }
            }
            .animation(reduceMotion ? nil : .smooth, value: landscape)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.folder, .data]) { result in
            switch result {
            case .success(let url): Task { await library.addFile(url) }
            case .failure(let error): library.message = error.localizedDescription
            }
        }
        .sheet(item: $detail, onDismiss: {
            if let next = pendingLaunch {
                pendingLaunch = nil
                playing = next
            }
        }) { game in
            GameInfo(game: game) { pendingLaunch = game; detail = nil }
        }
        .fullScreenCover(item: $playing) { game in PlayerScreen(game: game) }
        .modifier(RemoveGameDialog(game: $removal))
        .overlay {
            if library.busy > 0 {
                ProgressView("正在导入").padding(24).background(.background, in: .rect(cornerRadius: 20))
            }
        }
        .sensoryFeedback(.success, trigger: games.count)
        .task {
            #if DEBUG
            #if targetEnvironment(simulator)
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("-UITests"), let i = arguments.firstIndex(of: "-TestPort"),
               arguments.indices.contains(i+1), ["Ren","Yuri","Observatory"].contains(arguments[i+1]), !testing {
                testing = true
                do {
                    let sample = Bundle.main.bundleURL.appending(path: "PortSamples/" + arguments[i+1])
                    let game = try await library.install(sample)
                    print("PORT IMPORT", game.engineName, game.entry, game.launchIssue ?? "entry OK")
                    playing = game
                } catch { library.message = error.localizedDescription }
            }
            #endif
            if ProcessInfo.processInfo.arguments.contains("-FlowFixtures"), !testing {
                testing = true
                for _ in 0..<3 { await importTestArchive() }
                library.selected = games.dropFirst().first?.key
            }
            #endif
            await library.backfillCovers()
        }
    }

    private var portrait: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if games.isEmpty {
                        ContentUnavailableView {
                            Label("导入第一部游戏", systemImage: "books.vertical")
                        } description: {
                            Text("从「文件」选择游戏文件夹、ZIP、7z、RAR 或已编译的 Ink JSON，导入后即可查看兼容性。")
                        } actions: {
                            Button("从文件导入", systemImage: "folder.badge.plus", action: selectFile)
                                .mainAction().accessibilityIdentifier("select-file")
                        }.padding(.top, 48)
                    } else if visible.isEmpty {
                        ContentUnavailableView("没有匹配的游戏", systemImage: "magnifyingglass",
                                               description: Text("试试其他名称或分类。"))
                        Button("清除筛选") { filter = "全部"; search = "" }
                    } else {
                        if let recent = visible.filter({ $0.lastPlayed != nil }).max(by: {
                            ($0.lastPlayed ?? .distantPast) < ($1.lastPlayed ?? .distantPast)
                        }), search.isEmpty && filter == "全部" {
                            Feature(cover: recent.cover, eyebrow: "最近游玩   ·   \(recent.playtime)", name: recent.title,
                                    action: "进入游戏") { playing = recent }
                        }
                        HStack(alignment: .firstTextBaseline) {
                            Text(filter == "全部" ? "我的收藏架" : filter).font(.title2.bold())
                            Spacer()
                            Text("\(visible.count) 部").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        let rows = useRows || textSize.isAccessibilitySize
                        LazyVGrid(columns: rows ? [GridItem(.flexible())] :
                                    [GridItem(.adaptive(minimum: 132, maximum: 245), spacing: 16)],
                                  alignment: .leading, spacing: 20) {
                            ForEach(visible) { game in
                                Button { show(game) } label: {
                                    GameTile(game: game, row: rows, chosen: game.key == library.selected)
                                }
                                .buttonStyle(.plain).id(game.key)
                                .contextMenu {
                                    Button("删除游戏", systemImage: "trash", role: .destructive) { removal = game }
                                }
                                .accessibilityIdentifier("game-" + game.key.uuidString)
                            }
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 12)
                .frame(maxWidth: 980)
            }
            .searchable(text: $search, prompt: "名称或开发者")
            .task {
                // A single card is visible without scrolling. Avoid issuing a synchronous
                // scroll while the tab and its searchable navigation bar are mounting.
                guard visible.count > 1, let id = library.selected else { return }
                await Task.yield()
                if !Task.isCancelled { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    private func show(_ game: Game) {
        library.selected = game.key
        detail = game
    }

    private func selectFile() {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-TestImport") {
            Task { await importTestArchive() }
            return
        }
        #endif
        importing = true
    }

    #if DEBUG
    private func importTestArchive() async {
        let info = ProcessInfo.processInfo
        guard info.arguments.contains("-UITests") else { return }
        if let path = info.environment["ZERO_TEST_ARCHIVE_PATH"], !path.isEmpty {
            do { _ = try await library.install(URL(fileURLWithPath: path)) }
            catch { library.message = error.localizedDescription }
            return
        }
        guard let raw = info.environment["ZERO_TEST_ARCHIVE"],
              let data = Data(base64Encoded: raw) else { return }
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".zip")
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            try data.write(to: file, options: .atomic)
            _ = try await library.install(file)
        } catch { library.message = error.localizedDescription }
    }
    #endif
}

private struct GameTile: View {
    let game: Game
    let row, chosen: Bool
    var body: some View {
        let layout = row ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 9))
        layout {
            Artwork(url: game.cover, title: game.title)
                .aspectRatio(0.74, contentMode: .fit).frame(width: row ? 72 : nil)
                .clipShape(.rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, lineWidth: chosen ? 2 : 0) }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(game.title).font(.headline).lineLimit(2)
                    if game.favorite { Image(systemName: "heart.fill").foregroundStyle(.tint).accessibilityLabel("已收藏") }
                }
                Text(game.studio).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                Label(game.playtime, systemImage: "clock")
                    .font(.subheadline.monospacedDigit().weight(.medium))
                    .labelStyle(.titleAndIcon)
                    .accessibilityIdentifier("playtime")
                Label(game.status, systemImage: game.launchIssue == nil ? "checkmark.circle" : "info.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.contentShape(.rect)
    }
}

struct GameInfo: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let game: Game
    let launch: () -> Void
    @State private var removal: Game?

    private var engineBinding: Binding<String> {
        Binding(
            get: { game.engineOverride ?? "" },
            set: { game.engineOverride = $0.isEmpty ? nil : $0; library.persist() }
        )
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                let landscape = geometry.size.width > geometry.size.height * 1.15 && geometry.size.width >= 560
                if landscape {
                    landscapeBody(size: geometry.size)
                } else {
                    portraitBody
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button(game.favorite ? "取消收藏" : "收藏", systemImage: game.favorite ? "heart.fill" : "heart") {
                        game.favorite.toggle()
                        library.persist()
                    }.sensoryFeedback(.selection, trigger: game.favorite)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("删除游戏", systemImage: "trash", role: .destructive) { removal = game }
                        .accessibilityIdentifier("remove-game")
                }
            }
            .modifier(RemoveGameDialog(game: $removal, after: { dismiss() }))
        }
    }

    private var enginePicker: some View {
        Picker("运行引擎", selection: engineBinding) {
            Text("自动（\(game.engineName)）").tag("")
            ForEach(Engine.allCases.filter { $0 != .windows }, id: \.rawValue) { engine in
                Text(engine.rawValue).tag(engine.rawValue)
            }
        }
    }

    @ViewBuilder private var launchAction: some View {
        Group {
            if let issue = game.launchIssue {
                Label(issue, systemImage: "info.circle").foregroundStyle(.secondary)
            } else {
                Button(action: launch) {
                    Label("开始游戏", systemImage: "play.fill").frame(maxWidth: .infinity)
                }.mainAction().accessibilityIdentifier("launch")
            }
        }
    }

    private var portraitBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Artwork(url: game.cover, title: game.title, maxPixel: 1300)
                    .aspectRatio(1.6, contentMode: .fit).clipShape(.rect(cornerRadius: 20))
                Text(game.title).font(.largeTitle.bold()).fontDesign(.serif)
                    .accessibilityIdentifier("game-title")
                Label(game.playtime, systemImage: "clock").font(.headline.monospacedDigit())
                    .accessibilityIdentifier("game-time")
                Text("\(game.studio) · \(game.category) · \(game.version)").foregroundStyle(.secondary)
                if !game.synopsis.isEmpty { Text(game.synopsis) }
                launchAction
                Divider()
                enginePicker
                LabeledContent("安装状态", value: game.status)
                LabeledContent("启动次数", value: String(game.plays))
                if let date = game.lastPlayed { LabeledContent("上次游玩") { Text(date, style: .relative) } }
            }.padding(20)
        }
    }

    private func landscapeBody(size: CGSize) -> some View {
        let coverWidth = min(max(132, min(size.height * 0.42, size.width * 0.2)), 220)
        return HStack(alignment: .top, spacing: 22) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Artwork(url: game.cover, title: game.title, maxPixel: 900, fit: true)
                        .aspectRatio(0.74, contentMode: .fit)
                        .frame(width: coverWidth)
                        .clipShape(.rect(cornerRadius: 16))
                        .shadow(color: Color.black.opacity(0.22), radius: 12, x: 0, y: 5)
                    Text("\(game.studio) · \(game.category)").font(.subheadline).foregroundStyle(.secondary)
                    Text("版本 \(game.version)").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 14)
            }
            .frame(width: coverWidth)
            .scrollIndicators(.hidden)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(game.title).font(.title.bold()).fontDesign(.serif)
                        .accessibilityIdentifier("game-title")
                    HStack(spacing: 16) {
                        Label(game.playtime, systemImage: "clock").font(.subheadline.monospacedDigit())
                            .accessibilityIdentifier("game-time")
                        Label(game.status, systemImage: "checkmark.circle").font(.subheadline).foregroundStyle(.secondary)
                    }
                    launchAction
                    enginePicker
                    if !game.synopsis.isEmpty {
                        Divider()
                        Text("简介").font(.headline)
                        Text(game.synopsis).textSelection(.enabled).lineSpacing(3)
                    }
                    Divider()
                    LabeledContent("启动次数", value: String(game.plays))
                    if let date = game.lastPlayed { LabeledContent("上次游玩") { Text(date, style: .relative) } }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 14)
            }
            .frame(maxWidth: .infinity)
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            Color.clear
                .accessibilityElement()
                .accessibilityIdentifier("game-info-landscape")
        }
    }
}

private struct RemoveGameDialog: ViewModifier {
    @Environment(Library.self) private var library
    @Environment(Downloads.self) private var downloads
    @Binding var game: Game?
    var after: () -> Void = {}

    func body(content: Content) -> some View {
        content.confirmationDialog("删除游戏？", isPresented: Binding(
            get: { game != nil }, set: { if !$0 { game = nil } }
        ), titleVisibility: .visible, presenting: game) { target in
            let hasSave = target.hasSave
            Button(hasSave ? "删除游戏，保留存档" : "确认删除", role: .destructive) { remove(target, false) }
            if hasSave {
                Button("同时删除游戏和存档", role: .destructive) { remove(target, true) }
            }
            Button("取消", role: .cancel) {}
        } message: { target in
            Text("将移除《\(target.title)》的安装文件和游戏库记录。原始导入文件不受影响。")
        }
    }

    private func remove(_ game: Game, _ includingSave: Bool) {
        do {
            let id = game.key
            try library.remove(game, includingSave: includingSave)
            if let job = downloads.jobs.first(where: { $0.id == id && $0.phase == .done }) { downloads.remove(job) }
            after()
        } catch { library.message = error.localizedDescription }
    }
}
