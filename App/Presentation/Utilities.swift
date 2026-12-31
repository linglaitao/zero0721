import SwiftUI
import SwiftData

struct DownloadScreen: View {
    @Environment(Downloads.self) private var downloads
    @Query private var games: [Game]
    @State private var playing: Game?
    @State private var adding = false
    @State private var removing: Transfer?
    @State private var link = ""
    @State private var checksum = ""

    private var valid: Bool {
        guard let url = URL(string: link), url.scheme == "https", url.host != nil else { return false }
        return checksum.isEmpty || (checksum.count == 64 && checksum.allSatisfy(\.isHexDigit))
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(downloads.jobs) { job in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(job.name).font(.headline)
                        if job.phase == .running || job.phase == .paused {
                            if job.total > 0 {
                                ProgressView(value: min(1, Double(job.received) / Double(job.total)))
                            } else if job.phase == .running { ProgressView() }
                            Text(progress(job)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        if let error = job.failure { Text(error).font(.footnote).foregroundStyle(.secondary) }
                        HStack {
                            Text(job.phase.rawValue).font(.subheadline)
                            Spacer()
                            switch job.phase {
                            case .running: Button("暂停") { downloads.pause(job) }
                            case .paused, .failed:
                                Button(job.phase == .paused ? "继续" : "重试") { downloads.continueJob(job) }
                            case .checking: ProgressView().accessibilityLabel("正在解压并识别游戏")
                            case .saved:
                                Button("解压入库") { downloads.importSaved(job) }
                                    .accessibilityIdentifier("unpack-saved")
                                ShareLink(item: job.archive) {
                                    Label("存到文件", systemImage: "square.and.arrow.up")
                                }
                            case .done:
                                if let game = games.first(where: { $0.key == job.id }), game.launchIssue == nil {
                                    Button("开始游戏") { playing = game }.accessibilityIdentifier("download-launch")
                                } else {
                                    Text("请查看库内兼容性").font(.caption)
                                }
                            }
                            if job.phase != .checking {
                                if job.phase == .saved {
                                    Button("删除", role: .destructive) { removing = job }
                                } else {
                                    Button(job.phase == .done ? "清除记录" : "取消", role: .destructive) { downloads.remove(job) }
                                }
                            }
                        }.buttonStyle(.borderless)
                    }.padding(.vertical, 8)
                }
            }
            .overlay {
                if downloads.jobs.isEmpty {
                    ContentUnavailableView {
                        Label("暂无下载", systemImage: "arrow.down.to.line")
                    } description: {
                        Text("添加 ZIP、7z 或 RAR 直链，下载后自动解压并导入游戏库。")
                    } actions: { Button("添加下载") { adding = true }.mainAction() }
                }
            }
            .navigationTitle("下载")
            .confirmationDialog("删除已下载的压缩包？", isPresented: Binding(
                get: { removing != nil }, set: { if !$0 { removing = nil } }
            ), titleVisibility: .visible, presenting: removing) { job in
                Button("删除文件和记录", role: .destructive) { downloads.remove(job) }
            } message: { job in Text(job.name) }
            .fullScreenCover(item: $playing) { game in PlayerScreen(game: game) }
            .toolbar { Button("添加下载", systemImage: "plus") { adding = true } }
            .sheet(isPresented: $adding) {
                NavigationStack {
                    Form {
                        Section("ZIP、7z 或 RAR 直链") {
                            TextField("https://", text: $link).keyboardType(.URL)
                        }
                        Section("SHA-256 校验值（可选）") {
                            TextField("64 位十六进制", text: $checksum)
                        }
                    }
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .navigationTitle("添加下载").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("取消") { adding = false } }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("下载") {
                                guard let url = URL(string: link) else { return }
                                downloads.enqueue(name: url.lastPathComponent, url: url,
                                                  digest: checksum.isEmpty ? nil : checksum)
                                adding = false
                                checksum = ""
                                link = ""
                            }.disabled(!valid)
                        }
                    }
                }.presentationDetents([.medium, .large])
            }
        }
    }

    private func progress(_ job: Transfer) -> String {
        let got = ByteCountFormatter.string(fromByteCount: job.received, countStyle: .file)
        if job.total <= 0 { return got }
        return got + " / " + ByteCountFormatter.string(fromByteCount: job.total, countStyle: .file)
    }
}

struct SettingsScreen: View {
    @Environment(Discovery.self) private var model
    @AppStorage("largeDialogue") private var large = false
    @AppStorage("appearance") private var appearance = "system"
    var body: some View {
        @Bindable var settings = model
        NavigationStack {
            Form {
                Section("外观") {
                    Picker("外观", selection: $appearance) {
                        Text("跟随系统").tag("system")
                        Text("浅色").tag("light")
                        Text("深色").tag("dark")
                    }.pickerStyle(.segmented)
                }
                Section("阅读") { Toggle("大号对白", isOn: $large) }
                Section {
                    Toggle("显示成人内容与未分级列表", isOn: $settings.adult)
                    ForEach(model.catalog.sources.filter(\.supported)) { source in
                        Toggle(isOn: Binding(get: { !model.disabled.contains(source.id) }, set: { enabled in
                            if enabled { model.disabled.remove(source.id) } else { model.disabled.insert(source.id) }
                        })) {
                            VStack(alignment: .leading) {
                                Text(source.name)
                                Text(sourceStatus(source)).font(.caption).foregroundStyle(.secondary)
                            }
                        }.disabled(source.status != "alive")
                    }
                    LabeledContent("清单 v\(model.catalog.version)", value: model.status)
                    Button("更新来源清单", systemImage: "arrow.clockwise") { Task { await model.refresh() } }
                } header: { Text("来源") } footer: {
                    Text("默认启用直链和磁力来源。鲲仅提供搜索和作品资料。未分级列表关闭时，真红小站、TouchGal 和 GGBases 仅展示已知标题。真红条目缺少封面时按标题向 VNDB、Bangumi 查询。")
                }
                Section("兼容性") {
                    LabeledContent("主引擎", value: "Suika2 · 原生引擎")
                    ForEach(EngineRuntime.allCases.filter { $0.isPort }, id: \.self) { engine in
                        LabeledContent(engine.title, value: engine.bundled ? "已内置" : "仅识别")
                    }
                    LabeledContent("轻量剧情", value: "Ink · inkjs 2.4.1")
                    Text("ZIP、7z、RAR 自动解压入库。加密包和分卷请先解压为文件夹。启动前会检查引擎与入口文件。iOS 无法直接运行 Windows 程序。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("零七二一") {
                    if let url = URL(string: Discovery.repository) { Link("GitHub 项目主页", destination: url) }
                    LabeledContent("构建", value: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—")
                    NavigationLink("开源许可") {
                        ScrollView {
                            Text(["Suika-LICENSE", "CoverFlow-LICENSE", "Ink-LICENSE", "ZIP-LICENSE", "Archive-LICENSE"].compactMap { name in
                                Bundle.main.url(forResource: name, withExtension: "md")
                                    .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
                            }.joined(separator: "\n\n")).font(.footnote).padding()
                        }.navigationTitle("开源许可")
                    }
                }
            }.navigationTitle("设置")
        }
    }

    private func sourceStatus(_ source: Source) -> String {
        if model.disabled.contains(source.id) { return source.kind == "jsonfeed" ? "作品资料 · 默认关闭" : "已停用" }
        if let failure = model.failures[source.id] { return failure }
        if source.kind == "csze" { return model.adult ? "游戏区近期种子 · 磁力" : "需开启未分级列表" }
        if source.kind == "jsonfeed" { return "搜索与资料 · 网盘请前往原站" }
        if source.kind == "touchgal" { return "公开资源 · 部分网络需在站内验证" }
        if source.kind == "shinnku" { return model.adult ? "直链 · 多平台压缩包" : "直链 · 仅展示已知标题" }
        if !model.adult && source.options.nsfw == true { return "仅匹配已知标题" }
        return source.hosts.first ?? source.status
    }
}
