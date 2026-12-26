import CoreGraphics
import CoreText
import Foundation
func tests(){
 let index=Index(bank)
 var total=0
 for s in 1...3 {
  for n in stride(from:1,through:bank.questions.filter{$0.s==s}.count,by:8){
   let page=bank.page(s,n)
   let text=page.map{$0.a+" "+$0.b}.joined(separator:"\n")
   let found=index.find(text)
   if found.map({$0.id}) != page.map({$0.id}) {print("mismatch",s,n,found.map{$0.id})}
   for q in page {for p in profiles {_ = q.result(p,bank.labels)}}
   total += page.count
  }
 }
 print("checked",total)
 for s in 1...3{
  for n in stride(from:1,through:arg(2)=="full" ? bank.questions.filter{$0.s==s}.count:1,by:8){
  let p=bank.page(s,n)
  let ctx=CGContext(data:nil,width:2220,height:830,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
  ctx.setFillColor(gray:1,alpha:1);ctx.fill(CGRect(x:0,y:0,width:2220,height:830))
  let font=CTFontCreateWithName("HiraginoSans-W3" as CFString,27,nil)
  for q in p{
   for (x,str) in [(40,String(q.n)+"   "+q.a),(1170,q.b)]{
    let t=NSAttributedString(string:str,attributes:[NSAttributedString.Key(kCTFontAttributeName as String):font])
    ctx.textPosition=CGPoint(x:x,y:810-(q.n-n+1)*95)
    CTLineDraw(CTLineCreateWithAttributedString(t),ctx)
   }
  }
  do{let t=try recognize(ctx.makeImage()!)
  let found=index.find(t).map{$0.id};let ids=p.map{$0.id};print("OCR",s,n,found.count,"miss",ids.filter{!found.contains($0)},"extra",found.filter{!ids.contains($0)})}catch{print(error)}
  }
 }
}
