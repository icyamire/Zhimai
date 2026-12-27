import SwiftUI
import UniformTypeIdentifiers

@main
@MainActor
struct ZhimaiApp: App {
    @StateObject private var launch = LibraryLaunch()
    @StateObject private var plan = PlanSession()
    @StateObject private var github = GitHubModel()

    var body: some Scene {
        WindowGroup {
            Group {
                if let store = launch.store {
                    Studio()
                        .environmentObject(store)
                        .environmentObject(plan)
                        .environmentObject(github)
                } else if let error = launch.error {
                    VStack(spacing: 16) {
                        Label("无法打开本地知识库", systemImage: "folder.badge.questionmark")
                            .font(.headline)
                        Text(error).foregroundStyle(.secondary)
                        Button("重新打开") { launch.open() }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding()
                } else {
                    ProgressView("正在打开本地知识库…")
                }
            }
            .onAppear { launch.open() }
        }
    }
}

// 所有窗口共用一次启动，在显示首屏后异步读取历史版本。
@MainActor
private final class LibraryLaunch: ObservableObject {
    @Published private(set) var store: Workspace?
    @Published private(set) var error: String?
    private var opening = false

    func open() {
        guard !opening, store == nil else { return }
        opening = true
        error = nil
        Task {
            defer { opening = false }
            do {
                let loaded = try await Task.detached(priority: .userInitiated) {
                    let base = try FileManager.default.url(
                        for: .applicationSupportDirectory, in: .userDomainMask,
                        appropriateFor: nil, create: true
                    )
                    return try LibraryStartup.open(at: base.appendingPathComponent("Zhimai", isDirectory: true))
                }.value
                store = Workspace(loaded)
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

enum Panel: Identifiable {
    case edit(Vertex, String?)
    case assistant(String?)
    case history, rules, input, backup, github
    case exchange(String?,LogicScope)
    var id: String {
        switch self {
        case .edit(let v,_): return "edit"+v.id
        case .assistant: return "assistant"
        case .history: return "history"
        case .github: return "github"
        case .exchange:return "exchange"
        case .rules: return "rules"
        case .input: return "input"
        case .backup: return "backup"
        }
    }
}
struct Backup: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var bytes: Data
    init(_ bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws { bytes = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:bytes) }
}
@MainActor final class Workspace: ObservableObject {
    @Published private(set) var timeline: Timeline
    @Published var selection: String
    @Published var panel: Panel?
    @Published var trail = [String]()
    @Published var column: NavigationSplitViewColumn = .sidebar
    @Published var warning = ""
    private let storage: MarkdownStore
    var graph: NetworkGraph { timeline.head.graph }
    var selected: Vertex? { graph[selection] }
    init(_ loaded: LibraryStartup) {
        storage = loaded.disk
        timeline = loaded.book
        warning = loaded.warning
        let graph = loaded.book.head.graph
        selection = graph["ex-example-angle"]?.id ?? graph.roots.first?.id ?? ""
    }
    func visit(_ id: String) {
        guard graph[id] != nil else { return }
        if id != selection && !selection.isEmpty { trail.append(selection) }
        selection = id;column = .detail
    }
    func back() {
        while let last = trail.popLast() {
            if graph[last] != nil { selection = last;return }
        }
    }
    func create(_ kind: Kind, under parent: Vertex? = nil) {
        let item = Vertex(kind:kind,title:"",courses:parent?.courses ?? [],root:parent == nil)
        panel = .edit(item,parent?.id)
    }
    private func write(_ book: Timeline,focus: String?) throws {
        try storage.write(book)
        timeline = book
        if let focus,graph[focus] != nil { visit(focus) }
        else if selected == nil { selection = graph.roots.first?.id ?? "" }
        trail = trail.filter { graph[$0] != nil }
        panel = nil
    }
    func commit(_ graph: NetworkGraph, _ note: String, focus: String? = nil) throws {
        var book = timeline
        try book.record(graph,note:note)
        try write(book,focus:focus)
    }
    func checkout(_ id: String) throws {
        guard timeline.history.contains(where:{ $0.id == id }) else { return }
        var book = timeline; book.current = id
        try write(book,focus:nil); trail.removeAll()
    }
    func compact() throws {
        try write(Timeline(graph:graph,note:"保留当前图谱"),focus:nil)
    }
}
struct Studio: View {
    @EnvironmentObject private var store: Workspace
    @EnvironmentObject private var plan: PlanSession
    @EnvironmentObject private var github: GitHubModel
    var body: some View {
        NavigationSplitView(preferredCompactColumn:$store.column) {
            LibrarySidebar()
                .navigationSplitViewColumnWidth(min:265,ideal:325,max:450)
        } detail: {
            if let v = store.selected { ReaderView(item:v).id(v.id) }
            else {
                ContentUnavailableView {
                    Label("打开知识库",systemImage:"books.vertical")
                } description: {
                    Text("从节点仓库获取公开课程，或从文件导入已有的 Markdown。")
                } actions: {
                    Button("GitHub 与公开课程") { store.panel = .github }.buttonStyle(.borderedProminent)
                    Button("从文件导入") { store.panel = .input }
                }
            }
        }
        .tint(.indigo)
        .sheet(item:$store.panel) { panel in
            screen(panel).environmentObject(store).environmentObject(plan).environmentObject(github)
        }
        .alert("本地资料",isPresented:Binding(get:{ !store.warning.isEmpty },set:{ if !$0 { store.warning = "" } })) {
            Button("知道了") { store.warning = "" }
        } message: { Text(store.warning) }
    }
    @ViewBuilder private func screen(_ route: Panel) -> some View {
        switch route {
        case .edit(let value,let parent): VertexEditor(original:value,parent:parent)
        case .rules: RulesEditor(initial:store.graph.rules)
        case .history: HistoryView()
        case .github: GitHubPane()
        case .input: ImportView()
        case .backup: ExportView()
        case .exchange(let key,let range): LogicWorkspace(focus:key,initial:range)
        case .assistant(let link): AssistantView(link:link)
        }
    }
}
struct LibrarySidebar: View {
    @EnvironmentObject private var store: Workspace
    @State private var query = ""
    @State private var course = ""
    @State private var filter = ""
    private let categories: [Kind] = [.concept,.chain,.exercise,.paper,.system,.data,.logic,.calculation,.group,.step,.source]
    private var visible: [Vertex] {
        let term = query.key
        return store.graph.items.filter { v in
            if !filter.isEmpty && v.kind.rawValue != filter { return false }
            if filter.isEmpty && term.isEmpty && !v.root { return false }
            if !course.isEmpty && !v.courses.contains(course) { return false }
            return term.isEmpty || [v.title,v.body,v.math,v.calc,v.origin].contains { $0.lowercased().contains(term) }
        }
    }
    var body: some View {
        let all = visible
        List {
            Section {
                Picker("课程",selection:$course) {
                    Text("全部课程").tag("")
                    ForEach(store.graph.courses,id:\.self) { Text($0).tag($0) }
                }
                Picker("视图",selection:$filter) {
                    Text("所有入口").tag("")
                    ForEach(categories,id:\.self) { Text($0.rawValue).tag($0.rawValue) }
                }
                Button { store.panel = .github } label: { Label("GitHub · 同步与贡献",systemImage:"arrow.triangle.branch") }
                Button { store.panel = .assistant(nil) } label: { Label("AI 建图",systemImage:"sparkles") }
                if !course.isEmpty || !filter.isEmpty {
                    Button("重置筛选") { course = "";filter = "";query = "" }.font(.caption)
                }
            }
            if all.isEmpty { Text("没有匹配的节点").foregroundStyle(.secondary) }
            ForEach(categories,id:\.self) { kind in
                let list = all.filter { $0.kind == kind }
                if !list.isEmpty {
                    Section("\(kind.rawValue)  \(list.count)") {
                        ForEach(list) { v in
                            Button { store.visit(v.id) } label: {
                                Label(v.title,systemImage:kind.icon).lineLimit(2)
                                    .foregroundStyle(v.id == store.selection ? Color.indigo : Color.primary)
                                    .frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                            }
                            .listRowBackground(v.id == store.selection ? Color.indigo.opacity(0.13) : Color.clear)
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .searchable(text:$query,prompt:"搜索标题、公式或原文")
        .navigationTitle("知脉")
        .toolbar {
            ToolbarItem(placement:.topBarLeading) {
                Menu {
                    Button("导入文件或文字",systemImage:"square.and.arrow.down") { store.panel = .input }
                    Button("导出全库文本",systemImage:"doc.text") { store.panel = .exchange(nil,.library) }
                    Button("历史备份",systemImage:"square.and.arrow.up") { store.panel = .backup }
                    Button("版本与分支",systemImage:"clock.arrow.circlepath") { store.panel = .history }
                    Button("可调规则",systemImage:"slider.horizontal.3") { store.panel = .rules }
                } label: { Label("资料管理",systemImage:"ellipsis.circle") }
            }
            ToolbarItem(placement:.primaryAction) {
                Menu {
                    ForEach([Kind.concept,.chain,.exercise,.paper,.data,.calculation],id:\.self) { kind in
                        Button(kind.rawValue,systemImage:kind.icon) { store.create(kind) }
                    }
                    Divider()
                    Button("导入文件或文字",systemImage:"doc.badge.plus") { store.panel = .input }
                } label: { Label("新建",systemImage:"plus") }
            }
        }
        .onChange(of:store.timeline.current) { _,_ in
            if !store.graph.courses.contains(course) { course = "" }
        }
    }
}
