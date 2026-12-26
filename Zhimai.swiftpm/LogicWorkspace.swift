import SwiftUI
import UniformTypeIdentifiers

extension LogicFormat {
    var type: UTType { UTType(filenameExtension:suffix) ?? .plainText }
}
struct TextExport: FileDocument {
    static var readableContentTypes: [UTType] {
        [.plainText,LogicFormat.markdown.type,LogicFormat.swift.type]
    }
    let bytes: Data
    init(_ source: String) { bytes = Data(source.utf8) }
    init(configuration: ReadConfiguration) throws { bytes = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents:bytes)
    }
}

struct LogicWorkspace: View {
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    let focus: String?
    @State private var range: LogicScope
    @State private var format: LogicFormat = .markdown
    @State private var doc: LogicDocument?
    @State private var text = ""
    @State private var dirty = false
    @State private var status = ""
    @State private var issue = ""
    @State private var help = false
    @State private var confirmClose = false
    @State private var confirmApply = false
    @State private var plan: ImportPlan?
    @State private var exporting = false
    @State private var exportFile: TextExport?
    @State private var exportName = ""
    init(focus: String?,initial: LogicScope) {
        self.focus = focus;_range = State(initialValue:initial)
    }
    var body: some View {
        NavigationStack {
            VStack(alignment:.leading,spacing:10) {
                controls
                editor
                if !status.isEmpty {
                    Text(status).font(.footnote).foregroundStyle(Color.secondary).textSelection(.enabled)
                        .lineLimit(5).frame(maxWidth:.infinity,alignment:.leading)
                }
                actions
            }
            .padding()
            .background(Color(uiColor:.systemGroupedBackground))
            .navigationTitle("逻辑与导出")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button("关闭") { if dirty { confirmClose = true } else { dismiss() } }
                }
                ToolbarItemGroup(placement:.primaryAction) {
                    Button { help = true } label: { Label("语法与接口",systemImage:"questionmark.circle") }
                    Button("导出",systemImage:"square.and.arrow.up") { export() }.disabled(text.isEmpty)
                }
            }
            .interactiveDismissDisabled(dirty)
            .onAppear { if doc == nil { load(range) } }
            .sheet(isPresented:$help) { LogicHelp() }
            .fileExporter(isPresented:$exporting,document:exportFile,contentType:format.type,defaultFilename:exportName) { result in
                switch result {
                case .success(let url):status = "已保存 "+url.lastPathComponent
                case .failure(let error):issue = error.localizedDescription
                }
            }
            .confirmationDialog("关闭会放弃尚未应用的编辑。",isPresented:$confirmClose,titleVisibility:.visible) {
                Button("放弃编辑",role:.destructive) { dismiss() }
            }
            .confirmationDialog(status,isPresented:$confirmApply,titleVisibility:.visible) {
                Button("写入新版本") { commit() }
            }
            .problemAlert($issue)
        }
    }
    private var controls: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                if focus == nil { Label("全库",systemImage:"books.vertical") }
                else {
                    Picker("导出范围",selection:Binding(get:{ range },set:{ load($0) })) {
                        ForEach(LogicScope.allCases,id:\.self) { option in Text(option.rawValue).tag(option) }
                    }.pickerStyle(.menu).disabled(dirty)
                }
                Spacer()
                Text(dirty ? "草稿未应用" : "\(doc?.nodes.count ?? 0) 个节点")
                    .font(.caption).foregroundStyle(.secondary)
                ShareLink(item:text) { Label("分享文本",systemImage:"paperplane") }.labelStyle(.iconOnly)
            }
            Picker("文本格式",selection:Binding(get:{ format },set:{ change($0) })) {
                ForEach(LogicFormat.allCases,id:\.self) { kind in Text(kind.rawValue).tag(kind) }
            }.pickerStyle(.segmented)
            Group {
                switch format {
                case .markdown:Text("标题和引用可读可改。保留锚点和上层链接，正文每行以 > 开头。")
                case .outline:Text("阅读版不含编号。导回后只恢复标题层级、正文与逻辑块，最多六层。")
                case .logic:Text("编辑节点声明与运算，点校验查看结果。问号中列出可用的 swift 函数。")
                case .swift:Text("独立 Swift 程序，只读预览。修改逻辑后再次切换到这里即可重新生成。")
                }
            }.font(.footnote).foregroundStyle(.secondary)
        }
    }
    @ViewBuilder private var editor: some View {
        if format.readOnly {
            ScrollView([.vertical,.horizontal]) {
                Text(text).font(.system(.footnote,design:.monospaced)).textSelection(.enabled).padding()
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            .background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:14))
        } else {
            TextEditor(text:Binding(get:{ text },set:{ value in
                if text != value { text = value;dirty = true;status = "";plan = nil }
            })).font(.system(.subheadline,design:.monospaced))
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .scrollContentBackground(.hidden).padding(9)
                .background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:14))
        }
    }
    private var actions: some View {
        HStack {
            Button("校验",systemImage:"checkmark.circle") { review(false) }.disabled(doc == nil)
            Spacer()
            if dirty {
                Button("还原") { load(range) }
                Button("应用编辑") { review(true) }.buttonStyle(.borderedProminent)
            } else {
                Button("存储到文件") { export() }.buttonStyle(.borderedProminent).disabled(text.isEmpty)
            }
        }
    }
    private func load(_ scope: LogicScope) {
        do {
            let value = try LogicDocument(store.graph,focus:focus,scope:scope)
            let rendered = try value.text(format)
            range = scope;doc = value;text = rendered;dirty = false;plan = nil
            status = scope == .node ? "只含本节点，不展开下层。若算式需要上层输入，请改选所在整链。" : "外部引用 \(value.external.count) 项，仅携带标题和编号。"
        } catch { issue = error.localizedDescription }
    }
    private func current() throws -> LogicDocument {
        guard let doc else { throw ZError("没有打开的节点。") }
        if dirty && !format.readOnly { return try LogicDocument.parse(text,format:format) }
        return doc
    }
    private func change(_ next: LogicFormat) {
        guard format != next else { return }
        do {
            let value = try current()
            let converted = try value.text(next)
            doc = value;format = next;text = converted;status = ""
        } catch { issue = error.localizedDescription }
    }
    private func export() {
        let title = range == .library ? "知脉全库" : (doc?.nodes.first?.title.short ?? "知脉")
        let name = title.components(separatedBy:CharacterSet(charactersIn:"/\\:*?\"<>|\n\r")).joined(separator:"-")
        exportName = name+(format == .outline ? "-大纲" : "")+"."+format.suffix
        exportFile = TextExport(text);exporting = true
    }
    private func review(_ apply: Bool) {
        do {
            let value = try current()
            try value.syntaxCheck()
            let proposal = try value.merge(into:store.graph,update:true)
            let graph = proposal.graph
            let entryIDs = value.roots.map { graph.anchor($0.id) }.unique
            var rows = 0, checks = 0, last = ""
            for key in entryIDs {
                let result = graph.compute(key)
                if let error = result.error { throw ZError(error) }
                rows += result.rows.count
                checks += result.rows.filter { !$0.check.isEmpty }.count
                if let end = result.rows.last(where:{ $0.check.isEmpty }) {
                    last = (end.name.isEmpty ? "结果" : end.name)+" = "+graph.rules.format(end.result)
                }
            }
            status = "校验通过，共 \(rows) 行，含 \(checks) 条命题或条件语句。"+last
            if apply {
                status += "\n按编号更新 \(proposal.updated) 项，新增 \(proposal.created) 项，补建 \(proposal.unresolved) 个引用。未列出的节点将保留。"
                plan = proposal;confirmApply = true
            }
        } catch { issue = error.localizedDescription }
    }
    private func commit() {
        guard let plan else { return }
        do { try store.commit(plan.graph,"应用逻辑源码编辑",focus:plan.focus) }
        catch { issue = error.localizedDescription }
    }
}

struct LogicHelp: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section("逻辑源码") {
                    Text("node 声明编号、类型和标题。under 指向已声明的上层。use 引用另一节点，执行时不会自动跳过去。可用 course、text、formula、source、answer 保存课程、说明、公式、来源和答案。每行一个声明。")
                    Text(LogicDocument.example).font(.system(.footnote,design:.monospaced)).textSelection(.enabled)
                }
                Section("命题推理") {
                    Text("assume 列明假设。rule 的第一个参数是结论，后面是必须同时成立的前提。derive 尝试推导，check 核验已知或已推出的命题。fact 可将数值比较结果变成有名称的事实。规则来自输入，程序只检查规则应用。")
                    Text(LogicDocument.inferenceExample).font(.system(.footnote,design:.monospaced)).textSelection(.enabled)
                }
                Section("数值计算") {
                    Text("let 绑定数值。assume 检查前提，check 核对结论，show 输出结果。比较符号支持 <、<=、==、!=、>=、>。浮点误差可用 abs(a-b) < 1e-9 判断。校验只针对本次输入。")
                    Text("变量在一条链内只定义一次，按父节点优先的顺序执行。支持 pi、e、+、-、*、/、^ 与括号。原来的 x=1 和 sin(x) 写法仍可用。")
                }
                Section("已注册的 Swift 接口") {
                    ForEach(SwiftBridge.functions,id:\.name) { f in
                        HStack {
                            Text("swift."+f.name).font(.system(.body,design:.monospaced))
                            Spacer()
                            Text(count(f)).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    Text("dot 按前后两半分为两个向量。stdev 计算样本标准差。三角函数用弧度。扩展方式见 SwiftBridge.swift，未登记的调用会被拒绝。").font(.footnote)
                }
            }.navigationTitle("语法与接口")
                .toolbar { ToolbarItem(placement:.confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
    private func count(_ f: SwiftFunction) -> String {
        if f.name == "dot" { return "偶数个参数" }
        if f.arity.lowerBound == f.arity.upperBound { return "\(f.arity.lowerBound) 个参数" }
        return "\(f.arity.lowerBound) 至 \(f.arity.upperBound) 个参数"
    }
}
