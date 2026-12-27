import Foundation

// 每个版本的正文是可以直接打开的 Markdown。索引只记载历史关系、排列和个性化选项。
struct MarkdownStore {
    private struct Entry: Codable {
        let id: String
        let file: UUID
        let parent: String?
        let created: Date
        let note: String
        let order: [String]
        let rules: Rules
    }
    private struct Index: Codable {
        var current: String
        var entries: [Entry]
    }
    let directory: URL
    private var indexURL: URL { directory.appendingPathComponent("history.json") }
    var exists: Bool { FileManager.default.fileExists(atPath:indexURL.path) }
    private func snapshot(_ file: UUID) -> URL { directory.appendingPathComponent(file.uuidString+".md") }
    private func index() throws -> Index {
        let index = try JSONDecoder().decode(Index.self,from:Data(contentsOf:indexURL))
        guard (1...40).contains(index.entries.count),
              index.entries.map(\.id).unique.count == index.entries.count,
              Set(index.entries.map(\.file)).count == index.entries.count else { throw ZError("版本索引无效。") }
        return index
    }
    func read() throws -> Timeline {
        let index = try self.index()
        var book = Timeline(graph:NetworkGraph())
        book.history = [];book.current = index.current
        for entry in index.entries {
            let md = try String(contentsOf:snapshot(entry.file),encoding:.utf8)
            let doc = try LogicDocument.parse(md,format:.markdown,strict:false)
            let map = doc.lookup
            let restored = entry.order.compactMap { map[$0] }
            guard doc.external.isEmpty,restored.count == map.count,restored.count == entry.order.count else {
                throw ZError("版本内容与索引不一致，原始 Markdown 仍保留在本机。")
            }
            let graph = NetworkGraph(items:restored,rules:entry.rules)
            book.history.append(Revision(id:entry.id,parent:entry.parent,created:entry.created,note:entry.note,graph:graph))
        }
        try book.validate()
        return book
    }
    func write(_ book: Timeline) throws {
        let fm = FileManager.default
        try fm.createDirectory(at:directory,withIntermediateDirectories:true)
        let old = exists ? try index().entries : []
        let files = Dictionary(uniqueKeysWithValues:old.map { ($0.id,$0.file) })
        var list = [Entry](),size = 0,staged = [URL]()
        do {
            for revision in book.history {
                let file = files[revision.id] ?? UUID()
                let url = snapshot(file)
                if files[revision.id] == nil || !fm.fileExists(atPath:url.path) {
                    let doc = try LogicDocument(revision.graph,focus:nil,scope:.library)
                    let text = doc.markdown()
                    let back = try LogicDocument.parse(text,format:.markdown,strict:false)
                    guard back.nodes == doc.nodes,back.external.isEmpty else { throw ZError("无法无损写入 Markdown，请检查节点中的控制字符。") }
                    try Data(text.utf8).write(to:url,options:[.atomic,.completeFileProtection])
                    staged.append(url)
                }
                size += try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
                if size > 160_000_000 { throw ZError("历史超过 160 MB。请先备份，再压缩历史。") }
                list.append(Entry(id:revision.id,file:file,parent:revision.parent,created:revision.created,
                                  note:revision.note,order:revision.graph.items.map(\.id),rules:revision.graph.rules))
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]
            try encoder.encode(Index(current:book.current,entries:list)).write(to:indexURL,options:[.atomic,.completeFileProtection])
        } catch {
            for url in staged { try? fm.removeItem(at:url) }
            throw error
        }
        let live = Set(list.map(\.file))
        for entry in old where !live.contains(entry.file) { try? fm.removeItem(at:snapshot(entry.file)) }
    }
}

// 与 SwiftUI 分离，首次创建、旧版迁移、恢复与正常重启走同一条读取路径。
struct LibraryStartup {
    let disk: MarkdownStore
    let book: Timeline
    let warning: String

    static func open(at folder: URL) throws -> LibraryStartup {
        let manager = FileManager.default
        let old = folder.appendingPathComponent("Library-v1.json")
        let disk = MarkdownStore(directory: folder.appendingPathComponent("Notes", isDirectory: true))
        let blank = Timeline(graph: NetworkGraph(), note: "空白知识库")
        do {
            if disk.exists {
                return LibraryStartup(disk: disk, book: try disk.read(), warning: "")
            }
            let book: Timeline
            if manager.fileExists(atPath: old.path) {
                book = try JSONDecoder().decode(Timeline.self, from: Data(contentsOf: old))
                try book.validate()
            } else {
                book = blank
            }
            try disk.write(book)
            return LibraryStartup(disk: disk, book: book, warning: "")
        } catch {
            // 无法建立新目录时让界面提供重试，绝不把未落盘的结果当作已保存。
            guard disk.exists || manager.fileExists(atPath: old.path) else { throw error }
            let recovery = MarkdownStore(directory: folder.appendingPathComponent("Recovery-" + fresh(), isDirectory: true))
            let notice = "原始文件已保留。当前使用独立恢复目录，退出前请导出备份。原因：" + error.localizedDescription
            try recovery.write(blank)
            return LibraryStartup(disk: recovery, book: blank, warning: notice)
        }
    }
}
