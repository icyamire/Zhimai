import Foundation
import Combine

@MainActor
final class GitHubModel: ObservableObject {
    @Published var client: String
    @Published private(set) var identity: GHUser?
    @Published private(set) var device: GitHubLogin.Device?
    @Published private(set) var remotes = [HubKind:GHRemote]()
    @Published private(set) var busy = false
    @Published private(set) var note = ""
    @Published var problem = ""
    @Published var receipts = [GHReceipt]()
    @Published var plan: GHPlan?
    @Published var pendingImport: LogicDocument?
    @Published var kit: [HubKind:[String:String]]?
    @Published var pulls = [GHPull]()
    private var service: GitHubAPI?
    private var task: Task<Void,Never>?

    init() {
        client = GitHubConfig.clientID.isEmpty ? UserDefaults.standard.string(forKey:"ZhimaiPublicGitHubClient") ?? "" : GitHubConfig.clientID
    }
    func start(_ title: String, _ work: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true;problem = "";note = title
        task = Task {
            defer { self.busy = false;self.device = nil;self.task = nil }
            do { try await work() }
            catch is CancellationError { self.note = "已取消登录。" }
            catch { self.note = "";self.problem = error.localizedDescription }
        }
    }
    func api() throws -> GitHubAPI {
        guard let service else { throw ZError("请先登录 GitHub。") }
        return service
    }
    func message(_ value: String) { note = value }
    func login() {
        let flow = GitHubLogin(client:client.tidy)
        start("正在请求 GitHub 设备代码…") {
            let code = try await flow.begin()
            self.device = code
            self.note = "请在 GitHub 确认代码，授权后切回知脉。"
            let token = try await flow.finish(code)
            try Task.checkCancellation()
            self.device = nil
            let api = try await GitHubAPI.connect(token)
            try Task.checkCancellation()
            self.service = api;self.identity = api.user
            UserDefaults.standard.set(flow.client,forKey:"ZhimaiPublicGitHubClient")
            await self.prepare(api)
        }
    }
    func cancelLogin() { if device != nil { task?.cancel() } }
    func logout() {
        guard !busy else { return }
        service = nil;identity = nil;remotes.removeAll()
        device = nil;pendingImport = nil;plan = nil;kit = nil;pulls = [];receipts = []
        note = "已清除本次运行的 GitHub 令牌。授权可在 GitHub 的 Applications 中撤销。"
    }
    private func prepare(_ api: GitHubAPI) async {
        remotes.removeAll();var failed = [String]()
        for kind in HubKind.allCases {
            note = "正在检查 "+kind.title+"仓库…"
            do { remotes[kind] = try await api.prepare(kind) }
            catch { failed.append(kind.rawValue+" · "+error.localizedDescription) }
        }
        if !failed.isEmpty { note = failed.joined(separator:"\n") }
        else { note = api.user.maintainer ? "维护者模式 · 两个上游仓库均已就绪。" : "两个公开 Fork 均已就绪。未上传本机内容。" }
    }
    func refresh() {
        start("正在检查仓库…") { let api = try self.api();await self.prepare(api) }
    }
    func download(_ personal: Bool) {
        start("正在读取节点仓库…") {
            let api = self.service ?? GitHubAPI.publicReader()
            if personal {
                guard let target = self.remotes[.nodes] else { throw ZError("请先检查个人节点仓库。") }
                self.pendingImport = try await api.download(target.personal)
                self.note = "已读取 "+target.personal.full_name
            } else {
                self.pendingImport = try await api.downloadOfficialGraph()
                self.note = "已读取 "+HubKind.nodes.upstream
            }
        }
    }
    func previewNodes(_ graph: NetworkGraph,selection: String?,pr: Bool,title: String) {
        guard let remote = remotes[.nodes] else { return }
        start("正在对比当前图谱…") {
            self.plan = try await self.api().planNodes(remote,local:graph,selection:selection,pr:pr,title:title)
            self.note = "准备就绪，等待你确认公开内容。"
        }
    }
    func previewCode(_ files: [String:String],pr: Bool,title: String,expected: String?) {
        guard let remote = remotes[.app] else { return }
        start("正在准备源码提交…") {
            self.plan = try await self.api().planCode(remote,files:files,pr:pr,title:title,expected:expected)
            self.note = "已准备源码预览。"
        }
    }
    func publish(_ draft: GHPlan) {
        plan = nil
        start("正在写入 GitHub…") {
            let receipt = try await self.api().publish(draft)
            self.receipts = [receipt]
            self.note = draft.pr ? "已创建合并请求，等待上游审核。" : "已推送至 "+draft.target.personal.full_name
        }
    }
    func publishKit(_ input: [HubKind:[String:String]]) {
        kit = nil
        start("正在建立两个公开仓库…") {
            let api = try self.api()
            self.receipts = []
            for kind in [HubKind.nodes,.app] {
                guard let files = input[kind] else { throw ZError("缺少 "+kind.rawValue) }
                self.note = "正在初始化 "+kind.upstream
                let receipt = try await api.bootstrap(kind,files:files)
                self.receipts.append(receipt)
            }
            await self.prepare(api)
        }
    }
    func loadPulls(_ kind: HubKind) {
        guard let repo = remotes[kind] else { return }
        pulls = []
        start("正在读取合并请求…") {
            self.pulls = try await self.api().requests(repo)
            self.note = "查到 \(self.pulls.count) 个打开的请求。"
        }
    }
    func merge(_ pull: GHPull,into remote: GHRemote) {
        start("正在复核并合并…") {
            let result = try await self.api().merge(pull,into:remote)
            self.receipts = [result];self.pulls.removeAll { $0.id == pull.id }
            self.note = "已合并至 "+remote.kind.upstream
        }
    }
}
