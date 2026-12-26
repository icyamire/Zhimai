import Foundation

// 结构声明与运算共用一个顺序程序。所有字符串仅作为数据，不参与源码插值。
enum Quoted {
    static func value(_ text: String,swift: Bool = false) -> String {
        var result = "\""
        for s in text.unicodeScalars {
            switch s.value {
            case 34:result += "\\\""
            case 92:result += "\\\\"
            case 10:result += "\\n"
            case 13:result += "\\r"
            case 9:result += "\\t"
            case 0...31,127...159,0x2028,0x2029,0x202A...0x202E,0x2066...0x2069:
                let hex = String(format:"%04X",Int(s.value))
                result += swift ? "\\u{"+hex+"}" : "\\u"+hex
            default:result.unicodeScalars.append(s)
            }
        }
        return result+"\""
    }
}
extension LogicDocument {
    func source() -> String {
        let parent = parents
        var out = [String]()
        func put(_ name: String,_ args: String...) {
            out.append(name+"("+args.map { Quoted.value($0) }.joined(separator:", ")+")")
        }
        for v in nodes {
            put("node",v.id,v.kind.rawValue,v.title)
            if let p = parent[v.id] { put("under",p) }
            for course in v.courses { put("course",course) }
            if !v.body.isEmpty { put("text",v.body) }
            if !v.math.isEmpty { put("formula",v.math) }
            for ref in v.links {
                if let label = external[ref] { put("use",ref,label) }
                else { put("use",ref) }
            }
            if !v.origin.isEmpty { put("source",v.origin) }
            if !v.answer.isEmpty { put("answer",v.answer) }
            if !v.calc.isEmpty { out.append(v.calc) }
            out.append("")
        }
        return out.joined(separator:"\n")
    }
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
                    guard ["use","course"].contains(name) || seen.insert(name).inserted else { throw ZError("同一节点的 \(name) 声明重复。") }
                    let arg = args[0]
                    switch name {
                    case "under":try builder.attach(arg)
                    case "use":builder.reference(arg,label:args.count == 2 ? args[1] : nil)
                    case "course":builder.items[i].courses.append(arg)
                    case "text":builder.items[i].body = arg
                    case "formula":builder.items[i].math = arg
                    case "source":builder.items[i].origin = arg
                    case "answer":builder.items[i].answer = arg
                    default:break
                    }
                } else {
                    let i = builder.current
                    guard i >= 0 else { throw ZError("先用 node 声明节点。") }
                    if !builder.items[i].calc.isEmpty { builder.items[i].calc.append("\n") }
                    builder.items[i].calc += input
                }
            } catch { throw ZError("逻辑源码第 \(index+1) 行 · "+error.localizedDescription) }
        }
        return try builder.finish()
    }
    static let example = #"""
    node("example-length", "推理链", "向量长度与单位向量")
    course("线性代数")
    text("给定二维向量 (3, 4)，验证归一化后的长度。")

    node("vector-input", "数据", "向量分量")
    under("example-length")
    let x = 3
    let y = 4

    node("length-rule", "子步骤", "计算欧氏范数")
    under("example-length")
    formula("r = √(x² + y²)")
    let r = swift.norm(x, y)
    assume(r > 0)
    fact("向量非零", r > 0)
    rule("可以归一化", "向量非零")
    derive("可以归一化")

    node("unit", "计算", "归一化并核对")
    under("length-rule")
    check("可以归一化")
    let ux = x / r
    let uy = y / r
    let length = swift.norm(ux, uy)
    check(swift.abs(length - 1) < 1e-12)
    show(length)
    """#
}
