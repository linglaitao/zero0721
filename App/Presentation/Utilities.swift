import SwiftUI

struct DownloadScreen: View {
    @Environment(Downloads.self) private var downloads
    @State private var adding = false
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
                            case .checking: ProgressView()
                            case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            }
                            if job.phase != .checking {
                                Button(job.phase == .done ? "清除记录" : "取消", role: .destructive) { downloads.remove(job) }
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
                        Text("添加 HTTPS 直链，下载完成后会自动校验并导入 ZIP。")
                    } actions: { Button("添加下载") { adding = true }.mainAction() }
                }
            }
            .navigationTitle("下载")
            .toolbar { Button("添加下载", systemImage: "plus") { adding = true } }
            .sheet(isPresented: $adding) {
                NavigationStack {
                    Form {
                        Section("ZIP 直链") {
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
    var body: some View {
        @Bindable var settings = model
        NavigationStack {
            Form {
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
                    Text("搜索词或对应译名会发送到已启用的来源。默认只从 GGBases 匹配已知标题，隐藏其未分级封面和简介。外部站点有各自的内容分级。")
                }
                Section("兼容性") {
                    LabeledContent("可运行", value: "Ink · inkjs 2.4.1")
                    Text("仅识别格式的作品会保留在游戏库。当前包括 Ren’Py、ONScripter、Suika2 和 KiriKiri。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("零七二一") {
                    if let url = URL(string: Discovery.repository) { Link("GitHub 项目主页", destination: url) }
                    LabeledContent("构建", value: Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—")
                    NavigationLink("开源许可") {
                        ScrollView {
                            Text(["Ink-LICENSE", "ZIP-LICENSE"].compactMap { name in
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
        if model.disabled.contains(source.id) { return "已停用" }
        if model.unstable.contains(source.id) { return "暂不可用，下次搜索重试" }
        if !model.adult && source.options.nsfw == true { return "仅匹配已知标题" }
        return source.hosts.first ?? source.status
    }
}
