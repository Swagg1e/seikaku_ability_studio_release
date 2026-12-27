import Foundation

enum RecordMode:Int,CaseIterable {
    case off,results,images
    var title:String { ["不保存","仅分析记录","记录和题图"][rawValue] }
}

struct SessionTotals {
    let session=UUID()
    var strong=0,weak=0,review=0,pages=0,rechecks=0
    var seconds=0.0
    var total:Int {strong+weak+review}
    mutating func include(_ result:Reply) {
        pages+=1
        seconds+=result.seconds
        rechecks+=max(0,(result.attempts ?? 1)-1)
        for row in result.items {
            if row.review {review+=1}
            else if row.weak {weak+=1}
            else {strong+=1}
        }
    }
    func summary(_ mode:Exercise)->String {
        let labels=mode == .ability ? ("复算","推理"):("明确","推演")
        let mean=String(format:"%.1f",seconds/Double(max(1,pages)))
        return "本轮 \(total) 题次 · \(labels.0) \(strong) · \(labels.1) \(weak) · 核对 \(review) · 平均 \(mean) 秒/次 · 自动复核 \(rechecks) 次"
    }
}

// No configuration, identity, window title or credentials in the record.
struct PracticeRecord:Codable {
    let date:Date
    let session:UUID
    let exercise:String
    let event:String
    let capture:Int
    let model:String
    let seconds:Double
    let requests:Int
    let reused:Int
    let items:[Row]
    let image:String?
    var images:[String]?=nil
}

struct Journal {
    let directory:URL
    static let local=Journal(directory:FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        .appendingPathComponent("Seikaku Studio Release/Practice Records",isDirectory:true))
    private let fm=FileManager.default
    private func ensure(_ create:Bool) throws -> Bool {
        if !fm.fileExists(atPath:directory.path) {
            if !create {return false}
            try fm.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        }
        let info=try fm.attributesOfItem(atPath:directory.path)
        guard info[.type] as? FileAttributeType == .typeDirectory,
              info[.ownerAccountID] as? UInt32 == getuid(),
              info[.posixPermissions] as? Int == 0o700 else {throw Failure(error:"记录目录权限异常")}
        return true
    }
    func folder() throws -> URL {
        _=try ensure(true)
        return directory
    }
    private func files() throws -> [URL] {
        guard try ensure(false) else {return []}
        return try fm.contentsOfDirectory(at:directory,includingPropertiesForKeys:nil).filter { url in
            let base=url.deletingPathExtension().lastPathComponent
            guard ["png","json"].contains(url.pathExtension),base.hasPrefix("studio-"),
                  UUID(uuidString:String(base.dropFirst(7))) != nil else {return false}
            let info=try fm.attributesOfItem(atPath:url.path)
            return info[.type] as? FileAttributeType == .typeRegular && info[.ownerAccountID] as? UInt32 == getuid()
        }
    }
    func prune(days:Int,now:Date=Date(),all:Bool=false) throws {
        guard all || [7,30].contains(days) else {return}
        let cutoff=now.addingTimeInterval(-86400*Double(days))
        for file in try files() {
            let modified=try file.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate
            if all || (modified ?? .distantFuture) < cutoff {try fm.removeItem(at:file)}
        }
    }
    func records() throws -> [PracticeRecord] {
        let decoder=JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try files().filter{$0.pathExtension=="json"}.map {
            try decoder.decode(PracticeRecord.self,from:Data(contentsOf:$0))
        }.sorted{$0.date > $1.date}
    }
    static func encode<T:Encodable>(_ value:T) throws -> Data {
        let encoder=JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
        return try encoder.encode(value)
    }
    private func write(_ data:Data,_ name:String) throws {
        let url=directory.appendingPathComponent(name)
        try data.write(to:url,options:.withoutOverwriting)
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
    }
    func append(_ record:PracticeRecord,png:Data?,mode:RecordMode,group:[Data]?=nil) throws {
        guard mode != .off else {return}
        _=try ensure(true)
        let key="studio-"+UUID().uuidString
        let data:[Data] = mode == .images ? (group ?? png.map{[$0]} ?? []):[]
        let names=data.indices.map{ ($0==0 ? key:"studio-"+UUID().uuidString)+".png" }
        let entry=PracticeRecord(date:record.date,session:record.session,exercise:record.exercise,
            event:record.event,capture:record.capture,model:record.model,seconds:record.seconds,
            requests:record.requests,reused:record.reused,items:record.items,image:names.first,
            images:names.count>1 ? names:nil)
        let json=try Self.encode(entry)
        var written=[String]()
        do {
            for (bytes,name) in zip(data,names) {
                try write(bytes,name)
                written.append(name)
            }
            try write(json,key+".json")
        } catch {
            for name in written {try? fm.removeItem(at:directory.appendingPathComponent(name))}
            throw error
        }
    }
}
