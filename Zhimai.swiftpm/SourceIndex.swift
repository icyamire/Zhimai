// 随发行版生成的只读摘录，实际执行逻辑见各同名文件。
enum SourceIndex {
    static let excerpts: [String:String] = [
        "Studio.swift · ReaderView": #"""
// Studio.swift   L166
    private var descendants: [BranchRow] {
        graph.walk(item.id).dropFirst().filter { $0.depth <= depth }.map { BranchRow(node:$0.node,depth:$0.depth) }
    }
"""#,
        "Graph.swift · NetworkGraph.walk": #"""
// Graph.swift   L73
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
"""#,
        "Paper.swift · addPaper": #"""
// Paper.swift   L15
    mutating func addPaper(title: String, pages: [String]) throws -> String {
        let name = title.tidy.isEmpty ? "未命名论文" : String(title.tidy.prefix(300))
        guard pages.reduce(0,{ $0 + $1.utf8.count }) <= 2_000_000 else { throw ZError("单次请导入不超过 2 MB 的文字。") }
        let tokens = rules.conclusions.split { ",，、\n".contains($0) }.map { String($0).key }.filter { !$0.isEmpty }
        let table = try NSRegularExpression(pattern:#"(?:表|图|table|fig(?:ure)?\.?)\s*\d+(?:[.-]\d+)?"#,options:[.caseInsensitive])
        let quantity = try NSRegularExpression(pattern:#"\d+(?:[.,]\d+)?\s*(?:%|％|±|°|[mμk]?s\b|[mμk]?g\b|hz\b|[mμk]?v\b)|\d+\.\d+|\d{3,}|\d+\s*[,，\t|]\s*\d+"#, options:[.caseInsensitive])
        var parts = [Fragment]()
        for (p,page) in pages.enumerated() {
            for (l,raw) in page.split(omittingEmptySubsequences:false,whereSeparator:{ $0.isNewline }).enumerated() {
                let original = String(raw)
                let sentences = original.replacingOccurrences(of:"。",with:"。\n").replacingOccurrences(of:". ",with:". \n")
                for slice in sentences.split(separator:"\n") {
                    let s = String(slice).tidy
                    if s.isEmpty { continue }
                    guard parts.count < 3500 && s.count < 50000 else { throw ZError("内容过长，请分章节导入，每次最多 3500 句。") }
                    let range = NSRange(s.startIndex..., in:s)
                    let reference = table.firstMatch(in:s,range:range)?.range
                    let tag = reference.flatMap { Range($0,in:s) }.map { String(s[$0]).key.filter { !$0.isWhitespace } }
                    let lower = s.key
                    let conclusion = tokens.contains(where: { lower.contains($0) })
                    let method = ["方法","通过","采用","method","procedure"].contains(where:{ lower.contains($0) })
                    let number = quantity.firstMatch(in:s,range:range) != nil
    // 后续内容见原文件
"""#,
        "Formula.swift · NumericExpression": #"""
// Formula.swift   L57
    mutating func value() throws -> Scalar {
        let tree = try sum()
        spaces()
        guard current == nil else { throw ZError("第 \(index+1) 个字符未能解析，乘法要写 *。") }
        return tree
    }
"""#,
        "Science.swift · Science.inner": #"""
// Science.swift   L15
    static func inner(_ a: [Double],_ b: [Double]) -> Double {
        guard !a.isEmpty, a.count == b.count else { return .nan }
        #if canImport(Accelerate)
        var answer: Double = 0
        vDSP_dotprD(a,1,b,1,&answer,vDSP_Length(a.count))
        return answer
        #else
        return zip(a,b).reduce(0) { $0+$1.0*$1.1 }
        #endif
    }
"""#,
        "Markdown.swift · LogicDocument.markdown": #"""
// Markdown.swift   L49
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
    // 后续内容见原文件
"""#,
        "Reasoning.swift · Deductions.step": #"""
// Reasoning.swift   L33
    mutating func step(_ operation: Proposition) throws -> (label:String,uses:[String]) {
        switch operation {
        case .given(let p):
            try learn(p)
            return ("已列为假设",[])
        case .rule(let p,let premises):
            guard rules[p] == nil else { throw ZError("重复定义了「\(p)」的规则。") }
            rules[p] = premises
            return ("已登记规则",premises)
        case .derive(let p):
            guard let premises = rules[p] else { throw ZError("缺少「\(p)」的规则。") }
            let missing = premises.filter { !known.contains($0) }
            guard missing.isEmpty else { throw ZError("缺少前提 · "+missing.joined(separator:"、")) }
            try learn(p)
            return ("已推出结论",premises)
        case .check(let p):
            guard known.contains(p) else { throw ZError("尚未得到命题「\(p)」。") }
            return ("命题核验通过",[p])
        }
    }
"""#,
        "LogicSource.swift · LogicDocument.readSource": #"""
// LogicSource.swift   L47
    static func readSource(_ raw: String) throws -> LogicDocument {
        var builder = NodeBuilder()
        let commands: Set<String> = ["node","under","course","text","formula","use","source","answer"]
        var seen = Set<String>()
        for (index,input) in raw.components(separatedBy:"\n").enumerated() {
            let line = input.tidy
            if line.isEmpty { continue }
            do {
                if line.hasPrefix("//"),builder.items.isEmpty { continue }
                if let opening = line.firstIndex(of:"("),commands.contains(String(line[..<opening]).tidy) {
                    let name = String(line[..<opening]).tidy
                    guard line.last == ")" else { throw ZError("声明末尾必须是右括号。") }
                    let body = "["+String(line[opening...].dropFirst().dropLast())+"]"
                    guard let args = try? JSONDecoder().decode([String].self,from:Data(body.utf8)) else {
                        throw ZError("只允许双引号字符串参数。请检查引号和转义。")
                    }
                    if name == "node" {
                        guard args.count == 3,let kind = Kind(rawValue:args[1]) else { throw ZError("node 需要编号、类型、标题。") }
                        try builder.begin(id:args[0],kind:kind,title:args[2]);seen.removeAll();continue
                    }
                    let i = builder.current
                    guard i >= 0,args.count == 1 || (name == "use" && args.count == 2) else { throw ZError("缺少 node 声明或参数数量不符。") }
    // 后续内容见原文件
"""#,
        "SwiftBridge.swift · SwiftBridge.invoke": #"""
// SwiftBridge.swift   L77
    static func invoke(_ name: String,_ values: [Double]) throws -> Double {
        let function = try resolve(name,count:values.count)
        return try function.call(values)
    }
"""#,
        "SwiftEmitter.swift · SwiftEmitter.render": #"""
// SwiftEmitter.swift   L133
    static func render(_ doc: LogicDocument) throws -> String {
        guard !doc.nodes.isEmpty else { throw ZError("没有可生成的节点。") }
        let parents = doc.parents
        var output = SwiftEmitter(), calls = [String]()
        for v in doc.nodes {
            if v.root {
                if !calls.isEmpty { output.code.append("}\n") }
                output.env.removeAll();output.next = 0
                output.propositions.removeAll();output.deductions = Deductions()
                let name = "chain_\(calls.count+1)"
                calls.append("    try \(name)()")
                output.code.append("private func \(name)() throws {")
            }
            try output.emitNode(v,parent:parents[v.id])
        }
        output.code += ["}","","do {"] + calls + ["} catch {",#"    print("执行停止 ·", error)"#,"}",""]
        return try output.preface()+output.code.joined(separator:"\n")
    }
"""#,
        "MarkdownStore.swift · MarkdownStore.write": #"""
// MarkdownStore.swift   L47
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
    // 后续内容见原文件
"""#,
        "Draft.swift · GraphDraft.merge": #"""
// Draft.swift   L120
    func merge(into base: NetworkGraph, reuse: Bool, link: String? = nil) throws -> DraftPreview {
        guard (1...32).contains(nodes.count), !title.tidy.isEmpty, !course.tidy.isEmpty, !goal.tidy.isEmpty else { throw ZError("需要完整的标题、课程、目标和 1 至 32 个节点。") }
        let courseList = [course.tidy]
        var graph = base, indices = [String:String](), reused = 0
        var chain = Vertex(kind:.chain,title:title.tidy,body:goal,courses:courseList,links:link.map { [$0] } ?? [],origin:"建图草稿",root:true)
        var exercise = Vertex(kind:.exercise,title:String(("练习 · "+title.tidy).prefix(600)),body:goal,courses:courseList,links:[chain.id],answer:answer ?? "",root:true)
        let hasExercise = !exercise.answer.tidy.isEmpty
        for (i,p) in nodes.enumerated() {
            let key = p.name.key
            guard !key.isEmpty, indices[key] == nil, !p.step.tidy.isEmpty, !p.body.tidy.isEmpty else { throw ZError("第 \(i+1) 步有重名或缺失文本。") }
            let deps = try (p.requires ?? []).map { prior -> String in
                guard let id = indices[prior.key] else { throw ZError("「\(p.name)」的前置项「\(prior)」未在前文定义。") }
                return id
            }.unique
            let matches = base.items.filter { $0.kind == .concept && $0.title.key == key }
            let id: String
            if reuse && matches.count == 1 {
                id = matches[0].id; reused += 1
            } else {
                let v = Vertex(kind:.concept,title:p.name.tidy,body:p.body,courses:courseList,math:p.formula ?? "",links:deps,root:true)
                graph.items.append(v); id = v.id
            }
    // 后续内容见原文件
"""#,
        "SignIn.swift · PlanSession": #"""
// SignIn.swift   L294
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
    // 后续内容见原文件
"""#,
        "GitHubAPI.swift · GitHubAPI.prepare": #"""
// GitHubAPI.swift   L106
    func prepare(_ kind: HubKind) async throws -> GHRemote {
        guard user.id > 0 else { throw ZError("请先登录 GitHub。") }
        let original = try await official(kind)
        if user.maintainer { return GHRemote(kind:kind,upstream:original,personal:original) }
        let target = user.login+"/"+kind.rawValue
        if let fork = try await lookup(target) {
            try fork.validate(kind,user:user,upstream:original)
            return GHRemote(kind:kind,upstream:original,personal:fork)
        }
        // GitHub 异步分叉，只有重新读取到正确的上游 ID 才视为就绪。
        let _: GHRepo = try await call("/repos/\(kind.upstream)/forks","POST",["default_branch_only":true])
        for _ in 0..<15 {
            try await pause()
            if let fork = try await lookup(target) {
                try fork.validate(kind,user:user,upstream:original)
                return GHRemote(kind:kind,upstream:original,personal:fork)
            }
        }
        throw ZError("GitHub 正在准备 \(target)，请稍后点“重新检查”。")
    }
"""#,
        "GitHubAPI.swift · GitHubAPI.publish": #"""
// GitHubAPI.swift   L237
    func publish(_ plan: GHPlan) async throws -> GHReceipt {
        let personal = plan.target.personal, upstream = plan.target.upstream, kind = plan.target.kind
        guard !plan.title.tidy.isEmpty,plan.title.count <= 140 else { throw ZError("请填写 1 至 140 字的提交标题。") }
        try PublishFiles.validate(plan.files,kind:kind,installing:false)
        let now = try await official(kind)
        let own = user.maintainer ? now : try await repo(personal.full_name)
        try own.validate(kind,user:user,upstream:user.maintainer ? nil : now)
        guard now.id == upstream.id, own.id == personal.id, now.default_branch == upstream.default_branch,
              own.default_branch == personal.default_branch,try await head(plan.repo) == plan.base.head else {
            throw ZError("预览后仓库或分支已变更，请重新预览。")
        }
        let sha = try await commit(plan.files,title:plan.title,base:plan.base,repo:personal)
        if !plan.pr {
            try await advance(personal,to:sha,base:plan.base)
            return GHReceipt(label:"查看提交",url:personal.url.appendingPathComponent("commit/"+sha))
        }
        let branch = "zhimai/"+fresh()
        let _: Ref = try await call("/repos/\(personal.full_name)/git/refs","POST",["ref":"refs/heads/"+branch,"sha":sha])
        do {
            let pull: GHPull = try await call("/repos/\(kind.upstream)/pulls","POST",
                ["title":plan.title,"body":"通过知脉提交 · "+kind.title+"\n\n基于 "+String(plan.base.head.prefix(12))+"，请维护者审核。",
                 "head":user.login+":"+branch,"base":upstream.default_branch,"maintainer_can_modify":false])
            return GHReceipt(label:"查看合并请求 #\(pull.number)",url:upstream.url.appendingPathComponent("pull/\(pull.number)"))
        } catch {
            throw ZError("分支已创建于 \(personal.full_name) · \(branch)。PR 状态未确认。请先到 GitHub 查看，避免重复提交。")
        }
    }
"""#,
        "Graph.swift · Timeline.record": #"""
// Graph.swift   L160
    mutating func record(_ graph: NetworkGraph, note: String) throws {
        try graph.validate()
        let r = Revision(parent:current, note:note, graph:graph)
        history.append(r); current = r.id
        if history.count > 40 {
            let dropped = history.removeFirst().id
            for i in history.indices where history[i].parent == dropped { history[i].parent = nil }
        }
    }
"""#,
    ]
}
