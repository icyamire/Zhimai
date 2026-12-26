import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct GHBase: Equatable {
    let head: String
    let tree: String
    let files: [String:String]
}
struct GHPlan {
    let target: GHRemote
    let base: GHBase
    let files: [String:String]
    let title: String
    let pr: Bool
    let detail: String
    var repo: GHRepo { pr ? target.upstream : target.personal }
    var bytes: Int { files.values.reduce(0) { $0+$1.utf8.count } }
}
struct GHReceipt {
    let label: String
    let url: URL
}
struct GHPull: Decodable,Identifiable {
    struct Side: Decodable {
        struct Repo: Decodable { let id: Int }
        let ref,sha: String
        let repo: Repo?
    }
    let number: Int
    let title: String
    let head,base: Side
    let user: GHUser
    let draft: Bool?
    let state: String
    var id: Int { number }
}
struct GitHubAPI {
    let user: GHUser
    private let token: String
    private let send: GHTransport
    private let pause: () async throws -> Void
    private static let owner = GHUser(login:GitHubConfig.owner,id:GitHubConfig.ownerID)
    private struct Object: Decodable { let sha: String }
    private struct Ref: Decodable { let object: Object }
    private struct Commit: Decodable { let tree: Object }
    private struct Tree: Decodable {
        struct Item: Decodable { let path,sha,type,mode: String }
        let tree: [Item]
        let truncated: Bool
    }
    private struct Blob: Decodable { let content,encoding: String }
    private struct Merged: Decodable { let merged: Bool }

    init(user: GHUser,token: String,send: @escaping GHTransport = gitHubRequest,
         pause: @escaping () async throws -> Void = { try await Task.sleep(nanoseconds:2_000_000_000) }) {
        self.user = user;self.token = token;self.send = send;self.pause = pause
    }
    static func connect(_ token: String,send: @escaping GHTransport = gitHubRequest) async throws -> GitHubAPI {
        let provisional = GitHubAPI(user:GHUser(login:"",id:0),token:token,send:send)
        let user: GHUser = try await provisional.call("/user")
        guard !user.login.isEmpty, user.id > 0 else { throw ZError("GitHub 账号信息不完整。") }
        return GitHubAPI(user:user,token:token,send:send)
    }
    static func publicReader() -> GitHubAPI { GitHubAPI(user:GHUser(login:"",id:0),token:"") }
    private func call<T:Decodable>(_ path: String,_ method: String = "GET",_ data: [String:Any]? = nil) async throws -> T {
        try Task.checkCancellation()
        guard path.first == "/",let url = URL(string:"https://api.github.com"+path),
              url.host == "api.github.com",method == "GET" || !token.isEmpty else { throw ZError("GitHub 请求无效。") }
        var req = URLRequest(url:url)
        req.httpMethod = method
        if !token.isEmpty { req.setValue("Bearer "+token,forHTTPHeaderField:"Authorization") }
        req.setValue("application/vnd.github+json",forHTTPHeaderField:"Accept")
        req.setValue("Zhimai-iPad",forHTTPHeaderField:"User-Agent")
        if let data {
            req.setValue("application/json",forHTTPHeaderField:"Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject:data)
        }
        let (status,body) = try await send(req)
        guard (200..<300).contains(status) else {
            let reason: String
            switch status {
            case 401:reason = "登录已失效，请退出后重新授权。"
            case 403,429:reason = "权限、分支保护或访问频率限制，未强制覆盖。"
            case 404:reason = "目标不可访问或尚未初始化。"
            case 409,422:reason = "版本冲突、请求已存在或没有差异。请到仓库核对并刷新。"
            case 405:reason = "暂不能合并，请检查 PR 的审核、测试与冲突。"
            default:reason = "请求没有完成。请先到 GitHub 确认远端状态。"
            }
            throw GHFailure(status:status,detail:reason)
        }
        guard let decoded = try? JSONDecoder().decode(T.self,from:body) else { throw ZError("无法读取 GitHub 返回值。操作可能已完成，请刷新后核对。") }
        return decoded
    }
    private func repo(_ name: String) async throws -> GHRepo { try await call("/repos/"+name) }
    private func lookup(_ name: String) async throws -> GHRepo? {
        do { return try await repo(name) }
        catch let e as GHFailure where e.status == 404 { return nil }
    }
    func official(_ kind: HubKind) async throws -> GHRepo {
        let server = try await repo(kind.upstream)
        try server.validate(kind,user:Self.owner)
        return server
    }
    func prepare(_ kind: HubKind) async throws -> GHRemote {
        guard user.id > 0 else { throw ZError("请先登录 GitHub。") }
        let original = try await official(kind)
        if user.maintainer { return GHRemote(kind:kind,upstream:original,personal:original) }
        let target = user.login+"/"+kind.rawValue
        if let fork = try await lookup(target) {
            try fork.validate(kind,user:user,upstream:original)
            return GHRemote(kind:kind,upstream:original,personal:fork)
        }
        // GitHub 异步分叉，只有重新读取到正确的上游 ID 才视为就绪。
        let _: GHRepo = try await call("/repos/\(kind.upstream)/forks","POST",["default_branch_only":true])
        for _ in 0..<15 {
            try await pause()
            if let fork = try await lookup(target) {
                try fork.validate(kind,user:user,upstream:original)
                return GHRemote(kind:kind,upstream:original,personal:fork)
            }
        }
        throw ZError("GitHub 正在准备 \(target)，请稍后点“重新检查”。")
    }
    private func head(_ r: GHRepo) async throws -> String {
        let branch = r.default_branch.addingPercentEncoding(withAllowedCharacters:.urlPathAllowed) ?? ""
        let ref: Ref = try await call("/repos/\(r.full_name)/git/ref/heads/"+branch)
        return ref.object.sha
    }
    func snapshot(_ r: GHRepo) async throws -> GHBase {
        let key = try await head(r)
        let commit: Commit = try await call("/repos/\(r.full_name)/git/commits/"+key)
        let listing: Tree = try await call("/repos/\(r.full_name)/git/trees/\(commit.tree.sha)?recursive=1")
        guard !listing.truncated else { throw ZError("GitHub 返回的目录不完整，已停止。") }
        var files = [String:String]()
        for item in listing.tree where item.type == "blob" && ["100644","100755"].contains(item.mode) {
            files[item.path] = item.sha
        }
        return GHBase(head:key,tree:commit.tree.sha,files:files)
    }
    func read(_ r: GHRepo, _ sha: String) async throws -> String {
        let value: Blob = try await call("/repos/\(r.full_name)/git/blobs/"+sha)
        guard value.encoding == "base64",let bytes = Data(base64Encoded:value.content,options:.ignoreUnknownCharacters),
              let text = String(data:bytes,encoding:.utf8) else { throw ZError("仓库文件不是有效的 UTF-8 文本。") }
        return text
    }
    func graph(_ r: GHRepo,at base: GHBase) async throws -> LogicDocument {
        guard let sha = base.files[GitHubConfig.graphPath] else { throw ZError("此仓库缺少 Library/Graph.md。") }
        let text = try await read(r,sha)
        return try Self.checkedGraph(text)
    }
    private static func checkedGraph(_ text: String) throws -> LogicDocument {
        let doc = try LogicDocument.parse(text,format:.markdown)
        guard doc.external.isEmpty else { throw ZError("远端全库有缺失的节点。") }
        return doc
    }
    func download(_ r: GHRepo) async throws -> LogicDocument {
        let base = try await snapshot(r)
        return try await graph(r,at:base)
    }
    func downloadOfficialGraph() async throws -> LogicDocument {
        do {
            let origin = try await official(.nodes)
            return try await download(origin)
        } catch let failure as GHFailure where token.isEmpty && [403,429].contains(failure.status) {
            // 匿名 API 请求可能受共享网络的频率限制。备用路径只读取固定上游的公开文本。
            try Task.checkCancellation()
            let location = "https://raw.githubusercontent.com/" + HubKind.nodes.upstream +
                "/refs/heads/main/" + GitHubConfig.graphPath
            guard let url = URL(string:location), url.host == "raw.githubusercontent.com" else {
                throw ZError("公开图谱地址无效。")
            }
            var request = URLRequest(url:url)
            request.setValue("Zhimai-iPad",forHTTPHeaderField:"User-Agent")
            guard let (code,data) = try? await send(request), code == 200,
                  let text = String(data:data,encoding:.utf8) else {
                throw ZError("暂时无法读取公开课程。可登录后重试，或从文件导入 Zhimai-Nodes/Library/Graph.md。")
            }
            return try Self.checkedGraph(text)
        }
    }

    func planNodes(_ remote: GHRemote,local: NetworkGraph,selection: String?,pr: Bool,title: String) async throws -> GHPlan {
        guard remote.kind == .nodes,!local.items.isEmpty else { throw ZError("当前知识库为空。") }
        let server = pr ? remote.upstream : remote.personal
        let base = try await snapshot(server)
        let old = try await graph(server,at:base)
        let original = NetworkGraph(items:old.nodes)
        let publish: LogicDocument
        let detail: String
        if let key = selection,pr {
            let portion = try LogicDocument(local,focus:key,scope:.branch)
            let merged = try portion.merge(into:original,update:true)
            publish = try LogicDocument(merged.graph,focus:nil,scope:.library)
            detail = "选区 \(portion.nodes.count) 个节点，外部引用 \(portion.external.count) 个。仅把选区合入上游副本，其余个人笔记不上传。"
        } else {
            publish = try LogicDocument(local,focus:nil,scope:.library)
            let removed = Set(old.nodes.map(\.id)).subtracting(local.items.map(\.id)).count
            detail = "全部 \(publish.nodes.count) 个节点，含题目、答案和论文原文。将替换当前图谱，远端有 \(removed) 个编号不在本地。"
        }
        let output = publish.markdown()
        guard output != old.markdown() else { throw ZError("与目标版本一致，没有需要提交的更改。") }
        let again = try LogicDocument.parse(output,format:.markdown)
        guard again.nodes == publish.nodes else { throw ZError("Markdown 未能无损往返，未上传。") }
        return GHPlan(target:remote,base:base,files:[GitHubConfig.graphPath:output],title:title,pr:pr,detail:detail)
    }
    func planCode(_ remote: GHRemote,files: [String:String],pr: Bool,title: String,
                  expected: String? = nil) async throws -> GHPlan {
        guard remote.kind == .app,!files.isEmpty else { throw ZError("请先选择源文件。") }
        let server = pr ? remote.upstream : remote.personal
        let base = try await snapshot(server)
        if let expected,base.head != expected { throw ZError("打开编辑器后远端已有更新，请先核对新版本。") }
        try PublishFiles.validate(files,kind:.app,installing:false)
        return GHPlan(target:remote,base:base,files:files,title:title,pr:pr,
                      detail:"只提交列出的 Swift 源文件，未选择的文件保留。请逐项检查源码和公开配置。")
    }

    private func commit(_ files: [String:String],title: String,base: GHBase,repo: GHRepo) async throws -> String {
        let entries = files.keys.sorted().map { path in
            ["path":path,"mode":(path == "Verification/check.sh" ? "100755" : "100644"),
             "type":"blob","content":files[path] ?? ""]
        }
        let tree: Object = try await call("/repos/\(repo.full_name)/git/trees","POST",["base_tree":base.tree,"tree":entries])
        guard tree.sha != base.tree else { throw ZError("文件内容相同，没有产生新的提交。") }
        let gitUser = ["name":user.login,"email":"\(user.id)+\(user.login)@users.noreply.github.com"]
        let change: Object = try await call("/repos/\(repo.full_name)/git/commits","POST",
            ["message":title,"tree":tree.sha,"parents":[base.head],"author":gitUser,"committer":gitUser])
        return change.sha
    }
    private func advance(_ repo: GHRepo,to sha: String,base: GHBase) async throws {
        guard try await head(repo) == base.head else { throw ZError("目标已更新，请重新预览，没有移动默认分支。") }
        let branch = repo.default_branch.addingPercentEncoding(withAllowedCharacters:.urlPathAllowed) ?? ""
        let ref: Ref = try await call("/repos/\(repo.full_name)/git/refs/heads/"+branch,"PATCH",["sha":sha,"force":false])
        guard ref.object.sha == sha else { throw ZError("请在 GitHub 核实分支状态。") }
    }
    func publish(_ plan: GHPlan) async throws -> GHReceipt {
        let personal = plan.target.personal, upstream = plan.target.upstream, kind = plan.target.kind
        guard !plan.title.tidy.isEmpty,plan.title.count <= 140 else { throw ZError("请填写 1 至 140 字的提交标题。") }
        try PublishFiles.validate(plan.files,kind:kind,installing:false)
        let now = try await official(kind)
        let own = user.maintainer ? now : try await repo(personal.full_name)
        try own.validate(kind,user:user,upstream:user.maintainer ? nil : now)
        guard now.id == upstream.id, own.id == personal.id, now.default_branch == upstream.default_branch,
              own.default_branch == personal.default_branch,try await head(plan.repo) == plan.base.head else {
            throw ZError("预览后仓库或分支已变更，请重新预览。")
        }
        let sha = try await commit(plan.files,title:plan.title,base:plan.base,repo:personal)
        if !plan.pr {
            try await advance(personal,to:sha,base:plan.base)
            return GHReceipt(label:"查看提交",url:personal.url.appendingPathComponent("commit/"+sha))
        }
        let branch = "zhimai/"+fresh()
        let _: Ref = try await call("/repos/\(personal.full_name)/git/refs","POST",["ref":"refs/heads/"+branch,"sha":sha])
        do {
            let pull: GHPull = try await call("/repos/\(kind.upstream)/pulls","POST",
                ["title":plan.title,"body":"通过知脉提交 · "+kind.title+"\n\n基于 "+String(plan.base.head.prefix(12))+"，请维护者审核。",
                 "head":user.login+":"+branch,"base":upstream.default_branch,"maintainer_can_modify":false])
            return GHReceipt(label:"查看合并请求 #\(pull.number)",url:upstream.url.appendingPathComponent("pull/\(pull.number)"))
        } catch {
            throw ZError("分支已创建于 \(personal.full_name) · \(branch)。PR 状态未确认。请先到 GitHub 查看，避免重复提交。")
        }
    }
    func requests(_ target: GHRemote) async throws -> [GHPull] {
        try await call("/repos/\(target.kind.upstream)/pulls?state=open&per_page=100")
    }
    func merge(_ request: GHPull,into target: GHRemote) async throws -> GHReceipt {
        guard user.maintainer,request.draft != true,request.state == "open",
              request.base.repo?.id == target.upstream.id,request.base.ref == target.upstream.default_branch,
              !request.head.sha.isEmpty,request.user.id != user.id else { throw ZError("请使用维护者账号审核他人的主分支请求。") }
        let remote = try await official(target.kind)
        guard remote.id == target.upstream.id,remote.default_branch == request.base.ref else { throw ZError("上游仓库或默认分支已变更。") }
        let url = "/repos/\(target.kind.upstream)/pulls/\(request.number)"
        let latest: GHPull = try await call(url)
        guard latest.head.sha == request.head.sha,latest.base.ref == request.base.ref,latest.state == "open",
              latest.draft != true,latest.base.repo?.id == remote.id else { throw ZError("请求有更新，需重新审核。") }
        let merged: Merged = try await call(url+"/merge","PUT",["sha":request.head.sha])
        guard merged.merged else { throw ZError("未完成合并，请查看 GitHub 状态。") }
        return GHReceipt(label:"已合并 #\(request.number)",url:remote.url.appendingPathComponent("pull/\(request.number)"))
    }
}

extension GitHubAPI {
    func bootstrap(_ kind: HubKind,files: [String:String]) async throws -> GHReceipt {
        guard user.maintainer else { throw ZError("只有维护者可以初始化上游。") }
        try PublishFiles.validate(files,kind:kind,installing:true)
        let repository: GHRepo
        if let found = try await lookup(kind.upstream) { repository = found }
        else {
            repository = try await call("/user/repos","POST",["name":kind.rawValue,"description":kind.detail,
                "private":false,"auto_init":true,"allow_auto_merge":false])
        }
        try repository.validate(kind,user:Self.owner)
        var current: GHBase?
        for attempt in 0..<8 {
            do { current = try await snapshot(repository);break }
            catch let failure as GHFailure where [404,409].contains(failure.status) && attempt < 7 { try await pause() }
        }
        guard let base = current else { throw ZError("仓库还在初始化。") }
        let signature = kind == .app ? GitHubConfig.packagePath+"GitHubConfig.swift" : GitHubConfig.graphPath
        if let sha = base.files[signature],try await read(repository,sha) == files[signature],Set(files.keys).isSubset(of:Set(base.files.keys)) {
            return GHReceipt(label:"已有发布内容，保持原样",url:repository.url)
        }
        guard Set(base.files.keys).isSubset(of:["README.md"]),files[signature] != nil else {
            throw ZError("\(kind.upstream) 已有其他内容。首次发布不会覆盖已有仓库。")
        }
        let sha = try await commit(files,title:"发布知脉 3.0 · "+kind.title,base:base,repo:repository)
        try await advance(repository,to:sha,base:base)
        return GHReceipt(label:kind.title+"已发布",url:repository.url)
    }
}
