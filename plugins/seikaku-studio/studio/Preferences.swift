import SwiftUI
import UniformTypeIdentifiers

struct PreferencesSheet:View {
    @ObservedObject var model:Practice
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            Picker("偏好设置",selection:$model.preferenceTab) {
                Text("浮窗设置").tag(Practice.PreferenceTab.panel)
                Text("快捷键").tag(Practice.PreferenceTab.shortcuts)
                Text("练习记录").tag(Practice.PreferenceTab.records)
            }.labelsHidden().pickerStyle(.segmented)
            if model.preferenceTab == .shortcuts {
                ShortcutEditor(model:model)
            } else {
                if model.recordTab {
                    RecordSettings(model:model)
                } else {
                    panelSettings
                }
                HStack {
                    if !model.recordTab {Button("恢复默认"){model.restorePanelDefaults()}}
                    Spacer()
                    Button("完成"){model.showingPreferences=false}.keyboardShortcut(.defaultAction)
                }
            }
        }.padding(20).frame(width:492)
            .onExitCommand {model.showingPreferences=false}
    }
    @ViewBuilder private var panelSettings:some View {
        VStack(alignment:.leading,spacing:10) {
            Picker("显示屏幕",selection:$model.panelScreen) {
                ForEach(model.screenOptions){item in Text(item.title).tag(item.id)}
            }
            Picker("显示位置",selection:$model.panelEdge) {
                ForEach(PanelEdge.allCases,id:\.self){item in Text(item.title).tag(item)}
            }.pickerStyle(.segmented)
            if model.panelEdge == .center {
                CenterControls(style:$model.centerStyle)
                Text("提示和答案允许鼠标穿透。\(model.bindings[.answer].label) 显隐答案，\(model.bindings[.controls].label) 显示下方按钮。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            } else {
                Picker("显示模式",selection:$model.effectiveMode) {
                    ForEach(PanelMode.allCases,id:\.self){item in Text(item.title).tag(item)}
                }.pickerStyle(.segmented).disabled(model.panelEdge == .bottom)
                Text(model.panelEdge == .bottom
                     ? "底部居中仅支持独立浮窗。切回顶部后恢复原显示模式。"
                     : "自动适配会在带刘海的屏幕上贴合刘海，其他屏幕使用独立浮窗。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            Text("底部位置和指定外接屏仅本次运行有效。切换显示屏幕不会改变截图目标。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }.padding(16).background(.background,in:RoundedRectangle(cornerRadius:12))
        VStack(alignment:.leading,spacing:11) {
            Label("结果停留时间",systemImage:"timer").font(.headline)
            ForEach(Exercise.allCases,id:\.self){e in
                Picker(e.title,selection:Binding(get:{model.panel[e]},set:{value in
                    model.panel[e]=value
                    if model.exercise==e {model.holdResults=false}
                })) {
                    ForEach(Dwell.allCases,id:\.self){d in Text(d.title).tag(d)}
                }
            }
            Text(model.panelEdge == .center ? "停留时间结束后答案淡出。可在菜单栏的小书中保持展开或再次显示。" : "悬停暂停计时，收起后移到浮窗可再次查看。锁形按钮保持本轮结果展开，图钉仅控制置顶。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Divider()
            Toggle("动画效果",isOn:$model.panel.animations).toggleStyle(.switch)
            if reduceMotion {Text("系统已开启减少动态效果。").font(.caption).foregroundStyle(.secondary)}
        }.padding(16).background(.background,in:RoundedRectangle(cornerRadius:12))
    }
}

struct QuotaFooter:View {
    @State private var showInfo=false
    var body:some View {
        HStack(alignment:.firstTextBaseline,spacing:7) {
            Text("在线分析会消耗订阅额度。请仅用于自制或获准的模拟练习。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
            Button {showInfo=true} label:{Image(systemName:"info.circle")}
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .accessibilityLabel("额度和隐私说明").help("额度和隐私说明")
                .popover(isPresented:$showInfo) {
                    VStack(alignment:.leading,spacing:10) {
                        Label("额度和隐私",systemImage:"info.circle").font(.headline)
                        Text("**截图范围**　选窗不会截图。绑定虚拟机窗口后，截图会包含整个窗口。截图前请确认没有无关信息。加图仅在本机暂存，确认发送时提交整组图片。")
                        Text("**在线分析**　能力练习会向 ChatGPT 发送题图或识别文字。部分阅读题首次只发送文字，读图复核或验算时会发送题图。性格练习会发送题图、企业名称、模拟画像和本轮参照，独立验算不附本轮参照。")
                        Text("**订阅额度**　在线分析会消耗额度。自动模式可能追加一次复核。在线复核、重试、补图后重发和独立验算会增加用量。取消等待无法撤回已发送的内容，已消耗的额度不会退回。本应用不查询剩余额度。")
                        Text("**使用范围**　请仅用于自制或获准的模拟练习。正式测评前请确认规则，未经允许请勿使用。请自行核对、填写和提交。").foregroundStyle(.secondary)
                    }.fixedSize(horizontal:false,vertical:true).padding(18).frame(width:390)
                }
        }
    }
}

private struct RecordSettings:View {
    @ObservedObject var model:Practice
    @State private var entries=[PracticeRecord]()
    @State private var clearing=false
    private func refresh() {
        model.recordError=nil
        model.pruneRecords()
        do {entries=try model.journal.records()}
        catch {model.recordError="读取失败，请打开记录目录检查文件。"}
    }
    private func export() {
        let panel=NSSavePanel()
        panel.nameFieldStringValue="Studio练习记录.json"
        panel.allowedContentTypes=[.json]
        guard panel.runModal() == .OK,let url=panel.url else {return}
        do {
            try Journal.encode(entries).write(to:url,options:.atomic)
            try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
        } catch {model.recordError="导出失败，请检查文件权限。"}
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Picker("保存内容",selection:$model.recordMode) {
                ForEach(RecordMode.allCases,id:\.self){ mode in Text(mode.title).tag(mode)}
            }.pickerStyle(.segmented).labelsHidden().disabled(model.busy)
            Text("仅保存在本机。记录可能包含题目文字、选项、模拟依据与答案。题图可包含窗口内其他内容，仅在获准留存时开启。关闭后不再新增，已有记录仍按期限清理。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Picker("保留期限",selection:$model.retention) {
                Text("7 天").tag(7)
                Text("30 天").tag(30)
                Text("手动清除").tag(0)
            }.onChange(of:model.retention){_,_ in refresh()}
            Text("缩短期限会立即移除过期记录和题图。导出的副本由你管理。")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            HStack {
                Text("本机记录 · \(entries.count)").font(.headline)
                Spacer()
                Button("打开目录") {
                    do {NSWorkspace.shared.open(try model.journal.folder())}
                    catch {model.recordError="无法打开目录。"}
                }
                Button("导出 JSON"){export()}.disabled(entries.isEmpty)
            }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:8) {
                    if entries.isEmpty {Text("暂无记录").foregroundStyle(.secondary).frame(maxWidth:.infinity).padding()}
                    ForEach(entries.indices,id:\.self){ i in
                        let entry=entries[i]
                        DisclosureGroup {
                            Text("\(entry.event) · \(entry.model) · 请求 \(entry.requests) 次 · 复用 \(entry.reused) 组")
                            ForEach(entry.items.indices,id:\.self){ j in
                                let r=entry.items[j]
                                Text("\(r.id)   \(r.summary) · \(r.evidenceLabel)").fontWeight(.semibold)
                                Text([r.cue,r.reason,r.reference,r.basis,r.sourceModel].compactMap{$0}.joined(separator:"\n"))
                                    .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                                if let detail=r.diagnosticText {
                                    DisclosureGroup("判断详情") {
                                        Text(detail).font(.callout).textSelection(.enabled)
                                    }
                                }
                            }
                            let images=(entry.images ?? entry.image.map{[$0]} ?? []).filter {
                                $0.hasPrefix("studio-") && $0.hasSuffix(".png") &&
                                UUID(uuidString:String($0.dropFirst(7).dropLast(4))) != nil
                            }
                            if !images.isEmpty {
                                Button(images.count>1 ? "在访达中查看 \(images.count) 张题图":"在访达中查看题图"){
                                    NSWorkspace.shared.activateFileViewerSelecting(images.map{model.journal.directory.appendingPathComponent($0)})
                                }
                            }
                        } label:{
                            HStack {
                                Text(entry.date.formatted(date:.numeric,time:.standard)).monospacedDigit()
                                Spacer()
                                Text("\(entry.exercise) · \(entry.items.count) 题")
                                Text(String(format:"%.1f 秒",entry.seconds)).foregroundStyle(.secondary)
                            }.font(.callout)
                        }.padding(10).background(.background,in:RoundedRectangle(cornerRadius:9))
                    }
                }
            }.frame(height:175)
            if let error=model.recordError {Text(error).font(.caption).foregroundStyle(.orange)}
            Button("清除本机练习记录…",role:.destructive){clearing=true}.disabled(model.busy)
                .confirmationDialog("永久清除两个模式的练习记录与题图？",isPresented:$clearing,titleVisibility:.visible) {
                    Button("清除记录与题图",role:.destructive) {
                        do {try model.journal.prune(days:0,all:true);refresh()}
                        catch {model.recordError="清除未完成，请检查目录。"}
                    }
                    Button("取消",role:.cancel){}
                }
        }.onAppear {refresh()}.onChange(of:model.busy){_,busy in if !busy {refresh()}}
    }
}

private struct CenterControls:View {
    @Binding var style:CenterStyle
    private var color:Binding<Color> {
        Binding(get:{Color(nsColor:style.color)},set:{style.color=NSColor($0)})
    }
    var body:some View {
        VStack(spacing:9) {
            HStack(spacing:14) {
                CenterPreview(style:style).frame(width:216,height:76)
                    .background(LinearGradient(colors:[.white,Color(red:0.55,green:0.78,blue:1),.teal.opacity(0.62)],
                                               startPoint:.leading,endPoint:.trailing),in:RoundedRectangle(cornerRadius:11))
                    .accessibilityLabel("屏幕居中示例")
                VStack(alignment:.leading,spacing:8) {
                    ColorPicker("字色",selection:color,supportsOpacity:false)
                    HStack(spacing:9) {
                        ForEach([NSColor.black,NSColor.white,NSColor.systemMint,NSColor.systemBlue],id:\.self){ swatch in
                            Button {style.color=swatch} label:{
                                Circle().fill(Color(nsColor:swatch)).frame(width:19,height:19)
                                    .overlay(Circle().stroke(.secondary.opacity(0.45)))
                            }.buttonStyle(.plain).accessibilityLabel(swatch.accessibilityName)
                        }
                    }
                }
            }
            Grid(horizontalSpacing:12,verticalSpacing:8) {
                GridRow {
                    Text("字号").gridColumnAlignment(.leading)
                    Slider(value:$style.size,in:14...44,step:1).accessibilityLabel("字号")
                    Text("\(Int(style.size)) 点").monospacedDigit().gridColumnAlignment(.trailing)
                }
                GridRow {
                    Text("玻璃强度")
                    Slider(value:$style.glass,in:0...1,step:0.01).accessibilityLabel("玻璃强度")
                        .help("单独调节背景。调至 0% 时只显示文字。")
                    Text("\(Int((style.glass*100).rounded()))%").monospacedDigit()
                }
                GridRow {
                    Text("整体不透明度")
                    Slider(value:$style.opacity,in:0.20...1,step:0.05).accessibilityLabel("整体不透明度")
                    Text("\(Int((style.opacity*100).rounded()))%").monospacedDigit()
                }
            }
        }
    }
}
