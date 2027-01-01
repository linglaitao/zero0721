import SwiftUI

private enum Genre: String, CaseIterable {
    case native = "direct", win, krkr, ons
    case all = "", romance = "84", fantasy = "55", sweet = "7944", branching = "986", comedy = "1323"

    var label: String {
        switch self {
        case .native: return "Suika2"
        case .win: return "Windows"
        case .krkr: return "KiriKiri"
        case .ons: return "ONScripter"
        case .all: return "全部"
        case .romance: return "恋爱"
        case .fantasy: return "奇幻"
        case .sweet: return "甜作"
        case .branching: return "多结局"
        case .comedy: return "日常喜剧"
        }
    }
}

struct DiscoverScreen: View {
    @Environment(Discovery.self) private var model
    @Environment(Downloads.self) private var downloads
    @Environment(\.dynamicTypeSize) private var size
    @Binding var tab: SectionTab
    @State private var keyword = DiscoverScreen.initialQuery
    @State private var loadedCovers = Set<String>()
    @State private var selection: Match?
    @State private var verifyTouch = false
    @State private var chart = Chart.featured
    @State private var genre = Genre.all

    private static var initialQuery: String {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-UITests"), let index = arguments.firstIndex(of: "-UITestTerm"),
           arguments.indices.contains(index + 1) { return arguments[index + 1] }
        #endif
        return ""
    }

    private var charts: [Chart] {
        var list: [Chart] = model.disabled.contains("kungal") ? [.featured, .latest] : [.direct, .popular, .latest, .rating]
        if model.adult && model.catalog.sources.contains(where: {
            $0.magnetic && $0.status == "alive" && !model.disabled.contains($0.id)
        }) { list.append(.magnet) }
        return list
    }

    private var genres: [Genre] {
        if model.disabled.contains("kungal") || chart == .direct || chart == .featured {
            return model.adult && !model.disabled.contains("shinnku") ? [.all, .native, .win, .krkr, .ons] : [.all, .native]
        }
        return [.all, .romance, .fantasy, .sweet, .branching, .comedy]
    }

    private var query: BrowseQuery {
        let effective = charts.contains(chart) ? chart : (charts.first ?? .featured)
        return BrowseQuery(input: keyword, chart: effective, tag: effective == .magnet || !genres.contains(genre) ? "" : genre.rawValue,
                           adult: model.adult, disabled: model.disabled, version: model.catalog.version)
    }

    var body: some View {
        let request = query
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Color.clear.frame(height: 1).id("top")
                        if !request.searching {
                            controls
                        } else {
                            HStack {
                                Text("搜索结果").font(.headline)
                                Spacer()
                                if model.busy { ProgressView() }
                            }
                        }
                        if let notice = model.notice {
                            HStack {
                                Text(notice).font(.subheadline).foregroundStyle(.secondary)
                                    .accessibilityIdentifier("catalog-notice")
                                Spacer()
                                Button("重试") { Task { await model.load(request, force: true) } }
                            }
                        }
                        if model.failures["touchgal"] != nil {
                            Button("在 TouchGal 完成验证", systemImage: "safari") { verifyTouch = true }
                                .font(.subheadline)
                        }
                        catalog(request)
                    }
                    .padding(.horizontal, 18).padding(.bottom, 24)
                    .frame(maxWidth: 1040)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: request) { _, _ in proxy.scrollTo("top", anchor: .top) }
                .refreshable { await model.load(request, force: true) }
            }
            .navigationTitle("发现")
            .searchable(text: $keyword, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "搜索中文名、日文名或英文名")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("刷新作品", systemImage: "arrow.clockwise") {
                        Task { await model.load(request, force: true) }
                    }.disabled(model.busy)
                }
            }
            .task(id: request) { await model.load(request) }
            .sheet(isPresented: $verifyTouch) {
                TouchVerification { Task { await model.load(request, force: true) } }
            }
            .sheet(item: $selection) { match in
                RemoteInfo(match: model.matches.first(where: { $0.id == match.id }) ?? match) { name, url, digest, file in
                    let cover = match.availableSources.first(where: { $0.game.title == name })?.game.cover
                        ?? match.first.cover
                    downloads.enqueue(name: name, url: url, digest: digest, file: file, coverURL: cover)
                    selection = nil
                    tab = .downloads
                }
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("排行榜", selection: $chart) {
                ForEach(charts, id: \.self) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: charts, initial: true) { _, options in
                if !options.contains(chart) { chart = options.first ?? .featured }
            }
            .onChange(of: chart) { _, _ in genre = .all }
            .sensoryFeedback(.selection, trigger: chart)
            if query.chart != .magnet {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(genres, id: \.self) { item in
                            Button {
                                genre = item
                            } label: {
                                Text(item.label).font(.subheadline.weight(item == genre ? .bold : .medium))
                                    .foregroundStyle(item == genre ? Color.accentColor : Color.primary)
                                    .padding(.horizontal, 14).padding(.vertical, 7)
                                    .background(item == genre ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.09),
                                                in: .capsule)
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(item == genre ? .isSelected : [])
                        }
                    }
                }.scrollIndicators(.hidden)
            }
        }
    }

    @ViewBuilder
    private func catalog(_ request: BrowseQuery) -> some View {
        let columns = [GridItem(.adaptive(minimum: size.isAccessibilitySize ? 175 : 102, maximum: 205), spacing: 12)]
        if model.matches.isEmpty && model.busy {
            LazyVGrid(columns: columns, spacing: 20) {
                ForEach(0..<9, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 12).fill(.quaternary).aspectRatio(0.71, contentMode: .fit)
                        Capsule().fill(.quaternary).frame(height: 11).padding(.trailing, 14)
                    }
                }
            }.accessibilityHidden(true)
        } else if model.matches.isEmpty {
            ContentUnavailableView {
                Label(request.searching ? "没有匹配的作品" : "暂无作品", systemImage: "books.vertical")
            } description: {
                Text(request.searching ? "可尝试原名、简称，或在设置里检查内容筛选。" : "试试其他分类，或下拉刷新。")
            } actions: {
                if request.searching {
                    Button("返回发现") { keyword = "" }
                } else if model.canLoadMore {
                    Button("加载更多") { Task { await model.load(request, next: true) } }
                }
            }
        } else {
            LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                ForEach(model.matches) { match in
                    Button { selection = match } label: {
                        CatalogTile(game: match.first, source: match.availableSources[0].source) {
                            loadedCovers.insert(match.availableSources[0].id)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(match.first.title)
                    .accessibilityValue(loadedCovers.contains(match.availableSources[0].id) ? "封面已载入" : "")
                    .accessibilityIdentifier("work-" + match.availableSources[0].id)
                }
            }
            if model.busy && !request.searching {
                ProgressView().frame(maxWidth: .infinity)
            } else if model.canLoadMore {
                Button("加载更多") { Task { await model.load(request, next: true) } }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

}

private struct CatalogTile: View {
    let game: RemoteGame
    let source: Source
    let onReady: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            RemoteImage(url: game.cover, title: game.title, lookup: source.kind == "shinnku" && game.textOnly != true, onReady: onReady)
                .aspectRatio(0.71, contentMode: .fit)
                .overlay(alignment: .bottomTrailing) {
                    if source.kind == "shinnku" || (source.kind == "direct" && game.download != nil) {
                        Label("直链", systemImage: "arrow.down").font(.caption2.bold()).foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 4)
                            .background(.black.opacity(0.68), in: .capsule).padding(6)
                    } else if source.magnetic {
                        Label("磁力", systemImage: "link").font(.caption2.bold()).foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 4)
                            .background(.black.opacity(0.68), in: .capsule).padding(6)
                    } else if let score = game.score {
                        Label(score, systemImage: "star.fill").font(.caption2.bold()).foregroundStyle(.white)
                            .padding(.horizontal, 7).padding(.vertical, 4)
                            .background(.black.opacity(0.74), in: .capsule).padding(6)
                    }
                }
            Text(game.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(game.maker ?? game.year ?? source.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)

    }
}

struct RemoteImage: View {
    let url: String?
    let title: String
    var lookup = false
    var onReady: (() -> Void)? = nil
    @State private var bitmap: CGImage?

    var body: some View {
        Color.secondary.opacity(0.1)
            .overlay {
                if let bitmap {
                    Image(decorative: bitmap, scale: 1).resizable().scaledToFill()
                } else {
                    Artwork(url: nil, title: title)
                }
            }
            .clipShape(.rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.08), lineWidth: 0.5) }
            .accessibilityHidden(true)
            .task(id: [title, url ?? "", String(lookup)]) {
                bitmap = nil
                if let url, let address = URL(string: url),
                   let cover = await CoverThumbnails.shared.load(address), !Task.isCancelled {
                    bitmap = cover
                    onReady?()
                    return
                }
                guard lookup, !Task.isCancelled,
                      let address = await ShinnkuCovers.shared.find(title, excluding: url),
                      let cover = await CoverThumbnails.shared.load(address), !Task.isCancelled else { return }
                bitmap = cover
                onReady?()
            }
    }
}
