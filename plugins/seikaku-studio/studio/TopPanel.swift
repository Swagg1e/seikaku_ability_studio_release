import SwiftUI
import QuartzCore

// No global pointer or keyboard monitor. The small idle lip is the only
// interactive area after the panel retracts, including on stacked displays.
private final class HoverHost:NSHostingView<Island> {
    private var area:NSTrackingArea?
    var hover:((Bool)->Void)?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // .inVisibleRect follows the view through each animation frame. Replacing
        // this area during layout can generate a spurious exit under the cursor.
        guard area==nil else {return}
        let next=NSTrackingArea(rect:.zero,options:[.mouseEnteredAndExited,.activeAlways,.inVisibleRect],owner:self,userInfo:nil)
        area=next;addTrackingArea(next)
    }
    override func mouseEntered(with event:NSEvent) {
        if event.trackingArea === area {hover?(true)} else {super.mouseEntered(with:event)}
    }
    override func mouseExited(with event:NSEvent) {
        if event.trackingArea === area {hover?(false)} else {super.mouseExited(with:event)}
    }
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
}

final class TopPanel:NSPanel {
    override var canBecomeKey:Bool {false}
    override var canBecomeMain:Bool {false}
    override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?)->NSRect {frameRect}
    private let model:Practice
    private let surface=IslandSurface()
    let resultPanel=CenterPanel()
    private var resultScreen:NSScreen?
    private var centerClock:Task<Void,Never>?
    private(set) var controlsRequested=false
    private let answerKey=CaptureKey(),toolsKey=CaptureKey()
    private(set) var answerKeyBound=false,controlsKeyBound=false
    private var centerBindings:KeyBindings?
    var centered:Bool {running && anchor?.edge == .center}
    var canShowAnswer:Bool {
        centered && ((model.hasAnswer && !model.failed) || model.review.result != nil) &&
            !model.busy && !model.collecting && !model.needsWindow
    }
    private func clearCenter() {
        centerClock?.cancel();centerClock=nil
        resultPanel.hide()
        if centerBindings != nil {answerKey.clear();toolsKey.clear()}
        centerBindings=nil;answerKeyBound=false;controlsKeyBound=false;controlsRequested=false
    }
    private func registerCenter() {
        guard centerBindings != model.bindings else {return}
        answerKey.clear();toolsKey.clear()
        centerBindings=model.bindings
        answerKeyBound=answerKey.bind(model.bindings[.answer]) { [weak self] in self?.toggleAnswer() }
        controlsKeyBound=toolsKey.bind(model.bindings[.controls]) { [weak self] in self?.toggleControls() }
    }
    var controlsRequired:Bool {
        model.needsWindow || model.collecting || model.busy || (model.failed && model.review.result == nil) ||
            model.review.failure != nil
    }
    func toggleControls() {
        guard centered,!controlsRequired else {return}
        controlsRequested = !isVisible
        if !model.hasAnswer && !controlsRequested {folded=true}
        resize(seconds:0)
    }
    func toggleAnswer() {
        guard canShowAnswer else {return}
        folded.toggle()
        if folded {
            dismissal?.cancel();dismissal=nil;remaining=nil;deadline=nil
        } else {schedule()}
        resize(seconds:0)
    }
    private let pageKeys=PageKey.allCases.map{($0,CaptureKey())}
    var pageIndex:Int {surface.pageIndex}
    var pageCount:Int {surface.pages.count}
    var registeredPages:Set<PageKey> {surface.registered}
    private var animation:Task<Void,Never>?
    private var dismissal:Task<Void,Never>?
    private var monitor:Task<Void,Never>?
    private var previous:Event?
    private var fallback:NSScreen?
    private var deadline:TimeInterval?
    private var remaining:TimeInterval?
    private(set) var hovering=false
    private(set) var folded=false
    private(set) var anchor:PanelAnchor?
    private(set) var running=false
    private var destination=NSRect.zero
    private var event:Event {
        Event(waiting:model.waitingForWindow,busy:model.busy || model.collecting,review:model.review.working,compared:model.review.result != nil,answer:model.hasAnswer,failed:model.failed || model.review.error != nil,
              shot:model.captured,exercise:model.exercise,hold:model.holdResults,dwell:model.panel[model.exercise],mode:model.panel.mode)
    }
    private struct Event:Equatable {
        let waiting,busy,review,compared,answer,failed:Bool
        let shot:Int
        let exercise:Exercise
        let hold:Bool
        let dwell:Dwell
        let mode:PanelMode
    }
    init(model:Practice) {
        self.model=model
        super.init(contentRect:NSRect(x:0,y:0,width:456,height:42),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        title=model.exercise.appName+" · 截图"
        isOpaque=false;backgroundColor = .clear
        isReleasedWhenClosed=false;hidesOnDeactivate=false
        isExcludedFromWindowsMenu=false
        let host=HoverHost(rootView:Island(model:model,surface:surface))
        host.sizingOptions=[]
        host.hover={ [weak self] inside in self?.setHover(inside) }
        surface.turn={ [weak self] key in self?.turnPage(key) }
        contentView=host
    }
    func present(_ screen:NSScreen?) {
        stopTasks()
        resultScreen=nil
        running=true;fallback=screen;previous=nil;anchor=nil
        folded=false;hovering=false
        model.refreshDisplays(DisplayInfo.connected())
        sync()
        monitor=Task { [weak self] in
            while !Task.isCancelled {
                do {try await Task.sleep(nanoseconds:900_000_000)} catch {return}
                guard let self,self.running else {return}
                if self.model.panelScreen == .standard(.source) && NSScreen.screens.count>1 {self.updateAnchor()}
            }
        }
    }
    private func stopTasks() {
        releasePageKeys()
        clearCenter()
        dismissal?.cancel();monitor?.cancel();animation?.cancel()
        dismissal=nil;monitor=nil;animation=nil;remaining=nil;deadline=nil
    }
    func dismiss(animated:Bool=false) {
        stopTasks()
        running=false;hovering=false;previous=nil;resultScreen=nil
        surface.clear()
        guard animated,isVisible,model.panel.motion,let anchor,anchor.edge != .center else {
            orderOut(nil);alphaValue=1;return
        }
        let end=NSSize(width:anchor.attached ? anchor.lip:340,height:anchor.attached ? 4:24)
        move(to:rect(end),seconds:0.26,closing:true)
    }
    private func updateAnchor() {
        // Keep a lost-window prompt on the display where the user was practising.
        let lastScreen = model.needsWindow ? resultScreen ?? self.screen ?? fallback : fallback
        guard let screen=PanelAnchor.resolve(model.panel.monitor,target:model.target,fallback:lastScreen,
                                             external:model.externalDisplay) else {
            animation?.cancel();animation=nil
            dismissal?.cancel();dismissal=nil
            anchor=nil;previous=nil;hovering=false
            releasePageKeys()
            clearCenter()
            orderOut(nil)
            return
        }
        let next=PanelAnchor.forScreen(screen,mode:model.effectiveMode,edge:model.panelEdge)
        let changed=anchor != next || resultScreen?.frame != screen.frame
        resultScreen=screen
        guard changed else {return}
        if next.edge != .center {clearCenter()}
        let first=anchor==nil
        anchor=next
        surface.attached=next.attached
        surface.edge=next.edge
        (contentView as? HoverHost)?.sizingOptions=next.edge == .center ? [.intrinsicContentSize]:[]
        hasShadow = !next.attached && next.edge != .center
        if next.edge == .center {
            animation?.cancel();animation=nil;alphaValue=1
            registerCenter()
            if !controlsKeyBound || (!model.needsWindow && !model.keyBound) {controlsRequested=true}
            if hovering {hovering=false;schedule(delay:remaining)}
            if !first {resize(seconds:0)}
            return
        }
        if !isVisible {orderFrontRegardless()}
        if first {
            let seed=next.attached ? NSSize(width:next.lip,height:5):NSSize(width:360,height:30)
            setFrame(next.rect(seed),display:false)
            alphaValue=1
            orderFrontRegardless()
        } else {
            // Relocating a panel must not restart its dwell timer or reveal a folded result.
            if hovering {setHover(false)}
            resize(seconds:0)
        }
    }
    func sync() {
        guard running else {return}
        updateAnchor()
        guard anchor != nil else {return}
        let state=event
        let start=previous==nil
        // Quick Start only registers the capture key after the window is bound.
        if centered,previous?.waiting==true,!model.needsWindow,!model.keyBound {controlsRequested=true}
        if previous?.shot != state.shot || previous?.exercise != state.exercise ||
            previous?.answer != state.answer || previous?.compared != state.compared {
            surface.load(model)
        }
        updatePageKeys()
        if centered {registerCenter()}
        if previous != state {
            previous=state
            folded=false
            schedule()
        }
        resize(seconds:start ? 0.34:(state.busy ? 0.15:0.28))
    }
    private var paging:Bool {
        running && anchor != nil && model.isAbility && model.active && model.hasAnswer &&
            model.canSwitch && !model.collecting && pageCount>1
    }
    private var attemptedPages=false
    private func releasePageKeys() {
        guard attemptedPages else {return}
        for (_,key) in pageKeys {key.clear()}
        surface.registered=[]
        attemptedPages=false
    }
    private func updatePageKeys() {
        guard paging else {releasePageKeys();return}
        guard !attemptedPages else {return}
        attemptedPages=true
        for (direction,key) in pageKeys {
            if key.bind(model.bindings[direction.action],{ [weak self] in self?.turnPage(direction) }) {
                surface.registered.insert(direction)
            }
        }
    }
    private func turnPage(_ direction:PageKey) {
        guard paging else {return}
        let index=pageIndex+direction.offset
        if surface.pages.indices.contains(index) {surface.pageIndex=index}
        folded=false
        schedule()
        resize(seconds:0.16)
    }
    func setHover(_ inside:Bool) {
        guard running,inside != hovering else {return}
        if centered {hovering=false;remaining=nil;return}
        hovering=inside
        if inside {
            if let deadline {remaining=max(0.45,deadline-CACurrentMediaTime())}
            else if folded {remaining=0.65}
            dismissal?.cancel();deadline=nil
            if folded {folded=false;resize(seconds:0.2)}
        } else {
            // Tolerate brief exits when a shrinking window moves below the pointer.
            schedule(delay:remaining)
        }
    }
    private func schedule(delay:TimeInterval?=nil) {
        dismissal?.cancel();deadline=nil;remaining=nil
        let e=event
        guard !e.busy,!e.waiting,!(centered && model.needsWindow) else {return}
        if e.answer && (e.hold || e.dwell == .always) {return}
        let time=delay ?? (e.failed ? 6:(e.answer ? Double(e.dwell.rawValue):1.6))
        guard !hovering else {remaining=time;return}
        deadline=CACurrentMediaTime()+time
        dismissal=Task { [weak self] in
            do {try await Task.sleep(nanoseconds:UInt64(time*1e9))} catch {return}
            guard let self,self.running,!self.hovering,!self.model.busy,!self.model.collecting else {return}
            self.deadline=nil;self.remaining=nil
            self.folded=true
            self.resize(seconds:0.30)
        }
    }
    private func rect(_ size:NSSize)->NSRect {
        anchor?.rect(size) ?? .zero
    }
    private func updateCenterClock() {
        guard model.analyzing || model.review.working else {
            centerClock?.cancel();centerClock=nil
            return
        }
        guard centerClock==nil else {return}
        centerClock=Task { [weak self] in
            while !Task.isCancelled {
                do {try await Task.sleep(nanoseconds:250_000_000)} catch {return}
                guard let self,self.centered else {return}
                if self.resultPanel.displayedText != CenterStatus.text(self.model) ||
                    self.surface.retryAvailable != self.model.canRetry {self.resize(seconds:0)}
            }
        }
    }
    private func layoutCenter(_ anchor:PanelAnchor,_ screen:NSScreen) {
        updateCenterClock()
        var style=model.centerStyle
        if canShowAnswer && !folded {
            let answer=CenterAnswer.text(model,surface)
            let notice=model.review.failure.map{"\n"+$0} ?? ""
            resultPanel.show(answer+notice,style:style,anchor:anchor,screen:screen)
        } else if !canShowAnswer && (controlsRequired || !folded) {
            style.size=max(14,min(22,style.size*0.75))
            resultPanel.show(CenterStatus.text(model),style:style,anchor:anchor,screen:screen,status:true)
        } else {
            resultPanel.hide(animated:canShowAnswer && folded && model.panel.motion)
        }
        if surface.retryAvailable != model.canRetry {surface.retryAvailable=model.canRetry}
        guard controlsRequired || controlsRequested,let host=contentView else {
            if isVisible {orderOut(nil)}
            return
        }
        // A separate, tightly fitted non-activating window keeps the readout click-through.
        host.invalidateIntrinsicContentSize()
        host.layoutSubtreeIfNeeded()
        let measured=host.fittingSize
        let size=NSSize(width:ceil(measured.width),height:ceil(measured.height))
        var bounds=anchor.rect(size)
        let bottom=resultPanel.isVisible && (!folded || !canShowAnswer) ? resultPanel.frame.minY:anchor.edgeY
        bounds.origin.y=max(screen.visibleFrame.minY+3,bottom-size.height-6)
        if frame != bounds {setFrame(bounds,display:true)}
        if !isVisible {orderFrontRegardless()}
    }
    private func resize(seconds:Double) {
        guard let anchor else {return}
        if anchor.edge == .center {
            if let screen=resultScreen {layoutCenter(anchor,screen)}
            return
        }
        let open=Island.size(model,attached:anchor.attached,surface:surface)
        let shut=anchor.attached ? NSSize(width:anchor.lip,height:6):NSSize(width:456,height:42)
        let target=rect(folded ? shut:open)
        if target==destination && model.panel.motion && animation != nil && seconds>0 {return}
        if target==frame && animation==nil {return}
        move(to:target,seconds:seconds)
    }
    // Animate only the small panel bounds. The selected edge never moves, and no
    // transparent window is left covering the page at the end of the transition.
    private func move(to toFrame:NSRect,seconds:Double,closing:Bool=false) {
        animation?.cancel();animation=nil;destination=toFrame
        guard seconds>0,model.panel.motion else {
            setFrame(toFrame,display:true)
            if closing {orderOut(nil)}
            return
        }
        let from=frame,begin=CACurrentMediaTime()
        animation=Task { [weak self] in
            while !Task.isCancelled {
                guard let self else {return}
                let t=min(1,(CACurrentMediaTime()-begin)/seconds)
                if t>=1 {
                    if self.frame != toFrame {self.setFrame(toFrame,display:true)}
                    if closing {self.orderOut(nil);self.alphaValue=1}
                    self.animation=nil
                    return
                }
                let u=t-1
                let factor=from.height>toFrame.height ? 1+u*u*u : 1+2.15*u*u*u+1.15*u*u
                let size=NSSize(width:(from.width+(toFrame.width-from.width)*factor).rounded(),
                                height:(from.height+(toFrame.height-from.height)*factor).rounded())
                // Rounding produces repeated frames near the end of the animation.
                let next=self.rect(size)
                if self.frame != next {self.setFrame(next,display:true)}
                if closing {self.alphaValue=1-t}
                do {try await Task.sleep(nanoseconds:15_000_000)} catch {return}
            }
        }
    }
}
