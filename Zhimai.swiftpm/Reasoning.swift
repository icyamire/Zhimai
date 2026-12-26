import Foundation

// 有限的命题前向推理。每条规则只有一个结论，前提按“并且”解释。
enum Proposition {
    case given(String)
    case rule(String,[String])
    case derive(String)
    case check(String)
    static func parse(_ raw: String) throws -> Proposition? {
        guard let open = raw.firstIndex(of:"("),raw.last == ")" else { return nil }
        let name = String(raw[..<open]).tidy
        guard ["assume","rule","derive","check"].contains(name) else { return nil }
        let inner = String(raw[open...].dropFirst().dropLast()).tidy
        if !inner.hasPrefix("\"") { return nil }
        guard let args = try? JSONDecoder().decode([String].self,from:Data(("["+inner+"]").utf8)),
              let p = args.first,!args.contains(where:{ $0.tidy.isEmpty }) else { throw ZError("命题必须使用非空双引号字符串。") }
        if name == "rule" {
            guard args.count >= 2,args.count == args.unique.count else { throw ZError("rule 需要一个结论和至少一个不同的前提。") }
            return .rule(p,Array(args.dropFirst()))
        }
        guard args.count == 1 else { throw ZError("\(name) 只接收一个命题。") }
        if name == "assume" { return .given(p) }
        if name == "derive" { return .derive(p) }
        return .check(p)
    }
}
struct Deductions {
    private(set) var known = Set<String>()
    private(set) var rules = [String:[String]]()
    mutating func learn(_ goal: String) throws {
        guard known.insert(goal).inserted else { throw ZError("命题「\(goal)」已经成立。") }
    }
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
}

extension LogicDocument {
    static let inferenceExample = #"""
    node("sequence", "推理链", "用单调有界定理判断收敛")
    course("高等数学")
    text("已知一个实数数列单调递增且有上界，判断它是否收敛。")

    node("hypotheses", "大步骤", "已知条件")
    under("sequence")
    assume("数列为实数数列")
    assume("数列单调递增")
    assume("数列有上界")

    node("monotone", "知识点", "单调有界定理")
    under("sequence")
    text("这里将课程定理作为已知规则使用。")
    rule("数列收敛", "数列为实数数列", "数列单调递增", "数列有上界")

    node("conclusion", "论点", "逐项检查条件")
    under("sequence")
    derive("数列收敛")
    check("数列收敛")
    """#
}
