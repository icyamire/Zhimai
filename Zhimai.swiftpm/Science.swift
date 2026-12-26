import Foundation
#if canImport(Accelerate)
import Accelerate
#endif

// 同一组函数保留 Swift 参考实现，iPad 上向量内积交给 Accelerate。
enum Science {
    static var engine: String {
        #if canImport(Accelerate)
        return "双精度 · Swift / Accelerate"
        #else
        return "双精度 · Swift"
        #endif
    }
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
    static func evaluate(_ name: String, _ args: [Double]) throws -> Double? {
        guard !args.isEmpty else { return nil }
        switch name {
        case "dot":
            guard args.count.isMultiple(of:2) else { throw ZError("dot 要求两个等长向量，参数总数必须为偶数。") }
            let n = args.count/2
            return inner(Array(args.prefix(n)),Array(args.suffix(n)))
        case "norm":
            return sqrt(inner(args,args))
        case "mean":
            return args.reduce(0,+)/Double(args.count)
        case "stdev":
            guard args.count >= 2 else { throw ZError("样本标准差至少需要两个观测。") }
            let avg = args.reduce(0,+)/Double(args.count)
            let centered = args.map { $0-avg }
            return sqrt(inner(centered,centered)/Double(args.count-1))
        case "det2":
            guard args.count == 4 else { throw ZError("det2 需要按行填写 2×2 矩阵的四个元素。") }
            return args[0]*args[3]-args[1]*args[2]
        default: return nil
        }
    }
}
