import SwiftUI

// Reuse the page plan and displayed rows. Formatting has no effect on a reply or its history.
@MainActor enum CenterAnswer {
    static func text(_ model:Practice,_ surface:IslandSurface)->String {
        if let page=surface.page {
            var lines=page.lines.map { line in
                line.tiles.map { tile in
                    let note=tile.comparison.map{" · "+$0.verdict} ?? ""
                    let mark=tile.weak ? " 推":""
                    return tile.number+" "+tile.text+mark+note+(tile.warning ? " ⚠":"")
                }.joined(separator:"    ")
            }
            if surface.pages.count>1 {lines.append("\(surface.pageIndex+1) / \(surface.pages.count)")}
            return lines.joined(separator:"\n")
        }
        if let result=model.review.result {
            let lines=ReviewLine.compare(model.presented,result.displayed(model.intensity))
            return lines.map { line in
                let number=lines.count>1 ? AnswerTile(line).number+" ":""
                let mark=line.result?.weak==true ? " 推":""
                return number+(line.original?.summary ?? "—")+" → "+line.answer+mark+" · "+line.verdict
            }.joined(separator:"\n")
        }
        guard let original=model.presented else {return ""}
        let rows=original.items
        let columns=rows.contains{!$0.least.isEmpty} ? 3:4
        var lines=[String]()
        for (i,row) in rows.enumerated() {
            let number=rows.count==1 && model.isAbility ? "":AnswerTile(row).number+" "
            let value=row.least.isEmpty || row.review ? row.summary:row.choice+" / "+row.least
            let mark=(row.weak ? " 推":"")+(row.reference?.contains("变化")==true ? " ⚠":"")
            if i%columns==0 {lines.append("")} else {lines[lines.count-1]+="    "}
            lines[lines.count-1]+=number+value+mark
        }
        if rows.contains(where:{!$0.least.isEmpty}) {lines.append("最像 / 最不像")}
        return lines.joined(separator:"\n")
    }
}

// Status text follows the same opacity, contrast and click-through behavior as an answer.
@MainActor enum CenterStatus {
    static func text(_ model:Practice)->String {
        if model.bindingFocus {return "正在绑定窗口…"}
        if model.waitingForWindow && model.status==Practice.waitingTitle {
            return model.focusKeyBound ? "请切到练习窗口":"请选择练习窗口"
        }
        if model.review.working {return "Astra 验算中  "+CaptureWatch.display(model.review.elapsed)}
        if model.analyzing {
            let label=model.status.trimmingCharacters(in:CharacterSet(charactersIn:"…"))
            return label+"  "+CaptureWatch.display(model.watch.seconds)
        }
        if model.failed || model.needsWindow || model.collecting {return model.status}
        if model.keyBound && model.status.hasSuffix("等待截图") {return "按 "+model.shortcut.label+" 截图"}
        return model.status
    }
}

// Draw the glass separately so its highlights can stay faint without washing out the text.
private final class CenterLabel:NSView {
    var value=NSAttributedString()
    var outline=NSColor.white
    var textRect=NSRect.zero
    override var isOpaque:Bool {false}
    override func draw(_ dirtyRect:NSRect) {
        let stroke=NSMutableAttributedString(attributedString:value)
        stroke.addAttributes([.strokeColor:outline,.strokeWidth:8.0],range:NSRange(location:0,length:stroke.length))
        let options:NSString.DrawingOptions=[.usesLineFragmentOrigin,.usesFontLeading]
        stroke.draw(with:textRect,options:options)
        value.draw(with:textRect,options:options)
    }
}

final class CenterArtwork:NSView {
    private static let annotations=try! NSRegularExpression(pattern:#"(?<= )推(?= |\n|$)|(?<=\n)(?:[0-9]+ / [0-9]+|最像 / 最不像)$"#)
    private static let clock=try! NSRegularExpression(pattern:#"  [0-9]+:[0-9]{2}$"#)
    private let glyphs=CenterLabel()
    private let glass=NSView()
    override init(frame:NSRect) {
        #if compiler(>=6.2)
        if #available(macOS 26,*) {
            let material=NSGlassEffectView()
            material.style = .clear
            material.cornerRadius=17
            material.frame=glass.bounds
            material.autoresizingMask=[.width,.height]
            glass.addSubview(material)
        }
        #endif
        super.init(frame:frame)
        wantsLayer=true
        layer?.cornerRadius=17
        layer?.cornerCurve = .continuous
        layer?.borderWidth=0.7
        // NSGlassEffectView can replace its own alpha during material updates.
        glass.wantsLayer=true
        addSubview(glass)
        addSubview(glyphs)
        for child in [glass,glyphs] {child.autoresizingMask=[.width,.height]}
    }
    required init?(coder:NSCoder) {fatalError()}
    @discardableResult func configure(_ text:String,style:CenterStyle,limit:NSSize,status:Bool=false)->NSSize {
        let paragraph=NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byWordWrapping
        let light=0.299*style.red+0.587*style.green+0.114*style.blue>0.55
        let contrast=light ? NSColor.black:NSColor.white
        glyphs.outline=contrast.withAlphaComponent(0.91)
        glass.alphaValue=style.glass
        glass.isHidden=style.glass==0
        layer?.borderColor=NSColor.white.withAlphaComponent(min(0.35,style.glass*1.35)).cgColor
        layer?.backgroundColor=contrast.withAlphaComponent(min(0.24,style.glass*0.28)).cgColor
        alphaValue=style.opacity
        let maxText=NSSize(width:max(1,limit.width-28),height:max(1,limit.height-14))
        var textSize=NSSize.zero
        var points=style.size
        repeat {
            let base=NSFont.systemFont(ofSize:points,weight:status ? .semibold:.bold)
            let font=base.fontDescriptor.withDesign(.rounded).flatMap{NSFont(descriptor:$0,size:points)} ?? base
            let value=NSMutableAttributedString(string:text,attributes:[.font:font,.foregroundColor:style.color,.paragraphStyle:paragraph])
            // A changing time must not shift the centered text or resize the glass.
            if status,let match=Self.clock.firstMatch(in:text,range:NSRange(location:0,length:value.length)) {
                let digits=NSFont.monospacedDigitSystemFont(ofSize:max(12,points*0.85),weight:.medium)
                value.addAttribute(.font,value:digits,range:match.range)
            }
            // Keep inference markers and pagination visually secondary to the answer.
            let small=NSFont.systemFont(ofSize:max(10,points*0.60),weight:.medium)
            for match in Self.annotations.matches(in:text,range:NSRange(location:0,length:value.length)) {
                value.addAttribute(.font,value:small,range:match.range)
            }
            glyphs.value=value
            let bounds=glyphs.value.boundingRect(with:NSSize(width:maxText.width,height:CGFloat.greatestFiniteMagnitude),
                                                  options:[.usesLineFragmentOrigin,.usesFontLeading])
            textSize=NSSize(width:min(maxText.width,ceil(bounds.width)+2),height:ceil(bounds.height)+1)
            points-=2
        } while textSize.height>maxText.height && points>=14
        let result=NSSize(width:textSize.width+28,height:min(textSize.height,maxText.height)+14)
        setFrameSize(result)
        glass.frame=bounds;glyphs.frame=bounds
        glyphs.textRect=bounds.insetBy(dx:14,dy:7)
        glyphs.needsDisplay=true
        return result
    }
}

struct CenterPreview:NSViewRepresentable {
    let style:CenterStyle
    func makeNSView(context:Context)->NSView {
        let host=NSView()
        host.addSubview(CenterArtwork(frame:.zero))
        return host
    }
    func updateNSView(_ view:NSView,context:Context) {
        guard let art=view.subviews.first as? CenterArtwork else {return}
        let size=art.configure("③ 20%",style:style,limit:NSSize(width:216,height:76))
        art.setFrameOrigin(NSPoint(x:(216-size.width)/2,y:(76-size.height)/2))
    }
}

final class CenterPanel:NSPanel {
    private let art=CenterArtwork(frame:.zero)
    private(set) var displayedText=""
    private var fade:Task<Void,Never>?
    override var canBecomeKey:Bool {false}
    override var canBecomeMain:Bool {false}
    override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?)->NSRect {frameRect}
    init() {
        super.init(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        backgroundColor = .clear;isOpaque=false;hasShadow=false
        isReleasedWhenClosed=false;hidesOnDeactivate=false;ignoresMouseEvents=true
        isExcludedFromWindowsMenu=true
        animationBehavior = .none
        contentView=art
    }
    func show(_ text:String,style:CenterStyle,anchor:PanelAnchor,screen:NSScreen,status:Bool=false) {
        guard !text.isEmpty else {hide();return}
        displayedText=text
        fade?.cancel();fade=nil;alphaValue=1
        let size=art.configure(text,style:style,limit:NSSize(width:screen.frame.width*0.86,height:screen.frame.height*0.78),status:status)
        setFrame(anchor.rect(size),display:true)
        if !isVisible {orderFrontRegardless()}
    }
    func hide(animated:Bool=false) {
        guard isVisible else {return}
        guard animated else {
            fade?.cancel();fade=nil;orderOut(nil);alphaValue=1
            return
        }
        guard fade==nil else {return}
        fade=Task { [weak self] in
            for i in 1...12 {
                do {try await Task.sleep(nanoseconds:16_000_000)} catch {return}
                self?.alphaValue=1-CGFloat(i)/12
            }
            self?.orderOut(nil);self?.alphaValue=1;self?.fade=nil
        }
    }
}

// Only the buttons under the readout take mouse clicks. No panel-wide background or halo.
struct CenterTools:View {
    @ObservedObject var model:Practice
    @ObservedObject var surface:IslandSurface
    private var ink:Color {Color(nsColor:model.centerStyle.color)}
    private var base:Color {
        let style=model.centerStyle
        return (0.299*style.red+0.587*style.green+0.114*style.blue>0.55) ? .black:.white
    }
    private func chip(_ title:String,_ icon:String,_ help:String,key:String?=nil,iconOnly:Bool=false,
                      action:@escaping ()->Void)->some View {
        Button(action:action) {
            HStack(spacing:5) {
                Image(systemName:icon)
                if !iconOnly {Text(title)}
                if let key {ShortcutCap(text:key)}
            }.padding(.horizontal,iconOnly ? 0:10)
                .frame(minWidth:28,minHeight:28)
                .foregroundStyle(ink)
                .background(base.opacity(0.55+min(model.centerStyle.glass,0.25)),in:Capsule())
                .overlay(Capsule().strokeBorder(ink.opacity(0.14),lineWidth:0.7))
                .contentShape(Capsule())
        }.buttonStyle(.plain).fixedSize().accessibilityLabel(title).help(help)
    }
    private var expand:some View {
        chip("展开","arrow.up.left.and.arrow.down.right","展开主窗口",iconOnly:true){model.compact?(false)}
    }
    @ViewBuilder private var actions:some View {
        if model.needsWindow {
            if model.waitingForWindow {
                chip("绑定当前窗口","scope","先切到练习窗口。绑定时不截图。",
                     key:model.focusKeyBound ? model.bindings[.focus].label:nil){model.bindFocusedWindow()}
                    .disabled(!model.canBindFocus)
            }
            chip(model.waitingForWindow ? "手动选窗…":"重新选窗…","macwindow","从列表或系统选择器中选择窗口"){
                model.showWindowPicker()
            }.disabled(!model.canSwitch)
            expand
        } else if model.collecting {
            chip("加图","plus.square.on.square",PracticeHelp.append,key:model.appendBound ? model.appendShortcut.label:nil){
                model.appendShot()
            }.disabled(!model.canAppend)
            chip("发送","paperplane.fill",PracticeHelp.send,key:model.keyBound ? model.shortcut.label:nil){
                model.readOnce()
            }.disabled(!model.canCapture)
            chip("取消","xmark",PracticeHelp.discard){model.cancelCurrent()}
            expand
        } else if model.review.working {
            AstraButton(model:model,location:.center)
        } else if model.analyzing {
            if surface.retryAvailable {
                chip(model.retryTitle,"arrow.clockwise","使用原题重试，额外消耗订阅额度。"){model.retryAnalysis()}
            }
            chip("取消","xmark",PracticeHelp.cancel,key:model.cancelBound ? model.bindings[.cancel].label:nil){
                model.cancelAnalysis()
            }
        } else {
            if surface.pages.count>1 {
                ForEach(PageKey.allCases,id:\.code){ direction in
                    let title=direction.action.title
                    chip(title,direction == .previous ? "chevron.left":"chevron.right",
                         title+" "+model.bindings[direction.action].label,iconOnly:true){surface.turn?(direction)}
                        .disabled(!surface.pages.indices.contains(surface.pageIndex+direction.offset))
                }
            }
            if model.canVerify {AstraButton(model:model,location:.center)}
            chip("截图","camera.fill",PracticeHelp.capture,key:model.keyBound ? model.shortcut.label:nil){
                model.readOnce()
            }.disabled(!model.canCapture)
            if model.isAbility {
                if model.canSupplement {chip("补图","photo.badge.plus",PracticeHelp.supplement){model.supplement()}}
                chip("加图","plus.square.on.square",PracticeHelp.append,iconOnly:true){model.appendShot()}
                    .disabled(!model.canAppend)
            }
            if model.hasAnswer && model.panel[model.exercise] != .always {
                let label=model.holdResults ? "恢复自动收起":"保持展开"
                chip(label,model.holdResults ? "lock.fill":"lock.open",label,iconOnly:true){model.holdResults.toggle()}
            }
            let pin=model.pinned ? "取消置顶":"窗口置顶"
            chip(pin,model.pinned ? "pin.fill":"pin",pin,iconOnly:true){model.pinned.toggle()}
            expand
        }
    }
    var body:some View {
        VStack(spacing:7) {
            HStack(spacing:5) {actions}
            if !model.draft.isEmpty {DraftStrip(model:model,compact:true)}
        }.font(.system(size:12,weight:.medium)).fixedSize().opacity(max(0.6,model.centerStyle.opacity))
    }
}
