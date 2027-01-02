import AppKit

private final class Recorder:AnalysisPipe {
    var tasks=[Prompt]()
    var callbacks=[(Result<Reply,Error>)->Void]()
    var stops=0
    func send(_ prompt:Prompt,completion:@escaping(Result<Reply,Error>)->Void) {
        tasks.append(prompt)
        callbacks.append(completion)
    }
    func respond(_ index:Int) {
        let rows=["13","16(1)","16(3)"].map{
            Row(id:$0,cue:"question",kind:"ability",axis:"",direction:0,choice:"B",least:"",
                reason:"sample",options:["a","b"],review:false)
        }
        callbacks[index](.success(Reply(items:rows,model:"stub-astra",auth:"fixture",turn:1,seconds:1)))
    }
    func stop(){stops+=1}
    func warm(){}
}

private func example(_ page:Int)->CGImage {
    let c=CGContext(data:nil,width:250,height:250,bitsPerComponent:8,bytesPerRow:1000,
                    space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(gray:CGFloat(page)/10,alpha:1)
    c.fill(CGRect(x:0,y:0,width:250,height:250))
    return c.makeImage()!
}

@main struct BatchTests {
    @MainActor static func main() async throws {
        let domain="studio-test-"+UUID().uuidString
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(domain)
        let prefs=UserDefaults(suiteName:domain)!
        defer {prefs.removePersistentDomain(forName:domain);try? FileManager.default.removeItem(at:root)}
        let profile=Profile(company:"",profile:"",confirmed:true,ability:true)
        let app=Practice(profile,settings:prefs,journal:Journal(directory:root))
        var single:(()->Void)!,add:(()->Void)!,cancel:(()->Void)!
        var reads=0,page=1,delay=false
        let pipe=Recorder()
        app.makePipe={pipe}
        app.setKey={_,fn in single=fn;return true}
        app.setAbilityKeys={key,a,c in
            precondition(key == .shift)
            add=a;cancel=c;return (true,true)
        }
        let target=TargetWindow(name:"fixture") {
            reads+=1
            if delay {try? await Task.sleep(nanoseconds:80_000_000)}
            if page==9 {throw Failure(error:"offline failure")}
            return example(page)
        }
        app.recordMode = .images
        app.bind(target)
        app.start()
        func waitFor(_ cond:()->Bool) async {
            for _ in 0..<500 where !cond() {try? await Task.sleep(nanoseconds:10_000_000)}
            precondition(cond())
        }
        func append(_ n:Int) async {
            page=n;add()
            await waitFor{!app.adding}
        }
        for i in 1...3 {await append(i)}
        let original=app.draft.map(\.png)
        precondition(original.count==3 && pipe.tasks.isEmpty && reads==3 && !app.canVerify && !app.canRetry)
        let before=try app.journal.records()
        precondition(before.isEmpty)
        page=4
        single();single()
        await waitFor{pipe.tasks.count==1}
        let request=pipe.tasks[0]
        let json=try JSONSerialization.jsonObject(with:JSONEncoder().encode(request)) as! [String:Any]
        precondition(Set(json.keys)==["preferred","images","ability"] && request.images==original)
        precondition(reads==3 && app.captured==3 && app.submitted==1 && app.draft.isEmpty)
        pipe.respond(0)
        precondition(app.reply?.items.count==3 && app.canVerify && app.canSupplement)
        let records=try app.journal.records()
        let saved=try records[0].images!.map{try Data(contentsOf:root.appendingPathComponent($0))}
        precondition(saved==original && records.count==1 && records[0].requests==1)
        app.verify()
        precondition(pipe.tasks[1].verify && pipe.tasks[1].images==original && reads==3)
        cancel();pipe.respond(1)
        precondition(app.reply?.items.count==3 && app.review.result==nil && app.canCapture)
        print("PASS three adds + confirmation, no fourth read, one ordered request, group journal, verification cancel")
        app.supplement()
        precondition(app.draft.map(\.png)==original && reads==3)
        await append(4);add()
        precondition(app.draft.count==4 && reads==4 && !app.canAppend)
        app.removeShot(1)
        let rest=app.draft.map(\.png)
        precondition(rest.count==3 && rest[1]==original[2])
        await append(4)
        precondition(app.failed && app.draft.map(\.png)==rest)
        await append(9)
        precondition(app.failed && app.draft.map(\.png)==rest && !app.busy)
        cancel()
        precondition(!app.collecting && !app.canVerify && pipe.tasks.count==2)
        print("PASS explicit supplement, limit, deletion, duplicate, capture failure, discard")
        app.recordMode = .results
        page=5;single()
        await waitFor{pipe.tasks.count==3}
        precondition(pipe.tasks[2].images==nil && reads==7)
        cancel();pipe.respond(2)
        precondition(!app.hasAnswer && !app.busy && app.target != nil)
        page=6;delay=true;single();cancel()
        try await Task.sleep(nanoseconds:110_000_000)
        precondition(pipe.tasks.count==3 && !app.busy)
        add();single();cancel()
        try await Task.sleep(nanoseconds:110_000_000)
        precondition(pipe.tasks.count==3 && !app.collecting)
        add();single()
        await waitFor{pipe.tasks.count==4}
        precondition(pipe.tasks[3].images?.count==1 && app.analyzing)
        cancel();pipe.respond(3)
        precondition(!app.hasAnswer && !app.busy && !app.canVerify)
        print("PASS ordinary capture after discard, instant cancel, queued confirmation and late reply isolation")
        delay=false;page=3;single()
        await waitFor{pipe.tasks.count==5}
        pipe.respond(4);app.supplement()
        app.recordMode = .images
        await append(2)
        let two=app.draft.map(\.png)
        single()
        precondition(two.count==2 && pipe.tasks[5].images==two)
        pipe.respond(5)
        let restricted=try app.journal.records()
        precondition(restricted.filter{$0.image != nil}.count==1)
        let stale=add!
        await append(1)
        app.chooseWindow(list:true);app.cancelPicker()
        stale()
        precondition(!app.collecting && !app.busy)
        await append(1)
        app.selectExercise(.personality)
        precondition(app.draft.isEmpty && !app.appendBound && !app.cancelBound)
        app.selectExercise(.ability)
        precondition(app.draft.isEmpty && app.active)
        app.editShortcuts(true)
        precondition(app.assign(.capture,.shift) != nil && app.appendShortcut == .shift)
        precondition(app.assign(.append,.control)==nil && app.assign(.capture,.shift)==nil)
        app.setAbilityKeys={key,a,c in
            precondition(key == .control)
            add=a;cancel=c;return (true,true)
        }
        app.editShortcuts(false)
        precondition(app.shortcut == .shift && app.appendShortcut == .control && app.active)
        app.finish()
        add();single();cancel()
        precondition(!app.active && !app.collecting && !app.keyBound && pipe.tasks.count==6)
        print("PASS single result supplement, restrictive recording, stale callbacks, switch and release")
    }
}
