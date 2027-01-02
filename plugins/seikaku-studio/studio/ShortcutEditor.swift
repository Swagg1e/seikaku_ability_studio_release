import SwiftUI

struct ShortcutEditor:View {
    @ObservedObject var model:Practice
    @State private var recording:KeyAction?
    @State private var notice:String?
    private func stop() {
        model.recordingMonitor=nil
        recording=nil
    }
    private func begin(_ action:KeyAction) {
        let cancel=recording==action
        stop()
        notice=nil
        guard !cancel else {return}
        recording=action
        // Listen only to key-down events delivered to this app while the recorder is visible.
        model.recordingMonitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown) { event in
            guard model.showingPreferences,model.editingShortcuts,recording==action else {return event}
            if event.isARepeat {return nil}
            let key=Shortcut.from(event)
            if key.code==53 && key.modifiers==0 {stop();return nil}
            notice=model.assign(action,key)
            stop()
            return nil
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            Text("点击组合键后，按住 ⌥ 或 ⌃ 再按新键。可加按 ⇧ 或 ⌘，按 Esc 取消。")
                .fixedSize(horizontal:false,vertical:true)
            VStack(spacing:4) {
                ForEach(KeyAction.allCases) { action in
                    if action == .minus || action == .previous || action == .answer {Divider()}
                    let current=model.bindings[action]
                    HStack(spacing:8) {
                        Text(action.title)
                        if action == .verify {
                            Text("额外消耗订阅额度").font(.caption).foregroundStyle(.secondary)
                                .help(PracticeHelp.verify)
                        }
                        Spacer()
                        Button {begin(action)} label:{
                            Text(recording==action ? "按下新组合…":current.label)
                                .font(.system(size:13,weight:.medium)).frame(width:118)
                        }.tint(recording==action ? .teal:nil)
                            .accessibilityLabel(action.title+"，"+current.label)
                        Button {
                            stop()
                            notice=model.assign(action,action.standard)
                        } label:{Image(systemName:"arrow.counterclockwise").frame(width:16)}
                            .help("恢复默认 "+action.standard.label).disabled(current==action.standard)
                            .accessibilityLabel("恢复"+action.title+"的默认快捷键")
                    }.frame(height:27)
                }
            }.padding(14).background(.background,in:RoundedRectangle(cornerRadius:12))
            Text(notice ?? "本页打开时练习快捷键暂停。更改自动保存在本机，两种练习共用。")
                .font(.callout).foregroundStyle(notice == nil ? Color.secondary:Color.orange)
                .fixedSize(horizontal:false,vertical:true)
            HStack {
                Button("恢复默认") {stop();notice=nil;model.restoreKeys()}
                Spacer()
                Button("完成"){stop();model.showingPreferences=false}.keyboardShortcut(.defaultAction)
            }
        }
        .onDisappear {stop()}
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didResignActiveNotification)) { _ in stop() }
    }
}
