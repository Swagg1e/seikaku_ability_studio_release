import Foundation

/// Keep the model's original option separate from the locally verified choice.
struct ReviewLine:Identifiable {
    let id:String
    let original:Row?
    let result:Row?
    var answer:String {
        guard let result else {return "未识别"}
        if let choice=result.modelChoice {return choice.isEmpty ? "未给出选项":choice}
        return result.summary
    }
    private func normalized(_ values:[String])->[String] {
        values.map{$0.precomposedStringWithCompatibilityMapping.trimmingCharacters(in:.whitespacesAndNewlines)}
    }
    var verdict:String {
        guard let result else {return "缺少验算结果"}
        guard let original else {return "新增识别"}
        guard original.kind==result.kind,original.topic==result.topic,normalized(original.options)==normalized(result.options) else {return "选项识别有差异"}
        if let choice=result.modelChoice,choice != result.choice {return "模型与本地结果不同"}
        guard !original.review,!result.review else {return "待核对"}
        return normalized([original.summary])==normalized([answer]) ? "一致":"有差异"
    }
    static func compare(_ first:Reply?,_ second:Reply)->[ReviewLine] {
        let originals=first?.items ?? []
        let ids=originals.map{$0.id}
        return (ids+second.items.map{$0.id}.filter{!ids.contains($0)}).map { id in
            ReviewLine(id:id,original:originals.first{$0.id==id},result:second.items.first{$0.id==id})
        }
    }
}
