import AppKit

private final class Fake:AnalysisPipe {
    var tasks=[Prompt](),jobs=[(Result<Reply,Error>)->Void]()
    var stopped=false
    func warm(){}
    func stop(){stopped=true}
    func send(_ p:Prompt,completion:@escaping(Result<Reply,Error>)->Void){tasks.append(p);jobs.append(completion)}
    func result(_ ids:[Int],_ index:Int) {
        let rows=ids.map{ id in
            Row(id:String(id),cue:"sample",kind:"most_least",axis:"",direction:0,choice:"A",least:"D",
                reason:"sample",texts:["a\(id)","b","c","d"],options:["A","B","C","D"],review:false)
        }
        jobs[index](.success(Reply(items:rows,model:"fake",auth:"test",turn:index,seconds:1)))
    }
}

// Deterministic raster fixture. The leading/trailing cards can be clipped by the viewport.
private func example(_ shift:Int,_ selected:Bool=false) -> CGImage {
    let w=710,h=393
    let c=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    func square(_ x:Int,_ y:Int,_ dx:Int,_ dy:Int,_ color:UInt32) {
        c.setFillColor(red:CGFloat(color>>16)/255,green:CGFloat((color>>8)&255)/255,blue:CGFloat(color&255)/255,alpha:1)
        c.fill(CGRect(x:x,y:h-y-dy,width:dx,height:dy))
    }
    square(0,0,w,h,0xffffff)
    for i in 1...4 {
        let y=5+(i-1)*168-shift
        square(50,y,550,151,0x999999)
        square(51,y+1,100,29,0xe6f6f9)
        square(51,y+31,100,119,0xe6f6f9)
        square(90,y+70,5*i,10,0x101010)
        for j in 0...4 {
            let top=y+1+j*30
            square(152,top,40,29,0xffffff)
            square(193,top,52,29,0xf8bfde)
            square(246,top,52,29,0xfcfebf)
            square(299,top,300,29,0xffffff)
            if selected {square(210,top+7,10,11,0x222222)}
            square(305,top+7,60+i*6+j*3,9,0x222222)
        }
    }
    return c.makeImage()!
}

@main struct Test {
    @MainActor static func main() async throws {
        let p=try JSONDecoder().decode(Profile.self,from:Data(contentsOf:URL(fileURLWithPath:"tests/fixture.json")))
        let first=try Snapshot.extract(example(0),chrome:true)
        let second=try Snapshot.extract(example(168,true),chrome:true)
        let middle=try Snapshot.extract(example(80,true),chrome:true)
        precondition(first.grouped && first.keys.count==2 && second.keys.count==2)
        precondition(first.keys[1]==second.keys[0] && middle.keys==[first.keys[1]])
        print("PASS incomplete edge groups excluded, stable group keys through scrolling and changed radio state")
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let recordSuite="Test."+UUID().uuidString
        let prefs=UserDefaults(suiteName:recordSuite)!
        defer {try? FileManager.default.removeItem(at:root);prefs.removePersistentDomain(forName:recordSuite)}
        let app=Practice(p,settings:prefs,journal:Journal(directory:root))
        precondition(app.recordMode == .off && app.retention==7)
        app.recordMode = .images
        let fake=Fake()
        var reads=0,small=false,released=false,frame=example(0)
        var press:(()->Void)?
        app.makePipe={fake}
        app.setKey={_,fn in press=fn;return true}
        app.releaseKey={released=true}
        app.compact={small=$0}
        func waitFor(_ n:Int) async {
            for _ in 0..<100 where fake.jobs.count<n {try? await Task.sleep(nanoseconds:20_000_000)}
            precondition(fake.jobs.count==n)
        }
        app.start()
        precondition(!app.active)
        app.bind(TargetWindow(name:"test"){reads+=1;return frame})
        app.readOnce()
        precondition(reads==0 && !app.active && !small)
        app.start()
        precondition(app.active && small && app.keyBound && reads==0 && fake.jobs.isEmpty)
        press?();app.readOnce()
        await waitFor(1)
        precondition(reads==1 && fake.tasks[0].tiles==2 && fake.tasks[0].context.portrait==p.portrait)
        fake.result([1,2],0)
        frame=example(168,true)
        try? await Task.sleep(nanoseconds:100_000_000)
        precondition(reads==1)
        app.readOnce()
        await waitFor(2)
        precondition(fake.tasks[1].tiles==1 && !fake.tasks[1].history.isEmpty && app.reuse==1)
        fake.result([3],1)
        precondition(app.reply?.items.map(\.id)==["2","3"])
        press?()
        for _ in 0..<100 where app.busy {try? await Task.sleep(nanoseconds:20_000_000)}
        precondition(app.reuse==2 && reads==3 && app.submitted==2 && app.presented?.items.count==2)
        print("PASS start idle, button/hotkey single flight, no read on scroll, overlap only new tile sent, repeat no request")
        frame=example(336)
        press?()
        await waitFor(3)
        app.finish();press?();fake.result([4],2)
        precondition(released && !app.keyBound && !app.active && app.target==nil && app.reply==nil && app.history.hints.isEmpty && fake.stopped && reads==4)
        let records=try app.journal.records()
        precondition(records.count==3 && records.allSatisfy{$0.image != nil} && records.contains{$0.requests==0})
        precondition(app.status.contains("题次"))
        print("PASS session totals, per-shot PNG with cache, late reply not persisted")
        print("PASS finish releases key/selection, clears history and ignores late completion")
        let other=Practice(p)
        var presentations=[Bool]()
        other.compact={presentations.append($0)}
        other.makePipe={Fake()};other.setKey={_,_ in false}
        other.bind(TargetWindow(name:"lost"){throw Failure(error:"lost")})
        other.start()
        precondition(other.active && !other.keyBound)
        other.readOnce()
        try? await Task.sleep(nanoseconds:100_000_000)
        precondition(other.active && other.target==nil && !other.busy && other.captured==1 && !other.canCapture)
        precondition(other.needsWindow && other.failed && other.canShowPanel && presentations==[true])
        other.selectModel(.sol)
        precondition(other.failed && other.status.contains("窗口不可用"))
        other.selectExercise(.ability,resumePanel:true)
        other.selectExercise(.personality,resumePanel:true)
        precondition(other.needsWindow && other.failed && presentations==[true,false,true])
        other.chooseWindow(list:true)
        precondition(!other.canShowPanel)
        other.cancelPicker()
        precondition(other.canShowPanel && other.needsWindow && !other.canCapture)
        other.chooseWindow(list:true)
        other.bind(TargetWindow(name:"new"){example(0)})
        precondition(other.active && other.target?.name=="new" && other.canCapture && other.captured==1 && !other.failed)
        other.finish()
        print("PASS lost source never requests main window, survives model/tab switch and picker cancellation")
        print("PASS occupied shortcut leaves button available, lost window pauses and preserves progress until rebind")
        let a=Practice(p)
        precondition(CaptureWatch.display(0)=="00:00" && CaptureWatch.display(61)=="01:01")
        let pipe=Fake()
        a.makePipe={pipe};a.setKey={_,_ in true}
        a.selectExercise(.ability)
        precondition(a.isAbility && a.selectedModel == .auto)
        a.bind(TargetWindow(name:"fixture") {example(0)})
        a.start()
        a.readOnce()
        a.selectExercise(.personality)
        a.selectModel(.astra)
        for _ in 0..<100 where pipe.jobs.count<1 {try? await Task.sleep(nanoseconds:20_000_000)}
        precondition(a.isAbility && a.selectedModel == .auto && pipe.tasks.count==1)
        let payload=try JSONSerialization.jsonObject(with:JSONEncoder().encode(pipe.tasks[0])) as! [String:Any]
        precondition(Set(payload.keys)==["ability","png","preferred"] && pipe.tasks[0].tiles==0)
        var trial=pipe.tasks[0]
        var imageRetry=trial
        imageRetry.retry=true
        let encoded=try JSONSerialization.jsonObject(with:JSONEncoder().encode(imageRetry)) as! [String:Any]
        precondition(Set(encoded.keys)==["ability","png","preferred","retry"] && encoded["retry"] as? Bool==true)
        precondition(a.retryTitle=="Astra 重试")
        trial.reading=ReadingInput(format:"gab",number:"1",passage:"本文",statement:"設問",options:["A","B","C"])
        func hasRetry(_ q:Prompt) throws ->Bool {
            let body=try JSONSerialization.jsonObject(with:JSONEncoder().encode(q)) as! [String:Any]
            return body["retry"] as? Bool == true
        }
        let firstHasRetry=try hasRetry(trial)
        trial.retry=true
        let manualHasRetry=try hasRetry(trial)
        trial.verify=true
        let verifyHasRetry=try hasRetry(trial)
        let fixedHasRetry=try hasRetry(Prompt(context:trial.context,png:trial.png,history:[:],
                                              preferred:.terra,ability:true,reading:trial.reading,retry:true))
        trial.verify=false;trial.ability=false
        let personalityHasRetry=try hasRetry(trial)
        precondition(!firstHasRetry && manualHasRetry && !verifyHasRetry && !fixedHasRetry && !personalityHasRetry)
        print("PASS retry metadata isolated from first capture, verification, fixed model and personality mode")
        pipe.result([1],0)
        a.readOnce()
        for _ in 0..<100 where a.busy {try? await Task.sleep(nanoseconds:20_000_000)}
        precondition(a.reuse==1 && a.history.hints.isEmpty && pipe.tasks.count==1)
        a.selectModel(.sol)
        precondition(a.reply==nil && a.selectedModel == .sol && pipe.tasks.count==1)
        a.readOnce()
        for _ in 0..<100 where pipe.jobs.count<2 {try? await Task.sleep(nanoseconds:20_000_000)}
        precondition(pipe.tasks.count==2 && pipe.tasks[1].preferred == .sol)
        a.cancelAnalysis()
        let cancelledAt=a.watch.elapsed
        precondition(pipe.stopped && a.active && a.canCapture && a.target != nil && a.keyBound && !a.busy)
        pipe.result([1],1)
        precondition(a.reply==nil && a.submitted==2 && !a.canRetry && cancelledAt==a.watch.elapsed)
        let again=Fake()
        a.makePipe={again}
        a.readOnce()
        for _ in 0..<100 where again.jobs.isEmpty {try? await Task.sleep(nanoseconds:20_000_000)}
        precondition(again.tasks.count==1 && a.submitted==3)
        again.result([2],0)
        precondition(a.reply?.items.first?.id=="2" && !a.busy)
        print("PASS cancelled one slow request, ignored late response and retried without losing target or hotkey")
        a.finish()
        a.selectExercise(.personality)
        precondition(a.selectedModel == .terra && a.context.portrait==p.portrait && !a.isAbility && a.target==nil)
        print("PASS ability isolated payload, no personality crop or history, model lock while busy, cache reset, restore portrait")
        let ability=Profile(company:"",profile:"",preferred:.auto,confirmed:true,ability:true)
        var legacy=KeyBindings()
        legacy[.capture]=KeyAction.verify.standard
        legacy[.append] = .control
        legacy.save(prefs)
        let migrated=KeyBindings.load(prefs)
        precondition(migrated[.capture].label=="⌥⇧A" && migrated[.append] == .control)
        precondition(migrated[.verify].label=="⌃⌥A" && migrated.conflict(.verify,migrated[.verify])==nil)
        var custom=KeyBindings()
        custom[.append] = .control
        custom[.capture] = .shift
        custom.save(prefs)
        let b=Practice(ability,settings:prefs,journal:Journal(directory:root))
        precondition(b.shortcut == .shift && b.appendShortcut == .control)
        prefs.removeObject(forKey:KeyBindings.key)
        var sources=[String](),keys=[()->Void](),pipes=[Fake]()
        b.makePipe={let task=Fake();pipes.append(task);return task}
        b.setKey={_,cb in keys.append(cb);return true}
        b.selectModel(.sol)
        b.bind(TargetWindow(name:"ability"){sources.append("a");return example(0)})
        b.start()
        keys[0]()
        for _ in 0..<100 where pipes[0].jobs.isEmpty {try? await Task.sleep(nanoseconds:20_000_000)}
        precondition(!b.canSwitch && !b.hasPortrait)
        do {try b.receive(p);fatalError("busy handoff")} catch {}
        pipes[0].result([1],0)
        b.selectExercise(.personality)
        precondition(!b.ready && b.paused(.ability) && b.reply==nil && b.target==nil && !b.keyBound)
        b.bind(TargetWindow(name:"blocked"){sources.append("bad");return example(0)})
        b.start();b.readOnce();keys[0]()
        precondition(!b.active && b.target==nil && sources==["a"])
        var invalid=p;invalid.confirmed=false
        do {try b.receive(invalid);fatalError("unconfirmed handoff")} catch {}
        try b.receive(p)
        precondition(b.ready && b.hasPortrait && b.selectedModel == .terra && b.intensity == .vivid)
        b.bind(TargetWindow(name:"portrait"){sources.append("p");return example(0)})
        b.start()
        keys[0]()
        precondition(!b.busy && b.captured==0)
        keys[1]()
        for _ in 0..<100 where pipes[1].jobs.isEmpty {try? await Task.sleep(nanoseconds:20_000_000)}
        precondition(pipes[1].tasks[0].context.portrait==p.portrait && !pipes[1].tasks[0].ability)
        pipes[1].result([7,8],0)
        let hints=b.history.hints
        precondition(!hints.isEmpty && b.reply?.items.count==2)
        b.selectExercise(.ability)
        precondition(b.active && b.keyBound && b.paused(.personality) && b.shortcut == .shift)
        precondition(b.reply?.items.count==1 && b.history.hints.isEmpty && b.target?.name=="ability")
        precondition(b.selectedModel == .sol && b.submitted==1 && b.captured==1 && sources==["a","p"])
        var changed=p;changed.company="换画像"
        do {try b.receive(changed);fatalError("replaced paused profile")} catch {}
        precondition(b.context==p && b.isAbility)
        keys[2]()
        for _ in 0..<100 where b.busy {try? await Task.sleep(nanoseconds:20_000_000)}
        precondition(b.reuse==1 && pipes[2].tasks.isEmpty && sources==["a","p","a"])
        b.finish()
        b.selectExercise(.personality)
        precondition(b.active && b.history.hints==hints && b.reply?.items.count==2 && b.target?.name=="portrait")
        precondition(!b.paused(.ability) && b.captured==1 && b.submitted==1)
        b.finish()
        try b.receive(changed)
        precondition(b.context==changed && b.target==nil && b.history.hints.isEmpty)
        b.selectExercise(.ability)
        precondition(b.captured==0 && b.target==nil && b.reply==nil && !b.active)
        print("PASS ability-first setup, incoming portrait, paused window/history/cache isolation, stale hotkey rejection and independent completion")
        let suite="studio-config-"+UUID().uuidString
        let settings=UserDefaults(suiteName:suite)!
        let tmp=FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {try? FileManager.default.removeItem(at:tmp);settings.removePersistentDomain(forName:suite)}
        let store=ConfigurationStore(directory:tmp)
        let c=Practice(p,settings:settings,store:store)
        c.remember(p);c.remember(ability)
        var sol=ability;sol.preferred = .sol
        c.remember(sol)
        let fresh=Practice(ability,settings:settings,store:store)
        fresh.showingSettings=true
        try fresh.restore(.personality)
        precondition(fresh.context==p && fresh.target==nil && !fresh.showingSettings && fresh.captured==0)
        try fresh.restore(.ability)
        precondition(fresh.isAbility && fresh.context==p && fresh.selectedModel == .sol && fresh.target==nil && fresh.submitted==0)
        fresh.showingSettings=true
        try fresh.receive(sol)
        precondition(!fresh.showingSettings && fresh.isAbility && fresh.selectedModel == .sol)
        fresh.rememberSettings=false;fresh.remember(ability)
        let stored=try store.read(.ability)
        precondition(stored==sol && !Practice(ability,settings:settings,store:store).rememberSettings)
        try store.forget(.ability)
        do {try fresh.restore(.ability);fatalError("missing")} catch {}
        do {try store.save(invalid);fatalError("unconfirmed saved")} catch {}
        let saved=tmp.appendingPathComponent("personality.json")
        let fields=try JSONSerialization.jsonObject(with:Data(contentsOf:saved)) as! [String:Any]
        precondition(Set(fields.keys)==["confirmed","profile","portrait","company","intensity","preferred"])
        try FileManager.default.setAttributes([.posixPermissions:0o644],ofItemAtPath:saved.path)
        do {try fresh.restore(.personality);fatalError("insecure")} catch {}
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:saved.path)
        try Data("{}".utf8).write(to:saved)
        do {try fresh.restore(.personality);fatalError("corrupt")} catch {}
        precondition(fresh.isAbility && fresh.selectedModel == .sol)
        try store.save(p)
        print("PASS private per-mode configuration reload after recreation, replace, opt out, remove, invalid settings fail closed")
        var callbacks=[()->Void](),frames=[Int](),workers=[Fake]()
        c.setKey={_,fn in callbacks.append(fn);return true}
        c.makePipe={let pipe=Fake();workers.append(pipe);return pipe}
        c.bind(TargetWindow(name:"identical",windowID:10){frames.append(10);return example(0)})
        c.start()
        callbacks[0]()
        for _ in 0..<120 where workers[0].tasks.isEmpty {try? await Task.sleep(nanoseconds:20_000_000)}
        workers[0].result([5,6],0)
        let prior=c.history.hints
        c.verify()
        let verification=workers[0].tasks[1]
        precondition(verification.verify && verification.tiles==2 && verification.history.isEmpty && verification.preferred == .astra)
        precondition(verification.png==workers[0].tasks[0].png && frames==[10] && c.busy && !c.canSwitch && c.captured==1)
        let original=c.reply!
        var revised=original.items
        revised[0].choice="B"
        workers[0].jobs[1](.success(Reply(items:revised,model:"gpt-6.3-astra",auth:"chatgpt",turn:1,seconds:2)))
        let comparison=ReviewLine.compare(c.reply,c.review.result!)
        precondition(comparison.map(\.verdict)==["有差异","一致"] && c.history.hints==prior && c.reply?.items[0].choice=="A")
        c.chooseWindow(list:true)
        callbacks[0]();c.readOnce();c.verify()
        precondition(c.picking && !c.keyBound && !c.busy && c.captured==1 && frames==[10])
        c.cancelPicker()
        precondition(c.keyBound && c.target?.windowID==10 && c.review.result != nil && c.preview != nil)
        c.chooseWindow(list:true)
        c.bind(TargetWindow(name:"identical",windowID:11){frames.append(11);return example(0)})
        callbacks[0]();callbacks[1]()
        precondition(c.target?.windowID==11 && c.active && c.keyBound && c.history.hints==prior && !c.busy)
        precondition(c.review.result==nil && c.preview==nil && c.reply==nil && !c.canVerify && c.submitted==2 && c.captured==1)
        callbacks[2]()
        for _ in 0..<120 where workers[2].tasks.isEmpty {try? await Task.sleep(nanoseconds:20_000_000)}
        precondition(frames==[10,11] && workers[2].tasks[0].tiles==2 && c.reuse==0)
        workers[2].result([5,6],0)
        c.verify()
        c.endReview()
        workers[2].jobs[1](.success(Reply(items:revised,model:"gpt-6.3-astra",auth:"chatgpt",turn:1,seconds:5)))
        precondition(c.review.result==nil && c.reply?.items[0].choice=="A" && !c.busy && c.history.hints==prior)
        c.verify()
        workers[3].jobs[0](.failure(Failure(error:"test error")))
        precondition(!c.busy && c.review.error=="test error" && c.reply?.items[0].choice=="A")
        try store.save(changed)
        c.showingSettings=true
        do {try c.restore(.personality);fatalError("replaced active")} catch {}
        precondition(c.showingSettings && c.context==p && c.captured==2)
        c.showingSettings=false;c.finish()
        print("PASS same-title rebind, cancel, old hotkey, fresh image, preserved history, full independent review, failure and cancellation isolation")
    }
}
