import SwiftUI
import ScreenCaptureKit

// Monotonic elapsed time belongs to a capture, not to a view or a worker.
struct CaptureWatch {
    static let slowAfter=10
    private var started:TimeInterval?
    private var frozen:TimeInterval=0
    private var attempted:TimeInterval=0
    private var now:TimeInterval {ProcessInfo.processInfo.systemUptime}
    var elapsed:TimeInterval {started.map{max(0,now-$0)} ?? frozen}
    var seconds:Int {Int(elapsed)}
    var slow:Bool {seconds>=Self.slowAfter}
    var retryDue:Bool {started != nil && now-attempted>=Double(Self.slowAfter)}
    mutating func start() {attempted=now;started=attempted}
    mutating func retry() {attempted=now}
    mutating func stop() {frozen=elapsed;started=nil}
    static func display(_ seconds:Int)->String {String(format:"%02d:%02d",seconds/60,seconds%60)}
}

// Staged frames are local to an ability session. Keep the exact PNG for review and retry.
struct AbilityFrame {
    let clip:Clip
    let png:Data
    let mode:RecordMode
    var image:NSImage {NSImage(cgImage:clip.image,size:.zero)}
    init(_ clip:Clip,mode:RecordMode) throws {
        guard let data=NSBitmapImageRep(cgImage:clip.image).representation(using:.png,properties:[:]),
              data.count<=9*1024*1024 else {throw Failure(error:"图片过大，请缩小练习窗口")}
        self.clip=clip;self.png=data;self.mode=mode
    }
    var encodedSize:Int {((png.count+2)/3)*4}
}

@MainActor
final class Practice:ObservableObject {
    @Published private(set) var context:Profile
    @Published private(set) var exercise:Exercise
    @Published private(set) var selectedModel:PracticeModel
    private var choices=[Exercise:PracticeModel]()
    var isAbility:Bool {exercise == .ability}
    var hasPortrait:Bool {context.ability != true && context.ready}
    var ready:Bool {isAbility || hasPortrait}
    @Published var showingPreferences=false {
        didSet {
            if !showingPreferences {preferenceTab = .panel}
            editShortcuts(showingPreferences && preferenceTab == .shortcuts)
        }
    }
    enum PreferenceTab {case panel,shortcuts,records}
    @Published var preferenceTab=PreferenceTab.panel {
        didSet {editShortcuts(showingPreferences && preferenceTab == .shortcuts)}
    }
    var recordTab:Bool {
        get {preferenceTab == .records}
        set {preferenceTab=newValue ? .records:.panel}
    }
    func openKeys() {preferenceTab = .shortcuts;showingPreferences=true}
    func openRecords() {recordTab=true;showingPreferences=true}
    let journal:Journal
    @Published var recordMode:RecordMode {
        didSet {settings.set(recordMode.rawValue,forKey:"studio.records.mode")}
    }
    @Published var retention:Int {
        didSet {settings.set(retention,forKey:"studio.records.days");pruneRecords()}
    }
    @Published var recordError:String?
    private var totals=SessionTotals()
    private var captureMode=RecordMode.off
    private var captureDate=Date()
    private var requestStart=0
    private var lastPruned=Date.distantPast
    func pruneRecords() {
        do {try journal.prune(days:retention);lastPruned=Date()}
        catch {recordError="无法清理到期记录，请检查目录权限。"}
    }
    private func record(_ event:String,_ result:Reply?,image:CGImage?=nil,verification:Bool=false) {
        guard captureMode != .off,recordMode != .off else {return}
        let mode:RecordMode=captureMode == .images && recordMode == .images ? .images:.results
        let entry=PracticeRecord(date:verification ? Date():captureDate,session:totals.session,
            exercise:exercise.title,event:event,capture:captured,model:result?.model ?? selectedModel.title,
            seconds:result?.seconds ?? watch.elapsed,requests:verification ? 1:max(0,submitted-requestStart),
            reused:verification ? 0:reuse,items:result?.items ?? [],image:nil)
        do {
            if Date().timeIntervalSince(lastPruned)>3600 {pruneRecords()}
            var png:Data?
            if mode == .images,sentFrames.isEmpty,let image {
                png=NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:])
                guard png != nil else {throw Failure(error:"题图编码失败")}
            }
            try journal.append(entry,png:png,mode:mode,group:mode == .images ? sentImages:nil)
        } catch {recordError="未能保存练习记录，请检查目录权限和剩余空间。"}
    }
    private func completePage(_ result:Reply,image:CGImage,cached:Bool=false) {
        reply=result
        busy=false
        totals.include(result)
        record(cached ? "本地复用":"分析",presented,image:image)
    }
    @Published var panel:PanelPreferences {
        didSet {if panel != oldValue {panel.save(settings)}}
    }
    @Published var panelEdge:PanelEdge {
        didSet {settings.set(panelEdge == .center,forKey:PanelEdge.centerKey)}
    }
    @Published var centerStyle:CenterStyle {
        didSet {if centerStyle != oldValue {centerStyle.save(settings)}}
    }
    @Published private(set) var screenOptions=ScreenOption.options([])
    @Published private(set) var externalDisplay:CGDirectDisplayID?
    var panelScreen:PanelScreen {
        get {externalDisplay.map(PanelScreen.external) ?? .standard(panel.monitor)}
        set {
            guard screenOptions.contains(where:{$0.id==newValue}) else {return}
            switch newValue {
            case .standard(let monitor):
                externalDisplay=nil
                panel.monitor=monitor
            case .external(let id):externalDisplay=id
            }
        }
    }
    var effectiveMode:PanelMode {
        get {panelEdge == .top ? panel.mode:.floating}
        set {if panelEdge == .top {panel.mode=newValue}}
    }
    func refreshDisplays(_ displays:[DisplayInfo]) {
        let options=ScreenOption.options(displays)
        guard screenOptions != options else {return}
        if !options.contains(where:{$0.id==panelScreen}) {externalDisplay=nil}
        screenOptions=options
    }
    func restorePanelDefaults() {
        panelEdge = .top
        externalDisplay=nil
        panel=PanelPreferences()
        centerStyle=CenterStyle()
        holdResults=false
    }
    @Published var holdResults=false
    @Published private(set) var failed=false
    var hasAnswer:Bool {reply?.items.isEmpty==false}
    var canSwitch:Bool {!busy && !picking && !showingWindowList && !showingSettings && !showingPreferences}
    // A lost source pauses capture, not the session or its floating controls.
    var needsWindow:Bool {active && target == nil}
    // Quick start has no source yet. A failed capture keeps its own recovery UI.
    var waitingForWindow:Bool {needsWindow && !failed}
    static let waitingTitle="等待选择窗口"
    var canQuickStart:Bool {ready && !active && target == nil && canSwitch}
    var canBindFocus:Bool {waitingForWindow && canSwitch && !bindingFocus}
    @Published private(set) var focusKeyBound=false
    @Published private(set) var bindingFocus=false
    var canShowPanel:Bool {active && !picking && !showingSettings && !showingPreferences}
    var canCapture:Bool {canSwitch && active && target != nil}
    var canVerify:Bool {canSwitch && active && preview != nil && draft.isEmpty}
    @Published private(set) var draft=[AbilityFrame]()
    @Published private(set) var adding=false
    @Published private(set) var sentFrames=[AbilityFrame]()
    private var sendAfterAdd=false
    private var sentImages:[Data]? {sentFrames.isEmpty ? nil:sentFrames.map(\.png)}
    var collecting:Bool {adding || !draft.isEmpty}
    var canAppend:Bool {isAbility && canCapture && draft.count<4}
    var canSupplement:Bool {isAbility && canVerify && sentFrames.count<4}
    var canCancel:Bool {collecting || busy}
    var appendShortcut:Shortcut {bindings[.append]}
    var actionTitle:String {collecting ? "发送 \(draft.count) 张":"截图"}
    @Published private(set) var appendBound=false
    @Published private(set) var cancelBound=false
    struct ReviewState {
        static let cancelled="已取消验算"
        var failure:String? {error==Self.cancelled ? nil:error}
        var tiles=0
        var result:Reply?
        var error:String?
        var working=false
        var started:TimeInterval?
        var elapsed:Int {Int(max(0,ProcessInfo.processInfo.systemUptime-(started ?? ProcessInfo.processInfo.systemUptime)))}
    }
    @Published private(set) var review=ReviewState()
    @Published var showingSettings=false
    @Published var configNote:String?
    @Published var rememberSettings:Bool {
        didSet {settings.set(!rememberSettings,forKey:"disableCodexSave")}
    }
    let store:ConfigurationStore
    func remember(_ profile:Profile) {
        guard rememberSettings else {return}
        do {try store.save(profile);configNote=nil}
        catch {configNote="本次设置已应用，但未能保存到本机。"}
    }
    func restore(_ mode:Exercise) throws {
        guard let p=try store.read(mode) else {throw Failure(error:"本机没有此配置，请回到原对话重新发送")}
        try receive(p)
        configNote=nil
        status=target==nil ? "已加载练习配置，请选择窗口":"已加载练习配置 · 未截图"
    }
    // The other tab can retain its own source and results, never a running worker or hotkey.
    private struct SavedPractice {
        var totals=SessionTotals()
        var captureMode=RecordMode.off
        var watch=CaptureWatch()
        var holdResults=false
        var failed=false
        var target:TargetWindow?
        var active=false
        var status="选择一个独立的练习窗口"
        var reply:Reply?
        var history=PracticeHistory()
        var captured=0,submitted=0,reuse=0
        var preview:NSImage?
        var sentFrames=[AbilityFrame]()
        var review=ReviewState()
        var cache=[String:Reply]()
        var order=[String]()
    }
    private var other=SavedPractice()
    var hasSession:Bool {active || other.active}
    func paused(_ tab:Exercise)->Bool {tab != exercise && other.active}
    var models:[PracticeModel] {PracticeModel.allCases.filter{isAbility || $0 != .auto}}
    func selectModel(_ next:PracticeModel) {
        guard canSwitch,models.contains(next),next != selectedModel else {return}
        selectedModel=next
        choices[exercise]=next
        guard !needsWindow else {return}
        clearCurrent()
        if active {status="已切换到\(next.title)，请重新截图"}
    }
    func selectExercise(_ next:Exercise,resumePanel:Bool=false) {
        guard canSwitch,exercise != next else {return}
        let saved=SavedPractice(totals:totals,captureMode:captureMode,watch:watch,holdResults:holdResults,failed:failed,target:target,active:active,status:status,
            reply:reply,history:history,captured:captured,submitted:submitted,reuse:reuse,
            preview:preview,sentFrames:sentFrames,review:review,cache:cache,order:order)
        releaseResources()
        choices[exercise]=selectedModel
        exercise=next
        selectedModel=choices[next] ?? (isAbility ? .auto:(hasPortrait ? context.preferred ?? .terra:.terra))
        target=other.target;active=other.active
        holdResults=other.holdResults;failed=other.failed
        status=other.status;reply=other.reply;history=other.history
        captured=other.captured;submitted=other.submitted;reuse=other.reuse
        preview=other.preview;sentFrames=other.sentFrames;review=other.review;cache=other.cache;order=other.order
        totals=other.totals;captureMode=other.captureMode
        watch=other.watch
        other=saved
        if active && target != nil {
            arm()
            status=keyBound ? "已恢复练习 · 等待截图":"快捷键被占用，请点击截图"
        } else if waitingForWindow {armFocusKey()}
        compact?(resumePanel && active)
    }
    // Both chat tools can activate the existing window. Never overwrite an in-progress portrait.
    func receive(_ profile:Profile) throws {
        guard profile.ready else {throw Failure(error:"启动设置无效，请重新确认")}
        guard !busy,!bindingFocus,!picking,!showingWindowList,!showingPreferences else {throw Failure(error:"请先关闭偏好设置、完成选窗或等待分析结束")}
        let incoming:Exercise=profile.ability == true ? .ability:.personality
        if incoming == .personality {
            let changed = !hasPortrait || context.forAnalysis != profile.forAnalysis
            if changed && ((exercise == incoming && active) || paused(incoming)) {
                throw Failure(error:"请先完成当前性格练习，再更新画像。原有练习已保留。")
            }
            context=profile
            intensity=profile.intensity ?? .natural
        }
        showingSettings=false
        selectExercise(incoming)
        selectModel(profile.preferred ?? (isAbility ? .auto:.terra))
        if !active {
            status=target==nil ? "选择一个独立的练习窗口":"已选择窗口，开始前不会截图"
        }
    }
    @Published var intensity:Intensity
    @Published private(set) var bindings:KeyBindings {
        didSet {if bindings != oldValue {bindings.save(settings)}}
    }
    @Published private(set) var editingShortcuts=false
    var recordingMonitor:Any? {
        didSet {if let oldValue {NSEvent.removeMonitor(oldValue)}}
    }
    var shortcut:Shortcut {bindings[.capture]}
    // Updating keyboard bindings must never clear drafts, restart a worker or rebind the source.
    func editShortcuts(_ editing:Bool) {
        guard editingShortcuts != editing else {return}
        recordingMonitor=nil
        editingShortcuts=editing
        if editing {
            disarm()
        } else if active {
            if target != nil {bindPracticeKeys()}
            else if waitingForWindow {armFocusKey()}
        }
    }
    func assign(_ action:KeyAction,_ combination:Shortcut)->String? {
        guard editingShortcuts else {return "请在快捷键页修改。"}
        guard combination.valid else {return "请按住 ⌥ 或 ⌃，再按字母、数字、方向键或 Esc。"}
        if let other=bindings.conflict(action,combination) {return "已用于「"+other.title+"」，请换一个组合。"}
        let probe=CaptureKey()
        guard probe.bind(combination,{}) else {return "此组合已被占用，请换一个。"}
        probe.clear()
        bindings[action]=combination
        return nil
    }
    func restoreKeys() {if editingShortcuts {bindings=KeyBindings()}}
    private let settings:UserDefaults
    @Published var pinned:Bool {
        didSet {settings.set(pinned,forKey:"pinWindows")}
    }
    @Published private(set) var showingWindowList=false
    @Published private(set) var active=false
    @Published private(set) var busy=false {
        didSet {if !busy {watch.stop();pending=nil}}
    }
    @Published private(set) var picking=false
    @Published private(set) var target:TargetWindow?
    @Published var verifyBound=false
    @Published private(set) var keyBound=false
    @Published private(set) var status="选择一个独立的练习窗口"
    @Published private(set) var reply:Reply?
    @Published private(set) var history=PracticeHistory()
    @Published private(set) var captured=0
    @Published private(set) var submitted=0
    @Published private(set) var reuse=0
    @Published var copyHint:String?
    var copyTask:Task<Void,Never>?
    var stemLines:[QuestionStem.Line]?
    @Published private(set) var preview:NSImage? {
        didSet {
            copyTask?.cancel();copyTask=nil
            copyHint=nil;stemLines=nil
        }
    }
    var presented:Reply? {reply?.displayed(intensity)}
    private let picker=PracticePicker()
    private let key=CaptureKey(),appendKey=CaptureKey(),cancelKey=CaptureKey(),focusKey=CaptureKey()
    private var bridge:AnalysisPipe?
    private var generation=0
    private var cache=[String:Reply]()
    private var lastReading:ReadingScan?
    @Published private(set) var watch=CaptureWatch()
    private var pending:Snapshot?
    private var phases=[String]()
    private var attemptStart:TimeInterval=0
    var analyzing:Bool {busy && !adding && !review.working}
    var canRetry:Bool {analyzing && pending != nil && watch.retryDue}
    var prefersSolOnRetry:Bool {
        isAbility && selectedModel == .auto && pending?.reading?.input.format == "gab"
    }
    var retryTitle:String {
        guard isAbility,selectedModel == .auto else {return "原模型重试"}
        if prefersSolOnRetry {return "Sol 重试"}
        return pending?.reading == nil ? "Astra 重试":"Terra 重试"
    }
    private func interrupt() {
        generation+=1
        job?.cancel();job=nil
        bridge?.stop();bridge=nil
    }
    func cancelCurrent() {
        if review.working {endReview();return}
        if analyzing {cancelAnalysis();return}
        guard collecting else {return}
        generation+=1
        job?.cancel();job=nil
        clearDraft()
        busy=false;failed=false
        status="已取消暂存 · 未发送"
    }
    private func clearDraft() {
        draft=[];adding=false;sendAfterAdd=false
    }
    func cancelAnalysis() {
        guard analyzing else {return}
        interrupt()
        busy=false
        record("取消",nil,image:preview?.cgImage(forProposedRect:nil,context:nil,hints:nil))
        sentFrames=[];preview=nil
        status="本题已取消 · 可重新截图"
    }
    func retryAnalysis() {
        guard canRetry,let snap=pending else {return}
        if isAbility {phases.append(String(format:"已中止等待 %.2f 秒",watch.elapsed-attemptStart))}
        interrupt()
        watch.retry()
        do {
            try analyze(snap,generation,retry:true)
            if busy {status=retryTitle+"中…"}
        } catch {fail(error)}
    }
    private var order=[String]()
    private var job:Task<Void,Never>?
    var makePipe:() throws->AnalysisPipe={try Bridge()}
    var compact:((Bool)->Void)?
    var setKey:((Shortcut,@escaping ()->Void)->Bool)?
    var releaseKey:(()->Void)?
    var setAbilityKeys:((Shortcut,@escaping ()->Void,@escaping ()->Void)->(Bool,Bool))?
    var resolveFocus:(@MainActor () async throws ->TargetWindow)?
    var onFinish:(()->Void)?
    var name:String {
        if isAbility {return "能力"}
        let first=context.profile.components(separatedBy:" · ").first ?? ""
        return first.count<=10 && !first.contains("\n") ? first:"Seikaku"
    }
    init(_ profile:Profile,settings:UserDefaults = .standard,store:ConfigurationStore = .local,journal:Journal = .local) {
        context=profile
        exercise=profile.ability==true ? .ability:.personality
        selectedModel=profile.preferred ?? (profile.ability==true ? .auto:.terra)
        self.settings=settings
        self.journal=journal
        recordMode=RecordMode(rawValue:settings.integer(forKey:"studio.records.mode")) ?? .off
        retention=[0,7,30].contains(settings.object(forKey:"studio.records.days") as? Int ?? -1) ? settings.integer(forKey:"studio.records.days"):7
        panel=PanelPreferences.load(settings)
        panelEdge=settings.bool(forKey:PanelEdge.centerKey) ? .center:.top
        centerStyle=CenterStyle.load(settings)
        bindings=KeyBindings.load(settings)
        self.store=store
        rememberSettings = !settings.bool(forKey:"disableCodexSave")
        pinned=settings.object(forKey:"pinWindows") as? Bool ?? true
        intensity=profile.intensity ?? .natural
        pruneRecords()
    }
    func quickStart() {
        guard canQuickStart else {return}
        generation+=1
        active=true
        armFocusKey()
        compact?(true)
    }
    private func armFocusKey() {
        status=Self.waitingTitle
        guard !editingShortcuts else {return}
        focusKeyBound=focusKey.bind(bindings[.focus]) { [weak self] in self?.bindFocusedWindow() }
    }
    func bindFocusedWindow() {
        guard canBindFocus else {return}
        let resolve:@MainActor () async throws ->TargetWindow
        if let resolveFocus {resolve=resolveFocus}
        else {
            do {
                let current=try FocusedWindow.current()
                resolve={try await current.resolve()}
            } catch {status=error.localizedDescription;return}
        }
        bindingFocus=true
        let ticket=generation
        job=Task { [weak self] in
            guard !Task.isCancelled else {return}
            let result:Result<TargetWindow,Error>
            do {result = .success(try await resolve())}
            catch {result = .failure(error)}
            guard let self,self.generation==ticket else {return}
            self.job=nil
            self.bindingFocus=false
            guard self.canBindFocus else {return}
            switch result {
            case .success(let window):self.acceptWindow(window)
            case .failure(let error):self.status=error.localizedDescription
            }
        }
    }
    private var beforePicker=""
    // Only a user action on the panel or in the menu should open the main window.
    func showWindowPicker() {
        guard ready,canSwitch else {return}
        compact?(false)
        DispatchQueue.main.async { [weak self] in self?.chooseWindow() }
    }
    func chooseWindow(list:Bool?=nil) {
        guard ready,canSwitch else {return}
        beforePicker=collecting ? "暂存已清空 · 等待截图":status
        if active {releaseResources()}
        picking=true
        if list ?? CGPreflightScreenCaptureAccess() {showingWindowList=true}
        else {selectWindow()}
    }
    func cancelPicker(_ text:String="已取消窗口选择") {
        guard picking else {return}
        generation+=1
        showingWindowList=false;picking=false
        picker.stop()
        status=target==nil ? text:beforePicker
        if active && target != nil {
            arm()
            if !keyBound {status="快捷键被占用，请点击截图"}
        } else if waitingForWindow {
            armFocusKey()
            if text != "已取消窗口选择" {status=text}
        }
    }
    func selectWindow() {
        guard ready,picking else {return}
        showingWindowList=false
        picker.stop()
        status="请在系统选择器中点选练习窗口"
        let ticket=generation
        picker.pick { [weak self] window,text in
            guard let self,self.generation==ticket,self.picking else {return}
            if let window {self.bind(window)} else {self.cancelPicker(text)}
        }
    }
    func bind(_ window:TargetWindow) {
        guard ready,!busy,!showingSettings,(!active || picking) else {return}
        acceptWindow(window)
    }
    private func acceptWindow(_ window:TargetWindow) {
        let quick=waitingForWindow
        let returnToPanel=quick && picking
        focusKey.clear()
        focusKeyBound=false
        generation+=1
        showingWindowList=false;picking=false
        target=window
        if active {
            clearCurrent()
            arm()
            let action=quick ? "已绑定当前窗口":"已换窗口"
            status=keyBound ? action+" · 等待截图":action+"，请点击截图"
            if returnToPanel {compact?(true)}
            return
        }
        status="已选择窗口，开始前不会截图"
    }
    private func clearCurrent() {
        clearDraft();sentFrames=[]
        watch=CaptureWatch()
        failed=false
        lastReading=nil
        cache.removeAll();order.removeAll()
        reply=nil;preview=nil;reuse=0;review=ReviewState()
    }
    func start() {
        guard !active,canSwitch,target != nil,ready else {return}
        showingWindowList=false
        generation+=1
        active=true
        arm()
        status=keyBound ? "等待截图":"快捷键被占用，请点击截图"
        compact?(true)
    }
    private var binding=0
    private func arm() {
        bindPracticeKeys()
        // Warm up the transport only. No capture, profile or request on start.
        bridge=try? makePipe()
        bridge?.warm()
    }
    private func bindPracticeKeys() {
        guard !editingShortcuts else {return}
        binding+=1
        let token=binding
        let read:()->Void={ [weak self] in
            guard let self,self.binding==token else {return}
            self.readOnce()
        }
        keyBound=setKey?(shortcut,read) ?? key.bind(shortcut,read)
        let cancel:()->Void={ [weak self] in
            guard let self,self.binding==token,!self.showingPreferences else {return}
            self.cancelCurrent()
        }
        if isAbility {
            let add:()->Void={ [weak self] in
                guard let self,self.binding==token else {return}
                self.appendShot()
            }
            if let setAbilityKeys {(appendBound,cancelBound)=setAbilityKeys(appendShortcut,add,cancel)}
            else if setKey==nil {
                appendBound=appendKey.bind(appendShortcut,add)
            }
        }
        if setKey==nil && (!isAbility || setAbilityKeys==nil) {
            cancelBound=cancelKey.bind(bindings[.cancel],cancel)
        }
    }
    private func disarm() {
        binding+=1
        key.clear();appendKey.clear();cancelKey.clear();focusKey.clear()
        focusKeyBound=false
        appendBound=false;cancelBound=false
        if keyBound {releaseKey?()}
        keyBound=false
    }
    private func releaseResources() {
        lastReading=nil
        generation+=1
        clearDraft()
        disarm()
        bindingFocus=false
        job?.cancel();job=nil
        bridge?.stop();bridge=nil
        picker.stop()
    }
    func finish() {
        releaseResources()
        target=nil
        active=false;busy=false;picking=false;holdResults=false
        showingWindowList=false
        clearCurrent();history=PracticeHistory()
        captured=0;submitted=0
        status=totals.pages>0 ? totals.summary(exercise):"练习已完成，已释放窗口和快捷键"
        totals=SessionTotals();captureMode = .off
    }
    func removeShot(_ index:Int) {
        guard canCapture,draft.indices.contains(index) else {return}
        draft.remove(at:index)
        failed=false
        status=draft.isEmpty ? "等待截图":"已暂存 \(draft.count)/4 · 未发送"
    }

    // Explicitly reuse the last input, never infer continuity from the question number.
    func supplement() {
        guard canSupplement,let preview else {return}
        do {
            if !sentFrames.isEmpty {draft=sentFrames}
            else {
                guard let image=preview.cgImage(forProposedRect:nil,context:nil,hints:nil) else {
                    throw Failure(error:"无法读取原图，请重新截图")
                }
                draft=[try AbilityFrame(Clip(image),mode:captureMode)]
            }
            resetAnswer()
            status="已取回 \(draft.count) 张 · 请加图"
        } catch {failed=true;status=error.localizedDescription}
    }

    private func resetAnswer() {
        watch=CaptureWatch();failed=false;reply=nil;preview=nil;sentFrames=[]
        reuse=0;review=ReviewState();lastReading=nil
    }

    func appendShot() {
        guard canAppend,let target else {return}
        generation+=1
        let ticket=generation
        let mode=recordMode
        if draft.isEmpty {resetAnswer()}
        adding=true;busy=true;failed=false;sendAfterAdd=false
        status="正在加图…"
        job=Task { [weak self] in
            guard let self,self.generation==ticket else {return}
            do {
                let frame=try await target.capture()
                guard self.generation==ticket else {return}
                let shot=try await Task.detached(priority:.userInitiated) {
                    let snap=try Snapshot.extract(frame,chrome:target.chrome,ability:true,scanReading:false)
                    return try AbilityFrame(snap.clips[0],mode:mode)
                }.value
                guard self.generation==ticket else {return}
                guard !self.draft.contains(where:{$0.clip.key==shot.clip.key}) else {
                    throw Failure(error:"画面重复，未加入")
                }
                guard self.draft.reduce(shot.encodedSize,{$0+$1.encodedSize})<=12*1024*1024 else {
                    throw Failure(error:"整组过大，请删图或缩小窗口")
                }
                self.draft.append(shot)
                self.captured+=1
                self.status="已暂存 \(self.draft.count)/4 · 未发送"
                self.adding=false;self.busy=false
                if self.sendAfterAdd {self.sendAfterAdd=false;self.readOnce()}
            } catch {
                guard self.generation==ticket else {return}
                self.adding=false;self.busy=false;self.sendAfterAdd=false;self.failed=true
                self.status=error.localizedDescription
            }
        }
    }

    private func sendDraft() {
        generation+=1
        sentFrames=draft
        clearDraft()
        busy=true;failed=false;reuse=0
        captureMode=sentFrames.map(\.mode).reduce(recordMode){$0.rawValue<$1.rawValue ? $0:$1}
        captureDate=Date();requestStart=submitted
        phases=["按截图顺序发送 \(sentFrames.count) 张 · 不含暂存时间"]
        watch.start()
        do {try analyze(Snapshot(clips:sentFrames.map(\.clip),grouped:false),generation)}
        catch {fail(error)}
    }

    func readOnce() {
        // A quick confirmation while the last frame is encoding must not take another shot.
        if adding {sendAfterAdd=true;return}
        guard ready,canCapture,let target else {return}
        if !draft.isEmpty {sendDraft();return}
        sentFrames=[]
        generation+=1
        let ticket=generation
        failed=false;busy=true;reply=nil;preview=nil;reuse=0;review=ReviewState()
        status="正在截图…"
        phases=[]
        captureMode=recordMode;captureDate=Date();requestStart=submitted
        watch.start()
        captured+=1
        job=Task { [weak self] in
            guard let self,self.generation==ticket else {return}
            let frame:CGImage
            do {frame=try await target.capture()}
            catch {
                guard self.generation==ticket else {return}
                self.releaseResources()
                self.target=nil;self.busy=false;self.clearCurrent()
                self.failed=true
                self.status="窗口不可用，已保留进度"
                return
            }
            guard self.generation==ticket else {return}
            let capturedAt=self.watch.elapsed
            self.status="提取可见题目…"
            do {
                let ability=self.isAbility
                let previous=self.lastReading
                let snap=try await Task.detached(priority:.userInitiated) {
                    try Snapshot.extract(frame,chrome:target.chrome,ability:ability,previous:previous)
                }.value
                guard self.generation==ticket else {return}
                if ability {
                    self.phases=[String(format:"截屏 %.2f 秒 · 提取 %.2f 秒",capturedAt,self.watch.elapsed-capturedAt)]
                }
                self.lastReading=snap.reading
                try self.analyze(snap,ticket)
            } catch {
                guard self.generation==ticket else {return}
                self.fail(error)
            }
        }
    }
    private func fail(_ error:Error) {
        failed=true;busy=false
        record("分析失败",nil,image:preview?.cgImage(forProposedRect:nil,context:nil,hints:nil))
        status=error.localizedDescription
        onFinish?()
    }
    private func analyze(_ snap:Snapshot,_ ticket:Int,retry:Bool=false) throws {
        let encodingStart=watch.elapsed
        // A batch is one request, not a set of independent cacheable personality tiles.
        let batch = !sentFrames.isEmpty
        let keys=batch ? [snap.keys.joined(separator:"|")]:snap.keys
        let missing=keys.indices.filter{batch || cache[keys[$0]]==nil}
        reuse=keys.count-missing.count
        let all=try batch ? snap.clips[0].image:snap.compose(Array(keys.indices))
        preview=NSImage(cgImage:all,size:.zero)
        review.tiles=snap.grouped ? keys.count:0
        if missing.isEmpty,let prior=cache[keys[0]] {
            var result=prior
            result.items=keys.flatMap{cache[$0]?.items ?? []}
            result.seconds=watch.elapsed
            result.attempts=0
            result.timing=nil
            result.diagnostics=isAbility ? phases+["本地复用，未请求模型"]:nil
            completePage(result,image:all,cached:true)
            status="\(result.answerSource) · \(result.items.count) 题 · 本地复用"
            onFinish?();return
        }
        let png:Data
        if let first=sentFrames.first {png=first.png}
        else {
            let cg=try missing.count==keys.count ? all:snap.compose(missing)
            guard let data=NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:]),
                  data.count<=9*1024*1024 else {throw Failure(error:"图片过大，请缩小练习窗口")}
            png=data
        }
        if isAbility && !batch {phases.append(String(format:"合成与编码 %.2f 秒",watch.elapsed-encodingStart))}
        attemptStart=watch.elapsed
        if bridge==nil {bridge=try makePipe()}
        submitted+=1
        if batch {status="正在分析 \(sentFrames.count) 张截图…"}
        else if let reading=snap.reading {
            status=reading.reused ? "正文已复用 · 判断新设问…":"正在分析阅读题…"
        } else {status=snap.grouped ? "正在分析 \(missing.count) 题…":"正在分析截图…"}
        let prompt=Prompt(context:isAbility ? Profile(company:"",profile:""):context.forAnalysis,
                          png:png,history:isAbility ? [:]:history.hints,preferred:selectedModel,
                          tiles:snap.grouped ? missing.count:0,ability:isAbility,reading:snap.reading?.input,retry:retry,images:sentImages)
        let grouped=snap.grouped
        pending=snap
        bridge?.send(prompt){[weak self] result in
            guard let self,ticket==self.generation,self.active,self.analyzing else {return}
            do {
                let raw=try result.get()
                self.submitted+=max(0,(raw.attempts ?? 1)-1)
                if grouped && raw.items.count != missing.count {throw Failure(error:"题数不一致，请重新截图")}
                var pages=keys.map{batch ? []:self.cache[$0]?.items ?? []}
                for (offset,i) in missing.enumerated() {pages[i]=grouped ? [raw.items[offset]]:raw.items}
                let ids=pages.flatMap{$0.map(\.id)}
                guard Set(ids).count==ids.count else {throw Failure(error:"题号重复，请重新截图")}
                if grouped {
                    let numbers=ids.compactMap(Int.init)
                    guard numbers.count==ids.count, numbers==numbers.sorted() else {
                        throw Failure(error:"合并后题号顺序不符，请重截")
                    }
                }
                var final=raw
                for (offset,i) in missing.enumerated() {
                    var part=raw
                    if grouped {part.items=[raw.items[offset]]}
                    let checked=self.isAbility ? part:self.history.check(part)
                    pages[i]=checked.items
                    if !batch && !checked.items.isEmpty && !checked.items.contains(where:\.review) {
                        self.cache[keys[i]]=checked
                        self.order.append(keys[i])
                        if self.order.count>320 {self.cache.removeValue(forKey:self.order.removeFirst())}
                    }
                }
                final.items=pages.flatMap{$0}
                final.seconds=self.watch.elapsed
                if self.isAbility {
                    if let timing=raw.timing {self.phases.append(timing.summary)}
                    let overhead=max(0,final.seconds-self.attemptStart-raw.seconds)
                    self.phases.append(String(format:"通信与返回处理 %.2f 秒 · 共 %.2f 秒",overhead,final.seconds))
                    final.diagnostics=self.phases+["答案来源 · "+final.answerSource]
                }
                self.failed=ids.isEmpty
                self.completePage(final,image:all)
                let reused=raw.attempts==2 ? " · 复核":(self.reuse>0 ? " · 复用 \(self.reuse)":"")
                self.status=ids.isEmpty ? "未读到完整题目，请调整后重截":
                    "\(final.answerSource) · \(ids.count) 题"+reused
                self.onFinish?()
            } catch {
                self.bridge?.stop(); self.bridge=nil
                self.fail(error)
            }
        }
    }
    // Re-analyze the complete last image, including cached tiles, without any live capture.
    func verify() {
        guard canVerify,let image=preview else {return}
        generation+=1
        let ticket=generation
        review=ReviewState(tiles:review.tiles,working:true,started:ProcessInfo.processInfo.systemUptime)
        busy=true
        status="Astra 正在独立验算…"
        do {
            let data:Data
            if let first=sentFrames.first {data=first.png}
            else {
                guard let cg=image.cgImage(forProposedRect:nil,context:nil,hints:nil),
                      let png=NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:]),
                      png.count<=9*1024*1024 else {throw Failure(error:"验算图片过大，请缩小窗口后重截")}
                data=png
            }
            if bridge==nil {bridge=try makePipe()}
            let prompt=Prompt(context:isAbility ? Profile(company:"",profile:""):context.forAnalysis,
                              png:data,history:[:],preferred:.astra,tiles:review.tiles,ability:isAbility,verify:true,images:sentImages)
            submitted+=1
            bridge?.send(prompt){ [weak self] response in
                guard let self,self.generation==ticket,self.active,self.review.working else {return}
                do {
                    let result=try response.get()
                    guard result.modelTitle=="Astra",!result.items.isEmpty,
                          Set(result.items.map(\.id)).count==result.items.count else {
                        throw Failure(error:"未获得可核对的 Astra 结果，请检查裁图")
                    }
                    self.review.result=result
                    self.record("Astra 验算",result,verification:true)
                    self.review.working=false;self.busy=false
                    self.status="验算完成 · 原答案已保留"
                    self.onFinish?()
                } catch {self.endReview(error.localizedDescription)}
            }
        } catch {endReview(error.localizedDescription)}
    }
    func endReview(_ message:String=ReviewState.cancelled) {
        guard review.working else {return}
        generation+=1
        bridge?.stop();bridge=nil
        busy=false;review.working=false;review.error=message
        status="原答案已保留"
        onFinish?()
    }
}
