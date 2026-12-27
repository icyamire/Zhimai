import SwiftUI

struct VertexEditor: View {
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var value: Vertex
    @State private var courses: String
    @State private var find = ""
    @State private var problem = ""
    @State private var deleting = false
    @State private var syntaxHelp = false
    let parent: String?
    init(original: Vertex,parent: String?) {
        _value = State(initialValue:original)
        _courses = State(initialValue:original.courses.joined(separator:"，"))
        self.parent = parent
    }
    private var existing: Bool { store.graph[value.id] != nil }
    private var candidates: [Vertex] {
        let key = find.key
        let matches = store.graph.items.filter { v in
            v.id != value.id && !value.links.contains(v.id) && (key.isEmpty ? v.root : v.title.key.contains(key))
        }
        return Array(matches.prefix(30))
    }
    var body: some View {
        NavigationStack {
            Form {
                basics
                Section("逻辑语句与计算") {
                    TextEditor(text:$value.calc).font(.system(.body,design:.monospaced))
                        .textInputAutocapitalization(.never).autocorrectionDisabled().frame(minHeight:86)
                    Text("可逐行写 let r = swift.norm(3,4) 和 check(r == 5)。角度使用弧度，变量在整条链内只定义一次。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Button("语法与原生接口",systemImage:"questionmark.circle") { syntaxHelp = true }
                if value.kind == .exercise || !value.answer.isEmpty {
                    Section("原题参考答案") { TextField("答案",text:$value.answer,axis:.vertical).lineLimit(2...10) }
                }
                if !value.children.isEmpty { sortedChildren }
                references
                if existing {
                    Section { Button("删除节点与全部下层",role:.destructive) { deleting = true } }
                }
            }
            .navigationTitle(existing ? "编辑"+value.kind.rawValue : "新建"+value.kind.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { Button("保存") { save() }.disabled(value.title.tidy.isEmpty) }
            }
            .sheet(isPresented:$syntaxHelp) { LogicHelp() }
            .confirmationDialog("删除此节点与全部下层？其他节点对它们的引用也会移除。",isPresented:$deleting,titleVisibility:.visible) {
                Button("删除并记录版本",role:.destructive) { remove() }
            }
            .problemAlert($problem)
        }
    }
    private var basics: some View {
        Section {
            if let parent,let upper = store.graph[parent] { Text("上层 · "+upper.title.short).foregroundStyle(.secondary) }
            TextField("标题",text:$value.title,axis:.vertical).font(.headline)
            TextField("课程，用逗号分隔",text:$courses)
            TextField("定义、题干或推理",text:$value.body,axis:.vertical).lineLimit(3...16)
            TextField("展示公式",text:$value.math,axis:.vertical)
            TextField("来源或定位",text:$value.origin,axis:.vertical)
        } header: { Text("内容") }
    }
    private var sortedChildren: some View {
        Section("步骤顺序") {
            ForEach(value.children,id:\.self) { id in
                HStack {
                    Text(store.graph[id]?.title ?? "").lineLimit(2)
                    Spacer()
                    Button { move(id,-1) } label: { Image(systemName:"arrow.up") }.disabled(id == value.children.first)
                    Button { move(id,1) } label: { Image(systemName:"arrow.down") }.disabled(id == value.children.last)
                }.buttonStyle(.borderless)
            }
        }
    }
    private var references: some View {
        Section("跨链引用 · 知识点之间的引用视为先修") {
            ForEach(value.links,id:\.self) { id in
                if let other = store.graph[id] {
                    Button { value.links.removeAll { $0 == id } } label: {
                        Label(other.title,systemImage:"minus.circle.fill").foregroundStyle(.red)
                    }
                }
            }
            DisclosureGroup("添加引用") {
                TextField("输入标题，可查找任意层级",text:$find)
                ForEach(candidates) { v in
                    Button { value.links.append(v.id) } label: {
                        Label(v.kind.rawValue+" · "+v.title.short,systemImage:"plus.circle")
                    }
                }
                Text("按标题显示前 30 项。清空搜索时显示顶层入口。").font(.caption)
            }
        }
    }
    private func move(_ id: String,_ direction: Int) {
        guard let index = value.children.firstIndex(of:id),value.children.indices.contains(index+direction) else { return }
        value.children.swapAt(index,index+direction)
    }
    private func save() {
        var graph = store.graph
        value.title = value.title.tidy
        value.courses = courses.split { ",，、\n".contains($0) }.map { String($0).tidy }.filter { !$0.isEmpty }.unique
        graph.save(value,under:parent)
        do {
            for line in LogicLine.lines(value.calc) { _ = try LogicLine.parse(line) }
            try store.commit(graph,(existing ? "编辑 · " : "新增 · ")+value.title.short,focus:value.id)
        } catch { problem = error.localizedDescription }
    }
    private func remove() {
        var graph = store.graph
        let upper = graph.parents(value.id).first?.id
        graph.remove(value.id)
        do { try store.commit(graph,"删除 · "+value.title.short,focus:upper) }
        catch { problem = error.localizedDescription }
    }
}
extension View {
    func problemAlert(_ text: Binding<String>) -> some View {
        alert("请检查",isPresented:Binding(get:{ !text.wrappedValue.isEmpty },set:{ if !$0 { text.wrappedValue = "" } })) {
            Button("好") { text.wrappedValue = "" }
        } message: { Text(text.wrappedValue) }
    }
}
struct RulesEditor: View {
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var rules: Rules
    @State private var problem = ""
    init(initial: Rules) { _rules = State(initialValue:initial) }
    var body: some View {
        NavigationStack {
            Form {
                Section("显示与演算") {
                    Stepper("默认展开 \(rules.depth) 层",value:$rules.depth,in:1...6)
                    Stepper("数值显示 \(rules.digits) 位有效数字",value:$rules.digits,in:2...15)
                    Toggle("直接展开参考答案",isOn:$rules.showAnswers)
                }
                Section("论文核心观点关键词 · 仅用于后续导入") {
                    TextField("用逗号分隔",text:$rules.conclusions,axis:.vertical)
                }
                Section("生成节点时的附加要求") {
                    TextEditor(text:$rules.task).frame(minHeight:120)
                }
                Button("恢复默认设置") { rules = Rules() }
                Text("保存会产生新版本。需要修改 Swift 实现时，在应用架构中找到对应文件，再回到 Playground 编辑。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .navigationTitle("可调规则")
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("保存") {
                        var g = store.graph;g.rules = rules
                        do { try store.commit(g,"修改运行规则") } catch { problem = error.localizedDescription }
                    }
                }
            }.problemAlert($problem)
        }
    }
}
private struct RevisionLabel: View {
    let revision: Revision
    let current: Bool

    private var summary: String {
        let date = revision.created.formatted(date: .abbreviated, time: .standard)
        return "\(date) · \(revision.graph.items.count) 节点"
    }

    private var lineage: String {
        let id = String(revision.id.prefix(7))
        let parent = String((revision.parent ?? "起点").prefix(7))
        return "版本 \(id)   ←   \(parent)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: current ? "checkmark.circle.fill" : "circle")
                Text(verbatim: revision.note).font(.headline).lineLimit(2)
            }
            Text(verbatim: summary).font(.caption)
            Text(verbatim: lineage)
                .font(.system(.footnote, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

struct HistoryView: View {
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var problem = ""
    @State private var removing = false

    private var revisions: [Revision] { Array(store.timeline.history.reversed()) }

    private var history: some View {
        Section {
            Text("选择任意版本还原，继续修改会从该版本分支。修改时间与父版本分别记录，最近 40 次提交保存在本机。")
                .font(.subheadline).foregroundStyle(.secondary)
            ForEach(revisions) { revision in
                Button {
                    checkout(revision.id)
                } label: {
                    RevisionLabel(revision: revision, current: revision.id == store.timeline.current)
                }
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                history
                Button("压缩历史，仅保留当前图谱", role: .destructive) { removing = true }
            }
            .navigationTitle("版本与分支")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
            .confirmationDialog("清除其他所有本地版本？请先导出备份。", isPresented: $removing, titleVisibility: .visible) {
                Button("确认清除", role: .destructive) { compactHistory() }
            }
            .problemAlert($problem)
        }
    }

    private func compactHistory() {
        do { try store.compact() } catch { problem = error.localizedDescription }
    }

    private func checkout(_ id: String) {
        do { try store.checkout(id) } catch { problem = error.localizedDescription }
    }
}
