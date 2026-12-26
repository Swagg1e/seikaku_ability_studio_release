import Foundation
struct Question:Decodable,Identifiable {
 let id:String,n:Int,s:Int,a:String,b:String,w:[Int],weak:Bool
 func result(_ profile:[Int],_ labels:[String],_ intensity:Intensity = .natural)->(String,String) {
   let vals=w.map{profile[abs($0)-1]*($0<0 ? -1:1)}
   let total=vals.reduce(0,+)
   let info=w.map{ x in
     let side=s==2 ? (x>0 ? "正":"反") : (x>0 ? "B":"A")
     let v=profile[abs(x)-1]
     return side+" · "+labels[abs(x)-1]+" "+(v>0 ? "+":"")+String(v)
   }.joined(separator:"   /   ")
   if w.isEmpty {return ("—","题意不足，需本人判断")}
   if total==0 {return ("—",info+"  ·  无明显倾向")}
   let strong = !weak && abs(total)>=2 && (vals.count==1 || abs(total)>=3)
   let raw=total>0 ? (strong ? "④":"③"):(strong ? "①":"②")
   let display=weak ? raw : intensity.adjusted(raw,options:["①","②","③","④"])
   return (display,info+(weak ? "  ·  间接推测":""))
 }
}
struct Bank:Decodable {
 let labels:[String],questions:[Question]
 static func load() throws -> Bank {
  try JSONDecoder().decode(Bank.self,from:Data(contentsOf:Bundle.main.url(forResource:"bank",withExtension:"json")!))
 }
 func page(_ s:Int,_ n:Int)->[Question] {questions.filter{$0.s==s && $0.n>=n && $0.n<n+8}}
}
let names=["改善协作","ESTJ","ENTJ","ENFJ","ENTP"]
let profiles=[
[-1,2,1,1,1,1,1,0,-1,-1,2,1,1,-1,-1,1,1,-2,2,1,2,1,1,2,1,0,1],
[-1,0,1,2,2,2,2,-1,-1,-1,-1,2,1,-1,-2,1,1,0,2,2,1,0,2,-1,2,0,2],
[-1,1,1,1,0,2,2,-1,-1,-1,1,2,1,-2,-2,1,2,0,2,2,1,0,2,1,0,0,2],
[-2,1,1,1,1,1,1,1,0,0,1,1,2,0,1,-1,0,-1,-1,2,2,2,0,1,0,2,1],
[-2,2,1,-1,-1,1,2,0,0,0,2,1,2,-2,-1,2,1,0,2,1,1,0,1,2,-1,1,2]]
func norm(_ s:String)->String {
 String(s.precomposedStringWithCompatibilityMapping.unicodeScalars.filter{CharacterSet.letters.contains($0)})
}
func grams(_ s:String)->Set<String>{
 let a=Array(s); if a.count<2{return []}
 return Set((1..<a.count).map{String([a[$0-1],a[$0]])})
}
struct Index {
 let entries:[(Question,Set<String>,Set<String>)]
 init(_ b:Bank){entries=b.questions.map{($0,grams(norm($0.a)),grams(norm($0.b)))}}
 func find(_ text:String)->[Question] {
   let full=norm(text)
   let lines=text.components(separatedBy:.newlines).map(norm).filter{!$0.isEmpty}.map(grams)
   func good(_ raw:String,_ g:Set<String>)->Bool{
     if full.contains(norm(raw)) {return true}
     guard g.count>7 else{return false}
     return lines.contains{Double(g.intersection($0).count)/Double(g.count)>=0.79}
   }
   let strict=entries.filter{q,a,b in good(q.a,a) && (q.s==2 || good(q.b,b))}
   guard let first=strict.first?.0,strict.count>=3,strict.allSatisfy({$0.0.s==first.s && ($0.0.n-1)/8==(first.n-1)/8}) else{return strict.map{$0.0}}
   let all=grams(full)
   func overlap(_ g:Set<String>)->Double{Double(g.intersection(all).count)/Double(max(1,g.count))}
   return entries.compactMap{q,a,b in
      guard q.s==first.s && (q.n-1)/8==(first.n-1)/8 else{return nil}
      if strict.contains(where:{$0.0.id==q.id}) {return q}
      if q.s==2 {return overlap(a)>=0.75 ? q:nil}
      return (good(q.a,a) && overlap(b)>=0.55) || (good(q.b,b) && overlap(a)>=0.55) ? q:nil
   }
 }
}
