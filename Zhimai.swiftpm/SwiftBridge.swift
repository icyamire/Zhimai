import Foundation

// 在这里登记原生函数。call 是本机真正执行的 Swift 闭包。
// body 是可独立编译的等价代码，形参 a 为 [Double]。省略时仅允许在本机运行。
struct SwiftFunction {
    let name: String
    let arity: ClosedRange<Int>
    let body: String?
    let call: ([Double]) throws -> Double
    init(_ name: String, _ arity: ClosedRange<Int>, body: String? = nil,
         call: @escaping ([Double]) throws -> Double) {
        self.name = name; self.arity = arity; self.body = body; self.call = call
    }
    func check(_ count: Int) throws {
        guard arity.contains(count), name != "dot" || count.isMultiple(of:2) else {
            throw ZError("swift.\(name) 参数数量不符，请查看接口表。")
        }
    }
}

enum SwiftBridge {
    // 扩展示范。为保持两种运行方式一致，改动后同时测试 call 和 body。
    static let extensions: [SwiftFunction] = [
        SwiftFunction("lerp",3...3,body:"return a[0] + (a[1] - a[0]) * a[2]") { a in
            a[0] + (a[1] - a[0]) * a[2]
        },
        SwiftFunction("degrees",1...1,body:"return a[0] * 180.0 / Double.pi") { a in
            a[0] * 180.0 / Double.pi
        },
        SwiftFunction("hypot",2...2,body:"return Foundation.hypot(a[0], a[1])") { a in
            Foundation.hypot(a[0],a[1])
        }
    ]
    private static func unary(_ name: String, _ symbol: String,
                              _ f: @escaping (Double)->Double) -> SwiftFunction {
        SwiftFunction(name,1...1,body:"return \(symbol)(a[0])") { a in f(a[0]) }
    }
    private static func science(_ name: String,_ range: ClosedRange<Int>, _ impl: String) -> SwiftFunction {
        SwiftFunction(name,range,body:impl) { a in
            guard let value = try Science.evaluate(name,a) else { throw ZError("科学计算接口未注册。") }
            return value
        }
    }
    static let functions: [SwiftFunction] = [
        unary("sin","Foundation.sin",sin), unary("cos","Foundation.cos",cos),
        unary("tan","Foundation.tan",tan), unary("asin","Foundation.asin",asin),
        unary("acos","Foundation.acos",acos), unary("atan","Foundation.atan",atan),
        unary("sqrt","Foundation.sqrt",sqrt), unary("abs","Swift.abs",abs),
        unary("exp","Foundation.exp",exp), unary("log","Foundation.log",log),
        unary("ln","Foundation.log",log), unary("round","Foundation.round",round),
        unary("ceil","Foundation.ceil",ceil), unary("floor","Foundation.floor",floor),
        SwiftFunction("pow",2...2,body:"return Foundation.pow(a[0], a[1])") { pow($0[0],$0[1]) },
        SwiftFunction("min",1...128,body:"return a.min()!") { $0.min()! },
        SwiftFunction("max",1...128,body:"return a.max()!") { $0.max()! },
        science("dot",2...128,"""
        let n = a.count / 2
        return (0..<n).reduce(0.0) { sum, i in sum + a[i] * a[n+i] }
        """),
        science("norm",1...128,"return sqrt(a.reduce(0.0) { $0 + $1 * $1 })"),
        science("mean",1...128,"return a.reduce(0.0,+) / Double(a.count)"),
        science("stdev",2...128,"""
        let avg = a.reduce(0.0,+) / Double(a.count)
        let centered = a.map { $0 - avg }
        let squares = centered.reduce(0.0) { $0 + $1 * $1 }
        return sqrt(squares / Double(a.count - 1))
        """),
        science("det2",4...4,"return a[0] * a[3] - a[1] * a[2]")
    ] + extensions

    static func resolve(_ name: String, count: Int) throws -> SwiftFunction {
        let matches = functions.filter { $0.name == name }
        guard matches.count == 1, let f = matches.first else {
            throw ZError("swift.\(name) 未登记或重复登记。请检查 SwiftBridge.swift。")
        }
        try f.check(count);return f
    }
    static func invoke(_ name: String,_ values: [Double]) throws -> Double {
        let function = try resolve(name,count:values.count)
        return try function.call(values)
    }
}
