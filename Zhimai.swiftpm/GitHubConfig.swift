import Foundation

enum GitHubConfig {
    // Zhimai iPad by icyamire 的公开 Client ID。切勿在源码中放入 Client Secret 或访问令牌。
    static let clientID = "Ov23liCdAZ27tDyaoaur"
    static let owner = "icyamire"
    static let ownerID = 235409816
    static let graphPath = "Library/Graph.md"
    static let packagePath = "Zhimai.swiftpm/"
    static let registration = "https://github.com/settings/applications/new"
    static func validClient(_ value: String) -> Bool {
        let s = value.tidy
        return (10...32).contains(s.utf8.count) && s.utf8.allSatisfy { b in
            (48...57).contains(b) || (65...90).contains(b) || (97...122).contains(b)
        }
    }
}

enum HubKind: String, CaseIterable, Hashable {
    case app = "Zhimai", nodes = "Zhimai-Nodes"
    var upstream: String { GitHubConfig.owner+"/"+rawValue }
    var title: String { self == .nodes ? "知识库" : "软件" }
    var url: URL { URL(string:"https://github.com/"+upstream)! }
    var detail: String {
        self == .nodes ? "知脉 · Markdown 课程、例题、论文、逻辑链和透传层" : "知脉 · iPad 原生 SwiftUI 可计算知识图谱"
    }
}
struct GHUser: Decodable, Equatable {
    let login: String
    let id: Int
    var maintainer: Bool { id == GitHubConfig.ownerID && login.key == GitHubConfig.owner.key }
}
struct GHRepo: Decodable, Equatable {
    struct Source: Decodable, Equatable { let id: Int }
    let id: Int
    let owner: GHUser
    let full_name: String
    let default_branch: String
    let fork: Bool
    let parent: Source?
    let source: Source?
    let visibility: String
    var url: URL { URL(string:"https://github.com/"+full_name)! }
    func validate(_ kind: HubKind, user: GHUser, upstream: GHRepo? = nil) throws {
        guard owner.id == user.id,owner.login.key == user.login.key,
              full_name.key == (user.login+"/"+kind.rawValue).key,
              visibility == "public",!default_branch.isEmpty else {
            throw ZError("仓库归属、名称或公开状态异常，已停止。")
        }
        if let upstream {
            guard fork,source?.id == upstream.id || parent?.id == upstream.id else {
                throw ZError("存在同名仓库，但它不是 \(kind.upstream) 的 Fork，已停止写入。")
            }
        } else {
            guard user.maintainer,!fork else { throw ZError("上游身份校验失败。") }
        }
    }
}
struct GHRemote: Equatable {
    let kind: HubKind
    let upstream: GHRepo
    let personal: GHRepo
}
struct GHFailure: LocalizedError {
    let status: Int
    let detail: String
    var errorDescription: String? { "GitHub \(status) · "+detail }
}
