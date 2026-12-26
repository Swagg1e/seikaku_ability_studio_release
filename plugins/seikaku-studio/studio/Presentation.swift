import AppKit

enum PanelMode:String,Codable,CaseIterable {
    case automatic,notch,floating
    var title:String {
        switch self {case .automatic:return "自动适配";case .notch:return "刘海模式";case .floating:return "独立浮窗"}
    }
}
enum PanelMonitor:String,Codable,CaseIterable {
    case source,builtin,primary
    var title:String {
        switch self {case .source:return "跟随练习窗口";case .builtin:return "Mac 内置屏幕";case .primary:return "主显示器"}
    }
}
enum Dwell:Int,Codable,CaseIterable {
    case short=3,brief=5,regular=8,long=15,always=0
    var title:String { self == .always ? "始终显示":"\(rawValue) 秒" }
}
struct PanelPreferences:Codable,Equatable {
    var mode=PanelMode.automatic
    var monitor=PanelMonitor.source
    var ability=Dwell.regular
    var personality=Dwell.always
    var animations=true
    static let key="studio.panel.v1"
    static func load(_ defaults:UserDefaults)->Self {
        guard let data=defaults.data(forKey:key),let p=try? JSONDecoder().decode(Self.self,from:data) else {return Self()}
        return p
    }
    func save(_ defaults:UserDefaults) {
        if let data=try? JSONEncoder().encode(self) {defaults.set(data,forKey:Self.key)}
    }
    subscript(_ exercise:Exercise)->Dwell {
        get {exercise == .ability ? ability:personality}
        set {if exercise == .ability {ability=newValue} else {personality=newValue}}
    }
    var motion:Bool {animations && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion}
}

// All layout coordinates below are in AppKit points. Only the selected window's
// bounds are queried. They are in Quartz coordinates, relative to the primary display.
struct PanelAnchor:Equatable {
    var center:CGFloat
    var top:CGFloat
    var attached:Bool
    var lip:CGFloat
    static func forScreen(_ screen:NSScreen,mode:PanelMode)->Self {
        let left=screen.auxiliaryTopLeftArea, right=screen.auxiliaryTopRightArea
        let hasCutout=screen.safeAreaInsets.top>0 && left != nil && right != nil
        let attach=mode == .notch || (mode == .automatic && hasCutout)
        let gap=hasCutout ? right!.minX-left!.maxX:146
        let mid=hasCutout ? (left!.maxX+right!.minX)/2:screen.frame.midX
        // A tiny lip touches the housing; controls always remain below the camera and menu.
        let safeTop=screen.frame.maxY-screen.safeAreaInsets.top
        return Self(center:attach ? mid:screen.visibleFrame.midX,
                    top:attach && hasCutout ? safeTop: min(safeTop,screen.visibleFrame.maxY)-(attach ? 0:4),
                    attached:attach,lip:min(max(110,gap-10),320))
    }
    static func sourceIndex(_ quartz:CGRect,frames:[CGRect])->Int? {
        guard let primary=frames.first,!quartz.isEmpty else {return nil}
        let cocoa=CGRect(x:quartz.minX,y:primary.maxY-quartz.maxY,width:quartz.width,height:quartz.height)
        let overlaps=frames.map { frame -> CGFloat in
            let r=cocoa.intersection(frame)
            return r.isNull ? 0:r.width*r.height
        }
        guard let best=overlaps.max(),best>0 else {return nil}
        return overlaps.firstIndex(of:best)
    }
    @MainActor static func resolve(_ monitor:PanelMonitor,target:TargetWindow?,fallback:NSScreen?)->NSScreen? {
        let screens=NSScreen.screens
        switch monitor {
        case .builtin:
            return screens.first { screen in
                guard let num=screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {return false}
                return CGDisplayIsBuiltin(num.uint32Value) != 0
            } ?? screens.first
        case .primary:return screens.first
        case .source:
            if let bounds=target?.currentBounds,let i=sourceIndex(bounds,frames:screens.map(\.frame)) {return screens[i]}
            return screens.first{$0 == fallback} ?? screens.first
        }
    }
}
