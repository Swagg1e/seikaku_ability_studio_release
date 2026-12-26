import Foundation

// Only the local plugin's one-time empty marker is passed to LaunchServices.
// Never interpret a general document, URL or command as a startup instruction.
struct LaunchRequest {
    private let directory:URL
    init?(_ marker:URL) {
        let fm=FileManager.default
        let dir=marker.deletingLastPathComponent().resolvingSymlinksInPath()
        let root=fm.temporaryDirectory.resolvingSymlinksInPath()
        guard marker.isFileURL,marker.lastPathComponent=="activate.seikakulaunch",
              dir.deletingLastPathComponent().path==root.path,
              dir.lastPathComponent.hasPrefix("seikaku-launch-"),
              let stat=try? fm.attributesOfItem(atPath:dir.path),
              stat[.ownerAccountID] as? UInt32 == getuid(),
              stat[.posixPermissions] as? Int == 0o700,
              !fm.fileExists(atPath:dir.appendingPathComponent("ready").path) else {return nil}
        for name in ["activate.seikakulaunch","profile"] {
            let path=dir.appendingPathComponent(name).path
            guard let info=try? fm.attributesOfItem(atPath:path),
                  info[.type] as? FileAttributeType == .typeRegular,
                  info[.ownerAccountID] as? UInt32 == getuid(),
                  info[.posixPermissions] as? Int == 0o600,
                  let size=info[.size] as? Int,
                  name=="profile" ? (1...65536).contains(size):size==0 else {return nil}
        }
        directory=dir
    }
    func read() throws -> Profile {
        let data=try Data(contentsOf:directory.appendingPathComponent("profile"))
        let profile=try JSONDecoder().decode(Profile.self,from:data)
        guard profile.ready else {throw Failure(error:"请在会话确认完整设置")}
        return profile
    }
    func accept(_ profile:Profile,screenAccess:String) {
        struct Response:Encodable {
            let context:Profile
            let screenAccess:String
        }
        try? JSONEncoder().encode(Response(context:profile,screenAccess:screenAccess))
            .write(to:directory.appendingPathComponent("ready"),options:.atomic)
    }
    func reject(_ message:String) {
        try? JSONEncoder().encode(["error":message]).write(to:directory.appendingPathComponent("ready"),options:.atomic)
    }
}
