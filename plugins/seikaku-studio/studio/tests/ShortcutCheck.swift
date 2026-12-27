import AppKit
@main struct ShortcutCheck {
    @MainActor static func main() {
        _ = NSApplication.shared
        let a=CaptureKey(), b=CaptureKey()
        let cancel=CaptureKey()
        precondition(a.bind(.option,{}) && b.bind(.shift,{}) && cancel.bindCancel({}))
        let occupied=CaptureKey()
        precondition(!occupied.bindCancel({}))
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
