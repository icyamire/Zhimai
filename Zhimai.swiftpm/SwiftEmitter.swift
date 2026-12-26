import Foundation

// Swift 后端只从已解析的表达式树发射代码。用户的标题、正文与标识符都不能成为 Swift 语句。
struct SwiftEmitter {
    private var functions = [String:SwiftFunction]()
    private var env = [String:String]()
    private var code = [String]()
    private var next = 0
    private var deductions = Deductions()
    private var propositions = [String:String]()
    private func literal(_ value: String) -> String { Quoted.value(value,swift:true) }
    private mutating func result(_ expression: String) -> String {
        next += 1
        let temp = "t\(next)"
        code.append("    let \(temp): Double = try finite(\(expression))")
        return temp
    }
    private mutating func scalar(_ expression: Scalar) throws -> String {
        switch expression {
        case .number(let n):return String(try Scalar.finite(n))
        case .variable(let name):
            guard let id = env[name] else { throw ZError("没有 \(name) 的定义。请选择所在整链，或先添加输入。") }
            return id
        case .negative(let x):
            let a = try scalar(x)
            return result("-("+a+")")
        case .binary(let op,let left,let right):
            let a = try scalar(left),b = try scalar(right)
            guard ["+","-","*","/"].contains(op) else { throw ZError("未知运算。") }
            return result(a+" "+op+" "+b)
        case .call(let name,let args):
            let fun = try SwiftBridge.resolve(name,count:args.count)
            guard fun.body != nil else { throw ZError("swift.\(name) 还没有可导出的 Swift 函数体。") }
            functions[name] = fun
            let parts = try args.map { try scalar($0) }
            return result("swift."+fun.name+"("+parts.joined(separator:", ")+")")
        }
    }
    private mutating func bindFact(_ p: String,expr: String) {
        let id = "claim_\(propositions.count+1)"
        propositions[p] = id
        code.append("    let \(id): Bool = \(expr)")
        code.append("    try require(\(id), "+literal("命题不成立 · "+p)+")")
    }
    private mutating func emit(_ command: LogicLine, input: String) throws {
        switch command {
        case .bind(let name,let tree):
            guard env[name] == nil else { throw ZError("变量 \(name) 重复。") }
            let val = try scalar(tree)
            let ascii = name.utf8.allSatisfy { $0 < 128 }
            let id = ascii ? "v_"+name : "u_\(env.count)"
            env[name] = id
            code.append("    let \(id): Double = \(val)")
            code.append("    print("+literal(name+" =")+", "+id+")")
        case .show(let tree):
            let id = try scalar(tree)
            code.append("    print("+literal("结果 =")+", "+id+")")
        case .proposition(let command):
            let row = try deductions.step(command)
            switch command {
            case .given(let p): bindFact(p,expr:"true")
            case .rule: break
            case .derive(let p):
                let names = row.uses.compactMap { propositions[$0] }
                guard names.count == row.uses.count else { throw ZError("结论缺少前提。") }
                bindFact(p,expr:"["+names.joined(separator:", ")+"].allSatisfy { $0 }")
            case .check(let p):
                guard let id = propositions[p] else { throw ZError("命题尚未建立。") }
                code.append("    try require(\(id), "+literal(p)+")")
            }
            code.append("    print("+literal(row.label+" · "+input)+")")
        case .fact(let label,let lhs,let op,let rhs):
            let a = try scalar(lhs),b = try scalar(rhs)
            try deductions.learn(label)
            bindFact(label,expr:a+" "+op+" "+b)
            code.append("    print("+literal("数值命题成立 · "+label)+")")
        case .test(let label,let lhs,let op,let rhs):
            let a = try scalar(lhs),b = try scalar(rhs)
            let tag = label == "assume" ? "前提" : "校验"
            code.append("    try require(\(a) \(op) \(b), "+literal(tag+"不成立 · "+input)+")")
            code.append("    print("+literal(tag+"通过 · "+input)+")")
        }
    }
    private mutating func emitNode(_ v: Vertex,parent: String?) throws {
        func labels() -> [String] {
            var out = ["\n[\(v.kind.rawValue)] "+v.title+"  #"+v.id]
            if let p = parent { out.append("上层 · "+p) }
            if !v.courses.isEmpty { out.append("课程 · "+v.courses.joined(separator:" / ")) }
            if !v.body.isEmpty { out.append(v.body) }
            if !v.math.isEmpty { out.append(v.math) }
            if !v.links.isEmpty { out.append("引用 · "+v.links.joined(separator:", ")) }
            if !v.origin.isEmpty { out.append("来源 · "+v.origin) }
            return out
        }
        for label in labels() { code.append("    print("+literal(label)+")") }
        for input in LogicLine.lines(v.calc) {
            do { try emit(LogicLine.parse(input),input:input) }
            catch { throw ZError("「\(v.title.short)」\(input) · "+error.localizedDescription) }
        }
        if !v.answer.isEmpty { code.append("    print("+literal("参考答案 · "+v.answer)+")") }
    }
    private func preface() throws -> String {
        var header = """
        // 独立 Swift 程序。以 swift 文件名.swift 或 swiftc 运行。
        // 上层内容与引用用于追溯，只有当前分支内的计算和条件参与求值。
        import Foundation

        private struct Failure: Error, CustomStringConvertible {
            let description: String
            init(_ text: String) { description = text }
        }
        private func finite(_ n: Double) throws -> Double {
            guard n.isFinite else { throw Failure("请检查定义域、除数或溢出。") }
            return n
        }
        private func require(_ pass: Bool, _ message: String) throws {
            if !pass { throw Failure(message) }
        }

        """
        if !functions.isEmpty {
            header += "private enum swift {\n"
            for key in functions.keys.sorted() {
                guard let f = functions[key],let body = f.body else { throw ZError("缺少 \(key) 的源码。") }
                header += "    static func \(f.name)(_ a: Double...) -> Double {\n"
                header += body.components(separatedBy:"\n").map { "        "+$0 }.joined(separator:"\n")
                header += "\n    }\n"
            }
            header += "}\n"
        }
        return header+"\n"
    }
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
}
