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
enum PanelEdge:CaseIterable {
    case top,bottom,center
    var title:String {
        switch self {case .top:return "顶部居中";case .bottom:return "底部居中";case .center:return "屏幕居中"}
    }
    static let centerKey="studio.center.enabled"
}

// Keep the existing panel and screen preferences independently decodable.
struct CenterStyle:Codable,Equatable {
    static let key="studio.center.style.v1"
    var size:CGFloat=26
    var red:CGFloat=0.04
    var green:CGFloat=0.12
    var blue:CGFloat=0.17
    var opacity:CGFloat=0.95
    var glass:CGFloat=0.16
    var color:NSColor {
        get {NSColor(srgbRed:red,green:green,blue:blue,alpha:1)}
        set {
            guard let c=newValue.usingColorSpace(.sRGB) else {return}
            red=c.redComponent;green=c.greenComponent;blue=c.blueComponent
        }
    }
    static func load(_ settings:UserDefaults)->Self {
        guard let data=settings.data(forKey:key),
              let value=try? JSONDecoder().decode(Self.self,from:data),
              (14...44).contains(value.size),(0.2...1).contains(value.opacity),(0...1).contains(value.glass),
              [value.red,value.green,value.blue].allSatisfy({(0...1).contains($0)}) else {return Self()}
        return value
    }
    func save(_ settings:UserDefaults) {
        if let data=try? JSONEncoder().encode(self) {settings.set(data,forKey:Self.key)}
    }
}

// A connected display is a session selection, never part of the saved monitor preference.
enum PanelScreen:Hashable {
    case standard(PanelMonitor), external(CGDirectDisplayID)
}

struct DisplayInfo:Equatable {
    let id:CGDirectDisplayID
    let name:String
    let builtin:Bool
    let mirrored:Bool

    static func number(_ screen:NSScreen)->CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
    @MainActor static func connected()->[Self] {
        NSScreen.screens.compactMap { screen in
            guard let id=number(screen) else {return nil}
            return Self(id:id,name:screen.localizedName,builtin:CGDisplayIsBuiltin(id) != 0,
                        mirrored:CGDisplayIsInMirrorSet(id) != 0)
        }
    }
}

struct ScreenOption:Equatable,Identifiable {
    let id:PanelScreen
    let title:String
    static func options(_ displays:[DisplayInfo])->[Self] {
        var result=PanelMonitor.allCases.map {Self(id:.standard($0),title:$0.title)}
        let external=displays.filter{!$0.builtin && !$0.mirrored}.sorted{$0.id<$1.id}
        var numbers=[String:Int]()
        for screen in external {
            let number=numbers[screen.name,default:0]+1
            numbers[screen.name]=number
            let duplicate=external.contains{$0.id != screen.id && $0.name==screen.name}
            let suffix=duplicate ? " · \(number)":""
            result.append(Self(id:.external(screen.id),title:"外接显示器（\(screen.name)\(suffix)）"))
        }
        return result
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
    var edgeY:CGFloat
    var edge:PanelEdge
    var attached:Bool
    var lip:CGFloat
    func rect(_ size:NSSize)->NSRect {
        let y=edge == .center ? (edgeY-size.height/2).rounded():edgeY.rounded(.up)-(edge == .top ? size.height:0)
        return NSRect(x:(center-size.width/2).rounded(),y:y,width:size.width,height:size.height)
    }
    static func bottom(frame:CGRect,visible:CGRect)->Self {
        Self(center:frame.midX,edgeY:max(frame.minY,visible.minY)+4,edge:.bottom,attached:false,lip:0)
    }
    static func forScreen(_ screen:NSScreen,mode:PanelMode,edge:PanelEdge = .top)->Self {
        if edge == .center {
            return Self(center:screen.frame.midX,edgeY:screen.frame.midY,edge:.center,attached:false,lip:0)
        }
        if edge == .bottom {return bottom(frame:screen.frame,visible:screen.visibleFrame)}
        let left=screen.auxiliaryTopLeftArea, right=screen.auxiliaryTopRightArea
        let hasCutout=screen.safeAreaInsets.top>0 && left != nil && right != nil
        let attach=mode == .notch || (mode == .automatic && hasCutout)
        let gap=hasCutout ? right!.minX-left!.maxX:146
        let mid=hasCutout ? (left!.maxX+right!.minX)/2:screen.frame.midX
        // A tiny lip touches the housing; controls always remain below the camera and menu.
        let safeTop=screen.frame.maxY-screen.safeAreaInsets.top
        return Self(center:attach ? mid:screen.visibleFrame.midX,
                    edgeY:attach && hasCutout ? safeTop: min(safeTop,screen.visibleFrame.maxY)-(attach ? 0:4),
                    edge:.top,attached:attach,lip:min(max(110,gap-10),320))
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
    @MainActor static func resolve(_ monitor:PanelMonitor,target:TargetWindow?,fallback:NSScreen?,
                                   external:CGDirectDisplayID? = nil)->NSScreen? {
        let screens=NSScreen.screens
        if let external,let current=screens.first(where:{DisplayInfo.number($0)==external}) {return current}
        switch monitor {
        case .builtin:
            return screens.first { screen in
                guard let id=DisplayInfo.number(screen) else {return false}
                return CGDisplayIsBuiltin(id) != 0
            } ?? screens.first
        case .primary:return screens.first
        case .source:
            if let bounds=target?.currentBounds,let i=sourceIndex(bounds,frames:screens.map(\.frame)) {return screens[i]}
            return screens.first{$0 == fallback} ?? screens.first
        }
    }
}
