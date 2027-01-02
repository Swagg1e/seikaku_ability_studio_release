import SwiftUI
import ScreenCaptureKit

// Shared by the main window, floating panel and menu bar.
enum PracticeHelp {
    static let capture = "截取所选窗口并分析。在线分析会消耗订阅额度。"
    static let append = "仅在本机暂存，最多 4 张，暂不发送。"
    static let send = "发送全部暂存图片，不再截图。在线分析会消耗订阅额度。"
    static let supplement = "取回上次题图，暂不发送。补图后重新发送会消耗订阅额度。"
    static let verify = "使用上次题图独立验算，保留原答案。验算会额外消耗订阅额度。"
    static let cancel = "停止等待，保留练习进度。已发送的内容无法撤回，仍可能消耗订阅额度。"
    static let cancelReview = "停止验算，保留首答。已发送的请求仍可能消耗订阅额度。"
    static let discard = "清空本机暂存的图片，不发送。"
}

struct ShortcutCap:View {
    let text:String
    var body:some View {
        Text(text).font(.system(size:11,weight:.medium,design:.rounded)).fixedSize()
            .padding(.horizontal,4).frame(height:17)
            .background(.foreground.opacity(0.08),in:RoundedRectangle(cornerRadius:5))
            .accessibilityHidden(true)
    }
}

// Same action and quota notice in all three layouts.
struct AstraButton:View {
    enum Location {case main,edge,center}
    @ObservedObject var model:Practice
    let location:Location
    @Environment(\.colorScheme) private var scheme
    private var running:Bool {model.review.working}
    private var title:String {running ? "取消验算":"Astra 验算"}
    private var key:String? {
        if running {return model.cancelBound ? model.bindings[.cancel].label:nil}
        return model.verifyBound ? model.bindings[.verify].label:nil
    }
    var body:some View {
        let dark=location == .edge || (location == .main && scheme == .dark)
        let ink=dark ? Color(red:0.87,green:0.80,blue:1):Color(red:0.31,green:0.19,blue:0.60)
        let fill=dark ? ink.opacity(0.15):Color(red:0.92,green:0.89,blue:1).opacity(0.94)
        let note=running ? PracticeHelp.cancelReview:PracticeHelp.verify
        let shortcut=key.map{$0+" · "} ?? (model.canVerify && model.hasAnswer ? "快捷键已占用，可在偏好设置中更改。":"")
        Button {
            if running {model.endReview()} else {model.verify()}
        } label:{
            HStack(spacing:5) {
                Image(systemName:running ? "xmark.circle.fill":"checkmark.seal.fill")
                Text(title)
                if location != .edge,let key {ShortcutCap(text:key)}
            }.font(.system(size:12,weight:.semibold))
                .padding(.horizontal,location == .edge ? 8:10).frame(height:location == .edge ? 24:28)
                .foregroundStyle(ink).background(fill,in:Capsule())
                .overlay(Capsule().strokeBorder(ink.opacity(0.16),lineWidth:0.7))
                .contentShape(Capsule())
        }.buttonStyle(.plain).fixedSize().disabled(!running && !model.canVerify)
            .accessibilityLabel(title).accessibilityHint(note)
            .help(shortcut+note)
    }
}

// The same numbered previews are used in the top panel and the main window.
struct DraftStrip:View {
    @ObservedObject var model:Practice
    var compact=false
    @State private var inspecting:String?
    var body:some View {
        HStack(spacing:9) {
            ForEach(Array(model.draft.enumerated()),id:\.element.clip.key) { index,frame in
                ZStack(alignment:.topTrailing) {
                    Button {
                        inspecting=frame.clip.key
                    } label:{
                        Image(nsImage:frame.image).resizable().scaledToFit()
                            .frame(width:62,height:42).background(Color.white,in:RoundedRectangle(cornerRadius:6))
                            .clipShape(RoundedRectangle(cornerRadius:6))
                            .overlay(alignment:.bottomLeading) {
                                Text("\(index+1)").font(.system(size:10,weight:.bold))
                                    .foregroundStyle(.white).frame(width:15,height:15)
                                    .background(.black.opacity(0.78),in:Circle()).padding(2)
                            }
                    }.help("放大第 \(index+1) 张")
                        .popover(isPresented:Binding(get:{inspecting==frame.clip.key},set:{if !$0 {inspecting=nil}})) {
                            Image(nsImage:frame.image).resizable().scaledToFit().frame(width:460,height:395)
                        }
                    Button {model.removeShot(index)} label:{
                        Image(systemName:"xmark.circle.fill").symbolRenderingMode(.palette)
                            .foregroundStyle(.white,Color.gray).font(.system(size:15))
                    }.offset(x:4,y:-4).disabled(!model.canCapture).help("移除第 \(index+1) 张")
                }
            }
            if !compact {
                Spacer(minLength:0)
                Text(model.failed ? model.status:(model.adding ? "正在加图…":"仅发已存图"))
                    .font(.system(size:11)).foregroundStyle(model.failed ? Color.orange:Color.secondary)
                    .lineLimit(2).fixedSize(horizontal:false,vertical:true)
            }
        }.buttonStyle(.plain).frame(height:46)
    }
}

struct CaptureClock:View {
    @ObservedObject var model:Practice
    private var dial:some View {
        let seconds=model.watch.seconds
        return Text(CaptureWatch.display(seconds))
            .font(.system(size:12,weight:.semibold,design:.monospaced))
            .foregroundStyle(seconds>=CaptureWatch.slowAfter ? Color.orange:Color.primary)
            .fixedSize().help(String(format:"单图从截图、多图从发送开始计时，含重试等待时间。%.1f 秒",model.watch.elapsed))
            .accessibilityLabel("截图耗时 \(seconds) 秒")
    }
    @ViewBuilder var body:some View {
        if model.analyzing {
            TimelineView(.periodic(from:.now,by:0.25)) { _ in
                HStack(spacing:7) {
                    dial
                    if model.canRetry {
                        Button {model.retryAnalysis()} label:{
                            HStack(spacing:3) {Image(systemName:"arrow.clockwise");Text(model.retryTitle)}
                                .foregroundStyle(Color.orange).padding(.horizontal,6).frame(height:23)
                                .background(Color.orange.opacity(0.15),in:Capsule())
                        }.buttonStyle(.plain)
                            .help("停止当前等待，使用原题内容重试一次，额外消耗订阅额度。下一题恢复原设置。")
                            .accessibilityLabel(model.retryTitle)
                    }
                    Button {model.cancelAnalysis()} label:{
                        HStack(spacing:3) {Image(systemName:"xmark.circle");Text("取消")}
                            .frame(height:23).contentShape(Rectangle())
                    }.buttonStyle(.plain).help((model.cancelBound ? model.bindings[.cancel].label+" · ":"")+PracticeHelp.cancel)
                        .accessibilityLabel("取消本题分析")
                }.fixedSize()
            }.fixedSize()
        } else if model.review.working {
            TimelineView(.periodic(from:.now,by:0.25)) { _ in
                Text(CaptureWatch.display(model.review.elapsed))
                    .font(.system(size:12,weight:.semibold,design:.monospaced))
                    .fixedSize().help("Astra 独立验算用时")
            }
        } else {dial}
    }
}

struct StudioWindowList:View {
    @ObservedObject var model:Practice
    @State private var windows=[SCWindow]()
    @State private var loaded=false
    @State private var refresh=0
    @State private var note:String?
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text("选择练习窗口").font(.headline)
                Spacer()
                Button("刷新"){refresh+=1}.disabled(!loaded)
            }
            if !loaded {ProgressView().controlSize(.small)}
            else if windows.isEmpty {Text("没有找到可见的应用窗口").foregroundStyle(.secondary)}
            else {
                ScrollView {
                    VStack(spacing:6) {
                        ForEach(windows,id:\.windowID){ w in
                            Button {
                                do {model.bind(try TargetWindow(SCContentFilter(desktopIndependentWindow:w),source:w))}
                                catch {note="选择失败，请刷新或使用系统选择器"}
                            } label:{
                                HStack {
                                    Image(systemName:model.target?.windowID==w.windowID ? "checkmark.circle.fill":"macwindow")
                                        .foregroundStyle(.teal)
                                    VStack(alignment:.leading,spacing:3) {
                                        Text(TargetWindow.label(w)).lineLimit(1).truncationMode(.middle)
                                        Text("\(Int(w.frame.width)) × \(Int(w.frame.height))  ·  左上角 (\(Int(w.frame.minX)), \(Int(w.frame.minY)))  ·  #\(w.windowID)")
                                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if model.target?.windowID==w.windowID {Text("当前").foregroundStyle(.teal)}
                                }.contentShape(Rectangle()).padding(.horizontal,6).frame(height:47)
                            }.buttonStyle(.bordered)
                        }
                    }
                }.frame(height:min(248,CGFloat(windows.count*62)))
            }
            if let note {Text(note).foregroundStyle(.orange)}
            Text("同名窗口可用系统选择器直接点选。换窗保留本次进度，等待你手动截图。")
                .font(.callout).fixedSize(horizontal:false,vertical:true).foregroundStyle(.secondary)
            HStack {
                Button("使用系统选择器…"){model.selectWindow()}
                Spacer()
                Button("取消"){model.cancelPicker()}.keyboardShortcut(.cancelAction)
            }
        }.padding(16).frame(width:405).task(id:refresh) {
            loaded=false;note=nil
            let catalog=try? await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true)
            guard !Task.isCancelled else {return}
            let available=(catalog?.windows ?? []).filter(FocusedWindow.eligible)
            // Keep the original Chrome list at the top, including its previous ordering.
            windows=available.filter(TargetWindow.isChrome)+available.filter{!TargetWindow.isChrome($0)}
            loaded=true
        }
    }
}

struct ConfigurationSheet:View {
    @ObservedObject var model:Practice
    @State private var profiles=[Exercise:Profile]()
    @State private var invalid=Set<Exercise>()
    @State private var problem:String?
    @State private var remove:Exercise?
    private func refresh() {
        profiles.removeAll();invalid.removeAll()
        for mode in Exercise.allCases {
            do {profiles[mode]=try model.store.read(mode)}
            catch {invalid.insert(mode)}
        }
    }
    private func item(_ mode:Exercise)->some View {
        VStack(alignment:.leading,spacing:7) {
            Label(mode.title,systemImage:mode == .ability ? "function":"person.crop.circle")
                .font(.headline)
            if let p=profiles[mode] {
                if mode == .personality {
                    Text(p.company).fontWeight(.medium)
                    Text(p.profile.components(separatedBy:"。").first ?? p.profile)
                        .lineLimit(2).foregroundStyle(.secondary)
                }
                HStack {
                    Text(mode == .ability ? (p.preferred ?? .auto).title :
                         (p.preferred ?? .terra).title + " · " + (p.intensity ?? .natural).title)
                        .foregroundStyle(.teal)
                    Spacer()
                    Button("移除"){remove=mode}
                    Button("加载"+mode.title) {
                        do {try model.restore(mode)}
                        catch {problem=error.localizedDescription}
                    }.buttonStyle(.borderedProminent).tint(.teal)
                }
            } else if invalid.contains(mode) {
                HStack {
                    Text("无法读取，请在原会话重新发送配置。").foregroundStyle(.orange)
                    Spacer()
                    Button("移除"){remove=mode}
                }
            } else {
                Text("暂无配置，请从原对话启动\(mode.title)。").foregroundStyle(.secondary)
            }
        }.padding(14).frame(maxWidth:.infinity,alignment:.leading)
            .background(.background,in:RoundedRectangle(cornerRadius:12))
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            Text("重新加载练习配置").font(.title2.bold())
            Text("选择上次从会话收到的设置。重启后需要重新选窗，加载不会截图。")
                .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            ForEach(Exercise.allCases,id:\.self){mode in item(mode)}
            if let problem {Text(problem).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)}
            Toggle("在本机保留每种练习的最近一次配置",isOn:$model.rememberSettings)
            Text("配置包含模型设置。性格练习还保存企业名称、模拟画像和选项强度。关闭后停止保存，已有配置可单独移除。截图和练习记录不会写入配置。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack {
                Spacer()
                Button("关闭"){model.showingSettings=false}.keyboardShortcut(.cancelAction)
            }
        }.padding(22).frame(width:455).onAppear{refresh()}
        .alert("移除本机保存的"+(remove?.title ?? "")+"配置？",
               isPresented:Binding(get:{remove != nil},set:{if !$0 {remove=nil}}),presenting:remove){mode in
            Button("移除",role:.destructive){
                do {try model.store.forget(mode);problem=nil;refresh()}
                catch {problem=error.localizedDescription}
            }
            Button("取消",role:.cancel){}
        } message:{_ in Text("当前练习不受影响。移除后需要从会话再次发送才能在下次启动时加载。")}
    }
}

struct VerificationCard:View {
    @ObservedObject var model:Practice
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Label("Astra 验算",systemImage:"checkmark.seal").font(.headline)
                Text("高推理").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let result=model.review.result {
                    Text(String(format:"%.1f 秒",result.seconds)).font(.callout.monospacedDigit())
                }
            }
            if model.review.working {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("正在独立分析上次截图…")
                    Spacer()
                }
            } else if let message=model.review.error {
                Text(message).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
            } else if let result=model.review.result {
                let lines=ReviewLine.compare(model.presented,result.displayed(model.intensity))
                ForEach(lines) {line in
                    Divider()
                    HStack {
                        Text(Int(line.id)==nil ? line.id:"第 \(line.id) 题").fontWeight(.medium)
                        Spacer()
                        Text(line.verdict).fontWeight(.medium)
                            .foregroundStyle(line.agrees ? Color.teal:Color.orange)
                    }
                    HStack(alignment:.top,spacing:18) {
                        VStack(alignment:.leading,spacing:3) {
                            Text("原答案").foregroundStyle(.secondary)
                            Text(line.original?.summary ?? "未识别")
                        }.frame(maxWidth:.infinity,alignment:.leading)
                        VStack(alignment:.leading,spacing:3) {
                            Text("Astra").foregroundStyle(.secondary)
                            Text(line.answer).font(.headline).foregroundStyle(.teal)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.fixedSize(horizontal:false,vertical:true)
                    if let row=line.result {
                        if !model.isAbility,let raw=result.items.first(where:{$0.id==line.id}),
                           raw.summary != row.summary {
                            Text("模型原始建议  \(raw.summary)   ·   已按\(model.intensity.title)强度显示")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        if line.localConflict {
                            Text("本地核对  "+row.summary).foregroundStyle(.orange)
                        }
                        if !line.agrees {Text(row.cue).font(.callout)}
                        if !row.reason.isEmpty {Text(row.reason).fixedSize(horizontal:false,vertical:true)}
                        if let note=row.reference {Text(note).foregroundStyle(.secondary).font(.callout)}
                    }
                }
            }
        }.padding(13).frame(maxWidth:.infinity,alignment:.leading)
            .background(.teal.opacity(0.07),in:RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).stroke(.teal.opacity(0.45),lineWidth:1))
            .overlay {
                if model.review.working {
                    ActivityGlow(shape:RoundedRectangle(cornerRadius:12),tint:.purple,moving:model.panel.motion)
                }
            }
    }
}
