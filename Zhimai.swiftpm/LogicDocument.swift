import Foundation

enum LogicScope: String, CaseIterable {
    case node = "本节点", branch = "本节点与下层", chain = "所在整链", library = "全库"
}
enum LogicFormat: String, CaseIterable {
    case markdown = "Markdown", outline = "简洁大纲", logic = "逻辑源码", swift = "Swift"
    var readOnly: Bool { self == .swift || self == .outline }
    var suffix: String {
        switch self { case .markdown,.outline: return "md"; case .logic: return "txt"; case .swift: return "swift" }
    }
}
struct ImportPlan {
    let graph: NetworkGraph
    let focus: String
    let created: Int
    let updated: Int
    let unresolved: Int
}
struct LogicDocument {
    let nodes: [Vertex]
    let external: [String:String]
    var roots: [Vertex] { nodes.filter(\.root) }
    var lookup: [String:Vertex] { Dictionary(uniqueKeysWithValues:nodes.map { ($0.id,$0) }) }
    var parents: [String:String] {
        var out = [String:String]()
        for v in nodes { for c in v.children { out[c] = v.id } }
        return out
    }
    init(_ graph: NetworkGraph, focus: String?, scope: LogicScope) throws {
        try graph.validate()
        var order = [Vertex]()
        let map = Dictionary(uniqueKeysWithValues:graph.items.map { ($0.id,$0) })
        if scope == .node {
            guard let key = focus,var v = map[key] else { throw ZError("请选择要导出的节点。") }
            v.root = true;v.children = [];order = [v]
        } else {
            var stack: [String]
            if scope == .library { stack = graph.roots.map(\.id).reversed() }
            else {
                guard let key = focus,map[key] != nil else { throw ZError("请先选择节点。") }
                stack = [scope == .chain ? graph.anchor(key) : key]
            }
            while let id = stack.popLast(),var v = map[id] {
                if order.isEmpty { v.root = true }
                order.append(v);stack.append(contentsOf:v.children.reversed())
            }
        }
        // Markdown 正文以 LF 换行，接受从 Windows 编辑器粘贴的 CRLF。
        nodes = order.map { entry in
            var v = entry
            if v.body.contains("\r\n") { v.body = v.body.replacingOccurrences(of:"\r\n",with:"\n") }
            if v.calc.contains("\r\n") { v.calc = v.calc.replacingOccurrences(of:"\r\n",with:"\n") }
            if v.math.contains("\r\n") { v.math = v.math.replacingOccurrences(of:"\r\n",with:"\n") }
            if v.answer.contains("\r\n") { v.answer = v.answer.replacingOccurrences(of:"\r\n",with:"\n") }
            if v.origin.contains("\r\n") { v.origin = v.origin.replacingOccurrences(of:"\r\n",with:"\n") }
            return v
        }
        let included = Set(order.map(\.id))
        var index = [String:String]()
        for v in order {
            for id in v.links where !included.contains(id) { index[id] = map[id]?.title ?? id }
        }
        external = index
    }
    init(nodes: [Vertex],external: [String:String]) {
        self.nodes = nodes;self.external = external
    }
    func text(_ format: LogicFormat) throws -> String {
        switch format {
        case .markdown: return markdown()
        case .outline: return readingCopy()
        case .logic: return source()
        case .swift: return try SwiftEmitter.render(self)
        }
    }
    // 文件导入默认复制。更新仅限文件中出现的节点，单节点编辑不会删掉原有下层。
    func merge(into base: NetworkGraph, update: Bool) throws -> ImportPlan {
        guard let start = roots.first else { throw ZError("没有可导入的入口。") }
        let existing = Dictionary(uniqueKeysWithValues:base.items.map { ($0.id,$0) })
        let ids = Set(nodes.map(\.id))
        var rename = [String:String]()
        var changed = 0
        for n in nodes where existing[n.id] != nil {
            if update { changed += 1 } else { rename[n.id] = fresh() }
        }
        func mapped(_ id: String) -> String { rename[id] ?? id }
        var target = base
        var missing = 0
        for key in external.keys.sorted() where existing[key] == nil {
            let placeholder = Vertex(id:key,kind:.source,title:external[key] ?? key,
                body:"此文件仅带有该引用的标题。导入带相同编号的来源并选择按编号更新，即可补全。",
                origin:"外部引用",root:true)
            target.items.append(placeholder);missing += 1
        }
        var positions = Dictionary(uniqueKeysWithValues:target.items.enumerated().map { ($0.element.id,$0.offset) })
        let oldParents = Dictionary(uniqueKeysWithValues:base.items.flatMap { n in n.children.map { ($0,n.id) } })
        if update {
            let moved = Set(nodes.filter { !$0.root }.map(\.id))
            for i in target.items.indices where !ids.contains(target.items[i].id) {
                target.items[i].children.removeAll { moved.contains($0) }
            }
        }
        for node in nodes {
            var n = node
            n.id = mapped(node.id)
            n.links = node.links.map(mapped)
            n.children = node.children.map(mapped)
            if let i = positions[n.id] {
                if n.root,let old = oldParents[n.id],!ids.contains(old) { n.root = false }
                let previous = target.items[i].children
                let extras = previous.filter { !ids.contains($0) }
                if !extras.isEmpty {
                    if !n.children.isEmpty && Set(n.children).isSubset(of:Set(previous)) {
                        var ordered = n.children.makeIterator()
                        n.children = previous.compactMap { key in ids.contains(key) ? ordered.next() : key }
                    } else { n.children += extras }
                }
                target.items[i] = n
            } else {
                positions[n.id] = target.items.count;target.items.append(n)
            }
        }
        try target.validate()
        return ImportPlan(graph:target,focus:mapped(start.id),created:nodes.count-changed,updated:changed,unresolved:missing)
    }
    func syntaxCheck() throws {
        for v in nodes {
            for (i,text) in LogicLine.lines(v.calc).enumerated() {
                do { _ = try LogicLine.parse(text) }
                catch { throw ZError("「\(v.title.short)」算式 \(i+1) · "+error.localizedDescription) }
            }
        }
    }
    static func parse(_ text: String,format: LogicFormat,strict: Bool = true) throws -> LogicDocument {
        let raw = text.hasPrefix("\u{feff}") ? String(text.dropFirst()) : text
        guard raw.utf8.count <= 64_000_000 else { throw ZError("文件超过 64 MB，请分链导入。") }
        let value = raw.replacingOccurrences(of:"\r\n",with:"\n")
        let doc: LogicDocument
        switch format {
        case .logic: doc = try readSource(value)
        case .markdown: doc = try readMarkdown(value)
        case .outline: doc = try outline(value)
        case .swift: throw ZError("导出的 Swift 可在外部运行。要重新建图，请选 Markdown 或逻辑源码。")
        }
        if strict { try doc.syntaxCheck() }
        return doc
    }
}

// 两种文本形式共享同一个结构检查器。父节点必须先出现，跨链引用允许向前引用。
struct NodeBuilder {
    var items = [Vertex]()
    var slots = [String:Int]()
    var ext = [String:String]()
    var current: Int { items.count-1 }
    mutating func begin(id: String,kind: Kind,title: String) throws {
        guard slots[id] == nil,!id.isEmpty,items.count < 30000 else { throw ZError("编号缺失、重复或节点超过 30000 个。") }
        slots[id] = items.count
        items.append(Vertex(id:id,kind:kind,title:title,root:true))
    }
    mutating func attach(_ key: String) throws {
        let i = current
        guard let parent = slots[key],parent < i,items[i].root else { throw ZError("上层必须已声明，每个节点只能指定一次上层。") }
        let id = items[i].id
        items[parent].children.append(id);items[i].root = false
    }
    mutating func reference(_ key: String, label: String?) {
        let i = current
        items[i].links.append(key)
        if let title = label { ext[key] = title }
    }
    func finish() throws -> LogicDocument {
        var refs = [String:String]()
        for v in items {
            for key in v.links where slots[key] == nil {
                guard let title = ext[key],!title.tidy.isEmpty else { throw ZError("「\(v.title.short)」引用了未声明的 \(key)。外部引用要写出标题。") }
                refs[key] = title
            }
        }
        let placeholders = refs.map { Vertex(id:$0.key,kind:.source,title:$0.value,root:true) }
        try NetworkGraph(items:items+placeholders).validate()
        var stack = Array(items.filter(\.root).reversed()), order = [Vertex]()
        while let v = stack.popLast() {
            order.append(v)
            for key in v.children.reversed() { if let i = slots[key] { stack.append(items[i]) } }
        }
        return LogicDocument(nodes:order,external:refs)
    }
}

