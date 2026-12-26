import SwiftUI
import CryptoKit
import Network
import Security
import SafariServices

struct BrowserPage: Identifiable {
    let id = UUID()
    let url: URL
}
struct AuthorizationBrowser: UIViewControllerRepresentable {
    let page: BrowserPage
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url:page.url)
    }
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
struct Registration: Codable, Identifiable {
    let id: String
    let subject: String
    let label: String
}
private struct OAuthAttempt {
    let state = fresh()
    let nonce = fresh()
    let verifier = (fresh()+fresh()).replacingOccurrences(of:"-",with:"")
    let account: Registration?
    var redirect = ""
    func url(host: String) -> URL? {
        let encoded = Data(SHA256.hash(data:Data(verifier.utf8))).base64EncodedString()
        let challenge = encoded.replacingOccurrences(of:"+",with:"-").replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"")
        var fields = ["client_id":account?.id ?? PlanAPI.firstClient, "redirect_uri":redirect,
                      "response_type":"code", "scope":PlanAPI.scopes, "resource":PlanAPI.resource,
                      "code_challenge":challenge, "code_challenge_method":"S256",
                      "nonce":nonce,"state":state,"ext_agent_host_id":host]
        if account == nil { fields["agent_name_hint"] = "Zhimai" }
        return URL(string:PlanAPI.host+"/api/accounts/authorize?"+PlanAPI.form(fields))
    }
}

private struct Tokens: Decodable {
    let access_token: String
    let id_token, refresh_token, scope, token_type: String?
    let expires_in: Int
}
private struct Credential {
    let account: Registration
    let access: String
    let refresh: String?
    let expires: Date
    init(_ payload: Tokens, account: Registration, previous: Credential? = nil) throws {
        let grants = Set((payload.scope ?? "").split(separator:" ").map(String.init))
        guard (payload.scope == nil && previous != nil) ||
                (grants.contains("chatgpt.tokens.use.direct") && grants.contains("resource.invoke")) else {
            throw ZError("已登录，但未获得 ChatGPT 套餐调用权限。可改用复制提示词。")
        }
        guard !payload.access_token.isEmpty, payload.expires_in > 0,
              (payload.token_type ?? "bearer").lowercased() == "bearer" else { throw ZError("凭据格式无效。") }
        self.account = account
        access = payload.access_token
        refresh = payload.refresh_token ?? previous?.refresh
        expires = Date().addingTimeInterval(Double(payload.expires_in))
    }
}

// 采用系统 Security 驱动的 RS256 验签，不信任未验证的姓名或账号。
private enum Identity {
    static let failure = ZError("无法验证官方登录凭据。请检查日期与网络，重新授权。")
    private static func block(_ type: UInt8, _ data: Data) -> Data {
        let n = data.count
        var result = Data([type])
        if n < 128 { result.append(UInt8(n)) }
        else if n < 256 { result.append(contentsOf:[0x81,UInt8(n)]) }
        else { result.append(contentsOf:[0x82,UInt8(n>>8),UInt8(n & 255)]) }
        result.append(data)
        return result
    }
    private static func positive(_ number: Data) -> Data {
        block(0x02, (number.first ?? 0) >= 128 ? Data([0])+number : number)
    }
    static func verify(_ token: String, client: String, nonce: String, keys: Data) throws -> Registration {
        let parts = token.components(separatedBy:".")
        guard parts.count == 3, let first = PlanAPI.decode64(parts[0]),
              let second = PlanAPI.decode64(parts[1]), let sig = PlanAPI.decode64(parts[2]),
              let head = try JSONSerialization.jsonObject(with:first) as? [String:Any],
              head["alg"] as? String == "RS256", let kid = head["kid"] as? String,
              let jwks = try JSONSerialization.jsonObject(with:keys) as? [String:Any],
              let list = jwks["keys"] as? [[String:Any]] else { throw failure }
        let matches = list.filter { $0["kid"] as? String == kid && $0["kty"] as? String == "RSA" }
        guard matches.count == 1, let entry = matches.first,
              (entry["use"] as? String ?? "sig") == "sig", (entry["alg"] as? String ?? "RS256") == "RS256",
              let n64 = entry["n"] as? String, let e64 = entry["e"] as? String,
              let n = PlanAPI.decode64(n64), let e = PlanAPI.decode64(e64),
              (256...1024).contains(n.count), (1...8).contains(e.count) else { throw failure }
        let der = block(0x30,positive(n)+positive(e))
        let attrs = [kSecAttrKeyType as String:kSecAttrKeyTypeRSA, kSecAttrKeyClass as String:kSecAttrKeyClassPublic]
        let signed = Data((parts[0]+"."+parts[1]).utf8)
        guard let key = SecKeyCreateWithData(der as CFData,attrs as CFDictionary,nil),
              SecKeyVerifySignature(key,.rsaSignatureMessagePKCS1v15SHA256,signed as CFData,sig as CFData,nil),
              let claims = try JSONSerialization.jsonObject(with:second) as? [String:Any] else { throw failure }
        let audience = claims["aud"] as? [String] ?? [claims["aud"] as? String ?? ""]
        let now = Date().timeIntervalSince1970
        guard claims["iss"] as? String == PlanAPI.host, claims["nonce"] as? String == nonce,
              audience.contains(client), (audience.count == 1 || claims["azp"] as? String == client),
              (claims["azp"] as? String ?? client) == client,
              let expiry = claims["exp"] as? Double, expiry > now,
              let issued = claims["iat"] as? Double, issued <= now+120,
              (claims["nbf"] as? Double ?? 0) <= now+120,
              let sub = claims["sub"] as? String, !sub.isEmpty else { throw failure }
        let label = claims["email"] as? String ?? claims["name"] as? String ?? "ChatGPT 用户"
        return Registration(id:client,subject:sub,label:label)
    }
}

@MainActor
final class PlanSession: ObservableObject {
    @Published var browser: BrowserPage?
    @Published private(set) var notice = ""
    @Published private(set) var busy = false
    @Published private(set) var saved: [Registration] = []
    @Published private(set) var active: Registration?
    @Published private(set) var models = [ModelChoice]()
    @Published var model = ""
    private var session = URLSession(configuration:.ephemeral)
    private var auth: Credential?
    private var listener: NWListener?
    private var attempt: OAuthAttempt?
    private var timeout: Task<Void,Never>?
    private let hostID: String
    private let defaults = UserDefaults.standard
    init() {
        let prefs = UserDefaults.standard
        hostID = prefs.string(forKey:"zhimai.host") ?? "urn:uuid:"+fresh()
        prefs.set(hostID,forKey:"zhimai.host")
        if let data = prefs.data(forKey:"zhimai.accounts") {
            saved = (try? JSONDecoder().decode([Registration].self,from:data)) ?? []
        }
    }
    var pending: Bool { attempt != nil }
    func begin(_ account: Registration? = nil) {
        guard !busy,active == nil else { return }
        busy = true; notice = "正在准备本机回调…"
        do {
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = .hostPort(host:"127.0.0.1",port:.any)
            let server = try NWListener(using:params)
            let login = OAuthAttempt(account:account)
            attempt = login; listener = server
            server.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self, self.attempt?.state == login.state else { return }
                    switch state {
                    case .ready:
                        guard let port = self.listener?.port?.rawValue else { self.cancel();return }
                        var ready = login
                        ready.redirect = "http://127.0.0.1:\(port)/auth/callback"
                        guard let url = ready.url(host:self.hostID) else { self.cancel(); return }
                        self.attempt = ready
                        self.notice = "请在官方页面授权，保持本应用在前台。"
                        self.browser = BrowserPage(url:url)
                    case .failed(_), .waiting(_): self.cancel("无法启动回调。请使用复制提示词。")
                    default: break
                    }
                }
            }
            server.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in
                    guard let self, self.attempt?.state == login.state else { connection.cancel();return }
                    connection.start(queue:.main)
                    self.receive(connection,buffer:Data(),state:login.state)
                    DispatchQueue.main.asyncAfter(deadline:.now()+8) { connection.cancel() }
                }
            }
            server.start(queue:.main)
            timeout = Task { [weak self] in
                try? await Task.sleep(nanoseconds:600_000_000_000)
                if !Task.isCancelled { self?.cancel("登录超时。请重试或复制提示词。") }
            }
        } catch { closeListener(); busy = false; notice = "本机监听不可用，请用复制方式建图。" }
    }
    func cancel(_ message: String = "登录已取消。") {
        guard pending else { return }
        closeListener();busy = false;notice = message
    }
    private func closeListener() {
        timeout?.cancel(); timeout = nil; attempt = nil
        listener?.cancel(); listener = nil; browser = nil
    }
    private func receive(_ connection: NWConnection, buffer: Data,state: String) {
        connection.receive(minimumIncompleteLength:1,maximumLength:16384) { [weak self] data,_,finished,error in
            Task { @MainActor in
                guard let self,let pending = self.attempt,pending.state == state,
                      let port = self.listener?.port?.rawValue, let data,error == nil else { connection.cancel();return }
                let bytes = buffer+data
                guard bytes.count <= 32768 else { connection.cancel();return }
                let text = String(decoding:bytes,as:UTF8.self)
                guard text.contains("\r\n\r\n") else {
                    if finished { connection.cancel() }
                    else { self.receive(connection,buffer:bytes,state:state) }
                    return
                }
                guard let values = PlanAPI.callback(text,port:port,state:state) else { connection.cancel();return }
                let http = "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n已收到回调，请返回知脉查看登录结果。"
                connection.send(content:Data(http.utf8), completion:.contentProcessed { _ in connection.cancel() })
                self.closeListener()
                await self.finish(pending,values:values)
            }
        }
    }
    private func request(_ url: URL, form: [String:String]? = nil, bearer: String? = nil) -> URLRequest {
        var request = URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:90)
        if let form {
            request.httpMethod = "POST"
            request.httpBody = Data(PlanAPI.form(form).utf8)
            request.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type")
        }
        if let bearer { request.setValue("Bearer "+bearer,forHTTPHeaderField:"Authorization") }
        return request
    }
    private func fetch(_ request: URLRequest) async throws -> Data {
        let (bytes,response) = try await session.data(for:request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw PlanAPI.error(String(decoding:bytes,as:UTF8.self),code) }
        return bytes
    }
    private func tokens(_ fields: [String:String]) async throws -> Tokens {
        let data = try await fetch(request(URL(string:PlanAPI.host+"/api/accounts/oauth/token")!,form:fields))
        return try JSONDecoder().decode(Tokens.self,from:data)
    }
    private func finish(_ attempt: OAuthAttempt, values: [String:String]) async {
        defer { busy = false }
        notice = "正在验证官方授权…"
        do {
            let (client,code) = try PlanAPI.exchange(values,saved:attempt.account?.id)
            let result = try await tokens(["grant_type":"authorization_code","client_id":client,"code":code,
                                           "code_verifier":attempt.verifier,"redirect_uri":attempt.redirect,"resource":PlanAPI.resource])
            guard let proof = result.id_token else { throw Identity.failure }
            let keys = try await fetch(request(URL(string:PlanAPI.host+"/.well-known/jwks.json")!))
            let account = try Identity.verify(proof,client:client,nonce:attempt.nonce,keys:keys)
            if let old = attempt.account ?? saved.first(where:{ $0.id == client }),old.subject != account.subject { throw Identity.failure }
            saved.removeAll { $0.id == client }
            saved.append(account)
            defaults.set(try JSONEncoder().encode(saved),forKey:"zhimai.accounts")
            let credential = try Credential(result,account:account)
            auth = credential; active = account
            try await catalog()
            notice = "已授权。只有点击生成才发送下方请求。"
        } catch { notice = error.localizedDescription }
    }
    private func access() async throws -> String {
        guard let existing = auth else { throw ZError("请先登录。") }
        if existing.expires.timeIntervalSinceNow > 60 { return existing.access }
        guard let refresh = existing.refresh else { throw ZError("请退出后重新授权。") }
        let payload = try await tokens(["grant_type":"refresh_token","refresh_token":refresh,
                                        "client_id":existing.account.id,"resource":PlanAPI.resource])
        let updated = try Credential(payload,account:existing.account,previous:existing)
        auth = updated
        return updated.access
    }
    private struct Catalog: Decodable { let models: [ModelChoice] }
    private func catalog() async throws {
        let token = try await access()
        let data = try await fetch(request(URL(string:PlanAPI.resource+"/models")!,bearer:token))
        let choices = try JSONDecoder().decode(Catalog.self,from:data).models.filter { $0.visibility == "list" }
        models = choices;model = choices.first?.slug ?? ""
        if choices.isEmpty { throw ZError("当前账号没有可选模型。可尝试复制提示词。") }
    }
    func reload() async {
        guard !busy else { return }
        busy = true;defer { busy = false }
        do { try await catalog(); notice = "已更新可用模型。" } catch { notice = error.localizedDescription }
    }
    func forget(_ account: Registration) {
        guard !busy, active == nil else { return }
        saved.removeAll { $0.id == account.id }
        defaults.set(try? JSONEncoder().encode(saved),forKey:"zhimai.accounts")
    }
    func signOut() async {
        guard !busy, let old = auth else { return }
        busy = true; auth = nil; active = nil; models = []; model = ""
        defer { busy = false }
        notice = "已清除本地令牌。"
        do {
            let discovery = try await fetch(request(URL(string:PlanAPI.host+"/.well-known/openid-configuration")!))
            guard let info = try JSONSerialization.jsonObject(with:discovery) as? [String:Any],
                  let endpoint = info["revocation_endpoint"] as? String,
                  let url = URL(string:endpoint), url.scheme == "https",url.host == "auth.openai.com" else { throw Identity.failure }
            let form = ["token":old.refresh ?? old.access,"client_id":old.account.id,
                        "token_type_hint":old.refresh == nil ? "access_token" : "refresh_token"]
            _ = try await fetch(request(url,form:form))
            notice = "已退出本次会话。"
        } catch { notice = "已清除本地令牌。远端撤销未确认，请在 ChatGPT 中管理授权。" }
    }
    func generate(_ prompt: String) async throws -> String {
        guard !busy, !model.isEmpty, prompt.count < 80000 else { throw ZError("请先选择模型，并将请求控制在 8 万字以内。") }
        busy = true;defer { busy = false }
        let token = try await access()
        var req = request(URL(string:PlanAPI.resource+"/responses")!,bearer:token)
        req.httpMethod = "POST"
        req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        req.setValue("text/event-stream",forHTTPHeaderField:"Accept")
        let input: [[String:String]] = [["role":"user","content":prompt]]
        let body: [String:Any] = ["model":model,"store":false,"stream":true,"input":input]
        req.httpBody = try JSONSerialization.data(withJSONObject:body)
        let (bytes,response) = try await session.bytes(for:req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if !(200..<300).contains(code) {
            var detail = ""
            for try await line in bytes.lines { detail += line; if detail.utf8.count > 16000 { break } }
            throw PlanAPI.error(detail,code)
        }
        var parser = StreamText()
        for try await line in bytes.lines {
            try Task.checkCancellation()
            if let result = try parser.event(line) { return result }
        }
        throw ZError("网络提前断开，已丢弃未完成的响应。")
    }
}
