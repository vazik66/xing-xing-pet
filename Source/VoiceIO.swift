import AppKit
import AVFoundation

// The recognizer works on whole utterances. No audio leaves this process
// except through an anonymous pipe to the bundled offline decoder.
final class LocalRecognizer {
    private let resources: URL
    private var worker: Process?
    private var input: Pipe?, output: Pipe?
    init(_ resources: URL) { self.resources=resources }
    func close() {
        try? input?.fileHandleForWriting.close()
        if let worker, worker.isRunning { worker.terminate() }
        worker=nil; input=nil; output=nil
    }
    deinit { close() }
    func decode(_ samples: [Float]) throws -> String {
        guard !samples.isEmpty && samples.count<=480000 else { throw PetError("Invalid audio length") }
        if worker?.isRunning != true {
            close()
            let p=Process(), a=Pipe(), b=Pipe()
            p.executableURL=resources.deletingLastPathComponent().appendingPathComponent("MacOS/Recognize")
            p.arguments=[resources.appendingPathComponent("GigaAM").path]
            p.standardInput=a; p.standardOutput=b; p.standardError=FileHandle.nullDevice
            try p.run()
            worker=p; input=a; output=b
        }
        do {
            var n=UInt32(samples.count).littleEndian
            var data=Data(bytes:&n,count:4)
            samples.withUnsafeBytes { data.append(contentsOf:$0) }
            try input!.fileHandleForWriting.write(contentsOf:data)
            var reply=Data()
            while reply.count < 65536 {
                let part=output!.fileHandleForReading.availableData
                if part.isEmpty { break }
                reply.append(part)
                if reply.last==10 {
                    return String(decoding:reply,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
                }
            }
            throw PetError("GigaAM stopped. Try again.")
        } catch { close(); throw error }
    }
}

// A short pre-roll protects the first consonant. Require several loud frames
// before opening a segment and stop after a pause or the hard length limit.
struct PhraseDetector {
    private var frames=[Float]()
    private var onset=0, silence=0, speech=0
    private var floor:Float=0.0007
    private(set) var energy:Float=0
    var started: Bool { speech>0 }
    mutating func push(_ block: [Float]) -> [Float]? {
        guard !block.isEmpty else { return nil }
        let rms=sqrt(block.reduce(Float(0)) { $0+$1*$1 } / Float(block.count))
        energy=max(0,min(1,(20*log10(max(0.00001,rms))+53)/38))
        let voiced=rms>max(0.003,min(0.035,floor*3.1))
        frames.append(contentsOf:block)
        if !started {
            if !voiced { floor=floor*0.94+rms*0.06 }
            onset=voiced ? onset+block.count : max(0,onset-block.count)
            if frames.count>6400 { frames.removeFirst(frames.count-6400) }
            if onset>=960 { speech=onset }
        } else {
            if voiced { speech+=block.count; silence=0 } else { silence+=block.count }
            if silence>11520 || frames.count>=16000*24 { return finish() }
        }
        return nil
    }
    mutating func finish() -> [Float]? {
        let result=speech>=2880 ? frames : nil
        self=PhraseDetector()
        return result
    }
}

enum CallName {
    // Match only the beginning of a locally decoded phrase, before any text
    // can be added to history or sent to the conversation provider.
    static func remainder(_ text: String) -> String? {
        let prefix=#"(?i)^[\s\p{P}]*(?:(?:эй|hey)[\s\p{P}]+)?(?:(?:синь?|синг|сим|шинь?|ксинг|чинь?)[\s\p{P}]*(?:синь?|синг|сим|шинь?|ксинг|чинь?)|xing[\s\p{P}]*xing)(?![\p{L}\p{N}])[\s\p{P}]*"#
        guard let match=text.range(of:prefix,options:.regularExpression) else { return nil }
        return String(text[match.upperBound...])
    }
}

final class SpeechConverter {
    private let format:AVAudioFormat
    private let mono:AVAudioFormat
    private let converter:AVAudioConverter
    init(_ format:AVAudioFormat) throws {
        guard format.channelCount>0, format.sampleRate>0,
              let mono=AVAudioFormat(standardFormatWithSampleRate:16000,channels:1),
              let converter=AVAudioConverter(from:format,to:mono) else { throw PetError("No audio input") }
        self.format=format
        self.mono=mono
        self.converter=converter
    }
    func convert(_ buffer:AVAudioPCMBuffer) -> [Float]? {
        let size=AVAudioFrameCount(ceil(Double(buffer.frameLength)*16000/format.sampleRate)+32)
        guard let dest=AVAudioPCMBuffer(pcmFormat:mono,frameCapacity:size) else { return nil }
        var consumed=false
        let result=converter.convert(to:dest,error:nil) { _,state in
            if consumed { state.pointee = .noDataNow; return nil }
            consumed=true; state.pointee = .haveData; return buffer
        }
        guard result != .error, let pcm=dest.floatChannelData, dest.frameLength>0 else { return nil }
        return Array(UnsafeBufferPointer(start:pcm[0],count:Int(dest.frameLength)))
    }
}

final class VoiceInput {
    private let engine=AVAudioEngine()
    private let decoder: LocalRecognizer
    private let work=DispatchQueue(label:"Xing Xing · GigaAM",qos:.userInitiated)
    private var detector=PhraseDetector()
    private var ticket=0
    private var timeout: DispatchWorkItem?
    private var installed=false
    private var passive=false
    private var pending=0
    private(set) var listening=false
    var hasSpeech:Bool { detector.started }
    var meter:Float? { installed && !passive && listening ? detector.energy:nil }
    var phrase: ((String)->Void)?
    var failure: ((String)->Void)?
    var activity: (()->Void)?
    init(resources: URL) { decoder=LocalRecognizer(resources) }

    func stop(release: Bool=false) {
        ticket+=1
        listening=false
        pending=0
        passive=false
        timeout?.cancel(); timeout=nil
        if installed {
            engine.stop()
            engine.inputNode.removeTap(onBus:0)
            installed=false
        }
        detector=PhraseDetector()
        if release { work.async { [decoder] in decoder.close() } }
    }
    func releaseWhenIdle() {
        let id=ticket
        DispatchQueue.main.asyncAfter(deadline:.now()+60) { [weak self] in
            guard let self, self.ticket==id, !self.listening else { return }
            self.stop(release:true)
        }
    }
    func start(wake: Bool, silence:Double=26) {
        stop()
        let id=ticket
        listening=true
        passive=wake
        AVCaptureDevice.requestAccess(for:.audio) { [weak self] ok in
            DispatchQueue.main.async {
                guard let self, id==self.ticket else { return }
                guard ok else { self.stop(); self.failure?("permission"); return }
                do { try self.capture(id, wake:wake, silence:silence) }
                catch { self.stop(); self.failure?("input") }
            }
        }
    }
    private func capture(_ id: Int,wake: Bool,silence:Double) throws {
        let node=engine.inputNode, format=node.outputFormat(forBus:0)
        let converter=try SpeechConverter(format)
        node.installTap(onBus:0,bufferSize:1024,format:format) { [weak self] buffer,_ in
            guard let samples=converter.convert(buffer) else { return }
            DispatchQueue.main.async {
                guard let self,id==self.ticket else { return }
                if let clip=self.detector.push(samples) { self.recognize(clip) }
            }
        }
        installed=true
        try engine.start()
        if !wake { armTimeout(silence) }
    }
    private func armTimeout(_ seconds:Double) {
        let id=ticket
        let item=DispatchWorkItem { [weak self] in
            guard let self,id==self.ticket else { return }
            // The timeout is for the start of speech. Once speech begins,
            // let the normal pause detector and segment cap finish it.
            if self.detector.started { self.armTimeout(0.5) }
            else { self.finish() }
        }
        timeout=item
        DispatchQueue.main.asyncAfter(deadline:.now()+seconds,execute:item)
    }
    // Keep the tap and pre-roll across the pause after a standalone name.
    func followUp(_ seconds:Double=10) {
        passive=false
        armTimeout(seconds)
    }
    func finish() {
        if let clip=detector.finish() { recognize(clip) }
        else { stop(); phrase?("") }
    }
    private func recognize(_ clip: [Float]) {
        // Keep listening while the wake filter runs. Bound queued audio
        // when decoding falls behind on a busy machine.
        if passive {
            guard pending<2 else { return }
        } else {
            stop()
            activity?()
        }
        pending+=1
        let id=ticket
        work.async { [weak self,decoder] in
            let result=Result { try decoder.decode(clip) }
            DispatchQueue.main.async {
                guard let self,id==self.ticket else { return }
                self.pending-=1
                switch result {
                case let .success(text):
                    if !self.passive && self.listening { self.stop() }
                    self.phrase?(text)
                case .failure: self.failure?("decoder")
                }
            }
        }
    }
}

// Match the jaw to the playback clock. Short windows retain the pauses
// between syllables even when the desktop timer skips a frame.
struct SpokenReply {
    let audio: Data
    private let levels:[Float]
    private let step:Double
    init(file:URL) throws {
        audio=try Data(contentsOf:file)
        let source=try AVAudioFile(forReading:file)
        let format=source.processingFormat
        let capacity=AVAudioFrameCount(format.sampleRate*0.03)
        step=Double(capacity)/format.sampleRate
        guard let frame=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:capacity),
              let samples=frame.floatChannelData else { throw PetError("Invalid voice format") }
        var values=[Float]()
        while source.framePosition<source.length {
            try source.read(into:frame,frameCount:capacity)
            let n=Int(frame.frameLength)
            if n==0 { break }
            let energy=UnsafeBufferPointer(start:samples[0],count:n).reduce(Float(0)) { $0+$1*$1 }
            let db=10*log10(max(1e-8,energy/Float(n)))
            values.append(max(0,min(1,(db+42)/29)))
        }
        levels=values
    }
    func level(at time:TimeInterval)->Float {
        let i=Int(time/step)
        return levels.indices.contains(i) ? levels[i]:0
    }
}

final class VoiceOutput: NSObject, AVAudioPlayerDelegate {
    private let neural=NeuralVoice()
    func warm() { neural.warm() }
    func keepReady(_ enabled:Bool) { neural.keepReady(enabled) }
    private var reply:SpokenReply?
    private var player:AVAudioPlayer?
    private var next:(audio:AVAudioPlayer,reply:SpokenReply)?
    private var remaining=ArraySlice<String>()
    private var rendering=false
    private var voice=RussianVoice.preferred
    private var russian=false
    private var process:Process?
    private var generation=0
    var done: ((Bool)->Void)?
    var amplitude: Float {
        // The scheduled clip can already be audible by the time the
        // preceding player's finish callback reaches the main thread.
        if let next,next.audio.isPlaying,next.audio.currentTime>0 {
            return next.reply.level(at:next.audio.currentTime)
        }
        guard let player,player.isPlaying else { return 0 }
        return reply?.level(at:player.currentTime) ?? 0
    }
    func stop() {
        generation+=1
        if let process,process.isRunning { process.terminate() }
        process=nil
        remaining=[]
        rendering=false
        next?.audio.stop(); next=nil
        player?.stop(); player=nil; reply=nil
    }

    // Start with a short, natural phrase. Larger subsequent chunks preserve
    // prosody. Split at whitespace only, so decimals and identifiers survive.
    static func phrases(_ text:String)->[String] {
        var rest=text.prefix(1800).drop(while:{$0.isWhitespace})
        var result=[String]()
        while !rest.isEmpty {
            let first=result.isEmpty
            let limit=first ? 86:240
            let window=rest.prefix(limit)
            var sentence:String.Index?, clause:String.Index?, word:String.Index?
            for i in window.indices where rest[i].isWhitespace && i>rest.startIndex {
                let part=rest[..<i]
                guard let last=part.last,!last.isWhitespace else {continue}
                word=i
                guard part.count>=10 else {continue}
                if "!?…".contains(last) || rest[i].isNewline ||
                    (last=="." && part.dropLast().suffix(2).allSatisfy({!$0.isWhitespace})) {
                    sentence=i
                    if first {break}
                } else if ",:;".contains(last) && part.count>=22 {
                    clause=i
                }
            }
            let cut:String.Index
            if window.endIndex==rest.endIndex {
                // Keep short replies and the final phrase intact.
                cut=first && rest.count>54 ? (sentence ?? clause ?? rest.endIndex):rest.endIndex
            } else {
                cut=sentence ?? clause ?? word ?? rest.dropFirst(limit).firstIndex(where:{$0.isWhitespace}) ?? rest.endIndex
            }
            let chunk=rest[..<cut].trimmingCharacters(in:.whitespacesAndNewlines)
            if chunk.contains(where:{$0.isLetter || $0.isNumber}) {result.append(chunk)}
            rest=rest[cut...].drop(while:{$0.isWhitespace})
        }
        return result
    }
    static func synthesize(_ text: String, process: Process,russian:Bool) throws -> SpokenReply {
        // Use stdin so that dictated text is never an option or a shell command.
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".aiff")
        defer { try? FileManager.default.removeItem(at:url) }
        let pipe=Pipe()
        process.executableURL=URL(fileURLWithPath:"/usr/bin/say")
        process.arguments=["-v",russian ? "Milena":"Samantha","-o",url.path]
        process.standardInput=pipe; process.standardError=FileHandle.nullDevice
        try process.run()
        let safe=String(text.prefix(1800)).replacingOccurrences(of:"[[",with:" ").replacingOccurrences(of:"*",with:"")
        try pipe.fileHandleForWriting.write(contentsOf:Data((safe+"\n").utf8))
        try pipe.fileHandleForWriting.close()
        process.waitUntilExit()
        guard process.terminationStatus==0 else { throw PetError("Speech synthesis failed") }
        return try SpokenReply(file:url)
    }
    func speak(_ text:String,voice:RussianVoice) {
        stop()
        self.voice=voice
        russian=text.range(of:"[А-Яа-яЁё]",options:.regularExpression) != nil
        remaining=Self.phrases(text)[...]
        fill()
    }

    // At most one phrase ahead. The device clock schedules the handoff so
    // animation, the microphone and the completion handler see one utterance.
    private func fill() {
        guard next==nil,!rendering else {return}
        guard let text=remaining.popFirst() else {
            if player==nil {done?(true)}
            return
        }
        rendering=true
        let id=generation
        let accept:(Result<SpokenReply,Error>)->Void = { [weak self] result in
            DispatchQueue.main.async { [weak self] in
                guard let self,self.generation==id else {return}
                self.rendering=false
                self.process=nil
                do {
                    let track=try result.get()
                    let sound=try AVAudioPlayer(data:track.audio)
                    sound.delegate=self
                    if let current=self.player {
                        sound.prepareToPlay()
                        let left=current.isPlaying ? current.duration-current.currentTime:0
                        let ok=left>0.04 ? sound.play(atTime:sound.deviceCurrentTime+left):sound.play()
                        guard ok else {throw PetError("Audio queue")}
                        self.next=(sound,track)
                    } else {
                        guard sound.play() else {throw PetError("Audio playback")}
                        self.reply=track
                        self.player=sound
                        self.fill()
                    }
                } catch { self.fail() }
            }
        }
        if voice != .milena && russian {
            neural.generate(text,voice:voice,completion:accept)
        } else {
            let task=Process(), language=russian
            process=task
            DispatchQueue.global(qos:.userInitiated).async {
                accept(Result { try Self.synthesize(text,process:task,russian:language) })
            }
        }
    }
    private func fail() {
        stop()
        done?(false)
    }
    func audioPlayerDidFinishPlaying(_ player:AVAudioPlayer,successfully flag:Bool) {
        guard self.player===player else {
            if player===next?.audio {fail()}
            return
        }
        guard flag else { fail(); return }
        self.player=next?.audio
        reply=next?.reply
        next=nil
        fill()
    }
    func audioPlayerDecodeErrorDidOccur(_ player:AVAudioPlayer,error:Error?) {
        if player===self.player || player===next?.audio {fail()}
    }
}
