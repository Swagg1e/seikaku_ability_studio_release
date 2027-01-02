import AppKit
import SwiftUI

@MainActor enum StudioIcon {
    // Template alpha only. The system tints it for the wallpaper, appearance and menu selection.
    static let menu:NSImage = {
        let icon=NSImage(size:NSSize(width:18,height:18),flipped:false){ _ in
            NSColor.black.setFill()
            let cover=NSBezierPath(roundedRect:NSRect(x:2,y:1,width:14,height:16),xRadius:2.6,yRadius:2.6)
            cover.windingRule = .evenOdd
            let star=NSBezierPath()
            for i in 0..<10 {
                let angle=CGFloat.pi/2+CGFloat(i)*CGFloat.pi/5
                let r:CGFloat=i.isMultiple(of:2) ? 4.6:2.2
                let p=NSPoint(x:9+r*cos(angle),y:10.3+r*sin(angle))
                if i==0 {star.move(to:p)} else {star.line(to:p)}
            }
            star.close();cover.append(star)
            cover.append(NSBezierPath(roundedRect:NSRect(x:3.6,y:2.45,width:10.9,height:1.45),xRadius:0.72,yRadius:0.72))
            cover.fill()
            return true
        }
        icon.isTemplate=true
        return icon
    }()
    static let book:NSImage = {
        if let url=Bundle.main.url(forResource:"AppIcon",withExtension:"icns"),
           let image=NSImage(contentsOf:url) {return image}
        return NSImage(systemSymbolName:"book.closed.fill",accessibilityDescription:"Seikaku Studio")!
    }()
}

struct PinButton:View {
    @Binding var pinned:Bool
    var compact=false
    var body:some View {
        Button {pinned.toggle()} label:{
            Image(systemName:pinned ? "pin.fill":"pin")
                .font(.system(size:compact ? 12:14,weight:.medium))
                .foregroundStyle(pinned ? (compact ? Color.mint:.teal):Color.secondary)
                .frame(width:compact ? 24:29,height:compact ? 24:29)
                .background(pinned ? .teal.opacity(0.14):.secondary.opacity(0.1),in:Circle())
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
        .accessibilityLabel(pinned ? "取消置顶":"窗口置顶")
        .help(pinned ? "取消置顶，让其他窗口可以盖住 Studio":"让 Studio 保持在其他窗口前面")
    }
}

extension Studio:NSMenuDelegate {
    func setWindowLevels(_ pinned:Bool) {
        // Non-normal window levels otherwise default to .transient in Mission Control.
        let level:NSWindow.Level=pinned ? .floating:.normal
        window.level=level
        window.collectionBehavior=[.managed,.participatesInCycle,.moveToActiveSpace]
        island.level=level
        island.collectionBehavior=[.managed,.participatesInCycle,.fullScreenAuxiliary,
                                   pinned ? .canJoinAllSpaces:.moveToActiveSpace]
        island.resultPanel.level=level
        island.resultPanel.collectionBehavior=[.managed,.ignoresCycle,.fullScreenAuxiliary,
                                               pinned ? .canJoinAllSpaces:.moveToActiveSpace]
    }

    func installStatusItem() {
        let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.button?.image=StudioIcon.menu
        item.button?.toolTip=model.exercise.appName
        item.button?.setAccessibilityLabel("Seikaku Studio")
        let menu=NSMenu(title:"Seikaku Studio")
        menu.autoenablesItems=false
        menu.delegate=self
        item.menu=menu
        statusItem=item
        menuNeedsUpdate(menu)
    }
    func menuNeedsUpdate(_ menu:NSMenu) {
        guard let model else {return}
        menu.removeAllItems()
        @discardableResult
        func add(_ title:String,_ symbol:String,_ action:Selector?,enabled:Bool=true)->NSMenuItem {
            let entry=menu.addItem(withTitle:title,action:action,keyEquivalent:"")
            entry.target=self
            entry.isEnabled=enabled && action != nil
            entry.image=NSImage(systemSymbolName:symbol,accessibilityDescription:nil)
            return entry
        }
        add(model.isAbility ? "Ability Studio":("Seikaku Studio  ·  "+model.name),"book.closed",nil)
        if setup.presented {
            add("显示权限设置","lock.shield",#selector(expand))
            menu.addItem(.separator())
            add("退出 Seikaku Studio","power",#selector(quitFromMenu))
            return
        }
        if model.active {
            let idle=model.waitingForWindow ? "macwindow":(model.needsWindow ? "exclamationmark.triangle":"checkmark.circle")
            add(model.status,model.busy ? "hourglass":idle,nil)
        }
        menu.addItem(.separator())
        for tab in Exercise.allCases {
            let hint=tab==model.exercise || model.collecting ? "":"    "+switchHint
            let title=tab.title+(model.paused(tab) ? " · 已暂停":"")+hint
            let mode=add(title,tab == .ability ? "function":"person.crop.circle",#selector(changeExercise(_:)),enabled:model.canSwitch)
            mode.representedObject=tab == .ability
            mode.state=model.exercise==tab ? .on:.off
        }
        menu.addItem(.separator())
        add("显示主窗口","macwindow",#selector(expand))
        add("重新加载练习配置…","arrow.clockwise",#selector(settingsFromMenu),enabled:model.canSwitch)
        if model.ready {
            add((model.active && !model.waitingForWindow) || model.target != nil ? "重新选择窗口…":"选择练习窗口…","macwindow.badge.plus",
                #selector(chooseFromMenu),enabled:model.canSwitch)
        }
        if model.active {
            add("显示练习浮窗","rectangle.topthird.inset.filled",#selector(showIsland),enabled:model.canShowPanel)
            if island.centered {
                let answerKey=island.answerKeyBound ? "    "+model.bindings[.answer].label:""
                let toolsKey=island.controlsKeyBound ? "    "+model.bindings[.controls].label:""
                add((island.folded ? "显示居中答案":"隐藏居中答案")+answerKey,"eye",#selector(centerAnswerFromMenu),enabled:island.canShowAnswer)
                add((island.isVisible ? "收起控制条":"显示控制条")+toolsKey,"menubar.rectangle",#selector(centerToolsFromMenu),enabled:!island.controlsRequired)
            }
            let hint=model.keyBound ? "    "+model.shortcut.rawValue:""
            add((model.collecting ? model.actionTitle:"截图分析")+hint,model.collecting ? "paperplane":"camera",#selector(captureFromMenu),enabled:model.canCapture)
                .toolTip=model.collecting ? PracticeHelp.send:PracticeHelp.capture
            if model.isAbility {
                add("加图"+(model.appendBound ? "    "+model.appendShortcut.rawValue:""),"plus.square.on.square",#selector(appendFromMenu),enabled:model.canAppend)
                    .toolTip=PracticeHelp.append
            }
            if model.isAbility || model.busy {
                add("取消暂存或请求"+(model.cancelBound ? "    "+model.bindings[.cancel].label:""),"xmark.circle",#selector(cancelFromMenu),enabled:model.canCancel)
                    .toolTip=model.review.working ? PracticeHelp.cancelReview:(model.collecting ? PracticeHelp.discard:PracticeHelp.cancel)
            }
            let verifyHint=model.verifyBound ? "    "+model.bindings[.verify].label:""
            add("Astra 验算"+verifyHint,"checkmark.seal.fill",#selector(verifyFromMenu),enabled:model.canVerify)
                .toolTip=PracticeHelp.verify
        } else if model.ready {
            if model.target==nil {add("快速开始","bolt.fill",#selector(quickStartFromMenu),enabled:model.canQuickStart)}
            add("开始练习","play",#selector(startFromMenu),enabled:model.target != nil && model.canSwitch)
        } else {
            add("等待会话确认画像","person.crop.circle.badge.checkmark",nil)
        }
        menu.addItem(.separator())
        let models=NSMenu()
        models.autoenablesItems=false
        for choice in model.models {
            let item=models.addItem(withTitle:choice.title,action:#selector(changeModel(_:)),keyEquivalent:"")
            item.target=self
            item.representedObject=choice.rawValue
            item.state=model.selectedModel==choice ? .on:.off
        }
        let picker=add("模型 · "+model.selectedModel.title,"cpu",nil)
        picker.submenu=models
        picker.isEnabled = model.canSwitch
        func choices<T:Equatable>(_ title:String,_ symbol:String,_ values:[T],_ current:T?,
                                  _ action:Selector,enabled:Bool=true,label:(T)->String) {
            let options=NSMenu()
            options.autoenablesItems=false
            for value in values {
                let option=options.addItem(withTitle:label(value),action:action,keyEquivalent:"")
                option.representedObject=value;option.target=self
                option.state=value==current ? .on:.off
                option.isEnabled=enabled
            }
            let entry=add(title,symbol,nil)
            entry.submenu=options
            entry.isEnabled = enabled && !model.showingSettings && !model.picking && !model.showingPreferences
        }
        let screens=model.screenOptions
        choices("显示屏幕","display",screens,screens.first{$0.id==model.panelScreen},#selector(monitorFromMenu(_:)),label:\.title)
        choices("显示位置","arrow.up.arrow.down",PanelEdge.allCases,model.panelEdge,#selector(edgeFromMenu(_:)),label:\.title)
        choices("显示模式 · "+(model.panelEdge == .center ? "轻薄玻璃":model.effectiveMode.title),"rectangle.inset.filled",
                PanelMode.allCases,model.effectiveMode,#selector(modeFromMenu(_:)),enabled:model.panelEdge == .top,label:\.title)
        let dwell=model.panel[model.exercise]
        choices("结果停留时间 · "+dwell.title,"timer",Dwell.allCases,dwell,#selector(dwellFromMenu(_:)),label:\.title)
        add("动画效果","sparkles",#selector(motionFromMenu)).state=model.panel.animations ? .on:.off
        if model.active && dwell != .always {
            add("保持展开","lock",#selector(holdFromMenu)).state=model.holdResults ? .on:.off
        }
        let pin=add("窗口置顶",model.pinned ? "pin.fill":"pin",#selector(togglePin))
        pin.state=model.pinned ? .on:.off
        if model.active {add("完成练习","checkmark.circle",#selector(finishFromMenu),enabled:!model.showingSettings && !model.picking && !model.showingPreferences)}
        menu.addItem(.separator())
        add("快捷键设置…","keyboard",#selector(openKeySettings),enabled:!model.picking && !model.showingSettings && !model.showingPreferences)
        add("偏好设置…","gearshape",#selector(openPreferences),enabled:!model.picking && !model.showingSettings && !model.showingPreferences)
        add("屏幕录制权限…","lock.shield",#selector(showScreenSetup),enabled:canShowScreenSetup)
            .toolTip="完成两种练习后可检查或重新设置权限。"
        add("退出 Seikaku Studio","power",#selector(quitFromMenu))
    }
    @objc func centerAnswerFromMenu() {island.toggleAnswer()}
    @objc func centerToolsFromMenu() {island.toggleControls()}
    @objc func openKeySettings() {
        guard !setup.presented,!model.showingSettings,!model.picking,!model.showingPreferences else {return}
        expand()
        model.openKeys()
    }
    @objc func modeFromMenu(_ item:NSMenuItem) {
        if let mode=item.representedObject as? PanelMode {model.effectiveMode=mode}
    }
    @objc func monitorFromMenu(_ item:NSMenuItem) {
        if let selection=item.representedObject as? ScreenOption {model.panelScreen=selection.id}
    }
    @objc func edgeFromMenu(_ item:NSMenuItem) {
        if let edge=item.representedObject as? PanelEdge {model.panelEdge=edge}
    }
    @objc func dwellFromMenu(_ item:NSMenuItem) {
        guard let dwell=item.representedObject as? Dwell else {return}
        model.panel[model.exercise]=dwell
        model.holdResults=false
    }
    @objc func motionFromMenu() {model.panel.animations.toggle()}
    @objc func holdFromMenu() {model.holdResults.toggle()}
    @objc func showIsland() {if model.active {toggle(true)}}
    @objc func changeExercise(_ sender:NSMenuItem) {
        guard let ability=sender.representedObject as? Bool,model.canSwitch else {return}
        model.selectExercise(ability ? .ability:.personality)
        expand()
    }
    @objc func changeModel(_ sender:NSMenuItem) {
        guard let raw=sender.representedObject as? String,let next=PracticeModel(rawValue:raw) else {return}
        model.selectModel(next)
    }
    @objc func togglePin() {model.pinned.toggle()}
    @objc func appendFromMenu() {model.appendShot()}
    @objc func cancelFromMenu() {model.cancelCurrent()}
    @objc func captureFromMenu() {model.readOnce()}
    @objc func verifyFromMenu() {
        guard model.canVerify else {return}
        if !island.centered {expand()}
        model.verify()
    }
    @objc func settingsFromMenu() {
        guard model.canSwitch else {return}
        expand()
        model.showingSettings=true
    }
    @objc func chooseFromMenu() {model.showWindowPicker()}
    @objc func quickStartFromMenu() {model.quickStart()}
    @objc func startFromMenu() {model.start()}
    @objc func finishFromMenu() {
        guard model.active else {return}
        model.finish()
        expand()
    }
    @objc func quitFromMenu() {NSApp.terminate(nil)}
}
