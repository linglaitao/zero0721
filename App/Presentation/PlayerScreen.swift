import SwiftUI

struct PlayerScreen: View {
    let game: Game

    var body: some View {
        switch game.engineRuntime {
        case .suika: SuikaScreen(game: game)
        case .ink: InkScreen(game: game)
        case let port?: NativeGameScreen(game: game, port: port)
        case nil: ContentUnavailableView("不支持的引擎", systemImage: "questionmark.square")
        }
    }
}

private struct InkScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Library.self) private var library
    @Environment(\.scenePhase) private var phase
    @State private var clock = PlayClock()
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("largeDialogue") private var large = false
    @State private var runtime: (any Runtime)?
    @State private var frame: Frame?
    @State private var busy = false
    @State private var dialog: String?
    let game: Game

    private var saveURL: URL { game.saveURL }
    private var picture: URL? {
        guard let path = frame?.bg, !path.isEmpty else { return game.cover }
        return try? Paths.member(path, in: game.resourceRoot)
    }

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width > geometry.size.height
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 0) {
                    Artwork(url: picture, title: game.title, maxPixel: 2200, fit: true)
                        .aspectRatio(CGFloat(game.ratio), contentMode: .fit)
                        .overlay {
                            if let path = frame?.character, !path.isEmpty,
                               let asset = try? Paths.member(path, in: game.resourceRoot) {
                                Artwork(url: asset, maxPixel: 1600, fit: true)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: wide ? .infinity : geometry.size.height * 0.46)
                    if !wide { Spacer(minLength: 0) }
                }
                .contentShape(.rect)
                .onTapGesture {
                    if frame?.choices.isEmpty == true, frame?.ended == false { Task { await advance(-1) } }
                }
                VStack(spacing: 0) {
                    HStack {
                        Button("退出", systemImage: "xmark") { dismiss() }
                            .labelStyle(.iconOnly).floatingAction().accessibilityIdentifier("exit")
                        Spacer()
                        Menu {
                            Button("存档", systemImage: "square.and.arrow.down") { Task { await save() } }
                            Button("读档", systemImage: "book") { Task { await load() } }
                            Button("从头开始", systemImage: "arrow.counterclockwise") { Task { await start() } }
                            Toggle("大号对白", isOn: $large)
                        } label: {
                            Label("游戏菜单", systemImage: "ellipsis").labelStyle(.iconOnly)
                        }.floatingAction().disabled(busy || runtime == nil)
                    }.controlSize(.large).padding(12)
                    Spacer(minLength: 0)
                    if let frame {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 10) {
                                if !frame.speaker.isEmpty {
                                    Text(frame.speaker).font(.headline).foregroundStyle(.orange)
                                }
                                Button {
                                    guard !frame.ended, frame.choices.isEmpty else { return }
                                    Task { await advance(-1) }
                                } label: {
                                    Text(frame.text)
                                        .font(large ? .title2 : .body).lineSpacing(5)
                                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                        .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .allowsHitTesting(!busy && !frame.ended && frame.choices.isEmpty)
                                .accessibilityIdentifier("dialogue")
                                ForEach(Array(frame.choices.enumerated()), id: \.offset) { item in
                                    Button { Task { await advance(item.offset) } } label: {
                                        Text(item.element).frame(maxWidth: .infinity, minHeight: 32)
                                    }.buttonStyle(.bordered).disabled(busy)
                                }
                                if frame.ended {
                                    Button("读完了，返回游戏库", systemImage: "books.vertical") { dismiss() }.mainAction()
                                } else if frame.choices.isEmpty {
                                    HStack {
                                        Spacer()
                                        Image(systemName: "chevron.down").font(.caption).accessibilityHidden(true)
                                    }
                                }
                            }.padding(.horizontal, 24).padding(.vertical, 14)
                        }
                        .id(frame.text)
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(maxHeight: geometry.size.height * (wide && !typeSize.isAccessibilitySize ? 0.51 : 0.62))
                        .background(.black.opacity(wide ? 0.78 : 0.98))
                    } else if busy { ProgressView().padding() }
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .task {
            await start()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                account(phase == .active)
            }
        }
        .onChange(of: phase) { _, new in account(new == .active) }
        .onDisappear { account(false) }
        .alert("游戏", isPresented: Binding(get: { dialog != nil }, set: { if !$0 { dialog = nil } })) {
            Button("好") { dialog = nil }
        } message: { Text(dialog ?? "") }
    }

    private func account(_ active: Bool) {
        let delta = clock.transition(active: active && runtime != nil)
        if delta > 0 {
            game.playedSeconds += delta
            library.persist()
        }
    }

    private func start() async {
        guard !busy, let engine = Engine(rawValue: game.engineName) else { return }
        busy = true
        defer { busy = false }
        do {
            let adapter = try engine.runtime()
            let entry = try Paths.member(game.entry, in: game.folder)
            frame = try await adapter.open(entry)
            guard !Task.isCancelled else { return }
            runtime = adapter
            account(phase == .active)
            game.lastPlayed = .now
            game.plays += 1
            library.persist()
        } catch { dialog = error.localizedDescription }
    }

    private func advance(_ choice: Int) async {
        guard let runtime, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let next = try await runtime.next(choice: choice)
            withAnimation(reduced ? nil : .smooth(duration: 0.16)) { frame = next }
        } catch { dialog = error.localizedDescription }
    }

    private func save() async {
        guard let runtime, !busy else { return }
        busy = true
        defer { busy = false }
        do { try await runtime.save(to: saveURL); dialog = "已保存当前进度" }
        catch { dialog = error.localizedDescription }
    }

    private func load() async {
        guard let runtime, !busy else { return }
        guard FileManager.default.fileExists(atPath: saveURL.path) else { dialog = "还没有存档"; return }
        busy = true
        defer { busy = false }
        do { frame = try await runtime.load(from: saveURL) }
        catch { dialog = error.localizedDescription }
    }
}
