import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// 默认禁止跨地址重定向。令牌只随 api.github.com 的请求发送。
private final class GitHubSession: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = GitHubSession()
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 45
        return URLSession(configuration:config,delegate:self,delegateQueue:nil)
    }()
    func urlSession(_ session: URLSession,task: URLSessionTask,willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,completionHandler: @escaping (URLRequest?)->Void) { completionHandler(nil) }
    func run(_ request: URLRequest) async throws -> (Int,Data) {
        let (data,res) = try await session.data(for:request)
        return ((res as? HTTPURLResponse)?.statusCode ?? 0,data)
    }
}
typealias GHTransport = (URLRequest) async throws -> (Int,Data)
func gitHubRequest(_ request: URLRequest) async throws -> (Int,Data) { try await GitHubSession.shared.run(request) }

struct GitHubLogin {
    struct Device: Decodable {
        let device_code,user_code,verification_uri: String
        let expires_in,interval: Int
        var verificationURL: URL { URL(string:"https://github.com/login/device")! }
    }
    struct Access: Decodable {
        let access_token,scope,error: String?
    }
    let client: String
    var send: GHTransport = gitHubRequest
    var pause: (UInt64) async throws -> Void = { try await Task.sleep(nanoseconds:$0*1_000_000_000) }
    private func post<T:Decodable>(_ path: String,_ fields: [String:String]) async throws -> T {
        guard GitHubConfig.validClient(client) else { throw ZError("请填写 GitHub OAuth App 的公开 Client ID。") }
        var request = URLRequest(url:URL(string:"https://github.com/login/"+path)!)
        var parameters = fields;parameters["client_id"] = client
        request.httpMethod = "POST"
        request.httpBody = Data(PlanAPI.form(parameters).utf8)
        request.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type")
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        request.setValue("Zhimai-iPad",forHTTPHeaderField:"User-Agent")
        let (code,data) = try await send(request)
        guard code == 200,let value = try? JSONDecoder().decode(T.self,from:data) else {
            throw ZError("未能启动 GitHub 授权。请核实 Client ID，并在 OAuth App 中开启 Device Flow。")
        }
        return value
    }
    func begin() async throws -> Device {
        let d: Device = try await post("device/code",["scope":"public_repo"])
        guard d.verification_uri == d.verificationURL.absoluteString, !d.user_code.isEmpty,!d.device_code.isEmpty,
              (1...3600).contains(d.expires_in),(1...300).contains(d.interval) else {
            throw ZError("GitHub 授权页面或有效期异常。")
        }
        return d
    }
    func finish(_ device: Device) async throws -> String {
        let end = Date().addingTimeInterval(TimeInterval(device.expires_in))
        var wait = UInt64(device.interval)
        while Date() < end {
            try await pause(wait)
            try Task.checkCancellation()
            if Date() >= end { break }
            let result: Access = try await post("oauth/access_token",[
                "device_code":device.device_code,"grant_type":"urn:ietf:params:oauth:grant-type:device_code"])
            if let token = result.access_token,!token.isEmpty {
                let scopes = (result.scope ?? "").split { $0 == "," || $0 == " " }.map(String.init)
                guard scopes.contains("public_repo") || scopes.contains("repo") else { throw ZError("没有公开仓库权限。") }
                return token
            }
            switch result.error {
            case "authorization_pending":continue
            case "slow_down":wait += 5
            case "access_denied":throw ZError("已取消 GitHub 授权。")
            case "expired_token":throw ZError("设备代码已过期，请重新登录。")
            default:throw ZError("GitHub 未完成授权，请检查设备授权配置。")
            }
        }
        throw ZError("GitHub 授权超时，请重新登录。")
    }
}
