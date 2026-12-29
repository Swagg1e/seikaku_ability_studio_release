import AppKit
import ScreenCaptureKit

// Resolve only on a binding gesture. Quartz provides stacking order, whereas
// ScreenCaptureKit provides the actual single-window filter, not a focus order.
struct FocusedWindow:Equatable {
    let pid:pid_t
    let id:CGWindowID

    static func external(pid:pid_t,bundle:String?)->Bool {
        pid>0 && pid != ProcessInfo.processInfo.processIdentifier &&
            (bundle == nil || bundle != Bundle.main.bundleIdentifier)
    }
    static func eligible(_ window:SCWindow)->Bool {
        guard let owner=window.owningApplication else {return false}
        return external(pid:owner.processID,bundle:owner.bundleIdentifier) &&
            window.isOnScreen && window.windowLayer==0 && window.frame.width>80 && window.frame.height>80
    }
    @MainActor private static func front() throws -> Self {
        guard let app=NSWorkspace.shared.frontmostApplication,
              external(pid:app.processIdentifier,bundle:app.bundleIdentifier)
        else {throw Failure(error:"请先切到练习窗口")}
        let list=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]]
        // Never skip an unsuitable front window to silently select one behind it.
        guard let first=list?.first(where:{
            $0[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier &&
            $0[kCGWindowLayer as String] as? Int == 0
        }),let id=first[kCGWindowNumber as String] as? CGWindowID else {
            throw Failure(error:"无法确定当前窗口，请手动选择")
        }
        return Self(pid:app.processIdentifier,id:id)
    }
    // Freeze the identity in the button/hotkey handler, before scheduling an
    // asynchronous catalog lookup. Never substitute a newly focused window.
    @MainActor static func current() throws ->Self {
        guard CGPreflightScreenCaptureAccess() else {throw Failure(error:"仅用系统选窗，请点「手动选窗」")}
        return try front()
    }
    @MainActor func resolve() async throws ->TargetWindow {
        guard let catalog=try? await SCShareableContent.excludingDesktopWindows(true,onScreenWindowsOnly:true),
              let window=catalog.windows.first(where:{$0.windowID==id}),
              window.owningApplication?.processID==pid,Self.eligible(window) else {
            throw Failure(error:"无法绑定当前窗口，请手动选择")
        }
        guard try Self.front()==self else {throw Failure(error:"前台窗口已变化，请重试")}
        return try TargetWindow(SCContentFilter(desktopIndependentWindow:window),source:window)
    }
}

struct TargetWindow {
    static func isChrome(_ window:SCWindow)->Bool {
        window.owningApplication?.bundleIdentifier.hasPrefix("com.google.Chrome")==true
    }
    static func label(_ window:SCWindow)->String {
        let name=[window.owningApplication?.applicationName,window.title].compactMap{$0}.filter{!$0.isEmpty}
        return name.isEmpty ? "窗口 #\(window.windowID)":name.joined(separator:" · ")
    }
    let name:String
    let chrome:Bool
    let windowID:CGWindowID?
    let initialBounds:CGRect?
    var currentBounds:CGRect? {
        guard let windowID,
              let list=CGWindowListCopyWindowInfo(.optionIncludingWindow,windowID) as? [[String:Any]],
              let rect=list.first?[kCGWindowBounds as String] as? NSDictionary else {return initialBounds}
        return CGRect(dictionaryRepresentation:rect) ?? initialBounds
    }
    let capture: () async throws -> CGImage
    init(name:String,chrome:Bool=false,windowID:CGWindowID?=nil,initialBounds:CGRect?=nil,capture:@escaping () async throws->CGImage) {
        self.initialBounds=initialBounds
        self.name=name; self.chrome=chrome; self.windowID=windowID; self.capture=capture
    }
    init(_ filter:SCContentFilter,source:SCWindow?=nil) throws {
        var name="已选单个窗口", chrome=false
        var selected=source
        if #available(macOS 15.2, *) {
            let windows=filter.includedWindows
            guard windows.count <= 1 else {throw Failure(error:"请选择一个独立练习窗口")}
            // The single-window picker can omit window metadata under limited access.
            selected=windows.first ?? source
        }
        if let window=selected {
            if let owner=window.owningApplication,
               !FocusedWindow.external(pid:owner.processID,bundle:owner.bundleIdentifier) {
                throw Failure(error:"请选择一个独立练习窗口")
            }
            name=Self.label(window)
            chrome=Self.isChrome(window)
        }
        self.init(name:name,chrome:chrome,windowID:selected?.windowID,initialBounds:selected?.frame){try await grab(filter)}
    }
}

final class PracticePicker:NSObject,SCContentSharingPickerObserver {
    private let picker=SCContentSharingPicker.shared
    private var done: ((TargetWindow?,String)->Void)?
    func pick(_ handler:@escaping (TargetWindow?,String)->Void) {
        done=handler
        var config=SCContentSharingPickerConfiguration()
        config.allowedPickerModes=[.singleWindow]
        if let bundle=Bundle.main.bundleIdentifier {config.excludedBundleIDs=[bundle]}
        config.allowsChangingSelectedContent=false
        picker.defaultConfiguration=config
        picker.add(self)
        picker.isActive=true
        picker.present()
    }
    func stop() {
        done=nil
        picker.remove(self)
        picker.isActive=false
    }
    private func finish(_ filter:SCContentFilter?,_ message:String) {
        guard let callback=done else {return}
        done=nil
        do {
            if let filter {callback(try TargetWindow(filter),"")}
            else {stop();callback(nil,message)}
        } catch {stop();callback(nil,error.localizedDescription)}
    }
    func contentSharingPicker(_ picker:SCContentSharingPicker,didCancelFor stream:SCStream?) {
        DispatchQueue.main.async { self.finish(nil,"已取消窗口选择") }
    }
    func contentSharingPickerStartDidFailWithError(_ error:Error) {
        DispatchQueue.main.async { self.finish(nil,"无法打开系统选择器，请重试") }
    }
    func contentSharingPicker(_ picker:SCContentSharingPicker,didUpdateWith filter:SCContentFilter,for stream:SCStream?) {
        DispatchQueue.main.async { self.finish(filter,"") }
    }
}

func grab(_ filter:SCContentFilter) async throws -> CGImage {
    let c=SCStreamConfiguration()
    let s=filter.contentRect.size
    guard s.width>80, s.height>80 else { throw Failure(error:"窗口不可用") }
    let scale=min(2.0, max(1.0,Double(filter.pointPixelScale)), 4200/max(s.width,s.height))
    c.width=Int(s.width*scale)
    c.height=Int(s.height*scale)
    c.showsCursor=false
    c.ignoreShadowsSingleWindow=true
    c.includeChildWindows=false
    return try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:c)
}
