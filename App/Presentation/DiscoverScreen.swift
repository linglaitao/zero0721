import SwiftUI

struct DiscoverScreen: View {
    @Environment(Discovery.self) private var model
    @Environment(Downloads.self) private var downloads
    @Binding var tab: SectionTab
    @State private var keyword = ""
    @State private var selection: Match?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if !model.searched && !model.busy {
                        Feature(cover: Sample.image, eyebrow: "零七二一  /  原创短篇",
                                name: "七月的回信", action: "下载并导入  ·  3 MB") { getSample() }
                        Text("从来源搜索").font(.title2.bold())
                        Text("输入作品名称，搜索已启用的公开来源。鲲提供近期更新，部分资源需要到原站获取。")
                            .foregroundStyle(.secondary)
                        ForEach(model.catalog.sources.filter { $0.supported }) { source in
                            LabeledContent(source.name, value: active(source) ? "已启用" : "已关闭")
                            Divider()
                        }
                    } else {
                        if model.busy { ProgressView("正在查找作品…").frame(maxWidth: .infinity) }
                        if !model.busy && model.matches.isEmpty {
                            ContentUnavailableView("暂时没有匹配作品", systemImage: "magnifyingglass",
                                                   description: Text("可更换关键词，或在设置中查看来源状态。"))
                        }
                        ForEach(model.matches) { match in
                            Button { selection = match } label: {
                                HStack(spacing: 14) {
                                    RemoteImage(url: match.first.cover).frame(width: 74, height: 94)
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(match.first.title).font(.headline).lineLimit(3)
                                        Text(match.availableSources.map { $0.source.name }.joined(separator: " · "))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                                }.contentShape(.rect)
                            }.buttonStyle(.plain)
                        }
                    }
                }.padding(20).frame(maxWidth: 860)
            }
            .navigationTitle("发现")
            .searchable(text: $keyword, prompt: "搜索公开来源")
            .onSubmit(of: .search) { model.search(keyword) }
            .onChange(of: keyword) { _, value in if value.isEmpty { model.clear() } }
            .sheet(item: $selection) { match in
                RemoteInfo(match: match) { name, url in
                    downloads.enqueue(name: name, url: url)
                    selection = nil
                    tab = .downloads
                }
            }
        }
    }

    private func active(_ source: Source) -> Bool {
        source.status == "alive" && !model.disabled.contains(source.id) &&
            (model.adult || source.options.nsfw != true)
    }

    private func getSample() {
        guard let url = URL(string: Discovery.remote + "Assets/July.zip"), let digest = Sample.checksum else { return }
        downloads.enqueue(name: "七月的回信", url: url, digest: digest)
        tab = .downloads
    }
}

private struct RemoteImage: View {
    let url: String?
    var body: some View {
        let address = url.flatMap { URL(string: $0) }
        Color.secondary.opacity(0.1)
            .overlay {
                AsyncImage(url: address?.scheme == "https" ? address : nil) { image in
                    image.resizable().scaledToFill()
                } placeholder: { Image(systemName: "book.closed").foregroundStyle(.secondary) }
            }.clipShape(.rect(cornerRadius: 10)).accessibilityHidden(true)
    }
}

private struct RemoteInfo: View {
    @Environment(\.dismiss) private var dismiss
    let match: Match
    let download: (String, URL) -> Void
    @State private var selected = ""
    @State private var game: RemoteGame?
    @State private var destination: Destination?
    @State private var error: String?
    @State private var busy = false
    @State private var copied = false

    private var item: Listing {
        match.availableSources.first(where: { $0.id == selected }) ?? match.availableSources[0]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let cover = item.game.cover {
                        RemoteImage(url: cover).aspectRatio(1.6, contentMode: .fit)
                    }
                    Text(item.game.title).font(.title2.bold())
                    if match.availableSources.count > 1 {
                        Menu(item.source.name, systemImage: "arrow.triangle.swap") {
                            ForEach(match.availableSources) { row in
                                Button(row.source.name + " · " + row.game.id) { selected = row.id }
                            }
                        }
                    } else { Text(item.source.name).foregroundStyle(.secondary) }
                    Text(game?.summary ?? item.game.summary ?? "").textSelection(.enabled)
                    if let error { Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.secondary) }
                    if busy { ProgressView() }
                    else if let destination {
                        switch destination {
                        case .zip(let url):
                            Button("下载并导入", systemImage: "arrow.down") { download(item.game.title, url) }.mainAction()
                        case .web(let url):
                            Link("在浏览器打开 \(url.host ?? "来源")", destination: url)
                            Text("若需登录或手动获取，请在原站完成后从游戏库导入文件。").font(.footnote)
                        case .share(let url, let code, let password):
                            Link("打开 \(url.host ?? "资源链接")", destination: url)
                            if !code.isEmpty { LabeledContent("提取码", value: code).textSelection(.enabled) }
                            if !password.isEmpty { LabeledContent("解压密码", value: password).textSelection(.enabled) }
                            Text("请在原站获取并解压后，回到游戏库导入文件夹。").font(.footnote)
                        case .magnet(let value):
                            Button(copied ? "已复制" : "复制磁力链接", systemImage: "doc.on.doc") {
                                UIPasteboard.general.string = value
                                copied = true
                            }.mainAction()
                            Text("需要外部磁力客户端。").font(.footnote)
                        }
                    } else if let game {
                        Button("查看获取方式", systemImage: "link") { Task { await resolve(game) } }.mainAction()
                    } else {
                        Button("重试") { Task { await fetch() } }
                    }
                    Text("请只获取自己有权使用的资源。").font(.caption).foregroundStyle(.secondary)
                }.padding(20)
            }
            .navigationTitle("作品详情").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("关闭") { dismiss() } }
            .task(id: item.id) { await fetch() }
        }
    }

    private func fetch() async {
        let row = item
        busy = true
        game = nil
        copied = false
        error = nil
        destination = nil
        defer { if row.id == item.id { busy = false } }
        do {
            let detail = try await row.source.provider.detail(row.game)
            if row.id == item.id { game = detail }
        } catch {
            guard row.id == item.id else { return }
            self.error = error.localizedDescription
            if row.game.download?.isEmpty == false { game = row.game }
        }
    }

    private func resolve(_ value: RemoteGame) async {
        let row = item
        busy = true
        error = nil
        defer { if row.id == item.id { busy = false } }
        do {
            let result = try await row.source.provider.resolveDownload(value)
            if row.id == item.id { destination = result }
        } catch { if row.id == item.id { self.error = error.localizedDescription } }
    }
}
