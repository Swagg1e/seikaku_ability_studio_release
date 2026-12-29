import AppKit

// Display only. Neither the stored choices nor the values used for verification change.
struct AnswerTile:Identifiable {
    let id:String
    let row:Row
    let text:String
    let source:String?
    let comparison:ReviewLine?
    var number:String {
        guard let n=Int(id),String(n)==id,(1...35).contains(n) else {return id}
        return String(UnicodeScalar((n<=20 ? 0x245F:0x323C)+n)!)
    }
    static func brief(_ row:Row,_ value:String)->String {
        guard !row.review,row.exactValue==nil,row.picks==nil,
              let label=value.split(separator:" ").first.map(String.init),
              row.labels?.contains(label)==true else {return value}
        return label
    }
    init(_ row:Row,mixed:Bool=false) {
        self.row=row
        id=row.id
        text=Self.brief(row,row.summary)
        source=mixed ? row.sourceTitle:nil
        comparison=nil
    }
    init(_ line:ReviewLine) {
        // Each line is built from an original, an Astra result or both.
        row=line.original ?? line.result!
        id=line.id
        source=nil
        comparison=line
        let first=line.original.map{Self.brief($0,$0.summary)} ?? "—"
        let second=line.result.map{Self.brief($0,line.answer)} ?? "—"
        text=first+" → "+second
    }
    var weak:Bool {comparison?.result?.weak ?? row.weak}
    var warning:Bool {comparison.map{!$0.agrees} ?? (row.review || row.reference?.contains("变化")==true)}
    var fontSize:CGFloat {comparison==nil ? 19:15}
    var width:CGFloat {
        func measure(_ text:String,_ size:CGFloat)->CGFloat {
            ceil((text as NSString).size(withAttributes:[.font:NSFont.systemFont(ofSize:size,weight:.bold)]).width)
        }
        let markers:CGFloat=(weak ? 15:0)+(warning ? 15:0)
        let label=measure(number,15)+(source.map{measure($0,10)+5} ?? 0)
        let answer=measure(text,fontSize)+label+markers+14
        return max(78,answer,comparison.map{measure($0.verdict,10)+8} ?? 0)
    }
}

// Plan against the narrower attached panel. A wide value can take the full
// line. Always keep the original question number, even on the last page.
struct AnswerPage {
    struct Line {
        var tiles:[AnswerTile]=[]
        var width:CGFloat=0
        var height:CGFloat=32
    }
    let lines:[Line]
    var height:CGFloat {lines.reduce(0){$0+$1.height}}
    static let usable:CGFloat=412
    static func arrange(_ items:[AnswerTile])->[AnswerPage] {
        var lines=[Line]()
        for item in items {
            let width=item.width
            if lines.isEmpty || lines.last!.tiles.count==5 || lines.last!.width+width>usable {
                lines.append(Line())
            }
            let i=lines.count-1
            lines[i].tiles.append(item)
            lines[i].width+=min(width,usable)
            if item.comparison != nil {lines[i].height=36}
            if width>usable {lines[i].height=min(104,ceil(width/usable)*26+(item.comparison==nil ? 0:16))}
        }
        var pages=[AnswerPage]()
        var current=[Line]()
        var used:CGFloat=0
        for line in lines {
            // Header and insets 49 pt, paging controls 23 pt. Cap at 180 pt.
            if current.count==3 || used+line.height>108 {
                pages.append(AnswerPage(lines:current))
                current=[];used=0
            }
            current.append(line)
            used+=line.height
        }
        if !current.isEmpty {pages.append(AnswerPage(lines:current))}
        return pages
    }
    static func pages(_ reply:Reply?,review:Reply?)->[AnswerPage] {
        if let review {
            let compared=ReviewLine.compare(reply,review)
            guard compared.count>1 else {return []}
            let ordered=compared.filter{!$0.agrees}+compared.filter{$0.agrees}
            return arrange(ordered.map(AnswerTile.init))
        }
        guard let reply,reply.items.count>1 else {return []}
        let mixed=reply.answerSource=="多模型"
        return arrange(reply.items.map{AnswerTile($0,mixed:mixed)})
    }
}
