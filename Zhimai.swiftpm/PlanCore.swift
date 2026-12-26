import Foundation

enum PlanAPI {
    static let host = "https://auth.openai.com"
    static let resource = "https://api.openai.com/v1"
    static let firstClient = "dynamic_agent_client"
    static let scopes = "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct"
    static func form(_ pairs: [String:String]) -> String {
        let allowed = CharacterSet(charactersIn:"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return pairs.keys.sorted().map { key in
            key+"="+(pairs[key]?.addingPercentEncoding(withAllowedCharacters:allowed) ?? "")
        }.joined(separator:"&")
    }
    static func error(_ body: String, _ code: Int = 0) -> ZError {
        if body.contains("subscription_sharing_usage_limit_exceeded") || code == 429 { return ZError("当前用量或请求频率已达上限。请查看 ChatGPT 用量，稍后再试。") }
        if body.contains("subscription_sharing_usage_unavailable") || code == 403 { return ZError("此账号或工作区当前无法使用套餐授权，请在 ChatGPT 检查权限。") }
        if code == 401 || body.contains("invalid_grant") { return ZError("本次登录已失效，请重新登录。") }
        return ZError("未完成官方请求\(code > 0 ? "（HTTP \(code)）" : "")。可改用复制提示词。")
    }
    static func decode64(_ part: String) -> Data? {
        let s = part.replacingOccurrences(of:"-",with:"+").replacingOccurrences(of:"_",with:"/")
        return Data(base64Encoded:s+String(repeating:"=",count:(4-s.count%4)%4))
    }
    // Only accept a local HTTP GET bound to the current attempt.
    static func callback(_ request: String, port: UInt16, state: String) -> [String:String]? {
        let lines = request.components(separatedBy:"\r\n")
        guard let fields = lines.first?.split(separator:" "), fields.count == 3, fields[0] == "GET",
              fields[1].hasPrefix("/auth/callback?"),
              lines.contains(where:{ $0.lowercased() == "host: 127.0.0.1:\(port)" }),
              let items = URLComponents(string:String(fields[1]))?.queryItems else { return nil }
        var values = [String:String]()
        for item in items {
            guard values[item.name] == nil else { return nil }
            values[item.name] = item.value ?? ""
        }
        return values["state"] == state ? values : nil
    }
    static func exchange(_ values: [String:String], saved: String?) throws -> (String,String) {
        if values["error"] != nil { throw ZError("未获得授权。你可以继续使用离线功能。") }
        let client = values["client_id"] ?? saved ?? ""
        guard !client.isEmpty, client != firstClient, saved == nil || saved == client,
              let code = values["code"], !code.isEmpty else { throw ZError("回调中的账号注册信息不匹配，请重新登录。") }
        return (client,code)
    }
}

struct ModelChoice: Decodable, Identifiable {
    let slug, display_name: String
    let visibility: String?
    var id: String { slug }
}
struct StreamText {
    var partial = ""
    mutating func event(_ line: String) throws -> String? {
        guard line.hasPrefix("data:") else { return nil }
        let content = String(line.dropFirst(5)).tidy
        if content == "[DONE]" { throw ZError("响应缺少完成事件。请重试。") }
        guard let object = try JSONSerialization.jsonObject(with:Data(content.utf8)) as? [String:Any],
              let type = object["type"] as? String else { throw ZError("无法读取模型响应。") }
        switch type {
        case "response.output_text.delta":
            partial += object["delta"] as? String ?? ""
            if partial.utf8.count >= 200000 { throw ZError("回复太长，请缩小问题范围。") }
        case "response.completed":
            let result = object["response"] as? [String:Any]
            if let status = result?["status"] as? String, status != "completed" { throw PlanAPI.error(content) }
            var full = ""
            for element in result?["output"] as? [[String:Any]] ?? [] {
                for block in element["content"] as? [[String:Any]] ?? [] {
                    if block["type"] as? String == "output_text" { full += block["text"] as? String ?? "" }
                }
            }
            let text = full.isEmpty ? partial : full
            guard !text.tidy.isEmpty else { throw ZError("本次没有可用的草稿。") }
            return text
        case "error","response.failed","response.incomplete": throw PlanAPI.error(content)
        default: break
        }
        return nil
    }
}
