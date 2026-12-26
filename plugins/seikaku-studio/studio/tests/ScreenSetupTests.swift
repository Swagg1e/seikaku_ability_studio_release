// A disposable host with an artificial permission signal. No TCC changes,
// system settings, model connection, hotkey or external window capture.
import AppKit

@MainActor enum Live {
    static let root=Bundle.main.bundleURL.deletingLastPathComponent()
    static let store=ConfigurationStore(directory:root.appendingPathComponent("local"))
    static let flag=root.appendingPathComponent("granted")
    static var prompts=0
    static var settings=0
    static let setup=ScreenSetup(probe:{FileManager.default.fileExists(atPath:flag.path)},
                                 request:{prompts+=1;return false},openPrivacy:{settings+=1;return true})
    static func stateTests() {
        let suite="studio.setup."+UUID().uuidString
        let d=UserDefaults(suiteName:suite)!
        defer {d.removePersistentDomain(forName:suite)}
        var allowed=false
        func fresh()->ScreenSetup {
            ScreenSetup(defaults:d,probe:{allowed},request:{false},openPrivacy:{false})
        }
        let first=fresh()
        first.begin()
        precondition(first.presented && first.status=="setup")
        first.openSettings()
        precondition(first.step == .waiting && first.message != nil)
        first.finish()
        let second=fresh()
        second.begin()
        precondition(!second.presented && second.status=="picker")
        second.begin(manual:true)
        precondition(second.presented)
        allowed=true
        second.refresh()
        precondition(second.status=="granted")
        second.finish()
        let granted=fresh()
        granted.begin()
        precondition(!granted.presented && granted.status=="granted")
        allowed=false
        let revoked=fresh()
        revoked.begin()
        precondition(revoked.presented)
        revoked.prepareResume={.ability}
        revoked.rememberMode()
        precondition(fresh().takeResumeMode() == .ability && fresh().takeResumeMode()==nil)
        revoked.restartApp={revoked.restartFailed()}
        revoked.restart()
        precondition(!revoked.restarting && revoked.message != nil)
        revoked.restartApp=nil
        revoked.finish()
    }
    static func snapshot(_ ui:Studio,_ name:String) {
        let v=ui.window.contentView!
        v.layoutSubtreeIfNeeded()
        let bitmap=v.bitmapImageRepForCachingDisplay(in:v.bounds)!
        v.cacheDisplay(in:v.bounds,to:bitmap)
        try! bitmap.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent(name+".png"))
    }
    static func attach(_ ui:Studio) {
        if !FileManager.default.fileExists(atPath:flag.path) {return}
        DispatchQueue.main.asyncAfter(deadline:.now()+0.45) {
            precondition(setup.status=="granted" && !setup.presented && prompts==0 && settings==0)
            precondition(ui.model.hasPortrait && !ui.model.isAbility && !ui.model.showingSettings)
            precondition(ui.model.intensity == .vivid && !ui.model.active && ui.model.captured==0 && ui.model.submitted==0)
            precondition(setup.takeResumeMode()==nil)
            ui.showScreenSetup()
            precondition(setup.presented && setup.step == .granted)
            setup.finish()
            let text="PASS restarted pid \(getpid()), granted skips guide, confirmed persona restored, manual access available, no capture"
            try! text.write(to:root.appendingPathComponent("result"),atomically:true,encoding:.utf8)
            NSApp.terminate(nil)
        }
    }
    static func received(_ ui:Studio) {
        precondition(setup.presented && setup.status=="setup" && prompts==0 && settings==0)
        precondition(!ui.model.active && ui.model.captured==0 && ui.model.submitted==0)
        if ui.model.isAbility {return}
        stateTests()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds:450_000_000)
            snapshot(ui,"intro")
            setup.openSettings()
            setup.refresh(explicit:true)
            precondition(prompts==1 && settings==1 && setup.step == .waiting && setup.message != nil)
            setup.openSettings()
            precondition(prompts==1 && settings==2)
            try? await Task.sleep(nanoseconds:350_000_000)
            snapshot(ui,"authorization")
            try! String(getpid()).write(to:flag,atomically:true,encoding:.utf8)
            setup.restart()
        }
    }
}
