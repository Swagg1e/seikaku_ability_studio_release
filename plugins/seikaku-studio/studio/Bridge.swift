import Foundation

enum PracticeModel: String, Codable, CaseIterable {
    case auto, terra, sol, astra
    var title: String { self == .auto ? "自动":rawValue.capitalized }
}
enum Exercise:String,CaseIterable {
    case personality, ability
    var title:String { self == .ability ? "能力练习":"性格练习" }
    var appName:String { self == .ability ? "Ability Studio":"Seikaku Studio" }
}
struct Profile: Codable, Equatable {
    var company: String
    var profile: String
    var intensity: Intensity? = nil
    var preferred: PracticeModel? = nil
    var portrait: [String:String]? = nil
    var confirmed: Bool? = nil
    var ability: Bool? = nil
    static let fields=["取舍顺序","执行习惯","判断方式","人际协作","压力应对","兴趣与变化","边界与例外"]
    var forAnalysis:Profile {Profile(company:company,profile:profile,portrait:portrait)}
    var ready:Bool {
        if ability==true {return confirmed==true && portrait==nil && profile.isEmpty && company.isEmpty && intensity==nil}
        guard preferred != .auto else {return false}
        guard !company.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,company.count<=80,
              !profile.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,profile.count<=1600 else {return false}
        guard confirmed==true,let portrait,Set(portrait.keys)==Set(Self.fields) else {return false}
        return portrait.values.allSatisfy{!$0.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && $0.count<=280}
    }
}
struct ReadingInput:Codable {
    let format:String
    let number:String
    let passage:String
    let statement:String
    let options:[String]
}
struct Prompt: Encodable {
    let context: Profile
    let png: Data
    let history: [String:String]
    let preferred: PracticeModel
    var tiles: Int = 0
    var ability=false
    var verify=false
    var reading:ReadingInput?=nil
    var retry=false
    private enum Key:String,CodingKey {case context,png,history,preferred,tiles,ability,verify,reading,retry}
    func encode(to encoder:Encoder) throws {
        var container=encoder.container(keyedBy:Key.self)
        try container.encode(png,forKey:.png)
        try container.encode(preferred,forKey:.preferred)
        if verify {try container.encode(true,forKey:.verify)}
        if ability {
            try container.encode(true,forKey:.ability)
            if let reading,!verify {
                try container.encode(reading,forKey:.reading)
                if retry && preferred == .auto {try container.encode(true,forKey:.retry)}
            }
        } else {
            try container.encode(context,forKey:.context)
            try container.encode(history,forKey:.history)
            try container.encode(tiles,forKey:.tiles)
        }
    }
}
struct Row: Codable {
    let id, cue, kind, axis: String
    let direction: Int
    var choice, least, reason: String
    var reference: String?
    var texts: [String]? = nil
    let options: [String]
    var review: Bool
    var basis: String? = nil
    var derived: Bool? = nil
    var modelChoice:String? = nil
    var topic:String? = nil
    var stem:String? = nil
    var offersCopy:Bool {topic != "词汇"}
    var label: String {
        topic ?? ["pair":"两端倾向", "rating":"符合度", "single":"单选", "most_least":"最像与最不像", "ranking":"排序","ability":"参考答案"][kind] ?? "待核对"
    }
    var summary: String {
        if review { return "请核对" }
        return least.isEmpty ? choice : "最像 \(choice)   最不像 \(least)"
    }
}
struct Reply: Codable {
    var items: [Row]
    let model, auth: String
    let turn: Int
    var seconds: Double
    var attempts:Int? = nil
    var topic:String? {
        let labels=Set(items.compactMap(\.topic))
        if labels.count>1 {return "混合题型"}
        return labels.first
    }
    var modelTitle: String { model.split(separator:"-").last.map { $0.capitalized } ?? model }
}
struct Failure: Decodable, LocalizedError {
    let error: String
    var errorDescription: String? { error }
}

// One request at a time. The same subprocess keeps a warm ephemeral thread.
protocol AnalysisPipe:AnyObject {
    func send(_ request:Prompt,completion:@escaping(Result<Reply,Error>)->Void)
    func stop()
    func warm()
}
final class Bridge:AnalysisPipe {
    private let queue = DispatchQueue(label: "studio.practice.pipe", qos: .userInitiated)
    private let worker = Process()
    private let input = Pipe(), output = Pipe()

    init() throws {
        worker.executableURL = URL(fileURLWithPath:"/usr/bin/python3")
        worker.arguments = ["-I", "-B", Bundle.main.url(forResource:"engine", withExtension:"py")!.path]
        worker.standardInput = input
        worker.standardOutput = output
        worker.standardError = FileHandle.nullDevice
        try worker.run()
    }
    func warm() {
        queue.async { [self] in
            try? input.fileHandleForWriting.write(contentsOf:Data("{\"warm\":true}\n".utf8))
        }
    }
    func stop() {
        if worker.isRunning { worker.terminate() }
    }
    deinit { stop() }

    func send(_ request: Prompt, completion: @escaping (Result<Reply,Error>) -> Void) {
        queue.async { [self] in
            let result = Result<Reply,Error> {
                var message = try JSONEncoder().encode(request)
                message.append(10)
                try input.fileHandleForWriting.write(contentsOf:message)
                var data = Data()
                while data.last != 10 {
                    let bytes = output.fileHandleForReading.availableData
                    guard !bytes.isEmpty, data.count < 1024*1024 else {
                        throw Failure(error:"本地分析进程已断开，请重试。")
                    }
                    data.append(bytes)
                }
                if let error = try? JSONDecoder().decode(Failure.self, from:data) { throw error }
                return try JSONDecoder().decode(Reply.self, from:data)
            }
            DispatchQueue.main.async { completion(result) }
        }
    }
}
