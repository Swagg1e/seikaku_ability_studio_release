import AppKit
@main struct ShortcutCheck {
    @MainActor static func main() {
        _ = NSApplication.shared
        let a=CaptureKey(), b=CaptureKey()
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
