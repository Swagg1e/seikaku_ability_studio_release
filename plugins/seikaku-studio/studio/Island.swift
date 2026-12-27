import SwiftUI

@MainActor final class IslandSurface:ObservableObject {
    @Published var attached=false
    @Published var edge=PanelEdge.top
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
    static func size(_ model:Practice,attached:Bool)->NSSize {
        if model.collecting {return NSSize(width:456,height:99)}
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
            if model.review.result != nil {return "验算完成"}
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
            .help(running ? "取消验算并保留首答":"用原题图独立验算一次，高推理会额外使用 Codex 额度")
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
    private var draftHeader:some View {
        HStack(spacing:9) {
            Text("暂存 \(model.draft.count)/4").fontWeight(.semibold).foregroundStyle(color)
            Spacer(minLength:0)
            Button {model.appendShot()} label:{
                Text("＋ 加图"+(model.appendBound ? " "+model.appendShortcut.rawValue:""))
            }.disabled(!model.canAppend).help("只暂存当前画面，最多四张")
            Button {model.readOnce()} label:{
                Text("发送"+(model.keyBound ? " "+model.shortcut.rawValue:""))
                    .fontWeight(.semibold).foregroundStyle(color).padding(.horizontal,9)
                    .frame(height:24).background(color.opacity(0.16),in:Capsule())
            }.disabled(!model.canCapture).help("仅发送已暂存的图片，不再截图")
            Button(model.cancelBound ? "取消 ⌥Esc":"取消"){model.cancelCurrent()}
            Button {model.compact?(false)} label:{Image(systemName:"arrow.up.left.and.arrow.down.right")}
                .help("展开主窗口")
        }.font(.system(size:12)).buttonStyle(.plain).frame(height:24)
    }
    private var header:some View {
        HStack(spacing:showsVerification ? 5:7) {
            indicator.frame(width:14)
            if !showsVerification && !model.canSupplement {
                Text(model.reply?.topic?.components(separatedBy:" · ").first ?? model.name)
                    .fontWeight(.semibold).lineLimit(1).layoutPriority(1)
            }
            Text(model.copyHint ?? panelStatus).foregroundStyle(failed ? .orange:.white.opacity(0.74))
                .lineLimit(1).minimumScaleFactor(0.75).help(model.review.error ?? model.status)
            Spacer(minLength:0)
            if model.busy || model.hasAnswer || !model.isAbility {
                CaptureClock(model:model).layoutPriority(2)
            }
            if showsVerification {verifyButton}
            if !model.analyzing && !model.review.working {
                if model.isAbility {
                    if model.canSupplement {
                        Button("补图"){model.supplement()}.fixedSize().help("取回上次题图，继续加图后重新发送")
                    }
                    Button {model.appendShot()} label:{
                        HStack(spacing:3) {
                            Image(systemName:"plus.square.on.square")
                            if !showsVerification && !model.canSupplement {Text("加图"+(model.appendBound ? " "+model.appendShortcut.rawValue:""))}
                        }.frame(height:24).contentShape(Rectangle())
                    }.fixedSize().disabled(!model.canAppend).help("新建一组，暂存第一张图")
                }
                Button {model.readOnce()} label:{
                    HStack(spacing:4){
                        Image(systemName:"camera.fill")
                        Text("截图")
                        if model.keyBound && !showsVerification {Text(model.shortcut.rawValue).opacity(0.8)}
                    }.foregroundStyle(color).padding(.horizontal,8).frame(height:24)
                        .background(color.opacity(0.14),in:Capsule())
                }.fixedSize().disabled(!model.canCapture).help("截取所选窗口当前画面").accessibilityLabel("截图")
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
        let full=Self.size(model,attached:attached)
        let moving=model.panel.motion
        GeometryReader { geo in
            let h=geo.size.height
            ZStack(alignment:.top) {
                shape.fill(attached ? .black:Color(red:0.065,green:0.085,blue:0.10))
                if h<=10 {
                    Capsule().fill(.white.opacity(0.24)).frame(width:34,height:1.5).padding(.top,1)
                }
                VStack(spacing:7) {
                    if model.collecting {draftHeader} else {header}
                    if h>42,model.collecting {
                        DraftStrip(model:model)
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
