import Foundation

enum ReadingMode: String, CaseIterable {
    case markdown = "Markdown 节点"
    case outline = "普通 Markdown 大纲"
    case logic = "逻辑源码"
    case paper = "论文自动拆分"
    static func suggest(_ text: String, extension ext: String = "") -> ReadingMode {
        if LogicDocument.looksLikeMarkdown(text) { return .markdown }
        let first = text.trimmingCharacters(in:CharacterSet(charactersIn:"\u{feff}")).split(whereSeparator:{ $0.isNewline }).first(where:{ !$0.hasPrefix("//") && !String($0).tidy.isEmpty })
        if first?.hasPrefix("node(") == true { return .logic }
        if first?.hasPrefix("# ") == true || (ext == "md" && text.hasPrefix("#")) { return .outline }
        return .paper
    }
    func read(_ text: String) throws -> LogicDocument {
        switch self {
        case .markdown:return try LogicDocument.parse(text,format:.markdown)
        case .outline:return try LogicDocument.parse(text,format:.outline)
        case .logic:return try LogicDocument.parse(text,format:.logic)
        case .paper:throw ZError("论文需要分页解析。")
        }
    }
}

