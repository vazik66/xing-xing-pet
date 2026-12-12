import Foundation

enum RussianVoice:String, CaseIterable {
    case baya, xenia, kseniya, milena
    static let preferred:RussianVoice = .baya
    var name:String { rawValue.capitalized }
}

// Confined to a serial queue. Keep the weights warm across a conversation.
final class NeuralVoice {
    private static let home=FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Xing Xing/Speech-v1")
    private static let python=home.appendingPathComponent("venv/bin/python")
    private static let weights=home.appendingPathComponent("v5_6_ru.pt")
    static var installed:Bool {
        FileManager.default.isExecutableFile(atPath:python.path) &&
        FileManager.default.fileExists(atPath:weights.path)
    }
    private var worker:Process?
    private var input:FileHandle?
    private var output:FileHandle?
    private let queue=DispatchQueue(label:"Xing Xing · Silero",qos:.userInitiated)
    private var idle:DispatchWorkItem?
    private var listening=false
    private func close() {
        try? input?.close()
        if let worker,worker.isRunning { worker.terminate() }
        worker=nil; input=nil; output=nil
    }
    private func start(prime:Bool=false) throws {
        if worker?.isRunning != true {
            close()
            guard Self.installed,let script=Bundle.main.url(forResource:"speech",withExtension:"py") else {
                throw PetError("Silero · install-voice.sh")
            }
            let p=Process(), a=Pipe(), b=Pipe()
            p.executableURL=Self.python
            p.arguments=["-I","-B",script.path,Self.weights.path]
            if prime { p.arguments?.append("--warm") }
            p.qualityOfService = .userInitiated
            p.currentDirectoryURL=Self.home
            p.standardInput=a; p.standardOutput=b; p.standardError=FileHandle.nullDevice
            try p.run()
            worker=p; input=a.fileHandleForWriting; output=b.fileHandleForReading
        }
        scheduleUnload()
    }
    private func scheduleUnload() {
        idle?.cancel()
        idle=nil
        guard !listening,worker != nil else { return }
        let item=DispatchWorkItem { [weak self] in self?.close() }
        idle=item
        queue.asyncAfter(deadline:.now()+300,execute:item)
    }
    func warm() { queue.async { try? self.start(prime:true) } }
    func keepReady(_ enabled:Bool) {
        queue.async {
            self.listening=enabled
            self.scheduleUnload()
        }
    }
    func generate(_ text:String,voice:RussianVoice,completion:@escaping (Result<SpokenReply,Error>)->Void) {
        queue.async {
            do {
                try self.start()
                guard let input=self.input,let output=self.output else { throw PetError("Silero") }
                var request=try JSONSerialization.data(withJSONObject:["text":String(text.prefix(1800)),"voice":voice.rawValue])
                request.append(10)
                try input.write(contentsOf:request)
                func read(_ count:Int) throws -> Data {
                    var bytes=Data()
                    while bytes.count<count {
                        guard let chunk=try output.read(upToCount:count-bytes.count),!chunk.isEmpty else { throw PetError("Silero · EOF") }
                        bytes.append(chunk)
                    }
                    return bytes
                }
                let length=try read(4).withUnsafeBytes { Int(UInt32(littleEndian:$0.loadUnaligned(as:UInt32.self))) }
                guard (45...16000000).contains(length) else { throw PetError("Silero · WAV") }
                let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".wav")
                defer { try? FileManager.default.removeItem(at:url) }
                try read(length).write(to:url)
                completion(.success(try SpokenReply(file:url)))
            } catch {
                self.close()
                completion(.failure(error))
            }
        }
    }
}
