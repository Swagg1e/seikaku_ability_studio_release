import AppKit
import Vision

/// One in-memory page. Never cache a model decision as the meaning of a passage.
struct ReadingScan {
    let input:ReadingInput
    let articleKey:String
    let reused:Bool
    private struct Line {
        let text:String
        let x,y:CGFloat
        let confidence:Float
    }
    // Vision can be slow to initialize after an OS update. Allow only one
    // bounded local attempt, then keep the normal image route available.
    private static let available=DispatchSemaphore(value:1)
    private final class Request:@unchecked Sendable {
        let ready=DispatchSemaphore(value:0)
        var lines=[Line]()
    }
    // Warm Vision once on a synthetic line, never on the user's screen.
    private static let warmup:Void = {
        DispatchQueue.global(qos:.utility).async {
            let img=NSImage(size:NSSize(width:640,height:160))
            img.lockFocus()
            NSColor.white.setFill()
            NSRect(x:0,y:0,width:640,height:160).fill()
            ("本文を読んでください。問 1" as NSString).draw(at:NSPoint(x:24,y:55),
                withAttributes:[.font:NSFont.systemFont(ofSize:32),.foregroundColor:NSColor.black])
            img.unlockFocus()
            if let cg=img.cgImage(forProposedRect:nil,context:nil,hints:nil) {_=recognize(cg,timeout:40)}
        }
    }()
    static func prewarm() {_=warmup}
    private static func recognize(_ image:CGImage,timeout:Double=1.5)->[Line] {
        guard available.wait(timeout:.now()) == .success else {return []}
        let job=Request()
        DispatchQueue.global(qos:.userInitiated).async {
            defer {available.signal();job.ready.signal()}
            let r=VNRecognizeTextRequest()
            r.recognitionLanguages=["ja-JP","en-US"]
            r.recognitionLevel = .accurate
            r.usesLanguageCorrection=false
            do {try VNImageRequestHandler(cgImage:image,options:[:]).perform([r])}
            catch {return}
            let width=CGFloat(image.width),height=CGFloat(image.height)
            job.lines=(r.results ?? []).compactMap { obs in
                guard let c=obs.topCandidates(1).first else {return nil}
                return Line(text:c.string.trimmingCharacters(in:.whitespacesAndNewlines),
                            x:obs.boundingBox.minX*800,y:(1-obs.boundingBox.midY)*height*800/width,
                            confidence:c.confidence)
            }.sorted{$0.y<$1.y}
        }
        return job.ready.wait(timeout:.now()+timeout) == .success ? job.lines:[]
    }
    static func read(_ image:CGImage,split:Int,previous:ReadingScan?)->ReadingScan? {
        let w=image.width,h=image.height,scale=CGFloat(w)/800
        let offset=Int(46*scale)
        guard let article=image.cropping(to:CGRect(x:0,y:offset,width:w,height:split-offset)) else {return nil}
        let key=Clip(article).key
        let match=previous.flatMap{$0.articleKey==key ? $0.input:nil}
        var source=image
        if match != nil,let ctx=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:4*w,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) {
            ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
            ctx.setFillColor(gray:1,alpha:1)
            ctx.fill(CGRect(x:0,y:h-split,width:w,height:split-offset))
            source=ctx.makeImage() ?? image
        }
        let lines=recognize(source)
        let top=lines.filter{$0.y<23 && $0.x<160}.map(\.text).joined().precomposedStringWithCompatibilityMapping
        var number=top.filter(\.isNumber)
        if number.isEmpty,!lines.isEmpty,let header=image.cropping(to:CGRect(x:0,y:0,width:175*scale,height:23*scale)) {
            number=recognize(header).map(\.text).joined().precomposedStringWithCompatibilityMapping.filter(\.isNumber)
        }
        guard !number.isEmpty,number.count<=3,Int(number) != nil else {return nil}
        let prompt=lines.filter{$0.y>=23 && $0.y<46}.map(\.text).joined()
        let gap=CGFloat(split)/scale
        let body=lines.filter{$0.y>=46 && $0.y<gap}
        let passage=match?.passage ?? body.map(\.text).joined()
        let query=lines.filter{$0.y>=gap && $0.y<451}
        let statement=query.map(\.text).joined()
        let fragments=lines.filter{$0.y>=451 && $0.y<558 && $0.x<710}
        var bands=[[Line]]()
        for fragment in fragments {
            if let first=bands.last?.first,fragment.y-first.y<6 {bands[bands.count-1].append(fragment)}
            else {bands.append([fragment])}
        }
        let opts=bands.map { band -> Line in
            let parts=band.sorted{$0.x<$1.x}
            return Line(text:parts.map(\.text).joined(),x:parts[0].x,y:parts[0].y,confidence:parts.map(\.confidence).min() ?? 0)
        }
        guard (70...2800).contains(passage.count), (3...4).contains(opts.count),
              opts.allSatisfy({$0.x<42 && $0.text.count>5 && $0.confidence>=0.25}),
              body.allSatisfy({$0.confidence>=0.25}),query.allSatisfy({$0.confidence>=0.25}) else {return nil}
        let options=opts.map{$0.text.precomposedStringWithCompatibilityMapping}
        let format:String
        if options.count==3 && gap<420 && statement.count>=4 && prompt.contains("設問") {
            if options[0].contains("正し") && options[1].contains("間違") && options[2].contains("導") {
                format="gab"
            } else if options[0].contains("訴え") && options[1].contains("ではない") && options[2].contains("関係") {
                format="images"
            } else {return nil}
        } else if options.count==4 && gap>430 && statement.isEmpty && prompt.contains("筆者") && prompt.contains("近い") {
            format="main"
        } else {return nil}
        for (i,label) in ["A","B","C","D"].prefix(options.count).enumerated() {
            guard options[i].prefix(4).contains(label) else {return nil}
        }
        let cleaned=options.enumerated().map{ i,s -> String in
            let label=Character(["A","B","C","D"][i])
            return String(s.drop(while:{$0 != label}).dropFirst()).trimmingCharacters(in:.whitespaces)
        }
        return ReadingScan(input:ReadingInput(format:format,number:number,passage:passage,statement:statement,options:cleaned),
                           articleKey:key,reused:match != nil)
    }
}
