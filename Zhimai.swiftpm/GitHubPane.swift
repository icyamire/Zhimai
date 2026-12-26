import SwiftUI
import UniformTypeIdentifiers

struct GitHubPane: View {
    @EnvironmentObject private var hub: GitHubModel
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0
    @State private var selectKit = false
    @State private var nodeTitle = "更新知识节点与推理链"
    @State private var onlyCurrent = true

    var body: some View {
        NavigationStack {
            List {
                if !hub.note.isEmpty || hub.busy || !hub.receipts.isEmpty {
                    Section {
                        if hub.busy { ProgressView() }
                        if !hub.note.isEmpty { Text(hub.note).font(.callout).textSelection(.enabled) }
                        ForEach(hub.receipts,id:\.url) { item in Link(item.label,destination:item.url) }
                    }
                }
                if hub.identity == nil { login }
                else {
                    Picker("操作",selection:$page) {
                        Text("节点").tag(0)
                        Text("软件").tag(1)
                        Text("合并请求").tag(2)
                        Text("账号").tag(3)
                    }.pickerStyle(.segmented).disabled(hub.busy)
                    switch page {
                    case 0: nodeActions.disabled(hub.busy)
                    case 1: GitHubCodePanel().disabled(hub.busy)
                    case 2: GitHubReviews()
                    default: account.disabled(hub.busy)
                    }
                }
                if hub.identity == nil || page == 0 {
                    Section("获取课程与节点") {
                        Button("读取上游公开图谱",systemImage:"books.vertical") { hub.download(false) }
                        if let user = hub.identity,!user.maintainer, hub.remotes[.nodes] != nil {
                            Button("读取我的 Fork",systemImage:"arrow.down.doc") { hub.download(true) }
                        }
                        Text("读取不会改动本机。先预览，再选择如何合并。没有网络时可从发布包的 Zhimai-Nodes/Library/Graph.md 导入。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }.disabled(hub.busy)
                }
            }
            .navigationTitle(hub.identity.map { "@"+$0.login } ?? "GitHub")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() }.disabled(hub.busy) }
                if hub.identity != nil {
                    ToolbarItem(placement:.primaryAction) {
                        Button { hub.refresh() } label: { Label("重新检查",systemImage:"arrow.clockwise") }.disabled(hub.busy)
                    }
                }
            }
            .interactiveDismissDisabled(hub.busy)
            .onChange(of:hub.identity?.id) { _,_ in page = hub.identity?.maintainer == true && hub.remotes.isEmpty ? 3 : 0 }
            .sheet(isPresented:Binding(get:{ hub.plan != nil },set:{ if !$0 { hub.plan = nil } })) {
                if let p = hub.plan { GitHubPublishView(plan:p) }
            }
            .sheet(isPresented:Binding(get:{ hub.pendingImport != nil },set:{ if !$0 { hub.pendingImport = nil } })) {
                if let d = hub.pendingImport { GitHubImportView(doc:d) }
            }
            .sheet(isPresented:Binding(get:{ hub.kit != nil },set:{ if !$0 { hub.kit = nil } })) {
                if let k = hub.kit { GitHubInstallView(kit:k) }
            }
            .fileImporter(isPresented:$selectKit,allowedContentTypes:[.folder]) { result in
                do {
                    let url = try result.get()
                    let ok = url.startAccessingSecurityScopedResource()
                    defer { if ok { url.stopAccessingSecurityScopedResource() } }
                    hub.kit = try PublishFiles.distribution(url,client:hub.client.tidy)
                } catch { hub.problem = error.localizedDescription }
            }
            .problemAlert($hub.problem)
        }
    }
    @ViewBuilder private var login: some View {
        Section("GitHub 设备授权") {
            if let device = hub.device {
                Text("仅在 github.com/login/device 输入下方代码，切勿把代码发给别人。")
                Text(device.user_code).font(.title.monospaced().bold()).textSelection(.enabled)
                Link("前往 GitHub 完成授权",destination:device.verificationURL)
                Button("取消此次登录",role:.cancel) { hub.cancelLogin() }
            } else {
                if GitHubConfig.clientID.isEmpty {
                    TextField("OAuth App 公开 Client ID",text:$hub.client)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    DisclosureGroup("首次配置 · 由项目维护者完成") {
                        Text("用 icyamire 注册 OAuth App，填写项目主页和回调地址，开启 Device Flow。只需上方的公开 Client ID。首次发布会将它写入软件仓库。普通用户从正式仓库下载配置过的版本即可。")
                        Link("打开 GitHub OAuth App 注册",destination:URL(string:GitHubConfig.registration)!)
                        Text("请勿输入密码、Client Secret 或访问令牌。").foregroundStyle(.orange)
                    }
                }
                Text("申请 public_repo 权限，可读写账号有权访问的公开仓库。登录后自动创建或复用软件与节点两个公开 Fork。维护者直接使用自己的主仓库。")
                    .font(.footnote).foregroundStyle(.secondary)
                Button("登录 GitHub 并准备两个仓库",systemImage:"person.crop.circle.badge.checkmark") { hub.login() }
                    .disabled(hub.busy || !GitHubConfig.validClient(hub.client))
            }
        }
        Section("知脉开源项目") {
            ForEach(HubKind.allCases,id:\.self) { kind in Link(kind.upstream,destination:kind.url) }
            Text("公开项目采用 AGPL-3.0-only。请只公开你有权分享的代码和资料。").font(.footnote).foregroundStyle(.secondary)
        }
    }
    @ViewBuilder private var account: some View {
        Section("两份仓库") {
            ForEach(HubKind.allCases,id:\.self) { kind in
                if let target = hub.remotes[kind] {
                    Link(target.personal.full_name+" · "+target.personal.default_branch,destination:target.personal.url)
                    if !hub.identityIsOwner { Link("上游 · "+kind.upstream,destination:kind.url) }
                } else { Text(kind.title+"仓库尚未就绪") }
            }
            Button("重新检查并准备 Fork") { hub.refresh() }
        }
        if hub.identityIsOwner {
            Section("仅维护者 · 首次发布") {
                Text("选择解压后同时包含 Zhimai 和 Zhimai-Nodes 的目录。创建两个公开库，分别上传软件和公开示例，不读取个人资料。").font(.footnote)
                Button("选择发布目录",systemImage:"folder.badge.plus") { selectKit = true }
            }
        }
        Section("令牌只保留到退出或程序结束") {
            Button("退出本次登录",role:.destructive) { hub.logout() }
            Link("在 GitHub 管理和撤销授权",destination:URL(string:"https://github.com/settings/applications")!)
        }
    }
    @ViewBuilder private var nodeActions: some View {
        if let remote = hub.remotes[.nodes] {
            Section("推送当前版本 · 公开可见") {
                Link(remote.personal.full_name+" / "+remote.personal.default_branch,destination:remote.personal.url)
                TextField("提交标题",text:$nodeTitle)
                Button("推送全库 · \(store.graph.items.count) 个节点",systemImage:"arrow.up.doc") {
                    hub.previewNodes(store.graph,selection:nil,pr:false,title:nodeTitle.tidy)
                }.disabled(store.graph.items.isEmpty || nodeTitle.tidy.isEmpty)
                Text("全量替换目标的 Library/Graph.md。节点、数据、答案、原文、逻辑链、计算和下层都公开。分支历史、令牌与本机设置留在设备上。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("向上游贡献 · "+remote.kind.upstream) {
                Toggle("仅当前节点及下层",isOn:$onlyCurrent)
                if onlyCurrent,let v = store.selected { Text(v.title).foregroundStyle(.indigo) }
                Button("预览节点合并请求",systemImage:"arrow.triangle.pull") {
                    hub.previewNodes(store.graph,selection:onlyCurrent ? store.selected?.id : nil,pr:true,title:nodeTitle.tidy)
                }.disabled(nodeTitle.tidy.isEmpty || store.graph.items.isEmpty || (onlyCurrent && store.selected == nil))
                Text("从上游最新版本新建分支。选择局部内容时只合入该选区，跨链引用可能包含外部节点的标题和编号。无需先推送全库。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } else {
            Section { Text("节点仓库暂不可用。请前往“账号”检查仓库。") }
        }
    }
}
extension GitHubModel {
    var identityIsOwner: Bool { identity?.maintainer == true }
}
struct GitHubTextView: View {
    let text: String
    var body: some View {
        ScrollView([.vertical,.horizontal]) {
            Text(text).font(.system(.footnote,design:.monospaced)).textSelection(.enabled).padding()
        }
    }
}
struct GitHubPublishView: View {
    @EnvironmentObject private var hub: GitHubModel
    let plan: GHPlan
    var body: some View {
        NavigationStack {
            List {
                Section("确认公开发布") {
                    Text(plan.title).font(.headline)
                    Text("写入 "+plan.target.personal.full_name+" · "+(plan.pr ? "新建隔离分支" : plan.repo.default_branch))
                    if plan.pr { Text("请求合入 "+plan.target.kind.upstream+" / "+plan.target.upstream.default_branch) }
                    Text(plan.detail)
                    Text("所有人都能看到提交，删除文件也可能保留在 Git 历史中。请勿上传私密笔记、凭据或无权公开的内容。")
                        .font(.footnote).foregroundStyle(.orange)
                }
                Section("实际提交的文件 · \(plan.bytes) 字节") {
                    ForEach(plan.files.keys.sorted(),id:\.self) { path in
                        NavigationLink(path) { GitHubTextView(text:plan.files[path] ?? "") }
                    }
                }
                Button(plan.pr ? "公开分支并发起合并请求" : "确认公开推送至默认分支") { hub.publish(plan) }
                    .disabled(hub.busy)
            }.navigationTitle("公开提交预览")
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("取消") { hub.plan = nil } } }
        }
    }
}

struct GitHubImportView: View {
    @EnvironmentObject private var store: Workspace
    @EnvironmentObject private var hub: GitHubModel
    @State private var mode = 0
    @State private var error = ""
    let doc: LogicDocument
    var body: some View {
        NavigationStack {
            List {
                Section("从 GitHub 导入 \(doc.nodes.count) 个节点") {
                    Picker("处理同编号内容",selection:$mode) {
                        Text("保留本机，导入副本").tag(0)
                        Text("按编号更新，保留其他节点").tag(1)
                        Text("以远端替换当前图谱").tag(2)
                    }.pickerStyle(.inline)
                    Text("会新增本地版本，旧版本可以在历史中恢复。").font(.footnote)
                    Button("确认导入") { apply() }
                }
                Section("入口列表") { ForEach(doc.roots) { Text($0.title) } }
            }.navigationTitle("远端图谱")
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("取消") { hub.pendingImport = nil } } }
                .problemAlert($error)
        }
    }
    private func apply() {
        do {
            let base = mode == 2 ? NetworkGraph(rules:store.graph.rules) : store.graph
            let plan = try doc.merge(into:base,update:mode == 1)
            try store.commit(plan.graph,"从 GitHub 导入",focus:plan.focus)
            hub.pendingImport = nil
        } catch { self.error = error.localizedDescription }
    }
}

struct GitHubInstallView: View {
    @EnvironmentObject private var hub: GitHubModel
    let kit: [HubKind:[String:String]]
    var body: some View {
        NavigationStack {
            List {
                Text("将用当前账号创建两个公开的 AGPL-3.0-only 仓库。请检查每个文件，尤其是节点原文和公开 Client ID。")
                ForEach(HubKind.allCases,id:\.self) { kind in
                    Section(kind.upstream) {
                        let files = kit[kind] ?? [:]
                        ForEach(files.keys.sorted(),id:\.self) { path in
                            NavigationLink(path) { GitHubTextView(text:files[path] ?? "") }
                        }
                    }
                }
                Button("确认创建并公开发布两个仓库") { hub.publishKit(kit) }
            }.navigationTitle("首次发布")
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("取消") { hub.kit = nil } } }
        }
    }
}
