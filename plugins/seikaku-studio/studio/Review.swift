import Foundation

/// A single comparison drives the main window and the top panel.
struct ReviewLine:Identifiable {
    let id:String
    let original:Row?
    let result:Row?
    var localConflict:Bool {
        guard let result,let choice=result.modelChoice else {return false}
        return result.localConflict ?? (!choice.isEmpty && choice != result.choice)
    }
    var answer:String {
        guard let result else {return "未识别"}
        if result.exactValue != nil && !localConflict {return result.summary}
        if let choice=result.modelChoice {return choice.isEmpty ? (result.issue ?? "未给出选项"):choice}
        return result.summary
    }
    private static func normalized(_ value:String)->String {
        value.precomposedStringWithCompatibilityMapping.trimmingCharacters(in:.whitespacesAndNewlines)
    }
    private static func compatible(_ a:Row,_ b:Row,short:Bool=false)->Bool {
        func isNumber(_ row:Row)->Bool {row.topic=="分数填空" || row.topic=="数字填空"}
        let numeric=isNumber(a) && isNumber(b)
        if short && a.answerKind != b.answerKind {return false}
        guard a.kind==b.kind,(a.topic==b.topic || (numeric && !short)),
              a.labels==b.labels,a.options.map(normalized)==b.options.map(normalized) else {return false}
        guard a.kind=="ability" else {return !short}
        var hasText=false
        for pair in [(a.stem,b.stem),(a.question,b.question)] {
            let x=normalized(pair.0 ?? ""),y=normalized(pair.1 ?? "")
            if (short || (!x.isEmpty && !y.isEmpty)) && x != y {return false}
            if !x.isEmpty && x==y {hasText=true}
        }
        return !short || hasText
    }
    var verdict:String {
        guard let result else {return "缺少验算结果"}
        guard let original else {return "新增识别"}
        guard Self.compatible(original,result) else {return "题目或选项有差异"}
        if localConflict {return "模型与本地结果不同"}
        if result.review {return "待核对"}
        if original.review {return result.kind=="ability" ? "有参考答案":"待核对"}
        if let a=original.exactValue,let b=result.exactValue {return a==b ? "数值一致":"数值不同"}
        if let a=original.picks,let b=result.picks {return Set(a)==Set(b) ? "选择相同":"选择不同"}
        let same=Self.normalized(original.summary)==Self.normalized(answer)
        if original.labels != nil {return same ? "选择相同":"选择不同"}
        return same ? "一致":"有差异"
    }
    var agrees:Bool {["一致","数值一致","选择相同"].contains(verdict)}
    private static func alias(_ a:Row,_ b:Row)->Bool {
        let (short,long)=a.id.count<b.id.count ? (a.id,b.id):(b.id,a.id)
        return short.range(of:"^[0-9]{1,5}$",options:.regularExpression) != nil
            && long.hasSuffix("(\(short))")
            && long.range(of:"^[0-9]{1,5}\\([0-9]{1,5}\\)$",options:.regularExpression) != nil
            && compatible(a,b,short:true)
    }
    static func compare(_ first:Reply?,_ second:Reply)->[ReviewLine] {
        let originals=first?.items ?? []
        let exact=Set(originals.map(\.id)).intersection(second.items.map(\.id))
        let left=originals.filter{!exact.contains($0.id)}
        let right=second.items.filter{!exact.contains($0.id)}
        var used=exact
        var lines=originals.map { a -> ReviewLine in
            var match=second.items.first{$0.id==a.id}
            if match==nil {
                let candidates=right.filter{alias(a,$0)}
                if candidates.count==1,let b=candidates.first,left.filter({alias($0,b)}).count==1 {
                    match=b
                    used.insert(b.id)
                }
            }
            let id=match.map{$0.id.count>a.id.count ? $0.id:a.id} ?? a.id
            return ReviewLine(id:id,original:a,result:match)
        }
        for b in second.items where !used.contains(b.id) {
            lines.append(ReviewLine(id:b.id,original:nil,result:b))
        }
        return lines
    }
}
