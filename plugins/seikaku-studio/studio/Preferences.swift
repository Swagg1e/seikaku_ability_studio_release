import SwiftUI

struct PreferencesSheet:View {
    @ObservedObject var model:Practice
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            HStack {
                Image(systemName:"macbook").font(.title2).foregroundStyle(.teal)
                Text("顶栏偏好设置").font(.title2.bold())
                Spacer()
            }
            VStack(alignment:.leading,spacing:12) {
                Picker("显示模式",selection:$model.panel.mode) {
                    ForEach(PanelMode.allCases,id:\.self){item in Text(item.title).tag(item)}
                }.pickerStyle(.segmented)
                Picker("显示位置",selection:$model.panel.monitor) {
                    ForEach(PanelMonitor.allCases,id:\.self){item in Text(item.title).tag(item)}
                }
                Text("自动适配会在带刘海的屏幕上贴合刘海，其他屏幕使用独立浮窗。跟随练习窗口只检查其位置，不会截图。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }.padding(16).background(.background,in:RoundedRectangle(cornerRadius:12))
            VStack(alignment:.leading,spacing:11) {
                Label("结果停留时间",systemImage:"timer").font(.headline)
                ForEach(Exercise.allCases,id:\.self){e in
                    Picker(e.title,selection:Binding(get:{model.panel[e]},set:{value in
                        model.panel[e]=value
                        if model.exercise==e {model.holdResults=false}
                    })) {
                        ForEach(Dwell.allCases,id:\.self){d in Text(d.title).tag(d)}
                    }
                }
                Text("悬停暂停计时，收起后移到顶栏可再次查看。锁形按钮保持本轮结果展开，图钉仅控制置顶。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Divider()
                Toggle("动画效果",isOn:$model.panel.animations).toggleStyle(.switch)
                if reduceMotion {Text("系统已开启减少动态效果。").font(.caption).foregroundStyle(.secondary)}
            }.padding(16).background(.background,in:RoundedRectangle(cornerRadius:12))
            HStack {
                Button("恢复默认"){model.panel=PanelPreferences();model.holdResults=false}
                Spacer()
                Button("完成"){model.showingPreferences=false}.keyboardShortcut(.defaultAction)
            }
        }.padding(22).frame(width:462)
            .onExitCommand {model.showingPreferences=false}
    }
}

struct QuotaFooter:View {
    @State private var showInfo=false
    var body:some View {
        HStack(alignment:.firstTextBaseline,spacing:7) {
            Text("分析、重试和验算会使用 Codex 额度。请确认余量，仅在允许辅助的练习中使用。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Spacer(minLength:0)
            Button {showInfo=true} label:{Image(systemName:"info.circle")}
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .accessibilityLabel("额度和隐私说明").help("额度和隐私说明")
                .popover(isPresented:$showInfo) {
                    VStack(alignment:.leading,spacing:10) {
                        Label("额度和隐私",systemImage:"info.circle").font(.headline)
                        Text("按快捷键或点截图才会读取选定窗口。部分言语题发送本机识别的题目文字，其他能力题和读图复核发送题图。性格练习发送题图、画像和本次参照。请避免显示无关内容。")
                        Text("等待 10 秒后可用原截图重试，会额外请求模型。取消不能退回已消耗的额度。自动模式可能用 Sol 再请求一次。Astra 独立验算使用上次题图，性格练习另附画像。")
                        Text("此处不查询账户余量。请遵守测评规则，自行核对、填写和提交。").foregroundStyle(.secondary)
                    }.fixedSize(horizontal:false,vertical:true).padding(18).frame(width:350)
                }
        }
    }
}
