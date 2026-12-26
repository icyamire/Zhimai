import Foundation

struct PublishFiles {
    static let top = ["LICENSE","NOTICE","README.md","Guide.md","README.txt","CONTRIBUTING.md","SECURITY.md",".gitignore"]
    // 只接受当前产品知道如何处理的文件和目录。
    static func allowed(_ path: String,kind: HubKind,installing: Bool) -> Bool {
        let parts = path.components(separatedBy:"/")
        guard !path.contains("\\"), !parts.contains(".."), !parts.contains("."), !parts.contains(""),
              !path.contains("\n"),!path.contains("\r") else { return false }
        if installing && top.contains(path) { return true }
        guard parts.count == 2, !parts[1].hasPrefix(".") else { return false }
        if kind == .nodes {
            return path == GitHubConfig.graphPath ||
                (installing && parts[0] == "Examples" && ["md","txt","swift"].contains((parts[1] as NSString).pathExtension))
        }
        if installing && parts[0] == "Verification" {
            return parts[1].hasSuffix(".swift") || ["check.sh","README.txt"].contains(parts[1])
        }
        return parts[0] == "Zhimai.swiftpm" && parts[1].hasSuffix(".swift")
    }
    static func validate(_ files: [String:String],kind: HubKind,installing: Bool) throws {
        guard !files.isEmpty else { throw ZError("没有可提交的文本。") }
        let secret = try NSRegularExpression(pattern:#"(?:gh[pours]_[A-Za-z0-9]{24,}|github_pat_[A-Za-z0-9_]{24,}|sk-[a-zA-Z0-9_-]{32,}|-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----)"#)
        for (path,text) in files {
            guard allowed(path,kind:kind,installing:installing),!text.contains("\0") else { throw ZError("已阻止非预期文件 · "+path) }
            if secret.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)) != nil {
                throw ZError("在 \(path) 中发现可能的密钥，已取消上传，请检查。")
            }
        }
    }
    private static func file(_ url: URL) throws -> String {
        let info = try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
        guard info.isRegularFile == true,info.isSymbolicLink != true else { throw ZError("拒绝读取符号链接和特殊文件。") }
        return try String(contentsOf:url,encoding:.utf8)
    }
    static func sources(_ urls: [URL]) throws -> [String:String] {
        var files = [String:String]()
        for url in urls {
            let props = try url.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
            guard props.isSymbolicLink != true else { throw ZError("不支持符号链接。") }
            let children = props.isDirectory == true ? try FileManager.default.contentsOfDirectory(at:url,includingPropertiesForKeys:nil,options:.skipsHiddenFiles) : [url]
            for child in children where child.pathExtension == "swift" {
                let key = GitHubConfig.packagePath+child.lastPathComponent
                guard files[key] == nil else { throw ZError("重复文件名 · "+key) }
                files[key] = try file(child)
            }
        }
        try validate(files,kind:.app,installing:false)
        return files
    }

    // 仅创始人首次发布时读取用户选择的开源包。绝不扫描应用沙盒内的个人知识库。
    static func distribution(_ folder: URL,client: String) throws -> [HubKind:[String:String]] {
        guard GitHubConfig.validClient(client) else { throw ZError("缺少公开 Client ID。") }
        var result = [HubKind:[String:String]]()
        for kind in HubKind.allCases {
            let dir = folder.appendingPathComponent(kind.rawValue)
            let folderInfo = try dir.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
            guard folderInfo.isDirectory == true,folderInfo.isSymbolicLink != true else { throw ZError("请选择包含两个仓库的发布包目录。") }
            var files = [String:String]()
            let names = kind == .app ? ["Zhimai.swiftpm","Verification"] : ["Library","Examples"]
            for filename in top {
                let url = dir.appendingPathComponent(filename)
                if FileManager.default.fileExists(atPath:url.path) { files[filename] = try file(url) }
            }
            for name in names {
                let sub = dir.appendingPathComponent(name)
                let info = try sub.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
                guard info.isDirectory == true,info.isSymbolicLink != true else { throw ZError("发布包目录不完整。") }
                for url in try FileManager.default.contentsOfDirectory(at:sub,includingPropertiesForKeys:nil) {
                    let path = name+"/"+url.lastPathComponent
                    if allowed(path,kind:kind,installing:true) { files[path] = try file(url) }
                }
            }
            guard files["LICENSE"]?.contains("GNU AFFERO GENERAL PUBLIC LICENSE") == true,files["README.md"] != nil else {
                throw ZError("请核对 AGPL 许可和仓库说明。")
            }
            if kind == .app {
                let path = GitHubConfig.packagePath+"GitHubConfig.swift"
                guard let source = files[path],files[GitHubConfig.packagePath+"Package.swift"] != nil else { throw ZError("缺少应用工程。") }
                files[path] = source.replacingOccurrences(of:#"static let clientID = "[A-Za-z0-9]*""#,
                    with:"static let clientID = \""+client+"\"",options:.regularExpression)
            } else {
                guard let graph = files[GitHubConfig.graphPath] else { throw ZError("未找到发布用的图谱。") }
                _ = try LogicDocument.parse(graph,format:.markdown)
            }
            try validate(files,kind:kind,installing:true)
            result[kind] = files
        }
        return result
    }
}
