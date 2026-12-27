import AppKit
import Vision

// On-demand fallback for charts. Work exclusively with the already captured
// problem, never the current foreground window or the contents of the clipboard.
enum QuestionStem {
    struct Line {
        let text:String
        let x,y,height:CGFloat
    }

    static func scan(_ image:CGImage)->[Line] {
        let request=VNRecognizeTextRequest()
        request.recognitionLanguages=["ja-JP","en-US"]
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection=false
        do {try VNImageRequestHandler(cgImage:image,options:[:]).perform([request])}
        catch {return []}
        return (request.results ?? []).compactMap { obs in
            guard let text=obs.topCandidates(1).first?.string, !text.isEmpty else {return nil}
            let box=obs.boundingBox
            return Line(text:text,x:box.minX,y:1-box.midY,height:box.height)
        }.sorted{$0.y<$1.y}
    }
    private static func clean(_ raw:String)->String {
        // Japanese printed variants and common OCR spacing. Keep names, values
        // and punctuation inside the statement intact.
        var s=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        s=s.replacingOccurrences(of:"讓",with:"譲")
        s=s.replacingOccurrences(of:#"^((?:下|次|以下|右|左)?(?:の)?(?:表|図表|図|グラフ)[0-9０-９]*は)、"#,
                                 with:"$1",options:.regularExpression)
        if let range=s.range(of:#"[0-9]+(?=問に)"#,options:.regularExpression),
           let full=String(s[range]).applyingTransform(.fullwidthToHalfwidth,reverse:true) {
            s.replaceSubrange(range,with:full)
        }
        return s
    }
    private static func safe(_ s:String)->Bool {
        guard (5...440).contains(s.count),s.range(of:#"[ぁ-ゖァ-ヺ一-龯]"#,options:.regularExpression) != nil else {return false}
        return s.range(of:#"(?i)(://|/users/|www\.|@|\.html|[?&]\w+=|回答欄|解答欄|経過時間)"#,options:.regularExpression)==nil
    }
    static func text(_ lines:[Line],id:String,multiple:Bool)->String? {
        // Detect the common description before the numeric grid, even when
        // the instruction wraps onto a second line.
        let heading=#"^(?:下|次|以下|右|左|上|この|別掲|次に示す)?(?:の)?(?:表|図表|図|グラフ|資料|データ)[0-9０-９①-⑤]*[はにをで、]"#
        let ending=#"(?:答えなさい|答えよ|答えてください|選びなさい|選べ)[。．]?"#
        for (i,start) in lines.enumerated() where start.x<0.50 && safe(start.text) &&
                start.text.range(of:heading,options:.regularExpression) != nil {
            var block=start.text,prev=start
            for next in lines.dropFirst(i+1).prefix(4) {
                if block.range(of:ending,options:.regularExpression) != nil {break}
                guard next.y-prev.y <= max(0.015,2.15*max(prev.height,next.height)),
                      abs(next.x-start.x)<0.13,safe(next.text) else {break}
                if block.hasSuffix("。") && next.text.range(of:#"^(以下|次|下|これ|この|問|設問)"#,options:.regularExpression)==nil {break}
                block+=next.text;prev=next
            }
            if let end=block.range(of:ending,options:.regularExpression) {
                block=String(block[..<end.upperBound])
                if block.hasSuffix("。") || block.hasSuffix("．") {block.removeLast()}
            } else if !block.hasSuffix("。") {continue}
            if safe(block) {return clean(block)}
        }
        // A sheet without a common caption must match its own question number.
        if let number=Int(id) {
            let pattern="^(?:問(?:題)?\\s*|Q\\s*|【|\\[)?\(number)(?![0-9])(?:[\\.、\\]】 ]*)"
            for line in lines where line.x<0.42 {
                let s=line.text.precomposedStringWithCompatibilityMapping
                guard let prefix=s.range(of:pattern,options:.regularExpression) else {continue}
                let rest=String(s[prefix.upperBound...])
                if safe(rest) && rest.count>=10 && rest.range(of:#"(?:[。？?]|[なさ]い|せよ|どれか|求めよ)$"#,options:.regularExpression) != nil {
                    return clean(rest)
                }
            }
        }
        if !multiple,let line=lines.first(where:{$0.x<0.43 && safe($0.text) && $0.text.count>=14 &&
            $0.text.range(of:#"(?:いくらか|いくつか|いくらですか|どれか|求めよ|何人か|何円か|何%か)[。？?]?$"#,options:.regularExpression) != nil}) {
            return clean(line.text)
        }
        return nil
    }
}

@MainActor
extension Practice {
    func copyStem(_ row:Row,to board:NSPasteboard = .general) {
        guard active,row.offersCopy,reply?.items.contains(where:{$0.id==row.id})==true,let image=preview else {return}
        copyTask?.cancel()
        let revision=board.changeCount
        copyHint="正在提取题干…"
        let multiple=(reply?.items.count ?? 1)>1
        copyTask=Task { @MainActor [weak self] in
            guard !Task.isCancelled,let self else {return}
            var stem=row.kind=="ability" ? row.stem:row.cue
            if stem==nil && self.sentFrames.count<=1 && (row.topic==nil || ["数字填空","组合选择"].contains(row.topic ?? "")) {
                if self.stemLines==nil,let cg=image.cgImage(forProposedRect:nil,context:nil,hints:nil) {
                    let lines=await Task.detached(priority:.userInitiated){QuestionStem.scan(cg)}.value
                    guard !Task.isCancelled,self.preview===image else {return}
                    self.stemLines=lines
                }
                stem=QuestionStem.text(self.stemLines ?? [],id:row.id,multiple:multiple)
            }
            guard !Task.isCancelled,self.preview===image else {return}
            if let text=stem?.trimmingCharacters(in:.whitespacesAndNewlines),!text.isEmpty,board.changeCount==revision {
                board.clearContents()
                self.copyHint=board.setString(text,forType:.string) ? "已复制题干":"复制失败"
            } else {
                self.copyHint=board.changeCount==revision ? "未识别到题干":"剪切板已变化"
            }
            try? await Task.sleep(nanoseconds:1_800_000_000)
            if !Task.isCancelled {self.copyHint=nil}
        }
    }
}
