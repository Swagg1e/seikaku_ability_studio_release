import AppKit
import CryptoKit

struct Clip {
    let image:CGImage
    let key:String
    init(_ image:CGImage,inkOnly:Bool=false) {
        self.image=image
        // Ignore tiny background changes in the monochrome text of a validated
        // YES/NO tile. Other question types keep all color and scale information.
        let w=image.width, h=image.height
        guard let c=Raster.context(w,h),let base=c.data else {key=UUID().uuidString;return}
        c.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        var hash=SHA256()
        hash.update(data:Data("\(w)x\(h):\(inkOnly)".utf8))
        if inkOnly {
            let ptr=base.assumingMemoryBound(to:UInt8.self)
            var mask=Data(count:w*h)
            mask.withUnsafeMutableBytes { (mem:UnsafeMutableRawBufferPointer) in
                for i in 0..<(w*h) {mem[i]=ptr[4*i+1]<124 ? 1:0}
            }
            hash.update(data:mask)
        } else {
            hash.update(bufferPointer:UnsafeRawBufferPointer(start:base,count:4*w*h))
        }
        key=Data(hash.finalize()).base64EncodedString()
    }
}

struct Snapshot {
    let clips:[Clip]
    let grouped:Bool
    var reading:ReadingScan?=nil
    var keys:[String] {clips.map(\.key)}
    // Only the unrecognized tiles travel to the model. No HTML, scrolling or screen polling.
    func compose(_ missing:[Int]) throws -> CGImage {
        let images=missing.map{clips[$0].image}
        guard let first=images.first else {throw Failure(error:"没有完整题目，请滚动后重试")}
        if images.count==1 {return first}
        let height=images.reduce(0){$0+$1.height+14}-14
        let width=images.map(\.width).max()!
        guard let c=Raster.context(width,height) else {throw Failure(error:"无法处理截图")}
        c.setFillColor(gray:1,alpha:1);c.fill(CGRect(x:0,y:0,width:width,height:height))
        var y=height
        for image in images {
            y-=image.height
            c.draw(image,in:CGRect(x:0,y:y,width:image.width,height:image.height))
            y-=14
        }
        guard let result=c.makeImage() else {throw Failure(error:"无法生成题目裁图")}
        return result
    }

    static func extract(_ image:CGImage,chrome:Bool,ability:Bool=false,previous:ReadingScan?=nil,scanReading:Bool=true) throws -> Snapshot {
        guard image.width>80,image.height>80 else {throw Failure(error:"窗口图像无效，请重选窗口")}
        if !ability,let raster=Raster(image),let tiles=raster.pairs() {
            guard !tiles.isEmpty else {throw Failure(error:"请完整显示 A 到 D 后再截图")}
            return Snapshot(clips:tiles.map{Clip($0,inkOnly:true)},grouped:true)
        }
        // Other layouts keep headings and scale directions for the vision model.
        let trim=chrome ? min(image.height/6,Int((ability ? 40:86)*(image.width>1800 ? 2.0:1.0))) : 0
        guard let area=image.cropping(to:CGRect(x:0,y:trim,width:image.width,height:image.height-trim)) else {
            throw Failure(error:"请放大练习窗口")
        }
        if ability,scanReading,let (page,split)=Raster(area)?.readingPage(in:area),
           let scan=ReadingScan.read(page,split:split,previous:previous) {
            return Snapshot(clips:[Clip(page)],grouped:false,reading:scan)
        }
        return Snapshot(clips:[Clip(area)],grouped:false)
    }
}

// Locate the paired pink and yellow columns by color, then use the horizontal
// grid lines and the merged number cell to reject clipped rows on either edge.
private struct Raster {
    let ctx:CGContext
    let w:Int,h:Int
    let bytes:UnsafeMutablePointer<UInt8>
    static func context(_ w:Int,_ h:Int)->CGContext? {
        CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:4*w,
                  space:CGColorSpace(name:CGColorSpace.sRGB)!,
                  bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
    }
    init?(_ image:CGImage) {
        let w=image.width,h=image.height
        guard w>80,h>80,let c=Self.context(w,h),let memory=c.data else {return nil}
        c.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        self.w=w;self.h=h;ctx=c
        bytes=memory.assumingMemoryBound(to:UInt8.self)
    }
    @inline(__always) func band(_ x:Int,_ y:Int)->Int {
        let p=bytes+4*(w*y+x)
        let r=Int(p[0]),g=Int(p[1]),b=Int(p[2])
        if r>220 && r-g>30 && b-g>12 && b>182 && g>140 {return 1}
        if r>220 && g>226 && g-b>30 && b>126 && abs(g-r)<25 {return 2}
        return 0
    }
    func gray(_ x:Int,_ y:Int)->Bool {
        let p=bytes+4*(w*y+x)
        return p[0]>90 && p[0]<218 && abs(Int(p[0])-Int(p[1]))<12 && abs(Int(p[1])-Int(p[2]))<12
    }
    // Require a full-width turquoise header, two continuous margins and the
    // yellow answer area in the proportions of one complete reading page.
    // A color match alone never decides the task: check the actual labels too.
    func readingPage(in image:CGImage)->(CGImage,Int)? {
        guard w>=700,h>=535 else {return nil}
        func cyan(_ x:Int,_ y:Int)->Bool {
            let p=bytes+4*(y*w+x)
            return p[0]>=184 && p[0]<=226 && p[1]>=234 && p[2]>=235
        }
        func yellow(_ x:Int,_ y:Int)->Bool {
            let p=bytes+4*(y*w+x)
            return p[0]>=241 && p[1]>=241 && p[2]>=184 && p[2]<=226
        }
        for y in stride(from:0,to:h-530,by:3) where cyan(w/2,y) {
            var x0=w/2,x1=w/2
            while x0>0 && cyan(x0-1,y){x0-=1}
            while x1<w && cyan(x1,y){x1+=1}
            let width=x1-x0
            guard width>=690,width*5>=w*3 else {continue}
            var top=y
            while top>0 && cyan(w/2,top-1){top-=1}
            guard y-top<4 else {continue}
            let scale=Double(width)/800
            let end=top+Int(566*scale)
            guard end<=h else {return nil}
            for side in [x0+Int(9*scale),x1-Int(10*scale)] {
                guard stride(from:60,to:444,by:28).allSatisfy({cyan(side,top+Int(Double($0)*scale))}) else {return nil}
            }
            guard [460,498,545].allSatisfy({yellow(x1-Int(90*scale),top+Int(Double($0)*scale))}) else {return nil}
            guard let page=image.cropping(to:CGRect(x:x0,y:top,width:width,height:end-top)) else {return nil}
            // Gap between the article and the proposition. Four-choice
            // main-idea questions have no separate proposition box.
            let split=(312...407).first { line in
                let row=top+Int(Double(line)*scale)
                return (1...7).allSatisfy{cyan(x0+width*$0/8,row)}
            } ?? 448
            return (page,Int(Double(split)*scale))
        }
        return nil
    }
    func runs(_ values:[Int],threshold:Int)->[Range<Int>] {
        var ranges=[Range<Int>](),start=0
        for i in 0...values.count {
            if i<values.count && values[i]>=threshold {continue}
            if i>start {ranges.append(start..<i)}
            start=i+1
        }
        return ranges
    }
    func pairs()->[CGImage]? {
        var pink=[Int](repeating:0,count:w),yellow=pink
        for y in stride(from:0,to:h,by:4) {
            for x in 0..<w {
                switch band(x,y) {
                case 1:pink[x]+=1
                case 2:yellow[x]+=1
                default:break
                }
            }
        }
        let limit=max(9,(pink.max() ?? 0)/4)
        let lefts=runs(pink,threshold:limit),rights=runs(yellow,threshold:limit)
        guard let pair=lefts.compactMap({a->(Range<Int>,Range<Int>)? in
            guard a.count>=15,let b=rights.first(where:{$0.lowerBound>=a.upperBound && $0.lowerBound-a.upperBound<10 && abs($0.count-a.count)<a.count/4}) else{return nil}
            return (a,b)
        }).max(by:{$0.0.count<$1.0.count}) else {return nil}
        let (a,b)=pair, u=a.count
        var scores=[Int](repeating:0,count:h)
        for y in 0..<h {
            var red=0,yel=0
            for x in a where band(x,y)==1 {red+=1}
            for x in b where band(x,y)==2 {yel+=1}
            scores[y]=min(red,yel)
        }
        let rows=runs(scores,threshold:max(5,u/4)).filter{$0.count>=u/4}
        guard !rows.isEmpty else {return nil}
        var blocks=[[Range<Int>]]()
        for r in rows {
            if let last=blocks.last?.last,r.lowerBound-last.upperBound<=max(5,u/10) {
                blocks[blocks.count-1].append(r)
            } else {blocks.append([r])}
        }
        var rects=[CGRect]()
        for block in blocks where (4...5).contains(block.count) {
            let r=Array(block.suffix(4))
            let top=r[0].lowerBound-1,bottom=r[3].upperBound
            guard top>=0,bottom<h, r.allSatisfy({$0.count>u/3 && $0.count<u*2}) else {continue}
            // Both borders must reach through the text column. The number cell
            // must be merged across all four rows (a partial header never is).
            let x0=a.lowerBound-u*2, x1=b.upperBound+u*3
            guard x0>=0,x1<w, gray(x0,top),gray(x1,top),gray(x0,bottom),gray(x1,bottom),
                  (1...3).allSatisfy({!gray(x0,r[$0].lowerBound-1)}) else {continue}
            var lo=x0,hi=x1
            while lo>0 && gray(lo-1,bottom) {lo-=1}
            while hi+1<w && gray(hi+1,bottom) {hi+=1}
            guard lo>0,hi<w-1,hi-lo>u*8,hi-lo<u*14 else {continue}
            // Erase radio selections for privacy and for cache stability.
            for y in (top+1)..<bottom {
                for x in a.lowerBound..<b.upperBound {
                    let p=bytes+4*(y*w+x)
                    p[0]=255;p[1]=255;p[2]=255;p[3]=255
                }
            }
            rects.append(CGRect(x:lo,y:top,width:hi-lo+1,height:bottom-top+1))
        }
        // Finish masking before making one shared image, so successive edits
        // never copy a full Retina window for each individual question.
        guard !rects.isEmpty,let masked=ctx.makeImage() else {return []}
        return rects.compactMap{masked.cropping(to:$0)}
    }
}
