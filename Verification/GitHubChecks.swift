import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private typealias Dict = [String:Any]
private func encoded(_ value: Any) throws -> Data { try JSONSerialization.data(withJSONObject:value) }
private let owner = GHUser(login:GitHubConfig.owner,id:GitHubConfig.ownerID)
private let guest = GHUser(login:"sample-user",id:123)
private func check(_ condition: Bool,_ message: String) {
    precondition(condition,message)
    print("GitHub OK  "+message)
}
private func denied(_ name: String,_ work: () async throws -> Void) async {
    do { try await work();fatalError(name) } catch { print("GitHub OK  "+name) }
}

private final class GitServer {
    var forks = Set<String>()
    var history = [(String,String,Dict)]()
    var conflict = false
    var changed = false
    var branchChanged = false
    var graph = ""
    var seeded = true
    var initKind = ""
    let root = GitHubConfig.owner
    func repo(_ kind: HubKind,_ fork: Bool) -> Dict {
        let principal = fork ? guest : owner
        let id = kind == .nodes ? 22 : 11
        var data: Dict = ["id":fork ? id+100 : id,"owner":["login":principal.login,"id":principal.id] as Dict,
                         "visibility":"public","default_branch":"main","fork":fork,
                         "full_name":principal.login+"/"+kind.rawValue]
        if fork { data["parent"] = ["id":conflict ? 777 : id] }
        return data
    }
    func pull() -> Dict {
        ["number":4,"title":"贡献测试","state":"open","draft":false,"user":["id":guest.id,"login":guest.login] as Dict,
         "base":["ref":"main","sha":"abc","repo":["id":22]] as Dict,
         "head":["ref":"dev","sha":branchChanged ? "new" : "reviewed","repo":["id":122]] as Dict]
    }
    func send(_ r: URLRequest) async throws -> (Int,Data) {
        guard let url = r.url,url.host == "api.github.com" else { throw ZError("invalid URL") }
        let path = url.path,method = r.httpMethod ?? ""
        let payload = try JSONSerialization.jsonObject(with:r.httpBody ?? Data("{}".utf8)) as! Dict
        history.append((method,path,payload))
        if path == "/user" { return (200,try encoded(["login":guest.login,"id":guest.id] as Dict)) }
        if path == "/user/repos",let name = payload["name"] as? String,let kind = HubKind(rawValue:name) {
            seeded = true;initKind = name
            return (201,try encoded(repo(kind,false)))
        }
        for k in HubKind.allCases {
            let main = "/repos/"+k.upstream
            let fork = "/repos/"+guest.login+"/"+k.rawValue
            if path == main { return seeded ? (200,try encoded(repo(k,false))) : (404,Data()) }
            if path == fork { return forks.contains(k.rawValue) ? (200,try encoded(repo(k,true))) : (404,Data()) }
            if path == main+"/forks" {
                forks.insert(k.rawValue)
                return (202,try encoded(repo(k,true)))
            }
        }
        if path.contains("/git/ref/heads/") {
            let sha = changed ? "changed" : (path.contains(guest.login) ? "private-history" : "upstream")
            return (200,try encoded(["object":["sha":sha]]))
        }
        if path.contains("/git/commits/") { return (200,try encoded(["tree":["sha":"tree0"]])) }
        if path.contains("/git/trees/") {
            let files = [["type":"blob","mode":"100644","path":initKind.isEmpty ? GitHubConfig.graphPath : "README.md","sha":"blob"]]
            return (200,try encoded(["tree":files,"truncated":false] as Dict))
        }
        if path.contains("/git/blobs/") { return (200,try encoded(["content":Data(graph.utf8).base64EncodedString(),"encoding":"base64"])) }
        if path.hasSuffix("/git/trees") { return (201,try encoded(["sha":"tree1"])) }
        if path.hasSuffix("/git/commits") { return (201,try encoded(["sha":"commit1"])) }
        if path.contains("/git/refs") { return (200,try encoded(["object":["sha":"commit1"]])) }
        if path.hasSuffix("/pulls") && method == "GET" { return (200,try encoded([pull()])) }
        if path.hasSuffix("/pulls") || path.hasSuffix("/pulls/4") { return (200,try encoded(pull())) }
        if path.hasSuffix("/pulls/4/merge") { return (200,try encoded(["merged":true])) }
        throw ZError("unexpected route "+path)
    }
}

@main struct GitHubChecks {
    static func main() async throws {
        var issued = 0,delays = [UInt64]()
        let flow = GitHubLogin(client:"OvFakeClient0123",send:{ req in
            let body = String(decoding:req.httpBody!,as:UTF8.self)
            guard req.url?.host == "github.com",!body.contains("client_secret"),req.value(forHTTPHeaderField:"Authorization") == nil else {
                throw ZError("authorization must stay on GitHub")
            }
            if req.url?.path == "/login/device/code" {
                check(body.contains("scope=public_repo"),"public repository scope only")
                return (200,try encoded(["device_code":"test","user_code":"XXXX","verification_uri":"https://github.com/login/device","expires_in":900,"interval":5] as Dict))
            }
            issued += 1
            if issued == 1 { return (200,try encoded(["error":"authorization_pending"])) }
            if issued == 2 { return (200,try encoded(["error":"slow_down"])) }
            return (200,try encoded(["access_token":"mock","scope":"public_repo"]))
        },pause:{ delays.append($0) })
        let device = try await flow.begin()
        let value = try await flow.finish(device)
        check(value == "mock" && delays == [5,5,10],"device flow backoff")
        let service = GitServer()
        let who = try await GitHubAPI.connect(value,send:service.send)
        check(who.user == guest,"account identity")
        let api = GitHubAPI(user:guest,token:value,send:service.send,pause:{})
        let admin = GitHubAPI(user:owner,token:value,send:service.send,pause:{})
        let one = try await api.prepare(.app)
        let two = try await api.prepare(.nodes)
        _ = try await api.prepare(.nodes)
        let maintainer = try await admin.prepare(.nodes)
        check(one.personal.owner.id == guest.id && two.personal.owner.id == guest.id,"both forks owned by contributor")
        check(service.history.filter { $0.1.hasSuffix("/forks") }.count == 2,"idempotent forks")
        check(maintainer.personal.id == maintainer.upstream.id,"owner does not fork")
        service.conflict = true
        await denied("wrong fork rejected") { _ = try await api.prepare(.app) }
        service.conflict = false
        let open = Vertex(kind:.concept,title:"公开节点",root:true)
        let other = Vertex(kind:.paper,title:"只在本机的笔记",body:"personal-123",root:true)
        let local = NetworkGraph(items:[open,other])
        let seed = NetworkGraph(items:[Vertex(kind:.concept,title:"已有资料",root:true)])
        service.graph = try LogicDocument(seed,focus:nil,scope:.library).markdown()
        let guestReader = GHUser(login:"",id:0)
        var rawCalls = 0
        let limited: GHTransport = { req in
            if req.url?.host == "api.github.com" { return (403, Data()) }
            guard req.url?.absoluteString == "https://raw.githubusercontent.com/" + HubKind.nodes.upstream + "/refs/heads/main/Library/Graph.md",
                  req.httpMethod == "GET",req.value(forHTTPHeaderField:"Authorization") == nil else {
                throw ZError("unexpected anonymous request")
            }
            rawCalls += 1
            return (200,Data(service.graph.utf8))
        }
        let anon = GitHubAPI(user:guestReader,token:"",send:limited)
        let publicDoc = try await anon.downloadOfficialGraph()
        check(publicDoc.nodes == seed.items && rawCalls == 1,"public Markdown fallback on anonymous rate limit")
        await denied("authenticated requests never fall back to unauthenticated content") {
            _ = try await GitHubAPI(user:guest,token:value,send:limited).downloadOfficialGraph()
        }
        check(rawCalls == 1,"no token sent to raw file host")
        let savedGraph = service.graph
        service.graph = "this is not a graph"
        await denied("bad public Markdown rejected") { _ = try await anon.downloadOfficialGraph() }
        service.graph = savedGraph
        let contribution = try await api.planNodes(two,local:local,selection:open.id,pr:true,title:"提交单个节点")
        let content = contribution.files[GitHubConfig.graphPath]!
        check(!content.contains("personal-123") && content.contains("公开节点") && content.contains("已有资料"),"no unrelated local notes in selected PR")
        _ = try await api.publish(contribution)
        let commit = service.history.last { $0.1.hasSuffix("/git/commits") }!
        check(commit.2["parents"] as? [String] == ["upstream"],"PR starts at upstream revision")
        check(service.history.contains { $0.1 == "/repos/"+HubKind.nodes.upstream+"/pulls" && $0.0 == "POST" },"node PR targets nodes repository")
        check(!service.history.contains { $0.0 == "PATCH" },"no default branch moved by PR")
        let full = try await api.planNodes(two,local:local,selection:nil,pr:false,title:"全库")
        check(full.files[GitHubConfig.graphPath]!.contains("personal-123"),"full graph contains all current nodes")
        service.changed = true
        let writes = service.history.filter { $0.0 != "GET" }.count
        await denied("stale head prevented") { _ = try await api.publish(full) }
        check(writes == service.history.filter { $0.0 != "GET" }.count,"no write on stale plan")
        service.changed = false
        _ = try await api.publish(full)
        let move = service.history.last!
        check(move.0 == "PATCH" && move.1.contains(guest.login+"/Zhimai-Nodes/") && move.2["force"] as? Bool == false,"non-forced user push")
        let src = [GitHubConfig.packagePath+"NewView.swift":"import SwiftUI"]
        let code = try await api.planCode(one,files:src,pr:true,title:"代码")
        _ = try await api.publish(code)
        check(service.history.last!.1 == "/repos/"+HubKind.app.upstream+"/pulls","code PR targets software")
        await denied("outside path blocked") { _ = try await api.planCode(one,files:["../Secrets":"x"],pr:true,title:"bad") }
        await denied("credential patterns rejected") {
            try PublishFiles.validate(["Zhimai.swiftpm/Bad.swift":"ghp_"+String(repeating:"a",count:30)],kind:.app,installing:false)
        }
        let requests = try await admin.requests(maintainer)
        let request = requests[0]
        await denied("guest cannot merge") { _ = try await api.merge(request,into:two) }
        service.branchChanged = true
        await denied("stale PR cannot merge") { _ = try await admin.merge(request,into:maintainer) }
        service.branchChanged = false
        _ = try await admin.merge(request,into:maintainer)
        check(service.history.last!.0 == "PUT" && service.history.last!.2["sha"] as? String == "reviewed","reviewed SHA pinned for merge")
        await denied("only owner can initialize") { _ = try await api.bootstrap(.nodes,files:[:]) }
        if let path = ProcessInfo.processInfo.environment["ZHIMAI_KIT"] {
            let kit = try PublishFiles.distribution(URL(fileURLWithPath:path),client:"OvFakeClient0123")
            check(kit[.app]?["Zhimai.swiftpm/GitHubConfig.swift"]?.contains("OvFakeClient0123") == true,"inject public ID into first release")
            check(kit[.nodes]?[GitHubConfig.graphPath] != nil && kit[.app]?[GitHubConfig.graphPath] == nil,"separate release directories")
            for kind in HubKind.allCases {
                service.seeded = false
                _ = try await admin.bootstrap(kind,files:kit[kind]!)
                check(service.initKind == kind.rawValue,"initialize "+kind.rawValue)
            }
        }
    }
}
