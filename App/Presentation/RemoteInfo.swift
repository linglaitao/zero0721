import SwiftUI

struct RemoteInfo: View {
    @Environment(\.dismiss) private var dismiss
    let match: Match
    let download: (String, URL, String?) -> Void
    @State private var selected = ""
    @State private var game: RemoteGame?
    @State private var editionID = ""
    @State private var destination: Destination?
    @State private var error: String?
    @State private var busy = false
    @State private var copied = false

    private var item: Listing {
        match.availableSources.first(where: { $0.id == selected }) ?? match.availableSources[0]
    }

    private var edition: Edition? {
        let list = game?.editions ?? []
        return list.first { $0.id == editionID } ?? list.first
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    if match.availableSources.count > 1 {
                        Menu {
                            ForEach(match.availableSources) { row in
                                Button(row.source.name + " · " + row.game.id) { selected = row.id }
                            }
                        } label: {
                            Label("来源　\(item.source.name)", systemImage: "arrow.triangle.swap")
                        }
                    }
                    if !item.source.direct, let url = item.siteURL {
                        Link(destination: url) {
                            Label("前往\(item.source.name)原站获取", systemImage: "arrow.up.right.square")
                        }.accessibilityIdentifier("work-site")
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.secondary)
                    }
                    if busy {
                        ProgressView("正在读取资源…")
                    } else if let game {
                        if let choice = edition {
                            editions(game.editions ?? [], current: choice)
                        }
                        if item.source.direct, let url = game.download.flatMap({ URL(string: $0) }) {
                            Button {
                                download(game.title, url, game.digest)
                            } label: {
                                Label("下载并自动导入", systemImage: "arrow.down.circle").frame(maxWidth: .infinity)
                            }.mainAction().accessibilityIdentifier("direct-download")
                        } else if let destination {
                            resolved(destination)
                        } else if game.work != true || edition != nil {
                            Button { Task { await resolve(game) } } label: {
                                Label("获取下载链接", systemImage: "arrow.down.circle").frame(maxWidth: .infinity)
                            }.mainAction().accessibilityIdentifier("resolve")
                        } else {
                            Text("没有可直接解析的资源，请在原站查看。").foregroundStyle(.secondary)
                        }
                    } else {
                        Button("重试") { Task { await fetch() } }
                    }
                    if let summary = game?.summary ?? item.game.summary, !summary.isEmpty {
                        Divider()
                        Text("简介").font(.headline)
                        Text(summary).textSelection(.enabled).lineSpacing(4)
                    }
                    Text("请只获取自己有权使用的资源。来源标注的平台和本应用的引擎支持范围可能不同。")
                        .font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
            }
            .navigationTitle("作品详情").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("关闭") { dismiss() } }
            .task(id: item.id) { await fetch() }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            RemoteImage(url: item.game.cover ?? match.first.cover, title: item.game.title)
                .frame(width: 110, height: 154)
            VStack(alignment: .leading, spacing: 8) {
                Text(item.game.title).font(.title2.bold()).lineLimit(4)
                if let original = item.game.original, original != item.game.title {
                    Text(original).font(.subheadline).foregroundStyle(.secondary)
                }
                Text(item.game.subtitle.isEmpty ? item.source.name : item.game.subtitle)
                    .font(.subheadline).foregroundStyle(.secondary)
                if let score = item.game.score {
                    Label(score, systemImage: "star.fill").font(.subheadline.bold()).foregroundStyle(.tint)
                }
            }
        }
    }

    private func editions(_ items: [Edition], current: Edition) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Menu {
                ForEach(items) { option in
                    Button {
                        editionID = option.id
                        destination = nil
                        copied = false
                        error = nil
                    } label: {
                        Text(option.title)
                        Text(option.info)
                    }
                }
            } label: {
                HStack {
                    Text("选择资源（\(items.count)）").font(.headline)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                }.frame(minHeight: 44)
            }
            Text(current.title).font(.subheadline).lineLimit(3)
            Text(current.info).font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func resolved(_ destination: Destination) -> some View {
        switch destination {
        case .zip(let url):
            Button("下载并导入", systemImage: "arrow.down") { download(item.game.title, url, game?.digest) }.mainAction()
        case .web(let url):
            Link("在浏览器打开 \(url.host ?? "来源")", destination: url)
            Text("若需手动获取，请在原站完成后从游戏库导入文件。").font(.footnote)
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
    }

    private func fetch() async {
        let row = item
        busy = true
        game = nil
        copied = false
        editionID = ""
        error = nil
        destination = nil
        defer { if row.id == item.id { busy = false } }
        do {
            let detail = try await row.source.provider.detail(row.game)
            if row.id == item.id && !Task.isCancelled { game = detail }
        } catch {
            guard row.id == item.id, !Task.isCancelled else { return }
            self.error = error.localizedDescription
            if row.game.download?.isEmpty == false { game = row.game }
        }
    }

    private func resolve(_ value: RemoteGame) async {
        var request = value
        request.selectedResource = edition?.id
        let row = item
        busy = true
        error = nil
        defer { if row.id == item.id { busy = false } }
        do {
            let result = try await row.source.provider.resolveDownload(request)
            if row.id == item.id { destination = result }
        } catch { if row.id == item.id { self.error = error.localizedDescription } }
    }
}
