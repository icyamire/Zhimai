import SwiftUI
import UIKit

struct AssistantView: View {
    @EnvironmentObject private var store: Workspace
    @EnvironmentObject private var plan: PlanSession
    @Environment(\.dismiss) private var dismiss
    let link: String?
    @State private var goal = "用二阶泰勒公式估算 exp(0.1)，给出误差界和数值验证。"
    @State private var reply = ""
    @State private var reuse = true
    @State private var preview: DraftPreview?
    @State private var problem = ""
    @State private var copied = false
    @State private var welcome = false
    @State private var generation: Task<Void,Never>?
    @State private var attach = true
    @State private var requestConsent = false
    private var prompt: String { GraphDraft.prompt(task:goal,rules:store.graph.rules) }
    private var source: Vertex? { link.flatMap { store.graph[$0] } }
    private var usage: some View { Link("管理 ChatGPT 用量",destination:URL(string:"https://chatgpt.com/settings/usage")!) }
    var body: some View {
        NavigationStack {
            Form {
                goalSection
                accountSection
                draftSection
                if let preview { previewSection(preview) }
            }
            .navigationTitle("AI 建图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() }.disabled(plan.busy) }
                if preview != nil {
                    ToolbarItem(placement:.confirmationAction) { Button("合并") { apply() }.disabled(plan.busy) }
                }
            }
            .sheet(item:$plan.browser,onDismiss:{ if plan.pending { plan.cancel() } }) { page in
                AuthorizationBrowser(page:page).ignoresSafeArea()
            }
            .interactiveDismissDisabled(plan.busy)
            .onChange(of:reply) { _,_ in preview = nil }
            .onChange(of:goal) { _,_ in copied = false }
            .onChange(of:reuse) { _,_ in preview = nil }
            .onChange(of:attach) { _,_ in preview = nil }
            .onChange(of:plan.active?.id) { _,id in
                if let key = id, !UserDefaults.standard.bool(forKey:"zhimai.welcome."+key) {
                    welcome = true
                }
            }
            .alert("已启用 ChatGPT 套餐",isPresented:$welcome) {
                Button("知道了") {
                    if let id = plan.active?.id { UserDefaults.standard.set(true,forKey:"zhimai.welcome."+id) }
                }
            } message: { Text("符合条件的请求会消耗套餐用量，也可能使用你已启用的点数。在 ChatGPT 设置里可以查看和管理用量。") }
            .confirmationDialog("发送预览中的内容并使用 ChatGPT 套餐？将替换当前草稿。",isPresented:$requestConsent,titleVisibility:.visible) {
                Button("发送并生成") { generate() }
            }
            .problemAlert($problem)
        }
    }
    private var goalSection: some View {
        Section("1   输入目标与资料") {
            TextEditor(text:$goal).frame(minHeight:95)
            if let v = source {
                Button("追加当前节点内容 · "+v.title.short) {
                    goal += "\n"+[v.title,v.body,v.math,v.calc].filter { !$0.isEmpty }.joined(separator:"\n")
                }
                Toggle("合并后在本地引用当前节点",isOn:$attach)
            }
            DisclosureGroup("查看将发送的完整提示词") {
                Text(prompt).font(.footnote).textSelection(.enabled)
            }
            Button(copied ? "已复制，可以去 ChatGPT 粘贴" : "复制提示词",systemImage:"doc.on.doc") {
                UIPasteboard.general.string = prompt; copied = true
            }
            Link("打开 ChatGPT 对话",destination:URL(string:"https://chatgpt.com/")!)
            Text("可把提示词发给 ChatGPT，再将回复粘贴到第 3 步。复制和校验均在本机进行。")
                .font(.footnote).foregroundStyle(.secondary)
        }.disabled(plan.busy)
    }
    private var accountSection: some View {
        Section("2   可选 · ChatGPT 官方直连（实验）") {
            if let current = plan.active {
                Text(current.label).font(.headline)
                Text("使用 ChatGPT 套餐 · 可能使用已启用的点数").font(.footnote)
                if !plan.models.isEmpty {
                    Picker("模型",selection:$plan.model) {
                        ForEach(plan.models) { m in Text(m.display_name).tag(m.slug) }
                    }.disabled(plan.busy)
                    Button("生成草稿",systemImage:"sparkles") { requestConsent = true }
                        .disabled(plan.busy || goal.tidy.isEmpty || plan.model.isEmpty)
                }
                if generation != nil { Button("停止生成",role:.cancel) { generation?.cancel() } }
                Button("刷新模型") { Task { await plan.reload() } }.disabled(plan.busy)
                Button("退出本次登录") { Task { await plan.signOut() } }.disabled(plan.busy)
            } else {
                Text("登录并授权后，可以用符合条件的套餐用量生成草稿。凭据仅保留到本次运行结束。").font(.footnote)
                ForEach(plan.saved) { account in
                    HStack {
                        Button("重新登录 · "+account.label) { plan.begin(account) }
                        Spacer()
                        Button("忘记") { plan.forget(account) }
                    }.buttonStyle(.borderless).disabled(plan.busy)
                }
                Button { plan.begin() } label: {
                    Text(plan.saved.isEmpty ? "使用 ChatGPT 登录" : "使用其他 ChatGPT 账号登录")
                        .fontWeight(.medium).frame(maxWidth:.infinity,minHeight:44)
                        .background(Color.primary,in:Capsule()).foregroundStyle(Color(uiColor:.systemBackground))
                }.buttonStyle(.plain).disabled(plan.busy)
                if plan.pending { Button("取消登录") { plan.cancel() } }
            }
            if plan.busy { ProgressView() }
            if !plan.notice.isEmpty { Text(plan.notice).font(.footnote).foregroundStyle(.secondary) }
            usage
            Text("只发送第 1 步预览中的内容。若浏览器无法回到应用，请关闭授权页，使用第 1 步和第 3 步。")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
    private var draftSection: some View {
        Section("3   逻辑源码草稿") {
            TextEditor(text:$reply).font(.system(.footnote,design:.monospaced))
                .autocorrectionDisabled().textInputAutocapitalization(.never).frame(minHeight:155)
            Button("载入本地泰勒公式样例") { reply = GraphDraft.example }
            Toggle("复用唯一同名知识点，保留原定义",isOn:$reuse)
            Button("校验并预览",systemImage:"checkmark.circle") {
                do {
                    let draft = try GraphDraft.parse(reply)
                    preview = try draft.merge(into:store.graph,reuse:reuse,link:attach ? link : nil)
                } catch { preview = nil;problem = error.localizedDescription }
            }.disabled(reply.tidy.isEmpty)
        }.disabled(plan.busy)
    }
    private func previewSection(_ proposed: DraftPreview) -> some View {
        Section("4   确认后才写入本地资料库") {
            Text(proposed.graph[proposed.id]?.title ?? "").font(.headline)
            Text("新增知识点 \(proposed.added) · 复用 \(proposed.reused) · 推理链 1 · 例题 \(proposed.exercise == nil ? 0 : 1)")
                .font(.subheadline)
            let steps = proposed.graph[proposed.id]?.children.compactMap { proposed.graph[$0] } ?? []
            ForEach(steps) { step in
                VStack(alignment:.leading,spacing:5) {
                    Text(step.title).fontWeight(.medium)
                    Text(step.body).font(.footnote)
                    if let id = step.links.first,let point = proposed.graph[id] {
                        Text((store.graph[id] == nil ? "新定义 · " : "沿用 · ")+point.body).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            ForEach(proposed.graph.compute(proposed.id).rows) { row in
                Text(row.expression+"   →   "+(row.check.isEmpty ? proposed.graph.rules.format(row.result) : row.check)).font(.system(.footnote,design:.monospaced))
            }
            if let id = proposed.exercise { Text("参考答案 · "+(proposed.graph[id]?.answer ?? "")) }
            Text("语法与算式已检查。请自行核对定义、前提、同名概念和推理是否正确。").font(.footnote).foregroundStyle(.secondary)
            Button("合并到知识库",systemImage:"plus.circle.fill") { apply() }.disabled(plan.busy)
        }
    }
    private func generate() {
        let text = prompt
        generation = Task {
            defer { generation = nil }
            do {
                let content = try await plan.generate(text)
                if !Task.isCancelled { preview = nil; reply = content }
            } catch { if !Task.isCancelled { problem = error.localizedDescription } }
        }
    }
    private func apply() {
        guard let preview else { return }
        do { try store.commit(preview.graph,"合并建图草稿",focus:preview.id) }
        catch { problem = error.localizedDescription }
    }
}
