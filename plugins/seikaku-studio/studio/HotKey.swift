import AppKit
import Carbon

enum Shortcut:String,CaseIterable,Identifiable {
    case option="⌥ S", shift="⌥ ⇧ S", control="⌃ ⌥ S"
    var id: String {rawValue}
    var modifiers: UInt32 {
        UInt32(optionKey | (self == .shift ? shiftKey : self == .control ? controlKey : 0))
    }
}

// Match physical keys. Option with Shift can produce a different character in the current input method.
enum SwitchKey:String,CaseIterable {
    case minus="⌥⇧−", plus="⌥⇧+"
    var keyCode:UInt32 {
        let jis=Int(KBGetLayoutType(Int16(LMGetKbdType())))==kKeyboardJIS
        return code(jis:jis)
    }
    func code(jis:Bool)->UInt32 {
        switch self {
        case .minus:return UInt32(kVK_ANSI_Minus)
        case .plus:return UInt32(jis ? kVK_ANSI_Semicolon:kVK_ANSI_Equal)
        }
    }
}

enum PageKey:CaseIterable {
    case previous,next
    var code:UInt32 {UInt32(self == .previous ? kVK_LeftArrow:kVK_RightArrow)}
    var offset:Int {self == .previous ? -1:1}
    var label:String {self == .previous ? "⌥⇧←":"⌥⇧→"}
}

// Register each combination separately. IDs must be unique across simultaneous bindings. No global key monitor or Accessibility permission.
@MainActor final class CaptureKey {
    private var key: EventHotKeyRef?
    private var listener: EventHandlerRef?
    private var onPress: (() -> Void)?
    private var down=false
    private var local:Any?
    private static var nextToken:UInt32 = 0
    private var token:UInt32 = 0
    private static let signature: OSType = 0x53454B55
    func bind(_ shortcut:Shortcut,_ action:@escaping ()->Void) -> Bool {
        bind(shortcut,keyCode:UInt32(kVK_ANSI_S),action)
    }
    func bindCancel(_ action:@escaping ()->Void) -> Bool {
        bind(.option,keyCode:UInt32(kVK_Escape),action)
    }
    static let focusLabel="⌥⇧B"
    func bindFocus(_ action:@escaping ()->Void) -> Bool {
        bind(.shift,keyCode:UInt32(kVK_ANSI_B),action)
    }
    func bindPage(_ direction:PageKey,_ action:@escaping ()->Void) -> Bool {
        bind(.shift,keyCode:direction.code,action)
    }
    func bindSwitch(_ key:SwitchKey,global:Bool,_ action:@escaping ()->Void) -> Bool {
        if global {return bind(.shift,keyCode:key.keyCode,action)}
        clear()
        onPress=action
        listenLocally(.shift,keyCode:key.keyCode)
        return true
    }
    private func bind(_ shortcut:Shortcut,keyCode:UInt32,_ action:@escaping ()->Void) -> Bool {
        clear()
        Self.nextToken &+= 1
        token=Self.nextToken
        let types=[EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed)),
                   EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyReleased))]
        let ctx=Unmanaged.passUnretained(self).toOpaque()
        guard InstallEventHandler(GetApplicationEventTarget(),{ _, event, ctx in
            guard let event,let ctx else { return OSStatus(eventNotHandledErr) }
            var id=EventHotKeyID()
            let result=GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),
                                         nil,MemoryLayout<EventHotKeyID>.size,nil,&id)
            guard result == noErr else {return result}
            let pressed=GetEventKind(event)==UInt32(kEventHotKeyPressed)
            return MainActor.assumeIsolated {
                let owner=Unmanaged<CaptureKey>.fromOpaque(ctx).takeUnretainedValue()
                guard id.signature==CaptureKey.signature,id.id==owner.token else {return OSStatus(eventNotHandledErr)}
                if pressed && !owner.down { owner.down=true;owner.onPress?() }
                if !pressed { owner.down=false }
                return noErr
            }
        },types.count,types,ctx,&listener)==noErr else {return false}
        onPress=action
        let id=EventHotKeyID(signature:Self.signature,id:token)
        if RegisterEventHotKey(keyCode,shortcut.modifiers,id,GetApplicationEventTarget(),0,&key) != noErr {
            clear()
            return false
        }
        listenLocally(shortcut,keyCode:keyCode)
        return true
    }
    private func listenLocally(_ shortcut:Shortcut,keyCode:UInt32) {
        // Input routed straight to the app (e.g. app-scoped keyboard commands)
        // can arrive as ordinary keyDown rather than a system HotKey event.
        let flags:NSEvent.ModifierFlags = shortcut == .shift ? [.shift,.option]:
            shortcut == .control ? [.control,.option]:[.option]
        // Arrow events can carry .function even without a physical Fn press.
        let mask:NSEvent.ModifierFlags=PageKey.allCases.contains{$0.code==keyCode}
            ? [.command,.shift,.option,.control]:[.command,.shift,.option,.control,.function]
        local=NSEvent.addLocalMonitorForEvents(matching:.keyDown){ [weak self] event in
            guard event.keyCode==UInt16(keyCode),
                  event.modifierFlags.intersection(mask)==flags
            else {return event}
            if !event.isARepeat {self?.onPress?()}
            return nil
        }
    }
    func clear() {
        if let local {NSEvent.removeMonitor(local);self.local=nil}
        if let key { UnregisterEventHotKey(key) }
        if let listener { RemoveEventHandler(listener) }
        listener=nil; key=nil; onPress=nil; down=false
    }
}
