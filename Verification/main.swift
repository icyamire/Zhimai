import Foundation

var count = 0
func expect(_ success: Bool,_ name: String) {
    if !success { fatalError("FAILED \(name)") }
    count += 1;print("OK \(count)  \(name)")
}
func rejected(_ test: () throws -> Void) -> Bool {
    do { try test();return false } catch { return true }
}
let path = ProcessInfo.processInfo.environment["ZHIMAI_GRAPH"] ?? "../../Zhimai-Nodes/Library/Graph.md"
let fixture = try LogicDocument.parse(String(contentsOfFile:path,encoding:.utf8),format:.markdown)
let graph = NetworkGraph(items:fixture.nodes)
try graph.validate()
expect(graph.courses.count == 3,"courses")
expect(graph.items.filter { $0.kind == .concept }.count == 18,"knowledge")
expect(graph.items.filter { $0.kind == .chain }.count == 4,"chains")
let exercises = graph.roots.filter { $0.kind == .exercise }
expect(exercises.count == 10,"exercises")
let papers = graph.roots.filter { $0.kind == .paper }
expect(papers.count == 2,"papers")
for v in exercises {
    let run = graph.compute(v.id)
    expect(run.error == nil && !run.rows.isEmpty, v.title+" \(run.error ?? "")")
}
func value(_ id: String, _ key: String, _ source: NetworkGraph = graph) -> Double {
    source.compute("ex-example-"+id).values[key] ?? .nan
}
func close(_ a: Double,_ b: Double) -> Bool { abs(a-b)<1e-9 }
expect(close(value("angle","similarity"),0.8) && close(value("angle","angle"),36.86989764584402),"angle")
expect(close(value("fit","beta"),5),"least squares")
expect(value("sine","error") < value("sine","upper"),"Taylor bound")
expect(close(value("multivar","dz"),9),"chain rule")
expect(close(value("minimum","minimum"),-6),"minimum")
expect(close(value("area","area"),1/6),"area")
expect(close(value("columns","det"),0),"determinant")
expect(close(value("correlation","r"),-1),"correlation")
expect(close(graph.compute(papers[0].id).values["change"]!,3.7),"paper 1")
expect(close(graph.compute(papers[1].id).values["change"]!,-0.2),"paper 2")
let claim = graph[papers[0].links[0]]!
expect(claim.links.count == 2 && claim.links.allSatisfy { graph[$0]?.kind == .data },"reference by table")
expect(graph[claim.children[0]]?.origin.contains("第 2 页") == true,"source page")
var more = graph
let added = try more.addPaper(title:"实验",pages:["采用新方法。\n基线 96%。\n结论：准确率为 98%。"])
try more.validate()
expect(more.walk(added).filter { $0.node.kind == .data }.count == 2,"numbers separated")
expect(more[added]?.body.contains("98%") == true,"numeric conclusion retained")
expect(rejected { _ = try more.addPaper(title:"空",pages:[" "]) },"scanned page feedback")
var modified = graph
let root = "ex-example-angle"
var input = graph[graph[root]!.children[0]]!
input.calc = "u1=1\nu2=0\nv1=0\nv2=1";modified.save(input)
expect(close(value("angle","angle",modified),90),"changed inputs")
expect(close(value("fit","beta",modified),5),"unrelated chain unchanged")
var loop = modified
var cyclic = loop[root]!
cyclic.children.append(root);loop.save(cyclic)
expect(rejected { try loop.validate() },"downward cycle rejected")
var dangling = graph
var bad = dangling[root]!
bad.links = ["missing"];dangling.save(bad)
expect(rejected { try dangling.validate() },"dangling edge rejected")
var code = Vertex(kind:.calculation,title:"Test")
code.calc = "v=-2^2+2^3^2\nw=√"
let expr = Evaluation([code])
expect(expr.values["v"] == 508 && expr.error != nil,"precedence and unsupported symbols")
for calc in ["x=1/0","x=sqrt(-1)","x=1\nx=2","x=abs(z)","x=exp(9999)","x=run(42)"] {
    code.calc = calc;expect(Evaluation([code]).error != nil,"reject "+calc)
}
var book = Timeline(graph:graph)
let original = book.current
try book.record(modified,note:"参数修改")
book.current = original
try book.record(more,note:"另一分支")
expect(book.history[1].parent == book.history[2].parent,"branches share a parent")
let decoded = try JSONDecoder().decode(Timeline.self,from:JSONEncoder().encode(book))
try decoded.validate()
expect(decoded.head.graph == more && decoded.history[0].graph == graph,"JSON round trip")
var trim = Timeline(graph:NetworkGraph())
for n in 0...45 { try trim.record(NetworkGraph(),note:String(n)) }
try trim.validate()
expect(trim.history.count == 40,"history limit")
let draft = try GraphDraft.parse(GraphDraft.example)
let preview = try draft.merge(into:graph,reuse:true,link:root)
expect(preview.added == 3 && preview.exercise != nil && preview.graph[preview.id]!.links == [root],"draft adds chain, exercise and link")
let result = preview.graph.compute(preview.id)
expect(close(result.values["approx"]!,1.105) && result.values["err"]! < result.values["bound"]!,"draft calculation")
let again = try draft.merge(into:preview.graph,reuse:true)
expect(again.added == 0 && again.reused == 3,"reuse")
var invalid = draft
invalid.nodes[0].requires = ["unknown"]
expect(rejected { _ = try invalid.merge(into:graph,reuse:true) },"bad prerequisites")
invalid = draft;invalid.nodes[1].calc = "test=1/0"
expect(rejected { _ = try invalid.merge(into:graph,reuse:true) },"invalid math")
var reduced = preview.graph
reduced.remove(preview.id);try reduced.validate()
expect(reduced[preview.exercise!] != nil && reduced.compute(preview.exercise!).rows.count == 4,"independent example")
let req = "GET /auth/callback?code=TEST&state=abc&client_id=issued HTTP/1.1\r\nHost: 127.0.0.1:1234\r\n\r\n"
let params = PlanAPI.callback(req,port:1234,state:"abc")!
let exchange = try PlanAPI.exchange(params,saved:nil)
expect(exchange.0 == "issued" && exchange.1 == "TEST","local callback")
expect(PlanAPI.callback(req,port:1234,state:"no") == nil && PlanAPI.callback(req,port:9876,state:"abc") == nil,"state and port")
expect(rejected { _ = try PlanAPI.exchange(params,saved:"other") },"wrong client")
expect(rejected { _ = try PlanAPI.exchange(["error":"access_denied"],saved:nil) },"access denied")
expect(PlanAPI.form(["test":"a&+/%"]) == "test=a%26%2B%2F%25","form escaping")
var parser = StreamText()
_ = try parser.event(#"data: {"type":"response.output_text.delta","delta":"JSON"}"#)
let complete = try parser.event(#"data: {"type":"response.completed"}"#)
expect(complete == "JSON","read completion")
expect(rejected { _ = try parser.event(#"data: {"type":"response.incomplete"}"#) },"ignore partial")
for (expr,expected) in [("norm(3,4)",5.0),("dot(1,2,2,1)",4),("mean(1,2,3)",2),("stdev(1,2,3)",1),("det2(1,2,3,4)",-2)] {
    code.calc = "answer="+expr
    expect(close(Evaluation([code]).values["answer"] ?? .nan,expected),expr)
}
code.calc = "x=dot(1,2,3)"
expect(Evaluation([code]).error != nil,"uneven input")
var formulaOnly = graph
_ = try formulaOnly.addPaper(title:"数据",pages:["125.45%"])
try formulaOnly.validate()
expect(formulaOnly.roots.last(where:{ $0.kind == .paper })?.links.isEmpty == true,"do not fabricate a conclusion")
let ref = graph.incoming("point-dot").map { graph.anchor($0.id) }
expect(ref.contains("ex-example-angle"),"backlink to example")
let standalone = Vertex(kind:.calculation,title:"unrelated",calc:"other=4",root:true)
var jumped = graph
jumped.save(standalone)
var withLink = graph[root]!
withLink.links.append(standalone.id);jumped.save(withLink);try jumped.validate()
expect(jumped.compute(root).values["other"] == nil,"cross-link does not execute")
expect(graph["atlas-logic"]?.links.count == 2 && graph["atlas-data"]?.links.count == 2,"separate paper indexes")
let common = graph.items.filter { $0.kind == .logic && $0.body.hasPrefix("假设") }
expect(common.count == 2 && common[1].links.contains(common[0].id),"cross-paper claim")
let full = try LogicDocument(graph,focus:nil,scope:.library)
let md = full.markdown()
let logic = full.source()
let docMD = try LogicDocument.parse(md,format:.markdown)
let docLogic = try LogicDocument.parse(logic,format:.logic)
expect(docMD.nodes == full.nodes && docMD.external == full.external,"entire Markdown graph round trip")
expect(docLogic.nodes == full.nodes && docLogic.source() == logic,"entire logic program round trip")
expect(!md.contains("zhimai.pad") && !md.contains("children\":") && md.contains("](#n-"),"readable Markdown")
let angle = try LogicDocument(graph,focus:input.id,scope:.chain)
let leaf = try LogicDocument(graph,focus:input.id,scope:.node)
let updatedLeaf = try leaf.merge(into:graph,update:true)
expect(updatedLeaf.graph == graph,"update one node without losing its parent")
let standaloneRoot = try LogicDocument(graph,focus:root,scope:.node)
let updatedRoot = try standaloneRoot.merge(into:graph,update:true)
expect(updatedRoot.graph == graph && standaloneRoot.nodes.count == 1,"update one root without deleting descendants")
let independent = try LogicDocument.parse(angle.markdown(),format:.markdown).merge(into:NetworkGraph(),update:false)
expect(close(independent.graph.compute(independent.focus).values["similarity"]!,0.8),"round trip external references")
let independent2 = try angle.merge(into:graph,update:false)
expect(independent2.focus != root && independent2.graph[root] == graph[root] && independent2.unresolved == 0,"duplicate isolated tree")
let unit = try LogicDocument.parse(LogicDocument.example,format:.logic)
let unitRun = Evaluation(unit.nodes)
expect(unitRun.error == nil && unitRun.values["length"] == 1 && unitRun.rows.filter { !$0.check.isEmpty }.count == 6,"native unit vector")
let badMath = LogicDocument.example.replacingOccurrences(of:"let x = 3",with:"let x = 0").replacingOccurrences(of:"let y = 4",with:"let y = 0")
let zero = try LogicDocument.parse(badMath,format:.logic)
let failed = Evaluation(zero.nodes)
expect(failed.failedAt == "length-rule" && failed.values["ux"] == nil,"stop on false premise")
let unitMD = unit.markdown()
let edited = try LogicDocument.parse(unitMD.replacingOccurrences(of:"let x = 3",with:"let x = 0"),format:.markdown)
expect(Evaluation(edited.nodes).values["r"] == 4,"edit parameter as plain text")
let openMD = "# 三角形\n\n求斜边。\n\n## 两条直角边\n\n```swift\nlet x = 3\nlet y = 4\n```\n\n## 计算\n\n```swift\nlet c = swift.hypot(x,y)\ncheck(c == 5)\n```\n"
let generic = try LogicDocument.outline(openMD)
expect(generic.nodes.count == 3 && Evaluation(generic.nodes).values["c"] == 5,"ordinary Markdown with no metadata")
expect(rejected { _ = try LogicDocument.parse(LogicDocument.example+"\nlet blocked = swift.unknown(0)",format:.logic) },"unknown native")
expect(rejected { _ = try LogicDocument.parse(LogicDocument.example+"\nuse(\"missing\")",format:.logic) },"unresolved link")
expect(rejected { _ = try LogicDocument.parse(LogicDocument.example+"\nnode(\"unit\",\"数据\",\"dup\")",format:.logic) },"duplicate id")
expect(rejected { _ = try LogicDocument.parse(unitMD+"\n```swift\nshow(1)",format:.markdown) },"open fence")
let special = Vertex(id:"ed_\u{4f60}[]/%3B",kind:.concept,title:"含[方括号] & <文字>、\"双引号\"",body:"一\n\n# 标题\n> 引文\n```swift\nlet z = 0\n```\n\\(print(12345))\n",courses:["一、二"],calc:"let 半径 = 2\nshow(半径^2)",root:true)
let special2 = Vertex(kind:.chain,title:"<T>",links:[special.id],root:true)
let tricky = try LogicDocument(NetworkGraph(items:[special,special2]),focus:nil,scope:.library)
let backSpecial = try LogicDocument.parse(tricky.markdown(),format:.markdown)
let sourceSpecial = try LogicDocument.parse(tricky.source(),format:.logic)
expect(backSpecial.nodes == tricky.nodes && sourceSpecial.nodes == tricky.nodes,"ids, fences, quotes and Unicode")
let spicy = try tricky.text(.swift)
expect(spicy.contains("\\\\(print(12345))"),"text is never executed")
var intense = Vertex(kind:.chain,title:"内建接口",root:true)
let ops = SwiftBridge.functions.map { f in "show(swift."+f.name+"("+Array(repeating:"0.5",count:f.arity.lowerBound).joined(separator:", ")+"))" }
intense.calc = ops.joined(separator:"\n")
let coverage = LogicDocument(nodes:[intense],external:[:])
expect(Evaluation(coverage.nodes).error == nil && Evaluation(coverage.nodes).rows.count == SwiftBridge.functions.count,"all native entry points")
for expression in ["check(1 < 0)","assume(1 == 2)","let x = swift.hypot(2)","let x = swift.FileManager(0)","show(1/0)","let x = 1 == 1"] {
    code.calc = expression;expect(Evaluation([code]).error != nil,"reject "+expression)
}
let inference = try LogicDocument.parse(LogicDocument.inferenceExample,format:.logic)
let sufficient = Evaluation(inference.nodes)
expect(sufficient.error == nil && sufficient.deductions.known.contains("数列收敛"),"rule application")
let removed = LogicDocument.inferenceExample.replacingOccurrences(of:"assume(\"数列有上界\")",with:"")
let incomplete = try LogicDocument.parse(removed,format:.logic)
let impossible = Evaluation(incomplete.nodes)
expect(impossible.error?.contains("数列有上界") == true && impossible.failedAt == "conclusion","missing premise identified")
expect(rejected { _ = try incomplete.text(.swift) },"backend rejects missing premise")
expect(unitRun.deductions.known.contains("可以归一化"),"native computation becomes named fact")
code.calc = "assume(\"A；B//C\") // comment\ncheck(\"A；B//C\")"
expect(Evaluation([code]).error == nil,"quoted punctuation safely preserved")
code.calc = "fact(\"非零\",0 != 0)\nrule(\"可除\", \"非零\")\nderive(\"可除\")"
expect(Evaluation([code]).error != nil && !Evaluation([code]).deductions.known.contains("可除"),"reject false fact")
if let dir = ProcessInfo.processInfo.environment["TEST_EXPORT_DIR"] {
    for (name,doc) in [("Sequence",inference),("UnitVector",unit),("Angle",angle),("All",full),("Native",coverage),("Escaping",tricky),("Zero",zero)] {
        for format in LogicFormat.allCases {
            let path = dir+"/"+name+(format == .outline ? "-Outline" : "")+"."+format.suffix
            try doc.text(format).write(toFile:path,atomically:true,encoding:.utf8)
        }
    }
    try openMD.write(toFile:dir+"/Outline.md",atomically:true,encoding:.utf8)
}
let folder = FileManager.default.temporaryDirectory.appendingPathComponent(fresh(),isDirectory:true)
defer { try? FileManager.default.removeItem(at:folder) }
let disk = MarkdownStore(directory:folder)
try disk.write(book)
let reopened = try disk.read()
expect(reopened.history.map(\.graph) == book.history.map(\.graph) && reopened.head.id == book.head.id,"Markdown snapshot store with branches")
let names = try FileManager.default.contentsOfDirectory(atPath:folder.path)
expect(names.filter { $0.hasSuffix(".md") }.count == 3 && names.contains("history.json"),"separate readable revisions")
var originalBook = reopened
originalBook.current = original
try disk.write(originalBook)
let rewind = try disk.read()
expect(rewind.head.graph == graph && rewind.history.count == 3,"checkout on disk")
try disk.write(Timeline(graph:graph))
let single = try FileManager.default.contentsOfDirectory(atPath:folder.path)
expect(single.count == 2,"remove obsolete revisions after index saved")
try disk.write(Timeline(graph:NetworkGraph()))
let empty = try disk.read()
expect(empty.head.graph.items.isEmpty,"empty library")
let light = unit.readingCopy()
let lightDoc = try ReadingMode.outline.read(light)
expect(!light.contains("<a id=") && !light.contains("example-length") && Evaluation(lightDoc.nodes).values["r"] == 5,"minimal Markdown export")
expect(ReadingMode.suggest(unitMD) == .markdown && ReadingMode.suggest(light) == .outline && ReadingMode.suggest(unit.source()) == .logic,"recognize three inputs")
expect(ReadingMode.suggest("一篇论文。\n方法及数据。") == .paper,"preserve paper mode")
let recoded = try LogicDocument.parse(LogicDocument.example,format:.logic).source()
let recomposed = try LogicDocument.parse(recoded,format:.logic)
expect(unit.nodes == recomposed.nodes,"logic program stable")
let windows = try LogicDocument.parse(unitMD.replacingOccurrences(of:"\n",with:"\r\n"),format:.markdown)
expect(windows.nodes == unit.nodes,"Windows line endings")
let math = try SwiftBridge.invoke("lerp",[4,8,0.25])
expect(math == 5,"custom Swift registration")
let leafCalc = try LogicDocument(graph,focus:graph[graph[root]!.children.last!]!.children.first!,scope:.node)
expect(rejected { _ = try leafCalc.text(.swift) },"explain missing variables on an isolated leaf")
let partialUpdate = try edited.merge(into:NetworkGraph(items:unit.nodes),update:true)
expect(partialUpdate.updated == unit.nodes.count && partialUpdate.graph.compute("example-length").values["r"] == 4,"update edited chain by ID")
var tall = NetworkGraph()
var previous: String?
for i in 0..<12 {
    let n = Vertex(kind:.step,title:"第 \(i+1) 层",root:i == 0)
    tall.save(n,under:previous);previous = n.id
}
let tallDoc = try LogicDocument(tall,focus:nil,scope:.library)
let tallBack = try LogicDocument.parse(tallDoc.markdown(),format:.markdown)
expect(tallDoc.nodes == tallBack.nodes,"deep branches beyond six Markdown heading levels")
let oldAI = #"{"title":"A","course":"B","goal":"C","nodes":[{"name":"D","body":"E","step":"F","calc":"z=5"}]}"#
let legacyDraft = try GraphDraft.parse(oldAI)
expect(legacyDraft.nodes.count == 1,"older AI draft compatibility")
let asMD = try LogicDocument.parse(docLogic.markdown(),format:.markdown)
expect(asMD.source() == logic,"Markdown and logic semantics agree")
let branches = try LogicDocument.parse(angle.source(),format:.logic)
expect(branches.external == angle.external && branches.nodes == angle.nodes,"external declarations survive source")
print("PASS \(count) checks. \(graph.items.count) starter nodes.")
