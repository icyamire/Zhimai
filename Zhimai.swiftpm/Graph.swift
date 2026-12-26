import Foundation

struct ZError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
extension String {
    var tidy: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var key: String { tidy.lowercased().precomposedStringWithCanonicalMapping }
    var short: String { count > 42 ? String(prefix(41)) + "…" : self }
}
extension Array where Element == String {
    var unique: [String] {
        var used = Set<String>()
        return filter { used.insert($0).inserted }
    }
}
func fresh() -> String { UUID().uuidString.lowercased() }

enum Kind: String, CaseIterable, Codable {
    case concept = "知识点", chain = "推理链", exercise = "例题", paper = "论文"
    case group = "大步骤", step = "子步骤", data = "数据", calculation = "计算"
    case source = "原文", system = "应用架构", logic = "论点"
    var icon: String {
        switch self {
        case .concept: return "book.closed"
        case .chain: return "point.3.connected.trianglepath.dotted"
        case .exercise: return "square.and.pencil"
        case .paper: return "doc.richtext"
        case .group: return "folder"
        case .step: return "list.number"
        case .data: return "chart.bar"
        case .calculation: return "function"
        case .source: return "text.quote"
        case .system: return "chevron.left.forwardslash.chevron.right"
        case .logic: return "lightbulb"
        }
    }
}
struct Vertex: Identifiable, Codable, Hashable {
    var id = fresh()
    var kind: Kind
    var title: String
    var body = ""
    var courses: [String] = []
    var math = ""
    var calc = ""
    var children: [String] = []
    var links: [String] = []
    var answer = ""
    var origin = ""
    var root = false
}
struct Rules: Codable, Equatable {
    var digits = 9
    var showAnswers = false
    var depth = 1
    var task = "先解释成立条件，再给出推理和一个可核对的数值例子。"
    var conclusions = "结论,结果表明,因此,综上,conclusion,we find"
    func format(_ n: Double) -> String {
        String(format: "%.*g", locale: Locale(identifier: "en_US_POSIX"), min(15, max(2, digits)), n)
    }
}
struct NetworkGraph: Codable, Equatable {
    var items: [Vertex] = []
    var rules = Rules()
    subscript(id: String) -> Vertex? { items.first { $0.id == id } }
    var courses: [String] { items.flatMap(\.courses).unique.sorted() }
    var roots: [Vertex] { items.filter(\.root) }

    // Children are ordered, links may jump between trees without adding execution steps.
    func walk(_ start: String) -> [(node: Vertex, depth: Int)] {
        let map = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a,_ in a })
        var seen = Set<String>(), stack = [(start, 0)]
        var result: [(Vertex,Int)] = []
        while let (id, level) = stack.popLast() {
            guard seen.insert(id).inserted, let v = map[id] else { continue }
            result.append((v,level))
            for key in v.children.reversed() { stack.append((key, level + 1)) }
        }
        return result
    }
    func parents(_ id: String) -> [Vertex] { items.filter { $0.children.contains(id) } }
    func incoming(_ id: String) -> [Vertex] { items.filter { $0.links.contains(id) } }
    func anchor(_ id: String) -> String {
        var next = id, visited = Set<String>()
        while visited.insert(next).inserted, let p = parents(next).first { next = p.id }
        return next
    }
    func validate() throws {
        let ids = Set(items.map(\.id))
        guard items.count <= 30000, ids.count == items.count, !ids.contains("") else { throw ZError("节点过多或编号重复。") }
        for v in items {
            guard !v.title.tidy.isEmpty, v.title.count <= 600, v.body.count <= 500000, v.calc.count <= 5000,
                  v.children.count == Set(v.children).count, v.links.count == Set(v.links).count, !v.links.contains(v.id),
                  (v.children + v.links).allSatisfy({ ids.contains($0) }) else {
                throw ZError("节点“\(v.title.short)”的内容或引用不完整。")
            }
        }
        var descendants = Set<String>()
        for v in items {
            for child in v.children {
                guard descendants.insert(child).inserted else { throw ZError("同一个子步骤只能有一个上层。多处使用请通过引用跳转。") }
            }
        }
        guard items.allSatisfy({ $0.root != descendants.contains($0.id) }) else { throw ZError("节点缺少上层，或被重复设为入口。") }
        try noCycles(items.map { ($0.id, $0.children) }, message: "子步骤不能包含它的上层。")
        let concepts = Set(items.filter { $0.kind == .concept }.map(\.id))
        try noCycles(items.filter { $0.kind == .concept }.map { ($0.id, $0.links.filter { concepts.contains($0) }) }, message: "先修知识不能循环依赖。")
        guard (1...6).contains(rules.depth), (2...15).contains(rules.digits) else { throw ZError("显示参数超出范围。") }
    }
    private func noCycles(_ pairs: [(String,[String])], message: String) throws {
        let edges = Dictionary(uniqueKeysWithValues: pairs)
        var degree = Dictionary(uniqueKeysWithValues: pairs.map { ($0.0,0) })
        for (_,out) in pairs { for v in out { degree[v,default:0] += 1 } }
        var stack = degree.compactMap { $0.value == 0 ? $0.key : nil }
        var count = 0
        while let x = stack.popLast() {
            count += 1
            for n in edges[x] ?? [] {
                degree[n,default:0] -= 1
                if degree[n] == 0 { stack.append(n) }
            }
        }
        guard count == pairs.count else { throw ZError(message) }
    }
    mutating func save(_ value: Vertex, under parent: String? = nil) {
        if let i = items.firstIndex(where: { $0.id == value.id }) { items[i] = value }
        else { items.append(value) }
        if let parent, let i = items.firstIndex(where: { $0.id == parent }), !items[i].children.contains(value.id) {
            items[i].children.append(value.id)
        }
    }
    mutating func remove(_ id: String) {
        let doomed = Set(walk(id).map { $0.node.id })
        items.removeAll { doomed.contains($0.id) }
        for i in items.indices {
            items[i].links.removeAll { doomed.contains($0) }
            items[i].children.removeAll { doomed.contains($0) }
        }
    }
}
struct Revision: Identifiable, Codable {
    var id = fresh()
    var parent: String?
    var created = Date()
    var note: String
    var graph: NetworkGraph
}
struct Timeline: Codable {
    var format = "zhimai.pad.1"
    var history: [Revision]
    var current: String
    init(graph: NetworkGraph, note: String = "初始知识库") {
        let r = Revision(parent:nil, note:note, graph:graph)
        history = [r]; current = r.id
    }
    var head: Revision { history.first { $0.id == current } ?? history[0] }
    mutating func record(_ graph: NetworkGraph, note: String) throws {
        try graph.validate()
        let r = Revision(parent:current, note:note, graph:graph)
        history.append(r); current = r.id
        if history.count > 40 {
            let dropped = history.removeFirst().id
            for i in history.indices where history[i].parent == dropped { history[i].parent = nil }
        }
    }
    func validate() throws {
        guard format == "zhimai.pad.1", (1...40).contains(history.count), history.contains(where: { $0.id == current }) else { throw ZError("备份格式或版本无效。") }
        var known = Set<String>()
        for r in history {
            if let p = r.parent, !known.contains(p) { throw ZError("版本来源无效。") }
            guard known.insert(r.id).inserted else { throw ZError("版本号重复。") }
            try r.graph.validate()
        }
    }
}
