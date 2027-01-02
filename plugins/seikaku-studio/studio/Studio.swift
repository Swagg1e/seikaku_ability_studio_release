import SwiftUI
import AppKit
import Combine
import ScreenCaptureKit

private let accent=Color(red:0.02,green:0.47,blue:0.46)

struct Panel:View {
    @ObservedObject var model:Practice
    @Environment(\.colorScheme) private var scheme
    @State private var inspect=false
    @State private var preview=false
    @State private var page=0
    @State private var copied=false

    var portraitSetup:some View {
        VStack(alignment:.leading,spacing:14) {
            Label("先在 ChatGPT 确认模拟画像",systemImage:"person.crop.circle.badge.checkmark")
                .font(.headline)
            Text("在对话中确认模拟画像和选项强度。收到配置后，即可选择练习窗口。")
                .foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            let request="使用 Seikaku Studio，和我确认本次性格练习的模拟画像与选项强度。如果本会话中已有我确认的完整设定，请直接沿用并在当前窗口启动性格练习。"
            Text(request).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                .padding(12).frame(maxWidth:.infinity,alignment:.leading)
                .background(.teal.opacity(0.09),in:RoundedRectangle(cornerRadius:10))
            HStack {
                Button {
                    let board=NSPasteboard.general
                    board.clearContents()
                    copied=board.setString(request,forType:.string)
                } label:{Label(copied ? "已复制":"复制指令",systemImage:copied ? "checkmark":"doc.on.doc")}
                Button("打开 ChatGPT") {
                    NSWorkspace.shared.open(URL(fileURLWithPath:"/Applications/ChatGPT.app"))
                }.buttonStyle(.borderedProminent).tint(accent)
            }
        }.padding(18).frame(maxWidth:.infinity,alignment:.leading)
            .background(.background,in:RoundedRectangle(cornerRadius:14))
    }

    var profile:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                Text("会话确认的模拟画像").font(.title3.bold())
                if let kind=model.context.simulationType {Label(kind+" · 仅补充弱倾向",systemImage:"person.fill.questionmark")}
                Text(model.context.profile)
                ForEach(Profile.fields,id:\.self){field in
                    if let value=model.context.portrait?[field] {
                        Text(field).font(.headline).foregroundStyle(.teal)
                        Text(value)
                    }
                }
                Text("如需更换画像，请先完成性格练习，再在原会话确认新画像。").foregroundStyle(.secondary)
            }.frame(maxWidth:.infinity,alignment:.leading).padding(18).textSelection(.enabled)
        }.frame(width:410,height:460)
    }
    var chooseButton:some View {
        Button(model.target==nil && (!model.active || model.waitingForWindow) ? "选择窗口…":"重新选择窗口…"){
            model.chooseWindow()
        }.disabled(model.busy || (model.picking && !model.showingWindowList))
        .popover(isPresented:Binding(get:{model.showingWindowList},set:{value in
            if !value && model.showingWindowList {model.cancelPicker()}
        })){StudioWindowList(model:model)}
    }
    var options:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack {
                Label("练习窗口",systemImage:"macwindow").fontWeight(.medium)
                Spacer()
                chooseButton
            }
            if let target=model.target {
                Label(target.name,systemImage:"checkmark.circle.fill").foregroundStyle(.teal)
                    .lineLimit(2).help(target.name)
            } else {
                Text("可手动选择窗口，或点「快速开始」后切到练习窗口按 \(model.bindings[.focus].label) 绑定。").foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Label("截图快捷键",systemImage:"keyboard").fontWeight(.medium)
                Spacer()
                Text(model.shortcut.label).monospaced()
                Button("快捷键设置…"){model.openKeys()}.disabled(model.picking)
            }
            if model.isAbility {
                Grid(alignment:.leading,horizontalSpacing:16,verticalSpacing:9) {
                    GridRow {
                        Label("计数",systemImage:"function").fontWeight(.medium)
                        Text("方程、单位换算、时间、图表和数量关系")
                    }
                    GridRow {
                        Label("言语",systemImage:"text.book.closed").fontWeight(.medium)
                        Text("GAB 逻辑判断、IMAGES 主旨判断、主旨选择")
                    }
                    GridRow {
                        Label("通用",systemImage:"viewfinder").fontWeight(.medium)
                        Text("数量、言语、逻辑、图形、空间及其他类别")
                    }
                }.labelStyle(.titleAndIcon)
                Text("单图按 \(model.shortcut.rawValue)。多图每张按 \(model.appendShortcut.rawValue) 暂存，最多 4 张，再按 \(model.shortcut.rawValue) 只发送已存图。\(model.bindings[.cancel].label) 取消暂存或分析。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            } else {
                IntensityControl(value:$model.intensity)
                Text("黄绿色「推」表示模拟推断，弱推断不随鲜明模式强化。").font(.callout).foregroundStyle(.secondary)
            }
        }.padding(17).background(.background,in:RoundedRectangle(cornerRadius:14))
    }
    var details:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Label(model.target?.name ?? (model.waitingForWindow ? Practice.waitingTitle:"请重新选择练习窗口"),systemImage:"macwindow")
                    .lineLimit(1).font(.callout).foregroundStyle(.secondary).help(model.target?.name ?? "")
                Spacer()
                chooseButton
            }
            if model.waitingForWindow {
                Text(model.focusKeyBound ? "返回浮窗，切到练习窗口后点「绑定当前窗口」或按 \(model.bindings[.focus].label)。也可以在这里手动选窗。":"返回浮窗，切到练习窗口后点「绑定当前窗口」。也可以在这里手动选窗。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            HStack {
                Text("本次截图 \(model.captured) 次").fontWeight(.medium)
                Text("模型请求 \(model.submitted) 次").foregroundStyle(.secondary)
                Spacer()
                if let image=model.preview {
                    Button(model.sentFrames.count>1 ? "查看 \(model.sentFrames.count) 张":"查看裁图"){
                        page=0;preview.toggle()
                    }.popover(isPresented:$preview) {
                        VStack {
                            if model.sentFrames.count>1 {
                                Picker("题图",selection:$page) {
                                    ForEach(model.sentFrames.indices,id:\.self){i in Text("图 \(i+1)").tag(i)}
                                }.pickerStyle(.segmented).frame(width:300)
                            }
                            Image(nsImage:model.sentFrames.indices.contains(page) ? model.sentFrames[page].image:image)
                                .resizable().scaledToFit().frame(width:460,height:395)
                        }.padding(8)
                    }
                if model.canSupplement {Button("补图"){model.supplement()}.help(PracticeHelp.supplement)}
                }
                AstraButton(model:model,location:.main)
            }
            if model.collecting {DraftStrip(model:model)}
            ScrollView {
                VStack(alignment:.leading,spacing:8) {
                    if model.isAbility {
                        if !model.picking && model.target != nil && (!model.appendBound || !model.cancelBound) {
                            Text((model.appendBound ? "":"加图键不可用。")+(model.cancelBound ? "":"取消键不可用。")+"请点击对应按钮。")
                                .foregroundStyle(.orange).font(.callout)
                        }
                    }
                    if model.review.working || model.review.result != nil || model.review.error != nil {
                        VerificationCard(model:model)
                        Text("原答案").font(.headline).padding(.top,4)
                    }
                    if let phases=model.reply?.diagnostics {
                        DisclosureGroup("本题耗时与模型") {
                            ForEach(phases.indices,id:\.self) { i in
                                Text(phases[i]).font(.callout).frame(maxWidth:.infinity,alignment:.leading)
                            }
                        }.font(.callout).foregroundStyle(.secondary)
                    }
                    if let rows=model.presented?.items {
                        ForEach(rows.indices,id:\.self){i in
                            let r=rows[i]
                            VStack(alignment:.leading,spacing:5){
                                HStack {
                                    Text(r.topic != nil && Int(r.id) != nil ? "第 \(r.id) 题":r.id).font(.headline.monospaced())
                                    Text(r.label).foregroundStyle(.secondary)
                                    Spacer()
                                    if !r.review {
                                        Text(r.evidenceLabel).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Text(r.summary).font(.headline)
                                        .foregroundStyle(r.review ? Color.orange : r.weak ? (scheme == .dark ? Color(red:197/255,green:232/255,blue:108/255) : Color(red:0.32,green:0.41,blue:0.04)) : .teal)
                                    if r.offersCopy {
                                        Button {model.copyStem(r)} label:{Label("复制题干",systemImage:"doc.on.doc")}
                                            .controlSize(.small).help("将题干复制到剪切板")
                                            .accessibilityLabel("将第 \(r.id) 题题干复制到剪切板")
                                    }
                                }
                                Text(r.cue).fixedSize(horizontal:false,vertical:true)
                                Text(r.reason).foregroundStyle(.secondary)
                                if let field=r.basis,!r.review {
                                    Text("依据 · "+field).font(.callout).foregroundStyle(.secondary)
                                }
                                if let detail=r.diagnosticText {
                                    DisclosureGroup("判断详情") {
                                        Text(detail).font(.callout).textSelection(.enabled)
                                            .frame(maxWidth:.infinity,alignment:.leading)
                                    }.font(.caption).foregroundStyle(.secondary)
                                }
                                if let note=r.reference {Text([note,r.sourceModel?.split(separator:"-").last.map { $0.capitalized }].compactMap{$0}.joined(separator:" · ")).font(.callout).foregroundStyle(.secondary)}
                            }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
                                .background(.background,in:RoundedRectangle(cornerRadius:10))
                                .contextMenu {
                                    if r.offersCopy {
                                        Button {model.copyStem(r)} label:{Label("将题干复制到剪切板",systemImage:"doc.on.doc")}
                                    }
                                }
                        }
                    } else if model.collecting {
                        Text("可滚动或切换小问后继续加图。发送只提交已暂存的图片。").foregroundStyle(.secondary)
                    } else if !model.busy && !model.waitingForWindow {
                        Text(model.isAbility ? "按快捷键或点「截图」，这里会显示参考答案和判断依据。":"截图后，这里会显示题目和模拟建议。").foregroundStyle(.secondary).padding(.vertical,12)
                    }
                }.textSelection(.enabled)
            }.id("\(model.exercise.rawValue)-\(model.captured)-\(model.review.working)")
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:11) {
                Image(nsImage:StudioIcon.book).resizable().interpolation(.high)
                    .scaledToFit().frame(width:46,height:46).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:2) {
                    Text(model.exercise.appName).font(.system(size:21,weight:.semibold,design:.rounded))
                    Text(model.isAbility ? "通用级 · 网测模拟练习":"性格模拟练习").foregroundStyle(.secondary)
                }
                Spacer()
                Picker("模型",selection:Binding(get:{model.selectedModel},set:{model.selectModel($0)})){
                    ForEach(model.models,id:\.self){m in Text(m.title).tag(m)}
                }.frame(width:155).disabled(!model.canSwitch)
                    .help("低推理。切换后重新截图，不会自动发送。")
                if model.recordMode != .off || model.recordError != nil {
                    Button {model.openRecords()} label:{
                        Image(systemName:model.recordError != nil ? "exclamationmark.triangle.fill" : model.recordMode == .images ? "photo.stack":"doc.text")
                            .foregroundStyle(model.recordError != nil ? Color.orange:Color.teal)
                    }.buttonStyle(.plain).help(model.recordError ?? model.recordMode.title)
                }
                Button {model.showingPreferences=true} label:{
                    Image(systemName:"gearshape").font(.system(size:15)).frame(width:23,height:27)
                }.buttonStyle(.plain).help("偏好设置 ⌘,").accessibilityLabel("偏好设置").disabled(model.picking)
                PinButton(pinned:$model.pinned)
            }
            HStack {
            Picker("练习类型",selection:Binding(get:{model.exercise},set:{model.selectExercise($0)})) {
                ForEach(Exercise.allCases,id:\.self){e in
                    Text(e.title + (model.paused(e) ? " · 已暂停":"")).tag(e)
                }
            }.labelsHidden().pickerStyle(.segmented).controlSize(.large)
                .disabled(!model.canSwitch)
                .help("按 \(model.bindings[.minus].label) 或 \(model.bindings[.plus].label) 来回切换练习。两种练习分别保留窗口和进度。有暂存图时，请先发送或取消。")
                .onChange(of:model.exercise){_,_ in inspect=false;preview=false;copied=false}
                Spacer()
                Button {model.showingSettings=true} label:{
                    Label("重新加载练习配置",systemImage:"arrow.clockwise")
                }.disabled(!model.canSwitch)
            }
            if let note=model.configNote {Text(note).font(.caption).foregroundStyle(.orange)}
            if model.isAbility {
                VStack(alignment:.leading,spacing:6) {
                    Label(model.reply?.topic ?? "各类网测通用 · 自动识别题型",systemImage:"text.viewfinder").font(.headline)
                    Text(model.selectedModel == .auto ? "Terra 首答，按需由 Sol 复核一次。等待满 10 秒可重试。复核和重试会额外消耗订阅额度。":"使用 \(model.selectedModel.title) 快速分析。更换模型后，下次截图生效。")
                        .font(.callout).fixedSize(horizontal:false,vertical:true)
                }.frame(maxWidth:.infinity,alignment:.leading).padding(14)
                    .background(.teal.opacity(0.09),in:RoundedRectangle(cornerRadius:14))
            } else if model.hasPortrait {
                HStack {
                    VStack(alignment:.leading,spacing:6) {
                        Label(model.context.company,systemImage:"lock.fill").font(.headline)
                        Text(model.context.profile.components(separatedBy:"。").first ?? model.name).lineLimit(2)
                    }
                    Spacer()
                    Button("查看画像"){inspect=true}.popover(isPresented:$inspect){profile}
                }.padding(16).background(.teal.opacity(0.09),in:RoundedRectangle(cornerRadius:14))
            }
            if !model.ready {portraitSetup}
            else if model.active {details}
            else {options}
            Spacer(minLength:0)
            HStack {
                if model.busy {ProgressView().controlSize(.small)}
                Text(model.copyHint ?? (model.ready ? model.status:"等待会话确认画像")).lineLimit(2).font(.callout).foregroundStyle(.secondary)
                Spacer()
                if model.active {
                    Button("返回浮窗"){model.compact?(true)}.disabled(!model.canShowPanel)
                    if model.collecting {
                        Button("取消"){model.cancelCurrent()}.help(PracticeHelp.discard)
                    } else if !model.waitingForWindow {CaptureClock(model:model)}
                    if !model.busy && !model.waitingForWindow {
                        if model.isAbility {Button("加图"){model.appendShot()}.disabled(!model.canAppend).help(PracticeHelp.append)}
                        Button(model.actionTitle){model.readOnce()}.disabled(!model.canCapture)
                            .help(model.collecting ? PracticeHelp.send:PracticeHelp.capture)
                            .modifier(Shutter(count:model.captured,moving:model.panel.motion))
                    }
                    Button("完成"){model.finish()}.disabled(model.picking).buttonStyle(.borderedProminent).tint(accent)
                } else {
                    if model.status.hasPrefix("本轮") && model.recordMode != .off {Button("查看记录"){model.openRecords()}}
                    if model.ready && model.target==nil {
                        Button {model.quickStart()} label:{Label("快速开始",systemImage:"bolt.fill")}
                            .buttonStyle(.borderedProminent).tint(accent).controlSize(.large)
                            .disabled(!model.canQuickStart)
                            .help("先进入浮窗，切到练习窗口后点「绑定当前窗口」或按 \(model.bindings[.focus].label)。绑定时不截图。")
                    }
                    Button("开始练习"){model.start()}.disabled(!model.ready || model.target==nil || model.picking)
                        .buttonStyle(.borderedProminent).tint(accent).controlSize(.large)
                }
            }
            QuotaFooter()
        }.padding(22).frame(minWidth:560,minHeight:578)
            .sheet(isPresented:$model.showingSettings){ConfigurationSheet(model:model)}
            .sheet(isPresented:$model.showingPreferences){PreferencesSheet(model:model)}
    }
}

@main @MainActor final class Studio:NSObject, NSApplicationDelegate, NSWindowDelegate {
    #if SETUP_TEST
    let setup=Live.setup
    let configStore=Live.store
    #elseif FIXTURE_TEST || HANDOFF_TEST
    let setup=ScreenSetup(probe:{true})
    let configStore=ConfigurationStore.local
    #else
    let setup=ScreenSetup()
    let configStore=ConfigurationStore.local
    #endif
    var model:Practice!
    var window:NSWindow!
    var island:TopPanel!
    var observation:AnyCancellable?
    var pinObservation:AnyCancellable?
    var statusItem:NSStatusItem?
    private let verifyKey=CaptureKey()
    private var verifyCombo:Shortcut?
    private let switchKeys=SwitchKey.allCases.map { ($0,CaptureKey()) }
    private var globalSwitching:Bool?
    private var switchBindings:KeyBindings?
    private(set) var switchHint=""
    private var layoutPending=false
    private var visibilityToken=0
    var screen:NSScreen?
    static func main() {
        let app=NSApplication.shared
        let delegate=Studio()
        app.delegate=delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate){app.run()}
    }
    func applicationDidFinishLaunching(_ notification:Notification) {
        if model != nil {return}
        if CommandLine.arguments.contains("--context"),
           let profile=try? JSONDecoder().decode(Profile.self,from:FileHandle.standardInput.readDataToEndOfFile()),
           profile.ready {
            configure(profile)
            return
        }
        // A first launch via open -a can deliver the document event on the next run-loop turn.
        DispatchQueue.main.asyncAfter(deadline:.now()+0.6) { [weak self] in
            guard let self,self.model == nil else {return}
            // A Dock launch must never write the blank defaults over a confirmed profile.
            let store=self.configStore
            let resume=self.setup.takeResumeMode()
            let enabled = !UserDefaults.standard.bool(forKey:"disableCodexSave")
            if enabled,let resume,let saved=try? store.read(resume) {
                self.configure(saved)
            } else {
                self.configure(Profile(company:"",profile:"",preferred:.auto,confirmed:true,ability:true))
                // Avoid an empty profile sheet on a clean installation.
                self.model.showingSettings=enabled && Exercise.allCases.contains { (try? store.read($0)) != nil }
            }
        }
    }
    func application(_ application:NSApplication,open urls:[URL]) {
        for url in urls {
            guard let launch=LaunchRequest(url) else {continue}
            do {
                let profile=try launch.read()
                guard !setup.restarting else {throw Failure(error:"正在重启 Studio，请稍后重新发送配置")}
                if let model {
                    try model.receive(profile)
                    expand()
                } else {
                    configure(profile)
                }
                #if !HANDOFF_TEST && !FIXTURE_TEST
                model.remember(profile)
                #endif
                if setup.presented && setup.step == .waiting {setup.rememberMode()}
                launch.accept(profile,screenAccess:setup.status)
                #if HANDOFF_TEST || SETUP_TEST
                Live.received(self)
                #endif
            } catch {
                launch.reject(error.localizedDescription)
            }
        }
    }
    private func configure(_ profile:Profile) {
        model=Practice(profile,store:configStore)
        model.refreshDisplays(DisplayInfo.connected())
        _=setup.takeResumeMode()
        setup.prepareResume={ [weak self] in
            guard let m=self?.model,m.rememberSettings,let saved=try? m.store.read(m.exercise),
                  (saved.preferred ?? (m.isAbility ? .auto:.terra)) == m.selectedModel,
                  m.isAbility || (saved == m.context && saved.intensity == m.intensity) else {return nil}
            return m.exercise
        }
        setup.restartApp={ [weak self] in self?.restartForAccess() }
        setup.begin()
        if model.isAbility {ReadingScan.prewarm()}
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:590,height:628),styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
        window.title=model.exercise.appName
        window.isReleasedWhenClosed=false
        window.contentView=NSHostingView(rootView:StudioRoot(setup:setup,model:model))
        window.delegate=self
        island=TopPanel(model:model)
        NSApp.applicationIconImage=StudioIcon.book
        installStatusItem()
        pinObservation=model.$pinned.combineLatest(setup.$presented)
            .map { pinned,presented in pinned && !presented }
            .removeDuplicates().sink { [weak self] pinned in
            // Let System Settings come to the front during permission setup.
            self?.setWindowLevels(pinned)
        }
        model.compact={ [weak self] in self?.toggle($0) }
        updateSwitchKeys()
        observation=model.objectWillChange.sink { [weak self] _ in
            guard let self,!self.layoutPending else {return}
            self.layoutPending=true
            DispatchQueue.main.async { [weak self] in
                guard let self else {return}
                self.layoutPending=false
                self.updateSwitchKeys()
                if self.model.isAbility {ReadingScan.prewarm()}
                self.window.title=self.model.exercise.appName
                self.island.title=self.model.exercise.appName+" · 截图"
                self.statusItem?.button?.toolTip=self.model.exercise.appName
                if self.island.running {self.island.sync()}
            }
        }
        let bar=NSMenu(),root=NSMenuItem(),menu=NSMenu(title:"Seikaku Studio")
        bar.addItem(root);root.submenu=menu
        menu.addItem(withTitle:"显示主窗口",action:#selector(expand),keyEquivalent:"1").target=self
        menu.addItem(withTitle:"屏幕录制权限…",action:#selector(showScreenSetup),keyEquivalent:"").target=self
        menu.addItem(withTitle:"偏好设置…",action:#selector(openPreferences),keyEquivalent:",").target=self
        menu.addItem(.separator())
        menu.addItem(withTitle:"退出 Seikaku Studio",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        NSApp.mainMenu=bar
        window.center()
        toggle(false)
        #if FIXTURE_TEST || SETUP_TEST
        Live.attach(self)
        #else
        if CommandLine.arguments.contains("--context"),var data=try? JSONEncoder().encode(profile) {
            data.append(10);FileHandle.standardOutput.write(data)
        }
        #endif
    }
    // Keep the registration through verification so holding the key cannot send another request.
    private func updateVerifyKey() {
        let available=model.active && model.hasAnswer && model.preview != nil && !model.collecting &&
            !model.editingShortcuts && (model.canVerify || model.review.working)
        let combo=available ? model.bindings[.verify]:nil
        guard combo != verifyCombo else {return}
        verifyCombo=combo
        verifyKey.clear()
        guard let combo else {model.verifyBound=false;return}
        model.verifyBound=verifyKey.bind(combo) { [weak self] in
            guard let self,self.model.canVerify,self.model.hasAnswer,!self.model.editingShortcuts,
                  self.window.attachedSheet==nil,NSApp.modalWindow==nil else {return}
            self.model.verify()
        }
    }
    // Only reserve system shortcuts while a practice is running or paused.
    // Changing tabs must not re-register the key that is still held down.
    private func updateSwitchKeys() {
        updateVerifyKey()
        let global=model.hasSession
        if model.editingShortcuts {
            if globalSwitching != nil {for (_,binding) in switchKeys {binding.clear()}}
            globalSwitching=nil
            return
        }
        guard globalSwitching != global || switchBindings != model.bindings else {return}
        globalSwitching=global
        switchBindings=model.bindings
        var hints=[String]()
        for (key,binding) in switchKeys {
            let combo=model.bindings[key == .minus ? .minus:.plus]
            let bound=binding.bind(combo,global:global) { [weak self] in self?.switchExercise() }
            hints.append(combo.label+(bound ? "":"（已占用）"))
        }
        switchHint=hints.joined(separator:" / ")
    }
    private func switchExercise() {
        guard !setup.presented,!setup.restarting,model.canSwitch,!model.collecting,
              window.attachedSheet==nil,NSApp.modalWindow==nil,
              model.hasSession || window.isVisible else {return}
        model.selectExercise(model.isAbility ? .personality:.ability,resumePanel:true)
    }
    @objc func expand() {toggle(false)}
    var canShowScreenSetup:Bool {
        model.canSwitch && !model.hasSession
    }
    @objc func showScreenSetup() {
        expand()
        guard !setup.presented,canShowScreenSetup else {return}
        setup.begin(manual:true)
    }
    func applicationDidBecomeActive(_ notification:Notification) {
        if setup.presented {setup.refresh()}
    }
    private func restartForAccess() {
        guard setup.presented,!model.hasSession else {
            setup.restartFailed()
            return
        }
        let config=NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance=true
        NSWorkspace.shared.openApplication(at:Bundle.main.bundleURL,configuration:config) { app,error in
            DispatchQueue.main.async {
                guard error == nil,let app,app.processIdentifier != getpid() else {
                    self.setup.restartFailed()
                    return
                }
                NSApp.terminate(nil)
            }
        }
    }
    @objc func openPreferences() {
        guard !setup.presented,!model.showingSettings,!model.picking,!model.showingPreferences else {return}
        expand()
        model.showingPreferences=true
    }
    func toggle(_ small:Bool) {
        guard !small || model.canShowPanel else {return}
        visibilityToken+=1
        let token=visibilityToken
        if small {
            if window.isMiniaturized {window.deminiaturize(nil)}
            if window.isVisible || screen==nil {screen=window.screen ?? NSScreen.main}
            if window.isVisible && model.panel.motion {
                window.ignoresMouseEvents=true
                NSAnimationContext.runAnimationGroup { context in
                    context.duration=0.17
                    window.animator().alphaValue=0
                } completionHandler:{ [weak self] in
                    Task { @MainActor in
                        guard let self else {return}
                        if self.visibilityToken==token {self.window.orderOut(nil)}
                        if self.visibilityToken==token || !self.island.running {
                            self.window.alphaValue=1;self.window.ignoresMouseEvents=false
                        }
                    }
                }
            } else {window.orderOut(nil);window.ignoresMouseEvents=false;window.alphaValue=1}
            island.present(screen)
        } else {
            island.dismiss(animated:!model.active)
            window.ignoresMouseEvents=false
            window.alphaValue=1
            if window.isMiniaturized {window.deminiaturize(nil)}
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
        }
    }
    func applicationDidChangeScreenParameters(_ notification:Notification) {
        model?.refreshDisplays(DisplayInfo.connected())
        guard let island,island.running else {return}
        screen=island.screen ?? NSScreen.main
        island.sync()
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        if model != nil {expand()}
        return true
    }
    func windowShouldClose(_ sender:NSWindow)->Bool {
        guard sender===window, statusItem?.isVisible==true else {return true}
        if model.showingSettings || model.showingPreferences || model.picking {return false}
        if model.active {toggle(true)} else {window.orderOut(nil)}
        return false
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {
        statusItem?.isVisible != true
    }
    func applicationWillTerminate(_ notification:Notification) {
        island?.dismiss()
        observation=nil;pinObservation=nil
        verifyKey.clear()
        for (_,binding) in switchKeys {binding.clear()}
        if let statusItem {NSStatusBar.system.removeStatusItem(statusItem)}
        model?.finish()
    }
}
