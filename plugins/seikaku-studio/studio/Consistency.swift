import Foundation

// Store semantic direction, never a raw ordinal. Rows with no comparable poles
// (e.g. an unanchored ranking) do not count as evidence.
struct PracticeHistory {
    struct Anchor {
        let sign: Int
        let id: String
        let excerpt: String
        var weight=2
    }
    private(set) var anchors = [String:Anchor]()
    private var relative=[String:Anchor]()
    private var seen=[[String]:Row]()
    private func cleaned(_ s:String)->String {
        s.precomposedStringWithCompatibilityMapping.filter{!$0.isWhitespace}
    }
    mutating func resolve(_ r:Row)->Row {
        guard !r.review else {return r}
        if let texts=r.texts, texts.count==4,let i=r.options.firstIndex(of:r.choice),let j=r.options.firstIndex(of:r.least) {
            let values=texts.map(cleaned)
            guard Set(values).count==4 else {return r}
            let key=["A-D"]+values.sorted()
            var row=r
            if let prior=seen[key],prior.weight>=r.weight,let words=prior.texts,
               let yes=prior.options.firstIndex(of:prior.choice),let no=prior.options.firstIndex(of:prior.least),
               let a=values.firstIndex(of:cleaned(words[yes])),let b=values.firstIndex(of:cleaned(words[no])) {
                row.choice=r.options[a];row.least=r.options[b]
                row.reference="同组复用 · "+prior.id
                row.reason=prior.reason;row.basis=prior.basis;row.derived=prior.derived;row.evidence=prior.evidence
                row.confidence=prior.confidence;row.reusedFrom=prior.id
                return row
            }
            if seen.count<512 {seen[key]=r}
            guard !r.weak else {return row}
            for (idx,sign) in [(i,1),(j,-1)] {
                let text=values[idx]
                if let prev=relative[text] {
                    if prev.sign != sign {
                        row.reference="相对排序变化 · 对照第"+prev.id+"题「"+prev.excerpt+"」"
                    } else if row.reference==nil {row.reference="同句同方向 · "+prev.id}
                } else if relative.count<320 {
                    relative[text]=Anchor(sign:sign,id:row.id,excerpt:String(text.prefix(16)))
                }
            }
            return row
        }
        let key=[r.kind,r.id,cleaned(r.cue),r.axis]+r.options
        if let prev=seen[key],prev.weight>=r.weight {
            // Keep the new observation even when showing a previous decision.
            var row=prev
            row.rawPick=r.rawPick;row.rawBasis=r.rawBasis;row.rawReason=r.rawReason
            row.rawConfidence=r.rawConfidence;row.rawIssue=r.rawIssue;row.typeCheck=r.typeCheck
            row.reusedFrom=prev.id
            return row
        }
        if seen.count<512 {seen[key]=r}
        return r
    }
    var hints: [String:String] {
        var map=anchors.filter{$0.value.weight==2}.mapValues { $0.sign > 0 ? "+" : "-" }
        for (text,prior) in relative {
            map["组内 · "+text]=(prior.sign>0 ? "YES " : "NO ")+prior.id
        }
        return map
    }
    mutating func check(_ response:Reply) -> Reply {
        var checked = response
        for index in response.items.indices {
            let row = resolve(response.items[index])
            checked.items[index]=row
            guard !row.review, !row.axis.isEmpty, row.axis.count <= 24, abs(row.direction)==1 else { continue }
            let axis=["关注细节":"核对细节","细节导向":"核对细节","重视细节":"核对细节"][row.axis] ?? row.axis
            if let previous = anchors[axis] {
                let note = "\(row.axis) · \(previous.id)「\(previous.excerpt)」"
                if previous.sign != row.direction {
                    if previous.weight==2 && row.weight==2 {
                        checked.items[index].review=true
                        checked.items[index].issue="方向冲突"
                        checked.items[index].reviewStage="跨题核对"
                        checked.items[index].confidence="无"
                        checked.items[index].choice=""
                        checked.items[index].least=""
                        checked.items[index].reason="同一情境的明确依据相反，请核对否定词和标尺。"
                        checked.items[index].reference="方向冲突 · " + note
                    } else {
                        checked.items[index].reference="情境或依据变化 · " + note
                    }
                } else {
                    checked.items[index].reference="方向一致 · " + note
                }
                if previous.weight>=row.weight {continue}
            }
            if anchors[axis] != nil || anchors.count < 320 {
                anchors[axis]=Anchor(sign:row.direction,id:row.id,excerpt:String(row.cue.prefix(16)),weight:row.weight)
            }
        }
        return checked
    }
}

extension Row {
    var adjustable:Bool {
        !review && (kind=="pair" || kind=="rating") && options.count>=4 &&
        !choice.isEmpty && options.contains(choice) && Set(options).count==options.count
    }
}
extension Reply {
    func displayed(_ level:Intensity) -> Reply {
        var view=self
        for i in items.indices where items[i].adjustable {
            let strength:Intensity = items[i].weak ? .gentle : level
            view.items[i].choice=strength.adjusted(items[i].choice,options:items[i].options)
        }
        return view
    }
    var endpoints:String {
        let eligible=items.filter{$0.adjustable}
        let count=eligible.filter{$0.choice==$0.options.first || $0.choice==$0.options.last}.count
        return eligible.isEmpty ? "" : "两端 \(count)/\(eligible.count)"
    }
}
