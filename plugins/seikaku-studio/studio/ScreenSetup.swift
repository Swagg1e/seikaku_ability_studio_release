import AppKit
import SwiftUI

/// Only the host app checks its own permission. No capture or model call here.
@MainActor final class ScreenSetup:ObservableObject {
    enum Step { case intro, waiting, granted }
    @Published private(set) var step:Step = .intro
    @Published private(set) var presented=false
    @Published private(set) var message:String?
    @Published private(set) var restarting=false
    private let defaults:UserDefaults
    private let probe:()->Bool
    private let request:()->Bool
    private let openPrivacy:()->Bool
    private let pickerKey="studio.useSystemPicker"
    private let resumeKey="studio.screenSetup.resume"
    var restartApp:(()->Void)?
    var prepareResume:(()->Exercise?)?

    init(defaults:UserDefaults = .standard,probe:@escaping ()->Bool = CGPreflightScreenCaptureAccess,
         request:@escaping ()->Bool = CGRequestScreenCaptureAccess,
         openPrivacy:@escaping ()->Bool = {
             NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
         }) {
        self.defaults=defaults
        self.probe=probe
        self.request=request
        self.openPrivacy=openPrivacy
    }
    var status:String {
        if step == .granted {return "granted"}
        return presented ? "setup":"picker"
    }
    func begin(manual:Bool=false) {
        message=nil
        step=probe() ? .granted:.intro
        if step == .granted {defaults.removeObject(forKey:pickerKey)}
        presented=manual || (step != .granted && !defaults.bool(forKey:pickerKey))
    }
    func refresh(explicit:Bool=false) {
        guard presented,!restarting else {return}
        if probe() {
            step = .granted
            defaults.removeObject(forKey:pickerKey)
            message=nil
        } else {
            if step == .granted {step = .intro}
            if explicit {message="尚未检测到授权。如果已打开开关，请重启 Studio。"}
        }
    }
    func openSettings() {
        guard presented,!restarting else {return}
        // macOS can offer to quit and reopen the app in System Settings.
        rememberMode()
        let first=step == .intro
        step = .waiting
        message=nil
        if first && request() {
            refresh()
            if step == .granted {return}
        }
        if !openPrivacy() {message="请从苹果菜单手动打开「系统设置」，按上方路径找到 Studio。"}
    }
    func finish() {
        guard !restarting else {return}
        if step != .granted {defaults.set(true,forKey:pickerKey)}
        defaults.removeObject(forKey:resumeKey)
        presented=false
    }
    // Only a mode and short expiry are persisted. The profile must already be
    // present in the normal protected store and match the foreground exercise.
    func rememberMode() {
        defaults.removeObject(forKey:resumeKey)
        if let mode=prepareResume?() {
            defaults.set([mode.rawValue:Date().addingTimeInterval(600)],forKey:resumeKey)
        }
    }
    func takeResumeMode()->Exercise? {
        defer {defaults.removeObject(forKey:resumeKey)}
        guard let pending=defaults.dictionary(forKey:resumeKey),pending.count==1,
              let (mode,value)=pending.first,let date=value as? Date,
              (0...600).contains(date.timeIntervalSinceNow) else {return nil}
        return Exercise(rawValue:mode)
    }
    func restart() {
        guard presented,!restarting,let restartApp else {return}
        restarting=true
        rememberMode()
        restartApp()
    }
    func restartFailed() {
        restarting=false
        message="未能自动重启。请按 ⌘Q 退出，再从 Codex 或启动脚本打开 Studio。"
    }
}

struct StudioRoot:View {
    @ObservedObject var setup:ScreenSetup
    let model:Practice
    var body:some View {
        if setup.presented {ScreenSetupView(setup:setup,model:model)}
        else {Panel(model:model)}
    }
}

struct ScreenSetupView:View {
    @ObservedObject var setup:ScreenSetup
    @ObservedObject var model:Practice
    private var granted:Bool {setup.step == .granted}
    private var waiting:Bool {setup.step == .waiting}
    private let tint=Color(red:0.02,green:0.47,blue:0.46)
    private func instruction(_ number:Int,_ title:String,_ detail:String)->some View {
        HStack(alignment:.top,spacing:12) {
            Text(String(number)).font(.headline.monospacedDigit()).foregroundStyle(.teal)
                .frame(width:26,height:26).background(.teal.opacity(0.12),in:Circle())
            VStack(alignment:.leading,spacing:4) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:12) {
                Image(nsImage:StudioIcon.book).resizable().scaledToFit().frame(width:52,height:52)
                    .accessibilityHidden(true)
                VStack(alignment:.leading,spacing:4) {
                    Text("Seikaku Studio").font(.title2.bold())
                    Text("性格练习与能力练习共用此设置").foregroundStyle(.secondary)
                }
                Spacer()
                Label(granted ? "已授权":(waiting ? "等待确认":"未授权"),
                      systemImage:granted ? "checkmark.circle.fill":"lock.shield")
                    .font(.callout.weight(.medium)).foregroundStyle(granted ? Color.teal:Color.secondary)
            }
            Text(granted ? "可以选择练习窗口了":"设置屏幕录制权限")
                .font(.system(size:24,weight:.semibold,design:.rounded))
            Text("授权后可以直接从列表选择 Chrome 窗口。Studio 只在你点「截图」「加图」或按对应的截图快捷键时读取选定窗口，不持续录屏，也不录音。")
                .fixedSize(horizontal:false,vertical:true)
            VStack(alignment:.leading,spacing:14) {
                instruction(1,"打开系统设置","进入「隐私与安全」中的「录屏与系统录音」。")
                Divider()
                instruction(2,"开启 Seikaku Studio","能力练习也使用这个名称。若列表里没有它，可点「＋」添加应用。")
                Button("在访达中显示应用") {
                    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                }.buttonStyle(.link).padding(.leading,38)
                Divider()
                instruction(3,"返回 Studio","按系统提示退出并重新打开，或在此重启。重启后会再次检查权限。")
            }.padding(18).frame(maxWidth:.infinity,alignment:.leading)
                .background(.background,in:RoundedRectangle(cornerRadius:14))
            Text("分析时会将题图或识别文字发送给 ChatGPT，性格练习另附画像和本轮参照。也可以跳过授权，每次通过系统选择器选窗。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if !model.rememberSettings || model.configNote != nil {
                Text("当前配置未保存。重启后可能需要从 Codex 会话重新发送。").font(.callout).foregroundStyle(.orange)
            }
            if let message=setup.message {Text(message).font(.callout).foregroundStyle(.orange)}
            Spacer(minLength:0)
            HStack {
                if !granted {
                    Button("仅用系统选窗"){setup.finish()}
                        .help("记住这个选择。以后可从菜单栏小书的「屏幕录制权限」重新设置。")
                }
                Spacer()
                if !granted {
                    Button("重新检测"){setup.refresh(explicit:true)}
                    if waiting {Button("打开系统设置"){setup.openSettings()}}
                }
                Button(granted ? "继续练习":(waiting ? "授权后重启 Studio":"前往授权")) {
                    if granted {setup.finish()}
                    else if waiting {setup.restart()}
                    else {setup.openSettings()}
                }.buttonStyle(.borderedProminent).tint(tint).controlSize(.large)
                if granted {Button("重启 Studio"){setup.restart()}}
            }.disabled(setup.restarting)
        }.padding(26).frame(minWidth:560,minHeight:578)
            .background(Color(nsColor:.windowBackgroundColor))
    }
}
