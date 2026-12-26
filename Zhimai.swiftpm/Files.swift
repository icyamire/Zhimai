import SwiftUI
import UniformTypeIdentifiers
import PDFKit

private struct Incoming {
    var name: String
    var pages = [String]()
    var pdf = false
    var snapshot: Timeline?
    var web: NetworkGraph?
    static func read(_ url: URL) throws -> Incoming {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        let suffix = url.pathExtension.lowercased()
        let name = url.deletingPathExtension().lastPathComponent
        let bytes = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
        guard bytes <= 160_000_000 else { throw ZError("文件超过 160 MB，请分段导入。") }
        if suffix == "pdf" {
            guard let doc = PDFDocument(url:url), !doc.isLocked, doc.pageCount <= 600 else { throw ZError("PDF 已加密、无法读取或超过 600 页。") }
            var pages = [String]()
            for i in 0..<doc.pageCount { pages.append(doc.page(at:i)?.string ?? "") }
            guard pages.contains(where:{ !$0.tidy.isEmpty }) else { throw ZError("PDF 没有可读取的文字层，请使用实况文本识别后粘贴。") }
            return Incoming(name:name,pages:pages,pdf:true)
        }
        let data = try Data(contentsOf:url)
        if suffix == "json" {
            if let history = try? JSONDecoder().decode(Timeline.self,from:data) {
                try history.validate()
                return Incoming(name:name,snapshot:history)
            }
            let web = try JSONDecoder().decode(WebLibrary.self,from:data).graph()
            return Incoming(name:name,web:web)
        }
        guard let raw = String(data:data,encoding:.utf8) else { throw ZError("纯文本请保存为 UTF-8 编码。") }
        return Incoming(name:name,pages:[raw])
    }
}
struct ImportView: View {
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var raw = ""
    @State private var reading = false
    @State private var choosing = false
    @State private var loaded: Incoming?
    @State private var picked = ""
    @State private var problem = ""
    @State private var mode: ReadingMode = .paper
    @State private var update = false
    @State private var pending: ImportPlan?
    @State private var summary = ""
    @State private var confirm = false
    private var types: [UTType] {
        [.plainText,.pdf,.json]+[UTType(filenameExtension:"md")].compactMap { $0 }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button("从文件选择",systemImage:"folder") { choosing = true }.disabled(reading)
                    Text("支持 .md、.txt、带文字层的 PDF 和旧版 JSON 备份。").font(.footnote).foregroundStyle(.secondary)
                    if loaded == nil && raw.isEmpty {
                        Button("试用向量归一化源码",systemImage:"function") { raw = LogicDocument.example;mode = .logic }
                    }
                    if loaded == nil && raw.isEmpty {
                        Button("试用单调有界推理",systemImage:"list.bullet.indent") { raw = LogicDocument.inferenceExample;mode = .logic }
                    }
                    if reading { ProgressView("正在本机读取…") }
                    if let file = loaded {
                        Text(file.name).font(.headline)
                        Button("清除所选文件") { loaded = nil; name = ""; picked = ""; mode = ReadingMode.suggest(raw) }
                    }
                }
                if let book = loaded?.snapshot {
                    Section("选择备份中的版本") {
                        Picker("版本",selection:$picked) {
                            ForEach(book.history.reversed()) { r in Text(r.note+" · "+String(r.id.prefix(7))).tag(r.id) }
                        }
                        Text("将该版本作为当前知识库的新分支导入。本地旧图谱可以在版本记录中找回。")
                    }
                } else if let web = loaded?.web {
                    Section("网页课程数据") {
                        Text("识别到 \(web.items.count) 个节点。导入后切换为此图谱，原图谱保留在历史版本中。")
                    }
                } else {
                    readingOptions
                }
            }
            .navigationTitle("导入资料")
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { Button("导入") { apply() }.disabled(reading || (loaded == nil && raw.tidy.isEmpty)) }
            }
            .fileImporter(isPresented:$choosing,allowedContentTypes:types) { result in
                do { read(try result.get()) } catch { problem = error.localizedDescription }
            }
            .confirmationDialog(summary,isPresented:$confirm,titleVisibility:.visible) {
                Button("合并并记录版本") {
                    guard let pending else { return }
                    do { try store.commit(pending.graph,"合并文本 · "+mode.rawValue,focus:pending.focus) }
                    catch { problem = error.localizedDescription }
                }
            }
            .problemAlert($problem)
        }
    }
    @ViewBuilder private var readingOptions: some View {
        if loaded?.pdf != true {
            Section("读取方式") {
                Picker("解析为",selection:$mode) {
                    ForEach(ReadingMode.allCases,id:\.self) { option in Text(option.rawValue).tag(option) }
                }
                if mode == .logic || mode == .markdown {
                    Toggle("按编号更新已有节点",isOn:$update)
                    Text(update ? "保留文件中未包含的节点。相同编号将更新。" : "默认创建副本。外部链接优先连接已有节点。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if mode == .outline {
                    Text("一级标题成为推理链，子标题成为步骤。swift 或 logic 代码块只接受本应用支持的计算语句。").font(.footnote)
                }
            }
        }
        if mode == .paper {
            Section("论文标题") { TextField("输入标题",text:$name) }
        }
        if let file = loaded {
            Section("预览") {
                if file.pdf {
                    let missing = file.pages.filter { $0.tidy.isEmpty }.count
                    Text("共 \(file.pages.count) 页，其中 \(missing) 页未读到文字。").font(.footnote)
                }
                Text(String(file.pages.first(where:{ !$0.tidy.isEmpty })?.prefix(450) ?? "")).font(.subheadline)
            }
        } else {
            Section("或直接粘贴文字") {
                TextEditor(text:$raw).frame(minHeight:180).autocorrectionDisabled().textInputAutocapitalization(.never)
                    .onChange(of:raw) { old,new in
                        if old.isEmpty && !new.isEmpty { mode = ReadingMode.suggest(new) }
                    }
            }
        }
        if mode == .paper {
            Section {
                Text("按关键词、数字和图表分组。关联需对照原文核查。每次最多 2 MB 文字、3500 句。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
    private func read(_ url: URL) {
        reading = true; loaded = nil
        Task {
            defer { reading = false }
            do {
                let data = try await Task.detached(priority:.userInitiated) { try Incoming.read(url) }.value
                name = data.name;loaded = data;picked = data.snapshot?.current ?? ""
                mode = data.pdf ? .paper : ReadingMode.suggest(data.pages.first ?? "",extension:url.pathExtension.lowercased())
                update = false
            } catch { problem = error.localizedDescription }
        }
    }
    private func apply() {
        do {
            if let g = loaded?.snapshot?.history.first(where:{ $0.id == picked })?.graph ?? loaded?.web {
                try store.commit(g,"导入图谱 · "+name.short,focus:g.roots.first?.id)
            } else if mode != .paper {
                let document = try mode.read(loaded?.pages.first ?? raw)
                let plan = try document.merge(into:store.graph,update:update && mode != .outline)
                pending = plan
                summary = "新增 \(plan.created) 个节点，更新 \(plan.updated) 个，缺失的外部引用 \(plan.unresolved) 个将以标题占位。"
                confirm = true
            } else {
                var graph = store.graph
                let key = try graph.addPaper(title:name,pages:loaded?.pages ?? [raw])
                try store.commit(graph,"导入论文 · "+name.short,focus:key)
            }
        } catch { problem = error.localizedDescription }
    }
}
struct ExportView: View {
    @EnvironmentObject private var store: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var document: Backup?
    @State private var save = false
    @State private var full = true
    @State private var problem = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("可选的历史备份 · JSON") {
                    Toggle("包含全部历史分支",isOn:$full)
                    Text("当前有 \(store.graph.items.count) 个节点。导出会包含文字、公式、原文片段及规则，不含登录凭据。")
                    Text("Playground 的运行数据与源码包分开保存。移动、删除或升级项目前请先备份。").foregroundStyle(.secondary)
                }
                Button("存储到文件",systemImage:"square.and.arrow.up") {
                    do {
                        let book = full ? store.timeline : Timeline(graph:store.graph,note:"图谱快照")
                        document = Backup(try JSONEncoder().encode(book));save = true
                    } catch { problem = error.localizedDescription }
                }
            }
            .navigationTitle("历史备份")
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } } }
            .fileExporter(isPresented:$save,document:document,contentType:.json,defaultFilename:"知脉备份") { result in
                switch result {
                case .success: dismiss()
                case .failure(let error): problem = error.localizedDescription
                }
            }.problemAlert($problem)
        }
    }
}
