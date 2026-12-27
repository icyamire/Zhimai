import SwiftUI
import UniformTypeIdentifiers

struct GitHubCodePanel: View {
    @EnvironmentObject private var hub: GitHubModel
    @State private var choosing = false
    @State private var files = [String:String]()
    @State private var revision: String?
    @State private var selected = ""
    @State private var library: GHBase?
    @State private var path = ""
    @State private var title = "改进知脉 iPad 应用"
    @State private var pr = true
    private var types: [UTType] {
        [.folder,.package]+["swift","swiftpm"].compactMap { UTType(filenameExtension:$0) }
    }
    var body: some View {
        if let remote = hub.remotes[.app] {
            Section("软件源码") {
                Picker("方式",selection:$pr) {
                    Text("向上游提 PR").tag(true)
                    Text("推送自己的主分支").tag(false)
                }.pickerStyle(.segmented).disabled(!files.isEmpty || hub.busy)
                    .onChange(of:pr) { _,_ in library = nil; path = "" }
                let source = pr ? remote.upstream : remote.personal
                Link(source.full_name+" · "+source.default_branch,destination:source.url)
                Button("打开仓库源码列表",systemImage:"list.bullet") { browse(source) }
                    .disabled(!files.isEmpty)
                if let library,!path.isEmpty {
                    Picker("选择文件",selection:$path) {
                        ForEach(paths(library),id:\.self) { key in
                            Text((key as NSString).lastPathComponent).tag(key)
                        }
                    }.disabled(!files.isEmpty)
                    Button("读取并编辑") { read(source,at:library) }.disabled(!files.isEmpty)
                }
                Button("选取本地 .swift 文件或工程包",systemImage:"folder") { choosing = true }
                    .disabled(!files.isEmpty)
                Text("运行中的 App 无权直接读取 Playground 编辑器里的项目。可从“文件”选择已保存的工程或 Swift 文件，也可直接编辑仓库内容。只提交工程顶层的 .swift 文件，不上传构建产物。")
                    .font(.footnote).foregroundStyle(.secondary)
            }.fileImporter(isPresented:$choosing,allowedContentTypes:types,allowsMultipleSelection:true) { result in
                do {
                    let urls = try result.get()
                    let opened = urls.filter { $0.startAccessingSecurityScopedResource() }
                    defer { for url in opened { url.stopAccessingSecurityScopedResource() } }
                    let list = try PublishFiles.sources(urls)
                    files = list;selected = list.keys.sorted().first ?? "";revision = nil
                } catch { hub.problem = error.localizedDescription }
            }
            if !files.isEmpty {
                Section("待提交 \(files.count) 个文件") {
                    Picker("编辑文件",selection:$selected) {
                        ForEach(files.keys.sorted(),id:\.self) { key in
                            Text((key as NSString).lastPathComponent).tag(key)
                        }
                    }
                    TextEditor(text:Binding(get:{ files[selected] ?? "" },set:{ files[selected] = $0 }))
                        .font(.system(.footnote,design:.monospaced)).textInputAutocapitalization(.never)
                        .autocorrectionDisabled().frame(minHeight:250)
                    TextField("提交标题",text:$title)
                    Button(pr ? "预览软件合并请求" : "预览源码推送") {
                        hub.previewCode(files,pr:pr,title:title.tidy,expected:revision)
                    }.disabled(title.tidy.isEmpty)
                    Button("清空选区和编辑",role:.destructive) {
                        files = [:];selected = "";revision = nil
                    }
                    Text("此处编辑为临时草稿。退出软件页前请先提交或自行保存。推送后需在 Playground 打开新版项目并重新运行。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        } else { Section { Text("软件仓库不可用，请在“账号”中检查。") } }
    }
    private func paths(_ base: GHBase) -> [String] {
        base.files.keys.filter { PublishFiles.allowed($0,kind:.app,installing:false) }.sorted()
    }
    private func browse(_ target: GHRepo) {
        hub.start("读取源码目录…") {
            let snapshot = try await hub.api().snapshot(target)
            guard let first = paths(snapshot).first else { throw ZError("仓库中没有可编辑的 Swift 源文件。") }
            library = snapshot;path = first
            hub.message("已读取 \(paths(snapshot).count) 个源文件。")
        }
    }
    private func read(_ target: GHRepo,at base: GHBase) {
        let key = path
        guard let sha = base.files[key] else { return }
        hub.start("读取 "+key) {
            let text = try await hub.api().read(target,sha)
            files = [key:text];selected = key;revision = base.head
            hub.message("已载入 "+key)
        }
    }
}

private struct PullRequestSection: View {
    @EnvironmentObject private var hub: GitHubModel
    let pr: GHPull
    let target: GHRemote
    @Binding var reviewed: Set<String>
    @Binding var pending: GHPull?

    private var key: String {
        "\(target.upstream.id)/\(pr.id)/\(pr.head.sha)"
    }

    private var details: String {
        let sha = String(pr.head.sha.prefix(9))
        return "@\(pr.user.login) → \(pr.base.ref) · \(sha)"
    }

    private var diffURL: URL {
        target.kind.url.appendingPathComponent("pull/\(pr.number)/files")
    }

    private var eligible: Bool {
        guard hub.identityIsOwner, pr.user.id != GitHubConfig.ownerID else { return false }
        guard pr.base.repo?.id == target.upstream.id, pr.draft != true else { return false }
        return pr.base.ref == target.upstream.default_branch
    }

    private var reviewedBinding: Binding<Bool> {
        let reviewKey = key
        return Binding(
            get: { reviewed.contains(reviewKey) },
            set: { checked in
                if checked { reviewed.insert(reviewKey) } else { reviewed.remove(reviewKey) }
            }
        )
    }

    var body: some View {
        Section {
            Text(verbatim: "#\(pr.number) · \(pr.title)").font(.headline)
            Text(verbatim: details).font(.caption)
            Link("查看 GitHub 文件差异", destination: diffURL)
            if eligible {
                Toggle("我已核对本次提交的差异", isOn: reviewedBinding)
                Button("同意并合并") { pending = pr }
                    .disabled(hub.busy || !reviewed.contains(key))
            }
        }
    }
}

struct GitHubReviews: View {
    @EnvironmentObject private var hub: GitHubModel
    @State private var kind = HubKind.nodes
    @State private var pending: GHPull?
    @State private var reviewed = Set<String>()

    private var controls: some View {
        Section("待审核的合并请求") {
            Picker("上游", selection: $kind) {
                ForEach(HubKind.allCases, id: \.self) { item in Text(item.title).tag(item) }
            }
            .pickerStyle(.segmented)
            .disabled(hub.busy)
            .onChange(of: kind) { _, next in
                pending = nil
                hub.pulls = []
                hub.loadPulls(next)
            }
            Button("刷新请求") { hub.loadPulls(kind) }.disabled(hub.busy)
            Link("在 GitHub 查看全部", destination: kind.url.appendingPathComponent("pulls"))
            Text("应用内展示最近 100 个打开的请求。合并前请核对变更与测试。审核期间若对方继续提交，会要求重新查看。")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .onAppear {
            if !hub.busy { hub.pulls = []; hub.loadPulls(kind) }
        }
    }

    private var confirming: Binding<Bool> {
        Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })
    }

    private func confirmTitle(_ pr: GHPull) -> String {
        let sha = String(pr.head.sha.prefix(9))
        return "合并 #\(pr.number) · \(sha)"
    }

    private func requests(for target: GHRemote) -> some View {
        let matches: [GHPull] = hub.pulls.filter { $0.base.repo?.id == target.upstream.id }
        return ForEach(matches) { pr in
            PullRequestSection(pr: pr, target: target, reviewed: $reviewed, pending: $pending)
        }
    }

    var body: some View {
        controls
        if let target = hub.remotes[kind] {
            requests(for: target)
                .confirmationDialog("将审核过的提交合并到 \(kind.upstream)？",
                                    isPresented: confirming, titleVisibility: .visible,
                                    presenting: pending) { pr in
                    Button(confirmTitle(pr)) { hub.merge(pr, into: target) }
                }
        }
    }
}
