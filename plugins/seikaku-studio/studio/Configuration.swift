import Foundation

/// Only accepted Codex launches are written. Practice data never enters this type.
struct ConfigurationStore {
    let directory:URL
    static let local = ConfigurationStore(directory:FileManager.default.urls(for:.applicationSupportDirectory,
        in:.userDomainMask)[0].appendingPathComponent("Seikaku Studio Release/Codex Settings",isDirectory:true))
    private let fm=FileManager.default
    private func url(_ mode:Exercise)->URL {directory.appendingPathComponent(mode.rawValue+".json")}
    private func check(_ file:URL,_ type:FileAttributeType,_ rights:Int) throws {
        let info=try fm.attributesOfItem(atPath:file.path)
        guard info[.type] as? FileAttributeType==type,
              info[.ownerAccountID] as? UInt32==getuid(),
              info[.posixPermissions] as? Int==rights,
              type == .typeDirectory || (1...65536).contains(info[.size] as? Int ?? 0) else {
            throw Failure(error:"本机配置的类型、大小或访问权限异常")
        }
    }
    func save(_ value:Profile) throws {
        guard value.ready else {throw Failure(error:"仅保存已确认的 Codex 设置")}
        let bytes=try JSONEncoder().encode(value)
        guard bytes.count<=65536 else {throw Failure(error:"配置过大")}
        try fm.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try check(directory,.typeDirectory,0o700)
        let tmp=directory.appendingPathComponent(UUID().uuidString)
        defer {try? fm.removeItem(at:tmp)}
        guard fm.createFile(atPath:tmp.path,contents:bytes,attributes:[.posixPermissions:0o600]) else {
            throw Failure(error:"无法保存本机配置")
        }
        try check(tmp,.typeRegular,0o600)
        let dst=url(value.ability==true ? .ability:.personality)
        guard rename(tmp.path,dst.path)==0 else {throw Failure(error:"无法更新本机配置")}
    }
    func read(_ mode:Exercise) throws -> Profile? {
        guard fm.fileExists(atPath:directory.path) else {return nil}
        try check(directory,.typeDirectory,0o700)
        let file=url(mode)
        guard fm.fileExists(atPath:file.path) else {return nil}
        try check(file,.typeRegular,0o600)
        let p=try JSONDecoder().decode(Profile.self,from:Data(contentsOf:file))
        guard p.ready,(p.ability==true)==(mode == .ability) else {
            throw Failure(error:"已保存的配置无效，请回到会话重新发送")
        }
        return p
    }
    func forget(_ mode:Exercise) throws {
        try check(directory,.typeDirectory,0o700)
        let file=url(mode)
        guard unlink(file.path)==0 || errno==ENOENT else {throw Failure(error:"无法移除本机配置")}
    }
}
