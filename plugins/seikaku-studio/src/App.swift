import Foundation
let bank=try! Bank.load()
func arg(_ i:Int)->String {CommandLine.arguments.indices.contains(i) ? CommandLine.arguments[i]:""}
@main struct OfflineBank {
    static func main() {
        if arg(1)=="--test" {tests(); return}
        guard arg(1)=="--lookup",let p=names.firstIndex(of:arg(2)),let group=Int(arg(3)),
              let start=Int(arg(4)), (1...3).contains(group), (1...bank.questions.filter{$0.s==group}.count).contains(start)
              else {exit(2)}
        for q in bank.page(group,start) {
            let r=q.result(profiles[p],bank.labels)
            print(q.id,r.0,r.1)
        }
    }
}
