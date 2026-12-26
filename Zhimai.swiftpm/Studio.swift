import SwiftUI

extension Kind {
    var tint: Color {
        switch self {
        case .concept,.logic: return .indigo
        case .exercise,.step: return .teal
        case .calculation,.data: return .orange
        case .paper,.source: return .blue
        case .chain,.group: return .purple
        case .system: return .secondary
        }
    }
}
extension View {
    func paperCard() -> some View {
        padding(16).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:17))
    }
}
struct NodeRow: View {
    @EnvironmentObject private var store: Workspace
    let item: Vertex
    var indent = 0
    var detail = false
    var body: some View {
        Button { store.visit(item.id) } label: {
            HStack(alignment:.center,spacing:12) {
                Image(systemName:item.kind.icon).frame(width:25).foregroundStyle(item.kind.tint)
                VStack(alignment:.leading,spacing:5) {
                    Text(item.title).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(3)
                    if detail {
                        let preview = [item.body,item.math,item.calc].filter { !$0.isEmpty }.joined(separator:"  ")
                        if !preview.isEmpty { Text(preview).font(.subheadline).lineLimit(3).foregroundStyle(.secondary) }
                    }
                    Text("\(item.kind.rawValue)  ·  下层 \(item.children.count)  ·  引用 \(item.links.count)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName:"chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.leading,CGFloat(indent)*18).padding(.vertical,7).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
struct ReaderView: View {
    @EnvironmentObject private var store: Workspace
    let item: Vertex
    @State private var mode = 0
    @State private var answer = false
    @State private var depth = 1
    private var graph: NetworkGraph { store.graph }
    private var parentID: String { graph.anchor(item.id) }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:15) {
                header
                Button { store.panel = .exchange(item.id,.branch) } label: {
                    HStack {
                        Label("逻辑与导出",systemImage:"chevron.left.forwardslash.chevron.right")
                        Spacer()
                        Text("Markdown · Swift").font(.caption)
                        Image(systemName:"chevron.right").font(.caption)
                    }.frame(maxWidth:.infinity)
                }.buttonStyle(.bordered)
                Picker("内容",selection:$mode) {
                    Text("透传").tag(0)
                    Text("导图").tag(1)
                    Text("演算").tag(2)
                }.pickerStyle(.segmented)
                switch mode {
                case 0: detail
                case 1: LocalMap(item:item)
                default: RunView(root:parentID,focus:item.id)
                }
            }.frame(maxWidth:940).padding()
                .frame(maxWidth:.infinity)
        }
        .background(Color(uiColor:.systemGroupedBackground))
        .navigationTitle(item.kind.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { bar }
        .onAppear { answer = graph.rules.showAnswers;depth = graph.rules.depth }
        .onChange(of:graph.rules) { _,new in depth = new.depth;answer = new.showAnswers }
    }
    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItemGroup(placement:.topBarLeading) {
            Button { store.back() } label: { Label("返回轨迹",systemImage:"arrow.uturn.backward") }.disabled(store.trail.isEmpty)
            if let up = graph.parents(item.id).first {
                Button { store.visit(up.id) } label: { Label("上层",systemImage:"arrow.up.circle") }
            }
        }
        ToolbarItemGroup(placement:.primaryAction) {
            Button { store.panel = .assistant(item.id) } label: { Label("AI 建图",systemImage:"sparkles") }
            Button { store.panel = .edit(item,nil) } label: { Label("编辑",systemImage:"square.and.pencil") }
            Menu {
                addMenu
                Divider()
                Button("逻辑与导出",systemImage:"doc.text") { store.panel = .exchange(item.id,.branch) }
                Button("GitHub 同步与贡献",systemImage:"arrow.triangle.branch") { store.panel = .github }
                Button("导入",systemImage:"square.and.arrow.down") { store.panel = .input }
                Button("备份",systemImage:"square.and.arrow.up") { store.panel = .backup }
                Button("版本与分支",systemImage:"clock.arrow.circlepath") { store.panel = .history }
                Button("可调规则",systemImage:"slider.horizontal.3") { store.panel = .rules }
            } label: { Label("更多",systemImage:"ellipsis.circle") }
        }
    }
    @ViewBuilder private var addMenu: some View {
        ForEach([Kind.group,.step,.calculation,.exercise,.data,.logic,.source],id:\.self) { kind in
            Button("加入"+kind.rawValue,systemImage:kind.icon) { store.create(kind,under:item) }
        }
    }
    private var header: some View {
        VStack(alignment:.leading,spacing:11) {
            if let parent = graph.parents(item.id).first {
                Button { store.visit(parent.id) } label: {
                    Label(parent.title.short,systemImage:"arrow.turn.left.up").font(.subheadline)
                }
            }
            HStack {
                Label(item.kind.rawValue,systemImage:item.kind.icon).font(.subheadline.bold()).foregroundStyle(item.kind.tint)
                if !item.courses.isEmpty { Text(item.courses.joined(separator:" · ")).font(.caption).foregroundStyle(.secondary) }
            }
            Text(item.title).font(.title.bold()).textSelection(.enabled)
            if !item.body.isEmpty && item.body != item.title {
                Text(item.body).lineSpacing(5).textSelection(.enabled)
            }
            if !item.math.isEmpty { Text(item.math).font(.system(.body,design:.serif)).textSelection(.enabled).foregroundStyle(.indigo) }
            if !item.calc.isEmpty {
                Text(item.calc).font(.system(.body,design:.monospaced)).textSelection(.enabled)
                Button("查看整条链的计算") { mode = 2 }.font(.subheadline)
            }
            if !item.origin.isEmpty { Text(item.origin).font(.footnote).foregroundStyle(.secondary) }
            if !item.answer.isEmpty {
                Divider()
                DisclosureGroup("原题参考答案",isExpanded:$answer) {
                    Text(item.answer).frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled).padding(.top,6)
                }
            }
            if item.kind == .logic, graph[parentID]?.kind == .paper {
                Button("设为论文核心观点") { pinClaim() }.buttonStyle(.bordered)
            }
            if item.kind == .system {
                Button("调整运行规则",systemImage:"slider.horizontal.3") { store.panel = .rules }
                if let snippet = SourceIndex.excerpts[item.origin] {
                    DisclosureGroup("查看随包 Swift 源码片段") {
                        ScrollView(.horizontal) {
                            Text(snippet).font(.system(.caption,design:.monospaced)).textSelection(.enabled)
                        }
                        Text("这是初始源码的摘录。在 Playground 的同名文件中编辑并重新运行。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }.paperCard()
    }
    private func pinClaim() {
        var g = graph
        guard var root = g[parentID] else { return }
        root.body = item.body;root.links = [item.id]+root.links.filter { g[$0]?.kind != .logic }
        root.origin = "人工选定 · "+item.origin
        g.save(root)
        do { try store.commit(g,"选择核心观点",focus:root.id) }
        catch { store.warning = error.localizedDescription }
    }
    private var descendants: [BranchRow] {
        graph.walk(item.id).dropFirst().filter { $0.depth <= depth }.map { BranchRow(node:$0.node,depth:$0.depth) }
    }
    @ViewBuilder private var detail: some View {
        let down = descendants
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("下层步骤").font(.headline)
                Spacer()
                Menu { addMenu } label: { Label("拆分",systemImage:"plus.circle") }
            }
            if down.isEmpty {
                Text("可继续添加例题、子步骤、数据或计算。").foregroundStyle(.secondary).font(.subheadline)
            } else {
                Stepper("展开 \(depth) 层",value:$depth,in:1...6).font(.subheadline)
                LazyVStack(spacing:2) {
                    ForEach(down) { row in
                        Divider()
                        NodeRow(item:row.node,indent:row.depth-1,detail:true)
                    }
                }
            }
        }.paperCard()
        let links = item.links.compactMap { graph[$0] }
        let incoming = graph.incoming(item.id)
        if !links.isEmpty { nodeList(item.kind == .concept ? "先修与引用" : "跨链引用",links) }
        if item.kind == .concept {
            let examples = incoming.map { graph.anchor($0.id) }.unique.compactMap { graph[$0] }.filter { $0.kind == .exercise }
            if !examples.isEmpty { nodeList("使用该知识点的例题",examples) }
        }
        if !incoming.isEmpty { nodeList("引用我的节点",incoming) }
        Button("编辑内容、顺序与引用",systemImage:"square.and.pencil") { store.panel = .edit(item,nil) }
            .frame(maxWidth:.infinity).padding(.bottom)
    }
    private func nodeList(_ title: String,_ nodes: [Vertex]) -> some View {
        LazyVStack(alignment:.leading,spacing:6) {
            Text(title).font(.headline)
            ForEach(nodes) { v in Divider();NodeRow(item:v) }
        }.paperCard()
    }
}
struct BranchRow: Identifiable {
    var node: Vertex
    var depth: Int
    var id: String { node.id }
}
struct RunView: View {
    @EnvironmentObject private var store: Workspace
    let root: String
    let focus: String
    var body: some View {
        let graph = store.graph
        let run = graph.compute(root)
        LazyVStack(alignment:.leading,spacing:12) {
            Text(graph[root]?.title ?? "当前链").font(.headline)
            Text(Science.engine).font(.caption.bold()).foregroundStyle(.indigo)
            Text("按下层顺序执行，跳转引用不参与求值。点算式可修改参数，蓝色数字为重算值。教材答案和推导文字保留原样。")
                .font(.footnote).foregroundStyle(.secondary)
            if run.rows.isEmpty && run.error == nil {
                Text("这条链暂时没有算式。").foregroundStyle(.secondary)
                Button("添加计算节点") { store.create(.calculation,under:graph[focus]) }
            }
            ForEach(run.rows) { row in
                Divider()
                Button {
                    if let v = graph[row.node] { store.panel = .edit(v,nil) }
                } label: {
                    VStack(alignment:.leading,spacing:6) {
                        HStack {
                            Text("\(row.id+1) · "+(graph[row.node]?.title ?? "")).font(.caption)
                            Spacer()
                            Image(systemName:"pencil")
                        }.foregroundStyle(.secondary)
                        Text(row.expression).font(.system(.subheadline,design:.monospaced)).foregroundStyle(.primary)
                        if row.check.isEmpty {
                            Text((row.name.isEmpty ? "" : row.name+"  ")+"= "+graph.rules.format(row.result))
                                .font(.title3.monospacedDigit().bold()).foregroundStyle(Color.blue)
                        } else {
                            Label(row.check,systemImage:"checkmark.seal.fill").foregroundStyle(Color.green)
                        }
                        if !row.uses.isEmpty { Text("读取 "+row.uses.joined(separator:"、")).font(.caption).foregroundStyle(.secondary) }
                    }.padding(7).frame(maxWidth:.infinity,alignment:.leading)
                    .background(row.node == focus ? Color.indigo.opacity(0.09) : Color.clear,in:RoundedRectangle(cornerRadius:9))
                }.buttonStyle(.plain)
            }
            if let message = run.error {
                Text(message).foregroundStyle(.red)
                if let id = run.failedAt,let v = graph[id] { Button("修正算式") { store.panel = .edit(v,nil) } }
            }
        }.paperCard()
    }
}

private struct Neighbor: Identifiable {
    let vertex: Vertex
    let label: String
    let reference: Bool
    var id: String { label+"-"+vertex.id }
}
struct LocalMap: View {
    @EnvironmentObject private var store: Workspace
    let item: Vertex
    @State private var scale: Double = 1
    private let column: CGFloat = 236
    private let line: CGFloat = 102
    private let start: CGFloat = 98
    private var left: [Neighbor] {
        let g = store.graph
        return g.parents(item.id).map { Neighbor(vertex:$0,label:"上层",reference:false) }
            + g.incoming(item.id).map { Neighbor(vertex:$0,label:"引用我的节点",reference:true) }
    }
    private var right: [Neighbor] {
        item.children.compactMap { store.graph[$0] }.enumerated().map { Neighbor(vertex:$0.element,label:"下层 \($0.offset+1)",reference:false) }
            + item.links.compactMap { store.graph[$0] }.map { Neighbor(vertex:$0,label:"跳转",reference:true) }
    }
    var body: some View {
        let before = left, after = right
        let height = CGFloat(max(1,min(40,max(before.count,after.count))))*line+20
        let width = start*2+column*2
        VStack(alignment:.leading,spacing:12) {
            Label("实线表示透传，虚线表示引用。轻点节点切换中心。",systemImage:"point.3.connected.trianglepath.dotted")
                .font(.footnote).foregroundStyle(.secondary)
            HStack { Image(systemName:"minus.magnifyingglass");Slider(value:$scale,in:0.55...1.3);Image(systemName:"plus.magnifyingglass") }
            ScrollView([.horizontal,.vertical]) {
                canvas(Array(before.prefix(40)),Array(after.prefix(40)),height:height)
                    .frame(width:width,height:height)
                    .scaleEffect(CGFloat(scale),anchor:.topLeading)
                    .frame(width:width*CGFloat(scale),height:height*CGFloat(scale),alignment:.topLeading)
            }.frame(height:max(175,min(550,height*CGFloat(scale)+10)))
            if max(before.count,after.count) > 40 { Text("每侧仅显示前 40 项，透传页列出全部。").font(.caption) }
        }.paperCard()
    }
    private func canvas(_ left: [Neighbor],_ right: [Neighbor],height: CGFloat) -> some View {
        let center = CGPoint(x:start+column,y:min(height/2,230))
        return ZStack(alignment:.topLeading) {
            Canvas { context,_ in
                for (side,nodes) in [left,right].enumerated() {
                    let offset: CGFloat = side == 0 ? -1 : 1
                    for (i,edge) in nodes.enumerated() {
                        let p = CGPoint(x:center.x+offset*90,y:center.y)
                        let q = CGPoint(x:center.x+offset*(column-90),y:CGFloat(i)*line+line/2+9)
                        let mid = (q.x+p.x)/2
                        var path = Path()
                        path.move(to:p)
                        path.addCurve(to:q,control1:CGPoint(x:mid,y:p.y),control2:CGPoint(x:mid,y:q.y))
                        context.stroke(path,with:.color(edge.reference ? .teal : .indigo),
                                       style:StrokeStyle(lineWidth:2,dash:edge.reference ? [5,4] : []))
                    }
                }
            }
            tile(item,"当前",true).position(center)
            side(left,x:start)
            side(right,x:start+2*column)
        }
    }
    private func side(_ items: [Neighbor],x: CGFloat) -> some View {
        ForEach(Array(items.enumerated()),id:\.element.id) { i,row in
            Button { store.visit(row.vertex.id) } label: { tile(row.vertex,row.label,false) }
                .buttonStyle(.plain).position(x:x,y:CGFloat(i)*line+line/2+9)
        }
    }
    private func tile(_ node: Vertex,_ role: String,_ center: Bool) -> some View {
        VStack(spacing:4) {
            Label(role,systemImage:node.kind.icon).font(.caption.bold()).foregroundStyle(center ? Color.white : node.kind.tint)
            Text(node.title).font(.subheadline.weight(.medium)).multilineTextAlignment(.center).lineLimit(2)
                .foregroundStyle(center ? Color.white : Color.primary)
        }.padding(5).frame(width:180,height:82)
            .background(center ? Color.indigo : node.kind.tint.opacity(0.12),in:RoundedRectangle(cornerRadius:14))
            .overlay(RoundedRectangle(cornerRadius:14).stroke(node.kind.tint.opacity(0.4)))
    }
}
