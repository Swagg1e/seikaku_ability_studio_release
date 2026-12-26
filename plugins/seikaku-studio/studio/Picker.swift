import AppKit
import ScreenCaptureKit

struct TargetWindow {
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
            guard window.owningApplication?.bundleIdentifier != Bundle.main.bundleIdentifier else {
                throw Failure(error:"请选择一个独立练习窗口")
            }
            let owner=window.owningApplication
            name=[owner?.applicationName,window.title].compactMap{$0}.filter{!$0.isEmpty}.joined(separator:" · ")
            chrome=owner?.bundleIdentifier.hasPrefix("com.google.Chrome")==true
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
