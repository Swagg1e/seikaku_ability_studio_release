import SwiftUI

@MainActor final class IslandSurface:ObservableObject {
    @Published var attached=false
    @Published var edge=PanelEdge.top
    @Published private(set) var pages=[AnswerPage]()
    @Published var pageIndex=0
    @Published var registered=Set<PageKey>()
    var turn:((PageKey)->Void)?
    var page:AnswerPage? {pages.indices.contains(pageIndex) ? pages[pageIndex]:nil}
    func clear() {
        pages=[]
        pageIndex=0
    }
    func load(_ model:Practice) {
        pageIndex=0
        pages=model.isAbility && !model.collecting
            ? AnswerPage.pages(model.presented,review:model.review.result):[]
    }
}

private struct IslandOutline:Shape {
    let attached:Bool
    func path(in rect:CGRect)->Path {
        guard attached else {return RoundedRectangle(cornerRadius:19,style:.continuous).path(in:rect)}
        let w=rect.width,h=rect.height
        let a=min(11,h*0.24),r=min(22,h*0.49)
        var p=Path()
        p.move(to:.zero)
        p.addCurve(to:CGPoint(x:a,y:a),control1:CGPoint(x:a*0.72,y:0),control2:CGPoint(x:a,y:a*0.28))
        p.addLine(to:CGPoint(x:a,y:h-r))
        p.addQuadCurve(to:CGPoint(x:a+r,y:h),control:CGPoint(x:a,y:h))
        p.addLine(to:CGPoint(x:w-a-r,y:h))
        p.addQuadCurve(to:CGPoint(x:w-a,y:h-r),control:CGPoint(x:w-a,y:h))
        p.addLine(to:CGPoint(x:w-a,y:a))
        p.addCurve(to:CGPoint(x:w,y:0),control1:CGPoint(x:w-a,y:a*0.28),control2:CGPoint(x:w-a*0.72,y:0))
        p.closeSubpath()
        return p
    }
}

// This timeline exists only while a request is outstanding.
struct ActivityGlow<S:Shape>:View {
    let shape:S
    let tint:Color
    let moving:Bool
    var body:some View {
        TimelineView(.animation(minimumInterval:1/30,paused:!moving)){context in
            let phase=context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:2.1)/2.1
            let edge=AngularGradient(colors:[tint.opacity(0.28),tint,.white,tint.opacity(0.42),tint.opacity(0.3),tint,tint.opacity(0.28)],
                                     center:.center,angle:.degrees(moving ? phase*360:0))
            ZStack {
                shape.stroke(edge,lineWidth:5).blur(radius:4).opacity(moving ? 0.67+0.2*cos(phase*2*Double.pi):0.45)
                shape.stroke(edge,lineWidth:2.4)
            }.clipShape(shape)
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct Shutter:ViewModifier {
    let count:Int
    let moving:Bool
    var anchor:UnitPoint = .top
    func body(content:Content)->some View {
        content.keyframeAnimator(initialValue:0.0,trigger:count){view,flash in
            view.scaleEffect(1-0.032*flash,anchor:anchor)
                .brightness(0.24*flash)
        } keyframes:{ _ in
            CubicKeyframe(moving ? 1.0:0.0,duration:0.055)
            CubicKeyframe(0.0,duration:0.105)
        }
    }
}

struct Island:View {
    @ObservedObject var model:Practice
    @ObservedObject var surface:IslandSurface
    private var failed:Bool {model.failed || model.review.error != nil}
    private var color:Color {
        if model.review.working {return Color(red:0.78,green:0.61,blue:1)}
        if failed {return .orange}
        return Color(red:92/255,green:232/255,blue:197/255)
    }
    private static func wide(_ rows:[Row],ability:Bool)->Bool {
        ability || rows.contains{$0.summary.count>5 && $0.least.isEmpty}
    }
    static func columns(_ count:Int,wide:Bool)->Int {
        if wide {return min(count,2)}
        return (5...6).contains(count) ? 3:min(count,4)
    }
    static func size(_ model:Practice,attached:Bool,surface:IslandSurface)->NSSize {
        if model.waitingForWindow {return NSSize(width:attached ? 440:456,height:74)}
        if model.collecting {return NSSize(width:456,height:99)}
        if model.isAbility,let page=surface.page {
            return NSSize(width:456,height:49+page.height+(surface.pages.count>1 ? 23:0))
        }
        let rows=model.reply?.items ?? []
        var width:CGFloat=456,height:CGFloat=42
        if attached {
            if rows.isEmpty {width=model.analyzing ? 418:404}
            else if rows.count==1 {width=440}
        }
        if model.isAbility,let result=model.review.result {
            let total=ReviewLine.compare(model.presented,result).count
            return NSSize(width:456,height:49+CGFloat(min(2,total))*63+(total>2 ? 18:0))
        }
        if !rows.isEmpty {
            let n=columns(rows.count,wide:wide(rows,ability:model.isAbility))
            height+=7+CGFloat(min(2,(rows.count+n-1)/n))*32
            if rows.count==1 && model.isAbility {height+=10}
            if rows.contains(where:{!$0.least.isEmpty}) || rows.count>2*n {height+=20}
        }
        return NSSize(width:width,height:height)
    }
    private var showsVerification:Bool {
        model.isAbility && (model.review.working || (model.hasAnswer && model.preview != nil))
    }
    private var panelStatus:String {
        if model.isAbility {
            if model.review.working {return "Astra 验算中"}
            if model.review.error != nil {return model.review.error=="已取消验算" ? "验算已取消":"验算失败"}
            if let result=model.review.result {
                return surface.page == nil ? "验算完成":String(format:"Astra %.1f 秒",result.seconds)
            }
            if model.hasAnswer,let reply=model.reply {return reply.answerSource}
        }
        return model.status
    }
    @ViewBuilder private var verifyButton:some View {
        let running=model.review.working
        let tint:Color=running ? .white:Color(red:0.84,green:0.74,blue:1)
        Button {
            if running {model.endReview()} else {model.verify()}
        } label:{
            Text(running ? "取消验算":"Astra 验算").fontWeight(.semibold)
                .foregroundStyle(tint).padding(.horizontal,8).frame(height:24)
                .background(tint.opacity(0.15),in:Capsule())
        }.fixedSize().disabled(!running && !model.canVerify)
            .help(running ? PracticeHelp.cancelReview:PracticeHelp.verify)
    }
    @ViewBuilder private var indicator:some View {
        if failed {
            Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(Color.orange)
        } else if model.busy {
            Image(systemName:model.review.working ? "checkmark.seal.fill":"viewfinder")
                .foregroundStyle(color)
                .symbolEffect(.pulse,options:.repeating,isActive:model.panel.motion)
        } else if model.hasAnswer && model.reuse>0 {
            Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.green)
                .symbolEffect(.bounce,value:model.panel.motion ? model.captured:0)
        } else {Circle().fill(color).frame(width:7,height:7)}
    }
    private var waitingControls:some View {
        VStack(spacing:7) {
            HStack(spacing:8) {
                Image(systemName:"macwindow").foregroundStyle(color)
                Text(Practice.waitingTitle).fontWeight(.semibold)
                Spacer()
                Button("手动选窗…"){model.showWindowPicker()}
                    .disabled(!model.canSwitch).help("从列表或系统选择器中选择窗口")
                PinButton(pinned:$model.pinned,compact:true)
                Button {model.compact?(false)} label:{
                    Image(systemName:"arrow.up.left.and.arrow.down.right").frame(width:23,height:22)
                }.help("展开主窗口").accessibilityLabel("展开")
            }.frame(height:24)
            HStack(spacing:6) {
                let hint=model.status != Practice.waitingTitle ? model.status :
                    (model.focusKeyBound ? "先切到练习窗口":"⌥⇧B 已占用，请点右侧按钮")
                Text(hint).lineLimit(1).minimumScaleFactor(0.8)
                    .foregroundStyle(model.status==Practice.waitingTitle && model.focusKeyBound ? Color.white.opacity(0.78):.orange)
                Spacer(minLength:0)
                Button {model.bindFocusedWindow()} label:{
                    HStack(spacing:5) {
                        Image(systemName:"scope")
                        Text(model.bindingFocus ? "正在绑定…":"绑定当前窗口").fontWeight(.semibold)
                        if model.focusKeyBound {Text(CaptureKey.focusLabel).opacity(0.85)}
                    }.padding(.horizontal,9).frame(height:25).foregroundStyle(color)
                        .background(color.opacity(0.15),in:Capsule())
                }.fixedSize().disabled(!model.canBindFocus)
                    .help("绑定当前窗口，不截图。截图前请确认窗口中没有无关信息。").accessibilityLabel("绑定当前窗口")
            }.frame(height:25)
        }.font(.system(size:12)).buttonStyle(.plain)
    }
    private var draftHeader:some View {
        HStack(spacing:9) {
            Text("暂存 \(model.draft.count)/4").fontWeight(.semibold).foregroundStyle(color)
            Spacer(minLength:0)
            Button {model.appendShot()} label:{
                Text("＋ 加图"+(model.appendBound ? " "+model.appendShortcut.rawValue:""))
            }.disabled(!model.canAppend).help(PracticeHelp.append)
            Button {model.readOnce()} label:{
                Text("发送"+(model.keyBound ? " "+model.shortcut.rawValue:""))
                    .fontWeight(.semibold).foregroundStyle(color).padding(.horizontal,9)
                    .frame(height:24).background(color.opacity(0.16),in:Capsule())
            }.disabled(!model.canCapture).help(PracticeHelp.send)
            Button(model.cancelBound ? "取消 ⌥Esc":"取消"){model.cancelCurrent()}.help(PracticeHelp.discard)
            Button {model.compact?(false)} label:{Image(systemName:"arrow.up.left.and.arrow.down.right")}
                .help("展开主窗口")
        }.font(.system(size:12)).buttonStyle(.plain).frame(height:24)
    }
    private var header:some View {
        HStack(spacing:showsVerification ? 5:7) {
            indicator.frame(width:14)
            if !model.needsWindow && !showsVerification && !model.canSupplement {
                Text(model.reply?.topic?.components(separatedBy:" · ").first ?? model.name)
                    .fontWeight(.semibold).lineLimit(1).layoutPriority(1)
            }
            Text(model.copyHint ?? panelStatus).foregroundStyle(failed ? .orange:.white.opacity(0.74))
                .lineLimit(1).minimumScaleFactor(0.75)
                .help(model.review.error ?? (model.hasAnswer ? model.status:model.target?.name ?? model.status))
            Spacer(minLength:0)
            if model.needsWindow {
                Button("重新选择窗口…"){model.showWindowPicker()}
                    .fixedSize().foregroundStyle(.orange).disabled(!model.canSwitch)
                    .help("保留进度，重新选择练习窗口")
            } else if model.busy || model.hasAnswer || !model.isAbility {
                CaptureClock(model:model).layoutPriority(2)
            }
            if showsVerification {verifyButton}
            if !model.needsWindow && !model.analyzing && !model.review.working {
                if model.isAbility {
                    if model.canSupplement {
                        Button("补图"){model.supplement()}.fixedSize().help(PracticeHelp.supplement)
                    }
                    Button {model.appendShot()} label:{
                        HStack(spacing:3) {
                            Image(systemName:"plus.square.on.square")
                            if !showsVerification && !model.canSupplement {Text("加图"+(model.appendBound ? " "+model.appendShortcut.rawValue:""))}
                        }.frame(height:24).contentShape(Rectangle())
                    }.fixedSize().disabled(!model.canAppend).help(PracticeHelp.append)
                }
                Button {model.readOnce()} label:{
                    HStack(spacing:4){
                        Image(systemName:"camera.fill")
                        Text("截图")
                        if model.keyBound && !showsVerification {Text(model.shortcut.rawValue).opacity(0.8)}
                    }.foregroundStyle(color).padding(.horizontal,8).frame(height:24)
                        .background(color.opacity(0.14),in:Capsule())
                }.fixedSize().disabled(!model.canCapture).help(PracticeHelp.capture).accessibilityLabel("截图")
            }
            if model.hasAnswer && model.panel[model.exercise] != .always {
                Button {model.holdResults.toggle()} label:{
                    Image(systemName:model.holdResults ? "lock.fill":"lock.open")
                        .foregroundStyle(model.holdResults ? color:.white)
                        .frame(width:21,height:24).contentShape(Rectangle())
                }.help(model.holdResults ? "恢复自动收起":"保持结果展开，不影响置顶")
                    .accessibilityLabel(model.holdResults ? "恢复自动收起":"保持展开")
            }
            PinButton(pinned:$model.pinned,compact:true)
            Button {model.compact?(false)} label:{
                Image(systemName:"arrow.up.left.and.arrow.down.right").frame(width:23,height:22)
            }.help("展开详情、验算或完成练习").accessibilityLabel("展开")
        }.font(.system(size:12)).buttonStyle(.plain).frame(height:24)
    }
    @ViewBuilder private func comparison(_ result:Reply)->some View {
        let lines=ReviewLine.compare(model.presented,result)
        let sorted=lines.filter{!$0.agrees}+lines.filter{$0.agrees}
        ScrollView(.vertical) {
            VStack(spacing:4) {
                ForEach(sorted) { line in
                    Button {model.compact?(false)} label:{
                        VStack(spacing:3) {
                            HStack {
                                Text(line.id).monospacedDigit()
                                Text(line.original?.sourceTitle ?? "首答").foregroundStyle(.secondary)
                                Text(line.original?.summary ?? "未识别").bold()
                                Spacer(minLength:2)
                                Text(line.verdict).font(.caption).foregroundStyle(line.agrees ? color:.orange)
                            }
                            HStack {
                                Text("Astra").fontWeight(.semibold)
                                Text(line.answer).font(.system(size:18,weight:.bold,design:.rounded))
                                if line.result?.weak==true {Text("推").font(.caption)}
                                Spacer(minLength:2)
                                Text(String(format:"%.1f 秒",result.seconds)).font(.caption)
                            }.foregroundStyle(Color(red:0.84,green:0.74,blue:1))
                        }.lineLimit(1).minimumScaleFactor(0.65).padding(.horizontal,10)
                            .frame(height:59).background(.white.opacity(0.10),in:RoundedRectangle(cornerRadius:8))
                    }.buttonStyle(.plain).help(line.result?.reason ?? line.verdict)
                    .contextMenu {
                        if let r=line.original,r.offersCopy {
                            Button("将题干复制到剪切板"){model.copyStem(r)}
                        }
                    }
                }
            }
        }.frame(height:CGFloat(min(2,lines.count))*63)
        if lines.count>2 {Text("滚动查看更多").font(.caption2).frame(height:11)}
    }
    private func answer(_ tile:AnswerTile,wrapped:Bool)->some View {
        let r=tile.row
        let tint:Color=tile.warning ? .orange : tile.comparison != nil ? Color(red:0.84,green:0.74,blue:1)
            : tile.weak ? Color(red:197/255,green:232/255,blue:108/255):color
        let detail=[r.summary,r.evidenceLabel,r.cue,r.reason,r.basis,r.reference,r.sourceModel,
                    tile.comparison?.answer,tile.comparison?.result?.reason].compactMap{$0}.joined(separator:"\n")
        return Button {model.compact?(false)} label:{
            VStack(spacing:0) {
                HStack(spacing:4) {
                    Text(tile.number).font(.system(size:15,weight:.medium))
                        .foregroundStyle(.white.opacity(0.7)).lineLimit(1).minimumScaleFactor(0.65)
                    if let source=tile.source {Text(source).font(.system(size:10)).foregroundStyle(.secondary)}
                    Text(tile.text).font(.system(size:tile.fontSize,weight:.bold,design:.rounded))
                        .foregroundStyle(tint).lineLimit(wrapped ? 4:1).minimumScaleFactor(0.65)
                    if tile.weak {Text("推").font(.system(size:10,weight:.semibold)).foregroundStyle(tint)}
                    if tile.warning {Image(systemName:"exclamationmark.triangle").font(.caption2).foregroundStyle(.orange)}
                }
                if let comparison=tile.comparison {
                    Text(comparison.verdict).font(.system(size:10)).foregroundStyle(tint)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(Rectangle())
        }.buttonStyle(.plain).help(detail)
        .accessibilityLabel("第 \(tile.id) 题，\(tile.text)")
        .accessibilityValue(tile.comparison?.verdict ?? r.evidenceLabel)
        .contextMenu {
            if r.offersCopy {Button("将题干复制到剪切板"){model.copyStem(r)}}
        }
    }
    private func flip(_ direction:PageKey)->some View {
        let previous=direction == .previous
        let title=previous ? "上一页":"下一页"
        return Button {surface.turn?(direction)} label:{
            HStack(spacing:4) {
                if previous {Image(systemName:"chevron.left")}
                Text(surface.registered.contains(direction) ? direction.label:title)
                if !previous {Image(systemName:"chevron.right")}
            }.frame(width:66,height:16).contentShape(Rectangle())
        }.disabled(!surface.pages.indices.contains(surface.pageIndex+direction.offset))
            .accessibilityLabel(title)
    }
    @ViewBuilder private func compactAnswers(_ page:AnswerPage)->some View {
        VStack(spacing:0) {
            ForEach(page.lines.indices,id:\.self){i in
                let line=page.lines[i]
                HStack(spacing:0) {
                    ForEach(line.tiles) {tile in
                        answer(tile,wrapped:line.height>36)
                            .frame(width:min(tile.width,AnswerPage.usable))
                    }
                }.frame(height:line.height)
            }
        }.frame(height:page.height)
        if surface.pages.count>1 {
            HStack(spacing:12) {
                flip(.previous)
                Text("\(surface.pageIndex+1) / \(surface.pages.count)").monospacedDigit()
                flip(.next)
            }.font(.system(size:11,weight:.medium)).buttonStyle(.plain).foregroundStyle(.white.opacity(0.82)).frame(height:16)
        }
    }
    @ViewBuilder private func results(_ rows:[Row])->some View {
        let columns=Self.columns(rows.count,wide:Self.wide(rows,ability:model.isAbility))
        let single=rows.count==1 && model.isAbility
        let height=CGFloat(min(2,(rows.count+columns-1)/columns))*32+(single ? 10:0)
        ScrollView(.vertical) {
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:5),count:columns),spacing:4) {
                ForEach(rows.indices,id:\.self){i in
                    let r=rows[i]
                    let shade:Color=r.review ? .orange : r.weak ? Color(red:197/255,green:232/255,blue:108/255):color
                    Button {model.compact?(false)} label:{
                        HStack(spacing:7) {
                            Text(r.topic != nil && Int(r.id) != nil ? "第 \(r.id) 题":r.id)
                                .font(.system(size:single ? 13:11,weight:.medium,design:.monospaced)).foregroundStyle(.white.opacity(0.7))
                            if model.reply?.answerSource=="多模型",let title=r.sourceTitle {
                                Text(title).font(.caption2).foregroundStyle(.secondary)
                            }
                            Text(r.least.isEmpty ? r.summary:"\(r.choice) / \(r.least)")
                                .font(.system(size:single ? 21:15,weight:.bold,design:.rounded))
                                .foregroundStyle(shade)
                            if r.weak {Text("推").font(.system(size:10,weight:.semibold)).foregroundStyle(shade)}
                            if r.reference?.contains("变化")==true {
                                Image(systemName:"exclamationmark.triangle").font(.caption2).foregroundStyle(.orange)
                            } else if !model.isAbility && r.reference != nil && !r.review && !r.weak {
                                Image(systemName:"checkmark").font(.caption2).foregroundStyle(.mint)
                            }
                        }.lineLimit(1).minimumScaleFactor(0.65)
                            .frame(maxWidth:.infinity,minHeight:single ? 40:29)
                            .background(.white.opacity(0.10),in:RoundedRectangle(cornerRadius:8))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    .accessibilityValue(r.evidenceLabel)
                    .contextMenu {
                        if r.offersCopy {
                            Button {model.copyStem(r)} label:{Label("将题干复制到剪切板",systemImage:"doc.on.doc")}
                        }
                    }
                    .help([r.evidenceLabel,r.cue,r.reason,r.basis,r.reference,r.sourceModel].compactMap{$0}.joined(separator:"\n"))
                }
            }
        }.frame(height:height).id(model.captured)
        let pair=rows.contains(where:{!$0.least.isEmpty})
        let more=rows.count>columns*2
        if pair || more {
            Text([pair ? "YES 最像  /  NO 最不像":nil,more ? "滚动查看更多":nil].compactMap{$0}.joined(separator:"    ·    "))
                .font(.system(size:10)).foregroundStyle(.white.opacity(0.68)).frame(height:13)
        }
    }
    var body:some View {
        let attached=surface.attached
        let shape=IslandOutline(attached:attached)
        let full=Self.size(model,attached:attached,surface:surface)
        let moving=model.panel.motion
        GeometryReader { geo in
            let h=geo.size.height
            ZStack(alignment:.top) {
                shape.fill(attached ? .black:Color(red:0.065,green:0.085,blue:0.10))
                if h<=10 {
                    Capsule().fill(.white.opacity(0.24)).frame(width:34,height:1.5).padding(.top,1)
                }
                VStack(spacing:7) {
                    if model.waitingForWindow {waitingControls}
                    else if model.collecting {draftHeader} else {header}
                    if h>42,model.collecting {
                        DraftStrip(model:model)
                    } else if h>42,model.isAbility,let page=surface.page {
                        compactAnswers(page)
                    } else if h>42,model.isAbility,let result=model.review.result {
                        comparison(result)
                    } else if h>42,let rows=model.presented?.items,!rows.isEmpty {
                        Group { results(rows) }
                            .opacity(min(1,max(0,(h-42)/30)))
                    }
                }.padding(.horizontal,attached ? 22:14).padding(.vertical,9)
                    .frame(width:full.width,height:full.height,alignment:.top)
                    .frame(width:geo.size.width,height:h,alignment:.top)
                    .opacity(min(1,max(0,(h-15)/25)))
                    .allowsHitTesting(h>=38)
                    .accessibilityHidden(h<38)
                if model.busy || model.collecting {
                    ActivityGlow(shape:shape,tint:color,moving:moving && model.busy)
                } else if failed || !attached {
                    shape.stroke(failed ? .orange:.white.opacity(0.15),lineWidth:failed ? 2:1)
                }
            }.clipShape(shape)
            .modifier(Shutter(count:model.captured,moving:moving,anchor:surface.edge == .bottom ? .bottom:.top))
            .keyframeAnimator(initialValue:0.0,trigger:failed){view,x in view.offset(x:x)} keyframes:{ _ in
                LinearKeyframe(moving && failed ? -3.0:0.0,duration:0.055)
                LinearKeyframe(moving && failed ? 3.0:0.0,duration:0.07)
                LinearKeyframe(moving && failed ? -1.5:0.0,duration:0.055)
                LinearKeyframe(0.0,duration:0.07)
            }
        }.foregroundStyle(.white).preferredColorScheme(.dark)
    }
}
