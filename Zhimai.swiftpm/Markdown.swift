import Foundation

// 使用通用 Markdown 标题、链接、引用段落和代码围栏。锚点携带稳定节点编号。
private enum MD {
    static let anchor = "<a id=\"n-"
    static let end = "\"></a>"
    static let fence = "```"
    static let index = "**外部引用索引**"
    static func encodeID(_ id: String) -> String {
        id.utf8.map { b in
            switch b { case 48...57,65...90,97...122,45: return String(UnicodeScalar(b))
            default:return String(format:"_%02X",b) }
        }.joined()
    }
    static func decodeID(_ part: String) throws -> String {
        let b = Array(part.utf8)
        var out = [UInt8](), i = 0
        while i < b.count {
            if b[i] == 95 {
                guard i+2 < b.count,let c = UInt8(String(decoding:b[(i+1)...(i+2)],as:UTF8.self),radix:16) else { throw ZError("锚点转义不完整。") }
                out.append(c);i += 3
            } else { out.append(b[i]); i += 1 }
        }
        guard let id = String(bytes:out,encoding:.utf8),!id.isEmpty else { throw ZError("锚点缺少有效编号。") }
        return id
    }
    static func inline(_ text: String) -> String {
        text.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;").replacingOccurrences(of:">",with:"&gt;")
            .replacingOccurrences(of:"[",with:"&#91;").replacingOccurrences(of:"]",with:"&#93;")
            .replacingOccurrences(of:"\r",with:"&#13;").replacingOccurrences(of:"\n",with:"&#10;")
    }
    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of:"&#10;",with:"\n").replacingOccurrences(of:"&#13;",with:"\r")
            .replacingOccurrences(of:"&#93;",with:"]").replacingOccurrences(of:"&#91;",with:"[")
            .replacingOccurrences(of:"&gt;",with:">").replacingOccurrences(of:"&lt;",with:"<").replacingOccurrences(of:"&amp;",with:"&")
    }
    static func link(_ title: String,_ key: String) -> String { "[\(inline(title))](#n-\(encodeID(key)))" }
    static func readLink(_ value: String) throws -> (id:String,title:String) {
        guard value.first == "[",value.last == ")",let r = value.range(of:"](#n-",options:.backwards) else { throw ZError("节点链接应指向 #n- 开头的锚点。") }
        return (try decodeID(String(value[r.upperBound...].dropLast())),plain(String(value[..<r.lowerBound].dropFirst())))
    }
    static func heading(_ s: String) -> (Int,String)? {
        let n = s.prefix { $0 == "#" }.count
        guard (1...6).contains(n),s.dropFirst(n).first == " " else { return nil }
        return (n,String(s.dropFirst(n+1)))
    }
}
extension LogicDocument {
    func markdown() -> String {
        var lines = [String](),depth = [String:Int]()
        let map = lookup, parent = parents
        func paragraph(_ label: String,_ body: String) {
            if body.isEmpty { return }
            lines += ["","**"+label+"**",""]
            lines += body.components(separatedBy:"\n").map { "> "+$0 }
        }
        for node in nodes {
            let up = parent[node.id]
            let d = min(6,(up.flatMap { depth[$0] } ?? 0)+1)
            depth[node.id] = d
            lines += [String(repeating:"#",count:d)+" "+MD.inline(node.title),"",MD.anchor+MD.encodeID(node.id)+MD.end,"","- **类型** "+node.kind.rawValue]
            if let up { lines.append("- **上层** "+MD.link(map[up]?.title ?? up,up)) }
            for c in node.courses { lines.append("- **课程** "+MD.inline(c)) }
            for ref in node.links { lines.append("- **引用** "+MD.link(map[ref]?.title ?? external[ref] ?? ref,ref)) }
            paragraph("正文",node.body);paragraph("公式",node.math)
            if !node.calc.isEmpty {
                var fence = MD.fence
                while node.calc.contains(fence) { fence.append("`") }
                lines += ["",fence+"swift",node.calc,fence]
            }
            paragraph("参考答案",node.answer);paragraph("来源",node.origin)
            lines.append("")
        }
        if !external.isEmpty {
            lines += ["---","",MD.index,""]
            for id in external.keys.sorted() {
                lines.append("- "+MD.anchor+MD.encodeID(id)+MD.end+" "+MD.inline(external[id] ?? id))
            }
            lines.append("")
        }
        return lines.joined(separator:"\n")
    }
    static func looksLikeMarkdown(_ text: String) -> Bool { text.contains(MD.anchor) && text.contains("- **类型** ") }
    static func readMarkdown(_ text: String) throws -> LogicDocument {
        let lines = text.components(separatedBy:"\n")
        var builder = NodeBuilder(), cursor = 0
        func skipBlank() { while cursor < lines.count && lines[cursor].tidy.isEmpty { cursor += 1 } }
        while cursor < lines.count {
            skipBlank()
            if cursor == lines.count { break }
            let line = lines[cursor]
            if line == "---" {
                cursor += 1; skipBlank()
                guard cursor < lines.count,lines[cursor] == MD.index else { throw ZError("第 \(cursor+1) 行的分隔符缺少外部引用索引。") }
                cursor += 1
                while cursor < lines.count {
                    let row = lines[cursor]
                    guard row.tidy.isEmpty || row.hasPrefix("- "+MD.anchor) else { throw ZError("索引之后出现未识别的内容。") }
                    cursor += 1
                }
                break
            }
            guard let (_,title) = MD.heading(line) else { throw ZError("第 \(cursor+1) 行应为节点标题。普通笔记请选 Markdown 大纲。") }
            cursor += 1;skipBlank()
            guard cursor < lines.count,lines[cursor].hasPrefix(MD.anchor),lines[cursor].hasSuffix(MD.end) else { throw ZError("「\(title.short)」缺少编号锚点。") }
            let id = try MD.decodeID(String(lines[cursor].dropFirst(MD.anchor.count).dropLast(MD.end.count)))
            cursor += 1;skipBlank()
            let kindPrefix = "- **类型** "
            guard cursor < lines.count,lines[cursor].hasPrefix(kindPrefix),
                  let kind = Kind(rawValue:String(lines[cursor].dropFirst(kindPrefix.count)).tidy) else { throw ZError("「\(title.short)」缺少有效类型。") }
            try builder.begin(id:id,kind:kind,title:MD.plain(title))
            let i = builder.current
            cursor += 1
            var seen = Set<String>()
            while cursor < lines.count {
                skipBlank()
                if cursor == lines.count { break }
                let field = lines[cursor]
                if MD.heading(field) != nil || field == "---" { break }
                cursor += 1
                if field.hasPrefix("- **课程** ") {
                    builder.items[i].courses.append(MD.plain(String(field.dropFirst("- **课程** ".count))))
                } else if field.hasPrefix("- **上层** ") {
                    let ref = try MD.readLink(String(field.dropFirst("- **上层** ".count)))
                    try builder.attach(ref.id)
                } else if field.hasPrefix("- **引用** ") {
                    let ref = try MD.readLink(String(field.dropFirst("- **引用** ".count)))
                    builder.reference(ref.id,label:ref.title)
                } else if field.hasPrefix(MD.fence) {
                    let fence = String(field.prefix { $0 == "`" })
                    guard ["swift",""].contains(String(field.dropFirst(fence.count)).tidy),seen.insert("code").inserted else { throw ZError("每个节点仅可有一个 Swift 逻辑块。") }
                    let begin = cursor
                    while cursor < lines.count && lines[cursor].tidy != fence { cursor += 1 }
                    guard cursor < lines.count else { throw ZError("「\(title.short)」代码围栏没有闭合。") }
                    builder.items[i].calc = lines[begin..<cursor].joined(separator:"\n");cursor += 1
                } else if ["**正文**","**公式**","**参考答案**","**来源**"].contains(field),seen.insert(field).inserted {
                    skipBlank()
                    var body = [String]()
                    while cursor < lines.count,lines[cursor].hasPrefix(">") {
                        let row = lines[cursor]
                        body.append(String(row.dropFirst(row.hasPrefix("> ") ? 2 : 1)));cursor += 1
                    }
                    let value = body.joined(separator:"\n")
                    switch field {
                    case "**正文**":builder.items[i].body = value
                    case "**公式**":builder.items[i].math = value
                    case "**参考答案**":builder.items[i].answer = value
                    default:builder.items[i].origin = value
                    }
                } else { throw ZError("第 \(cursor) 行存在未识别或重复的字段。正文各行以 > 开头。") }
            }
        }
        return try builder.finish()
    }

    // 普通笔记无需锚点或类型。标题确定树形结构，其他文字保留为正文。
    static func outline(_ raw: String) throws -> LogicDocument {
        guard raw.utf8.count <= 8_000_000 else { throw ZError("普通大纲请分成 8 MB 以内的章节。") }
        let lines = raw.replacingOccurrences(of:"\r\n",with:"\n").components(separatedBy:"\n")
        var builder = NodeBuilder(), levels = [(Int,String)](), body = [String](), index = 0
        func flush() {
            if !builder.items.isEmpty {
                let i = builder.current
                builder.items[i].body = body.joined(separator:"\n").tidy
            }
            body.removeAll()
        }
        while index < lines.count {
            let line = lines[index]; index += 1
            if let (d,title) = MD.heading(line) {
                flush()
                while let last = levels.last,last.0 >= d { levels.removeLast() }
                let id = fresh()
                try builder.begin(id:id,kind:levels.isEmpty ? .chain : .step,title:title.tidy)
                if let last = levels.last { try builder.attach(last.1) }
                levels.append((d,id))
            } else if line.hasPrefix(MD.fence) || line.hasPrefix("~~~") {
                let fence = String(line.prefix { $0 == line.first })
                let label = String(line.dropFirst(fence.count)).tidy
                let start = index
                while index < lines.count && lines[index].tidy != fence { index += 1 }
                guard index < lines.count else { throw ZError("第 \(start) 行的代码块缺少结束标记。") }
                if ["swift","logic"].contains(label) {
                    let i = builder.current
                    guard i >= 0 else { throw ZError("请在代码块前添加 # 标题。") }
                    let snippet = lines[start..<index].joined(separator:"\n")
                    if !builder.items[i].calc.isEmpty { builder.items[i].calc += "\n" }
                    builder.items[i].calc += snippet
                } else { body += Array(lines[(start-1)...index]) }
                index += 1
            } else if builder.items.isEmpty && !line.tidy.isEmpty {
                throw ZError("请用 # 标题 开始大纲，也可切换为论文导入。")
            } else { body.append(line) }
        }
        flush()
        let doc = try builder.finish()
        guard !doc.nodes.isEmpty else { throw ZError("大纲没有标题。") }
        try doc.syntaxCheck()
        return doc
    }
}

extension LogicDocument {
    // 面向阅读的通用 Markdown，不需要应用锚点。仅标题层级、文本与逻辑块可从大纲恢复。
    func readingCopy() -> String {
        let map = lookup,parent = parents
        var depth = [String:Int](),lines = [String]()
        func quote(_ value: String) -> String { value.components(separatedBy:"\n").map { "> "+$0 }.joined(separator:"\n") }
        for v in nodes {
            let level = (parent[v.id].flatMap { depth[$0] } ?? 0)+1
            depth[v.id] = level
            let prefix = level > 6 ? "第 \(level) 层 · " : ""
            lines.append(String(repeating:"#",count:min(6,level))+" "+prefix+MD.inline(v.title))
            if !v.body.isEmpty {
                let sensitive = v.body.components(separatedBy:"\n").contains { MD.heading($0) != nil || $0.hasPrefix(MD.fence) || $0.hasPrefix("~~~") }
                lines.append(sensitive ? quote(v.body) : v.body)
            }
            if !v.math.isEmpty { lines.append(quote(v.math)) }
            if !v.calc.isEmpty {
                var fence = MD.fence
                while v.calc.contains(fence) { fence += "`" }
                lines.append(fence+"swift\n"+v.calc+"\n"+fence)
            }
            if !v.links.isEmpty {
                let refs = v.links.map { MD.inline(map[$0]?.title ?? external[$0] ?? $0) }
                lines.append("**引用**　"+refs.joined(separator:"、"))
            }
            if !v.answer.isEmpty { lines.append("**参考答案**\n\n"+quote(v.answer)) }
            if !v.origin.isEmpty { lines.append("**来源**　"+MD.inline(v.origin)) }
        }
        return lines.joined(separator:"\n\n")+"\n"
    }
}
