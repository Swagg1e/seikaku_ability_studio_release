import AppKit
import Carbon

// Store physical key codes, not characters produced by the current input method.
struct Shortcut:Hashable,Codable {
    let code:UInt32
    let modifiers:UInt32
    static let option=Shortcut(code:UInt32(kVK_ANSI_S),modifiers:UInt32(optionKey))
    static let shift=Shortcut(code:UInt32(kVK_ANSI_S),modifiers:UInt32(optionKey|shiftKey))
    static let control=Shortcut(code:UInt32(kVK_ANSI_S),modifiers:UInt32(controlKey|optionKey))
    static let allCases=[option,shift,control]
    static let symbols:[UInt32:String]=[
        0:"A",1:"S",2:"D",3:"F",4:"H",5:"G",6:"Z",7:"X",8:"C",9:"V",11:"B",
        12:"Q",13:"W",14:"E",15:"R",16:"Y",17:"T",18:"1",19:"2",20:"3",21:"4",22:"6",
        23:"5",24:"=",25:"9",26:"7",27:"−",28:"8",29:"0",30:"]",31:"O",32:"U",33:"[",
        34:"I",35:"P",37:"L",38:"J",39:"'",40:"K",41:";",43:",",44:"/",45:"N",46:"M",
        47:".",53:"Esc",123:"←",124:"→",125:"↓",126:"↑"
    ]
    static let flags:[(NSEvent.ModifierFlags,Int,String)]=[
        (.control,controlKey,"⌃"),(.option,optionKey,"⌥"),(.shift,shiftKey,"⇧"),(.command,cmdKey,"⌘")
    ]
    static func from(_ event:NSEvent)->Self {
        let mods=flags.reduce(0){event.modifierFlags.contains($1.0) ? $0 | $1.1:$0}
        return Self(code:UInt32(event.keyCode),modifiers:UInt32(mods))
    }
    var valid:Bool {
        let mask=UInt32(optionKey|controlKey|shiftKey|cmdKey)
        return Self.symbols[code] != nil && modifiers & ~mask == 0
            && modifiers & UInt32(optionKey|controlKey) != 0
            && !(code == UInt32(kVK_Escape) && modifiers == UInt32(cmdKey|optionKey))
    }
    var label:String {
        let mods=Self.flags.compactMap{modifiers & UInt32($0.1) != 0 ? $0.2:nil}.joined()
        let symbol=code==SwitchKey.plus.keyCode && modifiers & UInt32(shiftKey) != 0 ? "+" : Self.symbols[code] ?? "?"
        return mods+symbol
    }
    var rawValue:String {label}
}

enum KeyAction:String,CaseIterable,Identifiable {
    case capture,append,verify,cancel,focus,minus,plus,previous,next,answer,controls
    var id:String {rawValue}
    var title:String {
        switch self {
        case .capture:return "截图或发送暂存"
        case .append:return "加图"
        case .verify:return "Astra 验算"
        case .cancel:return "取消暂存或请求"
        case .focus:return "绑定当前窗口"
        case .minus:return "切换练习"
        case .plus:return "切换练习（备用）"
        case .previous:return "上一页"
        case .next:return "下一页"
        case .answer:return "显示或隐藏居中答案"
        case .controls:return "显示或隐藏居中控制条"
        }
    }
    var standard:Shortcut {
        let code:UInt32
        switch self {
        case .capture:return .option
        case .append:return .shift
        case .cancel:return Shortcut(code:UInt32(kVK_Escape),modifiers:UInt32(optionKey))
        case .verify:code=UInt32(kVK_ANSI_A)
        case .focus:code=UInt32(kVK_ANSI_B)
        case .minus:code=SwitchKey.minus.keyCode
        case .plus:code=SwitchKey.plus.keyCode
        case .previous:code=PageKey.previous.code
        case .next:code=PageKey.next.code
        case .answer:code=UInt32(kVK_ANSI_O)
        case .controls:code=UInt32(kVK_ANSI_P)
        }
        return Shortcut(code:code,modifiers:UInt32(optionKey|shiftKey))
    }
}

struct KeyBindings:Equatable,Codable {
    static let key="studio.shortcuts.v1"
    private var custom=[String:Shortcut]()
    subscript(_ action:KeyAction)->Shortcut {
        get {custom[action.rawValue] ?? action.standard}
        set {custom[action.rawValue] = newValue == action.standard ? nil:newValue}
    }
    func conflict(_ action:KeyAction,_ key:Shortcut)->KeyAction? {
        KeyAction.allCases.first{$0 != action && self[$0] == key}
    }
    static func load(_ settings:UserDefaults)->Self {
        guard let data=settings.data(forKey:key),
              var stored=try? JSONDecoder().decode(Self.self,from:data) else {return Self()}
        // Older versions allowed any existing action to use the new Astra combination.
        if stored.custom[KeyAction.verify.rawValue]==nil,stored.conflict(.verify,stored[.verify]) != nil {
            // The first supported physical key is A.
            for code in Shortcut.symbols.keys.sorted() {
                let fallback=Shortcut(code:code,modifiers:UInt32(controlKey|optionKey))
                if stored.conflict(.verify,fallback)==nil {stored[.verify]=fallback;break}
            }
        }
        guard KeyAction.allCases.allSatisfy({stored[$0].valid && stored.conflict($0,stored[$0]) == nil})
        else {return Self()}
        return stored
    }
    func save(_ settings:UserDefaults) {
        if custom.isEmpty {settings.removeObject(forKey:Self.key)}
        else if let data=try? JSONEncoder().encode(self) {settings.set(data,forKey:Self.key)}
    }
}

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
    var action:KeyAction {self == .previous ? .previous:.next}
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
        bind(shortcut,global:true,action)
    }
    func bindCancel(_ action:@escaping ()->Void) -> Bool {
        bind(KeyAction.cancel.standard,action)
    }
    func bindFocus(_ action:@escaping ()->Void) -> Bool {
        bind(KeyAction.focus.standard,action)
    }
    func bindPage(_ direction:PageKey,_ action:@escaping ()->Void) -> Bool {
        bind(direction.action.standard,action)
    }
    func bindSwitch(_ key:SwitchKey,global:Bool,_ action:@escaping ()->Void) -> Bool {
        bind((key == .minus ? KeyAction.minus:KeyAction.plus).standard,global:global,action)
    }
    func bind(_ shortcut:Shortcut,global:Bool,_ action:@escaping ()->Void) -> Bool {
        clear()
        guard shortcut.valid else {return false}
        if !global {
            onPress=action
            listenLocally(shortcut)
            return true
        }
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
        if RegisterEventHotKey(shortcut.code,shortcut.modifiers,id,GetApplicationEventTarget(),0,&key) != noErr {
            clear()
            return false
        }
        listenLocally(shortcut)
        return true
    }
    private func listenLocally(_ shortcut:Shortcut) {
        local=NSEvent.addLocalMonitorForEvents(matching:.keyDown){ [weak self] event in
            guard Shortcut.from(event)==shortcut else {return event}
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
