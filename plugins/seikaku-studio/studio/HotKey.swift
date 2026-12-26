import AppKit
import Carbon

enum Shortcut:String,CaseIterable,Identifiable {
    case option="⌥ S", shift="⌥ ⇧ S", control="⌃ ⌥ S"
    var id: String {rawValue}
    var modifiers: UInt32 {
        UInt32(optionKey | (self == .shift ? shiftKey : self == .control ? controlKey : 0))
    }
}

// Register only this combination. No global key monitor or Accessibility permission.
@MainActor final class CaptureKey {
    private var key: EventHotKeyRef?
    private var listener: EventHandlerRef?
    private var onPress: (() -> Void)?
    private var down=false
    private var local:Any?
    private var token:UInt32 = 0
    private static let signature: OSType = 0x53454B55
    func bind(_ shortcut:Shortcut,_ action:@escaping ()->Void) -> Bool {
        clear()
        token &+= 1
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
        if RegisterEventHotKey(UInt32(kVK_ANSI_S),shortcut.modifiers,id,GetApplicationEventTarget(),0,&key) != noErr {
            clear()
            return false
        }
        // Input routed straight to the app (e.g. app-scoped keyboard commands)
        // can arrive as ordinary keyDown rather than a system HotKey event.
        let flags:NSEvent.ModifierFlags = shortcut == .shift ? [.shift,.option]:
            shortcut == .control ? [.control,.option]:[.option]
        local=NSEvent.addLocalMonitorForEvents(matching:.keyDown){ [weak self] event in
            guard event.keyCode==UInt16(kVK_ANSI_S),
                  event.modifierFlags.intersection([.command,.shift,.option,.control,.function])==flags
            else {return event}
            if !event.isARepeat {self?.onPress?()}
            return nil
        }
        return true
    }
    func clear() {
        if let local {NSEvent.removeMonitor(local);self.local=nil}
        if let key { UnregisterEventHotKey(key) }
        if let listener { RemoveEventHandler(listener) }
        listener=nil; key=nil; onPress=nil; down=false
    }
}
