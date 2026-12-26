import Foundation

// 兼容网页版“课程知识库”导出的数据。引用只在导入的资料内部解析。
struct WebLibrary: Decodable {
    struct Course: Decodable { let id, name: String }
    struct Topic: Decodable {
        let id, name, body, math: String
        let courses, pre: [String]
    }
    struct Step: Decodable { let ref, why, expr: String; let calc: String? }
    struct Chain: Decodable { let id, name, goal: String; let steps: [Step] }
    struct Question: Decodable {
        let id, name, question, answer, chain: String
        let steps: [Step]
        let parameters: String?
    }
    let format: String
    let courses: [Course]
    let points: [Topic]
    let chains: [Chain]
    let exercises: [Question]?

    func graph() throws -> NetworkGraph {
        guard format == "zhimai.pkm.1", points.count + chains.count + (exercises?.count ?? 0) < 20000 else {
            throw ZError("无法识别课程数据。")
        }
        var g = NetworkGraph()
        let titles = Dictionary(courses.map { ($0.id,$0.name) }, uniquingKeysWith: { a,_ in a })
        for p in points {
            g.items.append(Vertex(id:"point-"+p.id, kind:.concept, title:p.name, body:p.body, courses:p.courses.compactMap { titles[$0] }, math:p.math, links:p.pre.map { "point-"+$0 }, root:true))
        }
        let topics = Dictionary(g.items.map { ($0.id,$0) }, uniquingKeysWith: { a,_ in a })
        func append(_ value: Vertex, steps: [Step], params: String = "") {
            var root = value
            if !params.isEmpty {
                let inputs = Vertex(kind:.calculation, title:"题目参数", body:"修改参数会联动重算，参考答案保留原题结果。",calc:params)
                g.items.append(inputs);root.children.append(inputs.id)
            }
            for (i,s) in steps.enumerated() {
                let key = "point-"+s.ref, topic = topics[key]
                let courseNames = topic?.courses ?? []
                root.courses = (root.courses + courseNames).unique
                var v = Vertex(kind:.step, title:"\(i+1) · "+(topic?.title ?? "步骤"), body:s.why, courses:courseNames, math:s.expr, links:[key])
                if let calc = s.calc, !calc.isEmpty {
                    let c = Vertex(kind:.calculation,title:"数值代入",math:s.expr,calc:calc)
                    v.children.append(c.id);g.items.append(c)
                }
                g.items.append(v);root.children.append(v.id)
            }
            g.items.append(root)
        }
        for c in chains { append(Vertex(id:"chain-"+c.id,kind:.chain,title:c.name,body:c.goal,root:true), steps:c.steps) }
        for x in exercises ?? [] {
            let chain = x.chain.isEmpty ? [] : ["chain-"+x.chain]
            append(Vertex(id:"ex-"+x.id,kind:.exercise,title:x.name,body:x.question,links:chain,answer:x.answer,root:true),steps:x.steps,params:x.parameters ?? "")
        }
        try g.validate()
        return g
    }
}
