import Foundation

// 同一棵表达式树用于本机求值、依赖跟踪和 Swift 源码生成。
indirect enum Scalar {
    case number(Double), variable(String), negative(Scalar)
    case binary(String,Scalar,Scalar), call(String,[Scalar])
    static func finite(_ value: Double) throws -> Double {
        guard value.isFinite else { throw ZError("非有限数值。请检查溢出、零分母和定义域。") }
        return value
    }
    func evaluate(_ env: [String:Double],_ used: inout [String]) throws -> Double {
        switch self {
        case .number(let n): return try Self.finite(n)
        case .variable(let name):
            guard let n = env[name] else { throw ZError("变量 \(name) 尚未定义。") }
            if !used.contains(name) { used.append(name) }
            return n
        case .negative(let arg): return try -arg.evaluate(env,&used)
        case .binary(let op,let a,let b):
            let x = try a.evaluate(env,&used), y = try b.evaluate(env,&used)
            switch op {
            case "+": return try Self.finite(x+y)
            case "-": return try Self.finite(x-y)
            case "*": return try Self.finite(x*y)
            default:
                guard y != 0 else { throw ZError("不能除以零。") }
                return try Self.finite(x/y)
            }
        case .call(let name,let args):
            let values = try args.map { try $0.evaluate(env,&used) }
            return try Self.finite(SwiftBridge.invoke(name,values))
        }
    }
}

struct NumericExpression {
    private let chars: [Character]
    private var index = 0
    private var nesting = 0
    init(_ text: String) throws {
        guard text.count <= 240 else { throw ZError("单个表达式超过 240 字，请拆分。") }
        let clean = text.replacingOccurrences(of:"−",with:"-").replacingOccurrences(of:"×",with:"*")
            .replacingOccurrences(of:"÷",with:"/").replacingOccurrences(of:"²",with:"^2").replacingOccurrences(of:"³",with:"^3")
        chars = Array(clean)
    }
    private var current: Character? { index < chars.count ? chars[index] : nil }
    private mutating func spaces() { while current?.isWhitespace == true { index += 1 } }
    private mutating func accept(_ c: Character) -> Bool {
        spaces()
        if current == c { index += 1; return true }
        return false
    }
    static func parse(_ text: String) throws -> Scalar {
        var parser = try NumericExpression(text)
        return try parser.value()
    }
    mutating func value() throws -> Scalar {
        let tree = try sum()
        spaces()
        guard current == nil else { throw ZError("第 \(index+1) 个字符未能解析，乘法要写 *。") }
        return tree
    }
    private mutating func sum() throws -> Scalar {
        var n = try product()
        while true {
            if accept("+") { n = .binary("+",n,try product()) }
            else if accept("-") { n = .binary("-",n,try product()) }
            else { return n }
        }
    }
    private mutating func product() throws -> Scalar {
        var n = try unary()
        while true {
            if accept("*") { n = .binary("*",n,try unary()) }
            else if accept("/") { n = .binary("/",n,try unary()) }
            else { return n }
        }
    }
    private mutating func unary() throws -> Scalar {
        nesting += 1;defer { nesting -= 1 }
        guard nesting <= 36 else { throw ZError("表达式嵌套过深。") }
        if accept("-") { return .negative(try unary()) }
        if accept("+") { return try unary() }
        let n = try atom()
        if accept("^") { return .call("pow",[n,try unary()]) }
        return n
    }
    private mutating func identifier() throws -> String {
        let start = index
        guard let c = current,c.isLetter || c == "_" else { throw ZError("需要变量名或函数名。") }
        while current?.isLetter == true || current?.isNumber == true || current == "_" { index += 1 }
        return String(chars[start..<index])
    }
    private mutating func atom() throws -> Scalar {
        if accept("(") {
            let result = try sum()
            guard accept(")") else { throw ZError("缺少右括号。") }
            return result
        }
        let start = index
        guard let c = current else { throw ZError("缺少数值或变量。") }
        if c.isNumber || c == "." {
            while current?.isNumber == true || current == "." { index += 1 }
            if current == "e" || current == "E" {
                index += 1
                if current == "+" || current == "-" { index += 1 }
                while current?.isNumber == true { index += 1 }
            }
            guard let n = Double(String(chars[start..<index])),n.isFinite else { throw ZError("数值格式或范围无效。") }
            return .number(n)
        }
        var name = try identifier()
        let direct = name == "swift" && accept(".")
        if direct { spaces(); name = try identifier() }
        if accept("(") {
            var args = [try sum()]
            while accept(",") { args.append(try sum()) }
            guard accept(")") else { throw ZError("函数括号不完整。") }
            _ = try SwiftBridge.resolve(name,count:args.count)
            return .call(name,args)
        }
        if direct { throw ZError("swift. 后需要函数调用。") }
        if ["pi","π"].contains(name) { return .number(.pi) }
        if name == "e" { return .number(exp(1.0)) }
        return .variable(name)
    }
}
enum LogicLine {
    case bind(String,Scalar)
    case show(Scalar)
    case test(String,Scalar,String,Scalar)
    case proposition(Proposition)
    case fact(String,Scalar,String,Scalar)
    static func lines(_ text: String) -> [String] {
        var lines = [String]()
        for raw in text.components(separatedBy:.newlines) {
            var row = "",quoted = false, escaped = false
            let c = Array(raw)
            for i in c.indices {
                let ch = c[i]
                if escaped { row.append(ch);escaped = false;continue }
                if quoted && ch == "\\" { row.append(ch);escaped = true;continue }
                if ch == "\"" { quoted.toggle() }
                if !quoted,ch == "/",i+1 < c.count,c[i+1] == "/" { break }
                if !quoted && (ch == ";" || ch == "；") {
                    if !row.tidy.isEmpty { lines.append(row.tidy) }
                    row = ""
                } else { row.append(ch) }
            }
            if !row.tidy.isEmpty { lines.append(row.tidy) }
        }
        return lines
    }
    static func parse(_ raw: String) throws -> LogicLine {
        var input = raw.tidy
        if let p = try Proposition.parse(input) { return .proposition(p) }
        if input.hasPrefix("fact("),input.hasSuffix(")") {
            let content = String(input.dropFirst(5).dropLast()).tidy
            var quoted = false,escaped = false
            for i in content.indices {
                let c = content[i]
                if escaped { escaped = false;continue }
                if c == "\\" { escaped = true;continue }
                if c == "\"" { quoted.toggle() }
                if c == "," && !quoted {
                    let literal = String(content[..<i]).tidy
                    let predicate = String(content[content.index(after:i)...]).tidy
                    guard let name = try? JSONDecoder().decode(String.self,from:Data(literal.utf8)),!name.tidy.isEmpty,
                          case .test(_,let a,let op,let b) = try parse("check("+predicate+")") else { break }
                    return .fact(name,a,op,b)
                }
            }
            throw ZError("fact 需要一个双引号命题和一个数值比较。")
        }
        for command in ["assume","check","show"] where input.hasPrefix(command+"(") {
            guard input.hasSuffix(")") else { throw ZError("缺少右括号。") }
            var body = String(input.dropFirst(command.count+1).dropLast())
            if command == "show" { return .show(try NumericExpression.parse(body)) }
            body = body.replacingOccurrences(of:"≤",with:"<=").replacingOccurrences(of:"≥",with:">=").replacingOccurrences(of:"≠",with:"!=")
            for op in ["<=",">=","==","!=","<",">"] {
                if let sep = body.range(of:op) {
                    return .test(command,try NumericExpression.parse(String(body[..<sep.lowerBound])),op,
                                 try NumericExpression.parse(String(body[sep.upperBound...])))
                }
            }
            throw ZError("\(command) 内需要两个数值和一个比较符号。")
        }
        let declared = input.hasPrefix("let ") || input.hasPrefix("let\t")
        if declared { input = String(input.dropFirst(4)).tidy }
        if let sep = input.firstIndex(of:"=") {
            let name = String(input[..<sep]).tidy
            guard let f = name.first,f.isLetter || f == "_",
                  name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }),
                  !["pi","e","π","swift","let"].contains(name) else { throw ZError("变量名不合法或已保留。") }
            return .bind(name,try NumericExpression.parse(String(input[input.index(after:sep)...])))
        }
        guard !declared else { throw ZError("let 后需要赋值。") }
        return .show(try NumericExpression.parse(input))
    }
    static func compare(_ a: Double,_ op: String,_ b: Double) -> Bool {
        switch op {
        case "==": return a == b
        case "!=": return a != b
        case "<=": return a <= b
        case ">=": return a >= b
        case "<": return a < b
        default: return a > b
        }
    }
}

struct Calculation: Identifiable {
    var id: Int
    var node: String
    var expression: String
    var name: String
    var result: Double
    var uses: [String]
    var check = ""
}
struct Evaluation {
    var rows: [Calculation] = []
    var error: String?
    var failedAt: String?
    var values: [String:Double] = [:]
    var deductions = Deductions()
    init(_ order: [Vertex]) {
        for item in order where !item.calc.isEmpty {
            for input in LogicLine.lines(item.calc) {
                do {
                    var used = [String](),name = "",test = ""
                    let result: Double
                    switch try LogicLine.parse(input) {
                    case .bind(let variable,let expr):
                        guard values[variable] == nil else { throw ZError("变量 \(variable) 已定义。") }
                        result = try expr.evaluate(values,&used)
                        values[variable] = result;name = variable
                    case .show(let expr): result = try expr.evaluate(values,&used)
                    case .proposition(let p):
                        let outcome = try deductions.step(p)
                        used = outcome.uses;test = outcome.label;result = 1
                    case .fact(let label,let lhs,let op,let rhs):
                        let a = try lhs.evaluate(values,&used), b = try rhs.evaluate(values,&used)
                        guard LogicLine.compare(a,op,b) else { throw ZError("数值条件不成立，无法确认「\(label)」。") }
                        try deductions.learn(label);test = "数值命题成立"; result = 1
                    case .test(let label,let lhs,let op,let rhs):
                        let a = try lhs.evaluate(values,&used),b = try rhs.evaluate(values,&used)
                        test = label == "assume" ? "前提" : "校验"
                        guard LogicLine.compare(a,op,b) else { throw ZError("\(test)不成立，左值 \(a)，右值 \(b)。") }
                        result = 1
                        test += "通过"
                    }
                    rows.append(Calculation(id:rows.count,node:item.id,expression:input,name:name,result:result,uses:used,check:test))
                } catch {
                    self.error = "「\(item.title)」\(input)  ·  \(error.localizedDescription)"
                    failedAt = item.id; return
                }
            }
        }
    }
}
extension NetworkGraph {
    func compute(_ root: String) -> Evaluation { Evaluation(walk(root).map(\.node)) }
}
