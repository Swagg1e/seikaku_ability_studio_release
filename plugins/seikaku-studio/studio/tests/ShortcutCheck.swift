import AppKit
@main struct ShortcutCheck {
    @MainActor static func main() {
        _ = NSApplication.shared
        let a=CaptureKey(), b=CaptureKey()
        let cancel=CaptureKey()
        precondition(a.bind(.option,{}) && b.bind(.shift,{}) && cancel.bindCancel({}))
        let occupied=CaptureKey()
        precondition(!occupied.bindCancel({}))
        precondition(SwitchKey.minus.code(jis:false)==27 && SwitchKey.minus.code(jis:true)==27)
        precondition(SwitchKey.plus.code(jis:false)==24 && SwitchKey.plus.code(jis:true)==41)
        let minus=CaptureKey(),plus=CaptureKey()
        precondition(minus.bindSwitch(.minus,global:true,{}))
        precondition(plus.bindSwitch(.plus,global:true,{}))
        let verify=CaptureKey()
        precondition(verify.bind(KeyAction.verify.standard,{}) && !occupied.bind(KeyAction.verify.standard,{}))
        verify.clear()
        precondition(occupied.bind(KeyAction.verify.standard,{}))
        occupied.clear()
        print("PASS ⌥⇧A coexists with practice shortcuts, rejects duplicates and releases")
        let focus=CaptureKey()
        precondition(focus.bindFocus({}) && !occupied.bindFocus({}))
        focus.clear()
        precondition(occupied.bindFocus({}))
        occupied.clear()
        print("PASS ⌥⇧B coexists with capture, batch, cancel and switch keys, detects conflicts and releases")
        for key in SwitchKey.allCases {
            precondition(!occupied.bindSwitch(key,global:true,{}))
            (key == .minus ? minus:plus).clear()
            precondition(occupied.bindSwitch(key,global:true,{}))
            occupied.clear()
        }
        print("PASS ⌥⇧− and ⌥⇧+ coexist with capture, append and cancel, refuse duplicates and release")
        a.clear();b.clear();cancel.clear()
        precondition(occupied.bindCancel({}))
        occupied.clear()
        print("PASS simultaneous ⌥S, ⌥⇧S, ⌥Esc, cancel conflict and release")
        for shortcut in Shortcut.allCases {
            guard a.bind(shortcut,{}) else { print("OCCUPIED",shortcut.rawValue);continue }
            let conflict=b.bind(shortcut,{})
            if conflict {b.clear()}
            a.clear()
            precondition(b.bind(shortcut,{}))
            b.clear()
            print("PASS",shortcut.rawValue,"registered, duplicate rejected",!conflict,"released and re-registered")
        }
    }
}
