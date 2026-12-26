import Foundation

@main struct JournalTests {
    static func main() throws {
        let fm=FileManager.default
        let root=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dir=root.appendingPathComponent("records")
        defer {try? fm.removeItem(at:root)}
        let store=Journal(directory:dir)
        func row(_ id:Int,_ choice:String,_ weight:Int)->Row {
            Row(id:String(id),cue:"模拟行为\(id)",kind:"rating",axis:"协商",direction:choice=="4" ? -1:1,
                choice:choice,least:"",reason:"模拟",options:["1","2","3","4"],review:false,
                derived:weight<2,evidence:["type","derived","direct"][weight])
        }
        func page(_ r:Row)->Reply {Reply(items:[r],model:"test",auth:"dummy",turn:1,seconds:1.1)}
        for a in 0...2 {
            for b in 0...2 {
                var h=PracticeHistory()
                _=h.check(page(row(1,"4",a)))
                precondition(h.hints.isEmpty==(a<2))
                let second=h.check(page(row(2,"1",b))).items[0]
                precondition(second.review==(a==2 && b==2))
                precondition(h.anchors["协商"]?.weight==max(a,b))
                if b>a {precondition(h.anchors["协商"]?.id=="2")}
                for level in Intensity.allCases where a<2 {
                    precondition(page(row(1,"4",a)).displayed(level).items[0].choice=="3")
                }
            }
        }
        var h=PracticeHistory()
        var weak=row(1,"1",0);weak.texts=["A","B","C","D"];weak.least="2"
        var strong=row(2,"4",2);strong.texts=weak.texts;strong.least="3"
        _=h.check(page(weak))
        precondition(h.hints.isEmpty)
        precondition(h.check(page(strong)).items.first?.choice=="4")
        print("PASS ordered evidence, 9 conflict pairs, weak intensity cap, paired-option priorities")
        var low=row(3,"4",2)
        low.confidence="低";low.rawReason="假设";low.rawPick="4";low.rawConfidence="低"
        precondition(low.weak && low.weight==1 && low.grade=="直接依据")
        precondition(page(low).displayed(.vivid).items[0].choice=="3")
        var history=PracticeHistory()
        var firstStrong=row(3,"1",2)
        firstStrong.confidence="高"
        _=history.check(page(firstStrong))
        let reused=history.check(page(low)).items[0]
        precondition(reused.rawPick=="4" && reused.choice=="1" && reused.reusedFrom=="3")
        precondition(reused.rawConfidence=="低" && reused.confidence=="高")
        var opposite=row(4,"4",2)
        opposite.rawPick="4";opposite.rawReason="另一依据"
        let conflict=history.check(page(opposite)).items[0]
        precondition(conflict.review && conflict.reviewStage=="跨题核对" && conflict.choice.isEmpty)
        precondition(conflict.rawPick=="4" && conflict.diagnosticText!.contains("另一依据"))
        let original=try JSONEncoder().encode(conflict)
        let restored=try JSONDecoder().decode(Row.self,from:original)
        precondition(restored.diagnosticText==conflict.diagnosticText)
        precondition(weak.diagnosticText==nil)
        print("PASS separate raw and final confidence, reuse and conflict diagnostics")
        let entry=PracticeRecord(date:Date(),session:UUID(),exercise:"性格练习",event:"分析",capture:1,model:"test",
            seconds:1.1,requests:1,reused:0,items:[weak],image:nil)
        let png=Data([1,2,3])
        try store.append(entry,png:png,mode:.off)
        precondition(!fm.fileExists(atPath:dir.path))
        try store.append(entry,png:png,mode:.results)
        let first=try store.records()
        precondition(first.count==1 && first[0].image==nil)
        try store.append(entry,png:png,mode:.images)
        let two=try store.records()
        let files=try fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil)
        precondition(files.count==3 && two.compactMap(\.image).count==1)
        for f in files+[dir] {
            let a=try fm.attributesOfItem(atPath:f.path)
            precondition(a[.posixPermissions] as? Int == (f==dir ? 0o700:0o600))
        }
        let copy=try Journal.encode(two)
        let parsed=try JSONSerialization.jsonObject(with:copy) as! [[String:Any]]
        precondition(parsed.count==2 && !parsed[0].keys.contains("profile") && !parsed[0].keys.contains("auth"))
        let other=dir.appendingPathComponent("unrelated.txt")
        try png.write(to:other)
        try store.prune(days:0,now:.distantFuture)
        try store.prune(days:30,now:Date().addingTimeInterval(86400*9))
        let remain=try store.records()
        precondition(remain.count==2)
        try store.prune(days:7,now:Date().addingTimeInterval(86400*9))
        let names=try fm.contentsOfDirectory(atPath:dir.path)
        precondition(names==["unrelated.txt"])
        try store.append(entry,png:png,mode:.images)
        try store.prune(days:0,all:true)
        let final=try fm.contentsOfDirectory(atPath:dir.path)
        precondition(final==names)
        let link=root.appendingPathComponent("link")
        try fm.createSymbolicLink(at:link,withDestinationURL:dir)
        do {try Journal(directory:link).append(entry,png:png,mode:.images);fatalError("redirected")}
        catch {}
        print("PASS journal opt-in, JSON export, permissions, retention, manual clean, unrelated files and symlink guard")
    }
}
