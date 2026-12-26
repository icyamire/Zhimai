import Foundation

private struct Fragment {
    let line: String
    let origin: String
    let page: Int
    let tag: String?
    let section: String
    let score: Int
    let data: Bool
}
extension NetworkGraph {
    // 仅用本地规则分拣，所有连线均可以回查来源。
    @discardableResult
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
                    let isData = number || (reference?.location == 0 && !conclusion) || lower.hasPrefix("数据")
                    let section = conclusion ? "结论与解释" : (method ? "方法与推导" : "背景与论证")
                    let score = conclusion ? 3 : (method ? 1 : 2)
                    parts.append(Fragment(line:s, origin:"\(name) · 第 \(p+1) 页 · 第 \(l+1) 行", page:p,tag:tag,section:section,score:score,data:isData))
                }
            }
        }
        guard !parts.isEmpty else { throw ZError("没有读到文字。扫描件请先用实况文本提取文字，再粘贴。") }
        var logic = Vertex(kind:.group,title:"逻辑层 · "+name,body:"按论证作用分组，可点进每句话核查来源、修改链接。")
        var data = Vertex(kind:.group,title:"数据层 · "+name,body:"数字和图表片段按原文顺序保存。")
        var groups = ["背景与论证","方法与推导","结论与解释"].map { Vertex(kind:.group,title:$0) }
        let earlier = Dictionary(grouping:items.filter { $0.kind == .logic && !$0.body.tidy.isEmpty }, by:{ $0.body.key })
        var papers = [Vertex](), tableRefs = [String:[String]](), byPosition = [Int:String]()
        var candidate: (id:String,text:String,score:Int)?
        for (i,f) in parts.enumerated() where f.data {
            let src = Vertex(kind:.source,title:"原文位置",body:f.line,origin:f.origin)
            let datum = Vertex(kind:.data,title:f.line.short,body:f.line,children:[src.id],origin:f.origin)
            papers += [src,datum]; data.children.append(datum.id)
            byPosition[i] = datum.id
            if let k = f.tag { tableRefs[k, default:[]].append(datum.id) }
        }
        for (i,f) in parts.enumerated() where !f.data || f.score == 3 {
            let src = Vertex(kind:.source,title:"原文位置",body:f.line,origin:f.origin)
            var refs = f.tag.flatMap { tableRefs[$0] } ?? []
            if let same = byPosition[i] { refs.append(same) }
            let direct = !refs.isEmpty
            if refs.isEmpty {
                refs = [i-1,i+1,i-2,i+2].compactMap { k -> String? in
                    guard parts.indices.contains(k), parts[k].page == f.page else { return nil }
                    return byPosition[k]
                }
            }
            let why = refs.isEmpty ? "" : (direct ? " · 同句或同图表号，待核对" : " · 相邻数据，待核对")
            let sameClaims = (earlier[f.line.key] ?? []).prefix(5).map(\.id)
            let v = Vertex(kind:.logic,title:f.line.short,body:f.line,children:[src.id],links:(refs+sameClaims).unique,origin:f.origin+why)
            papers += [src,v]
            if let g = groups.firstIndex(where:{ $0.title == f.section }) { groups[g].children.append(v.id) }
            if candidate == nil || f.score >= (candidate?.score ?? 0) { candidate = (v.id,v.body,f.score) }
        }
        for group in groups where !group.children.isEmpty { papers.append(group); logic.children.append(group.id) }
        let root = Vertex(kind:.paper,title:name,body:candidate?.text ?? "只发现数据，请手动补充观点。",children:[logic.id,data.id],links:candidate.map { [$0.id] } ?? [],origin:"本地规则提取 · 核心观点候选，需人工核对",root:true)
        items += papers + [logic,data,root]
        // 每篇论文的两个层次分别保留，汇总图通过引用聚合，删除目录不会删除原文。
        for (id,label,branch) in [("atlas-logic","全部论文 · 逻辑图",logic),("atlas-data","全部论文 · 数据图",data)] {
            var index = self[id] ?? Vertex(id:id,kind:.group,title:label,body:"跨论文目录，点击下方引用可进入各篇论文。",root:true)
            if index.kind == .group { index.links.append(branch.id); save(index) }
        }
        return root.id
    }
}
