import SwiftUI

/// A display preference, applied to the original model choice on every render.
enum Intensity:String, Codable, CaseIterable, Identifiable {
    case gentle, natural, vivid
    var id: String { rawValue }
    var title:String {
        switch self {
        case .gentle: return "温和"
        case .natural: return "自然"
        case .vivid: return "鲜明"
        }
    }
    var note:String {
        switch self {
        case .gentle: return "向中间靠一档，不越过中点"
        case .natural: return "保留原始模拟强度"
        case .vivid: return "有倾向时选同侧端点，保留中立和待核对"
        }
    }
    func adjusted(_ choice:String, options:[String]) -> String {
        guard self != .natural, options.count>=4, !choice.isEmpty,
              Set(options).count==options.count, let index=options.firstIndex(of:choice) else {return choice}
        let end=options.count-1
        guard index*2 != end else {return choice}
        let left=index*2 < end
        if self == .vivid { return options[left ? 0 : end] }
        let next=left ? index+1 : index-1
        guard left ? next*2 < end : next*2 > end else {return choice}
        return options[next]
    }
}

struct IntensityControl:View {
    @Binding var value:Intensity
    var body:some View {
        HStack(spacing:10){
            Text("选项强度").font(.callout)
            Picker("选项强度",selection:$value) {
                ForEach(Intensity.allCases) { level in
                    Text(level.title).tag(level)
                }
            }.labelsHidden().pickerStyle(.segmented).frame(width:205)
            Spacer(minLength:0)
        }.help(value.note)
    }
}
