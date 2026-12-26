import AppKit
import Vision

import ImageIO
func recognize(_ image:CGImage) throws -> String {
 // Short Japanese phrases can disappear in one OCR pass. Combine observed
 // lines without relaxing the matching thresholds or inferring missing IDs.
 let native=(try? vision(image)) ?? ""
 guard let path=["/opt/homebrew/bin/tesseract","/usr/local/bin/tesseract"].first(where:{FileManager.default.isExecutableFile(atPath:$0)}) else {
    if !native.isEmpty {return native}
    throw CocoaError(.executableNotLoadable)
 }
 do {
     let second=try tesseract(image,path:path)
     return [native,second].filter{!$0.isEmpty}.joined(separator:"\n")
 } catch {
     if !native.isEmpty {return native}
     throw error
 }
}
private func tesseract(_ image:CGImage,path:String) throws -> String {
 let data=NSMutableData()
 let dest=CGImageDestinationCreateWithData(data,"public.png" as CFString,1,nil)!
 CGImageDestinationAddImage(dest,image,nil)
 guard CGImageDestinationFinalize(dest) else {throw CocoaError(.fileWriteUnknown)}
 let p=Process(),input=Pipe(),output=Pipe()
 p.executableURL=URL(fileURLWithPath:path)
 p.arguments=["stdin","stdout","-l","jpn","--psm","11"]
 p.standardInput=input;p.standardOutput=output;p.standardError=FileHandle.nullDevice
 let png=data as Data;try p.run()
 DispatchQueue.global().async {
   try? input.fileHandleForWriting.write(contentsOf:png)
   try? input.fileHandleForWriting.close()
 }
 let out=output.fileHandleForReading.readDataToEndOfFile()
 p.waitUntilExit()
 guard p.terminationStatus==0 else {throw CocoaError(.executableRuntimeMismatch)}
 return String(decoding:out,as:UTF8.self)
}
func vision(_ image:CGImage) throws -> String {
 let r=VNRecognizeTextRequest()

 r.recognitionLevel = .accurate
 r.recognitionLanguages=["ja-JP","en-US"]
 r.usesLanguageCorrection=false
 try VNImageRequestHandler(cgImage:image,options:[:]).perform([r])
 return (r.results ?? []).compactMap{$0.topCandidates(1).first?.string}.joined(separator:"\n")
}
