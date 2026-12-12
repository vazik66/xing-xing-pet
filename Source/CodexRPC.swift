import Foundation

// All request IDs, completions and notifications are handled on the main queue.
// The blocking pipe operations never run there.
final class CodexRPC {
    typealias JSON=[String:Any]
    private let process=Process(), input=Pipe(), output=Pipe()
    private let writer=DispatchQueue(label:"Xing Xing · Codex stdin")
    private var next=0
    private var pending=[Int:(Result<JSON,Error>)->Void]()
    private var closed=false
    var notification:((String,JSON)->Void)?
    var disconnected:(()->Void)?
    var tool:((JSON,@escaping (String,Bool)->Void)->Void)?
    private(set) var shared=false

    static var home:URL {
        if let dir=ProcessInfo.processInfo.environment["CODEX_HOME"],!dir.isEmpty { return URL(fileURLWithPath:dir) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
    }
    static var daemon: (URL,String)? {
        let path=home.appendingPathComponent("app-server-control/app-server-control.sock").path
        let paths=["/opt/homebrew/bin/websocat","/usr/local/bin/websocat"]
        guard FileManager.default.fileExists(atPath:path),
              let program=paths.first(where:FileManager.default.isExecutableFile(atPath:)) else { return nil }
        return (URL(fileURLWithPath:program),path)
    }

    func open(cwd:URL,proxy:URL?,shell:Bool=false,shared:Bool=false) throws {
        if shared {
            // The local daemon speaks WebSocket over a Unix socket, not JSONL.
            guard let (program,path)=Self.daemon else { throw PetError("Codex · daemon offline") }
            self.shared=true
            process.executableURL=program
            process.arguments=["-tE","-B","67108864","-","ws-c:unix:"+path]
        } else {
            try CodexJob.configure(process,directory:cwd,proxy:proxy)
            var args=["app-server","--stdio","--disable","apps","--disable","plugins","--disable","hooks",
                      "-c","web_search=\"disabled\"","-c","mcp_servers={}"]
            if !shell { args+=["--disable","shell_tool","--disable","unified_exec"] }
            process.arguments=args
        }
        process.standardInput=input; process.standardOutput=output; process.standardError=FileHandle.nullDevice
        try process.run()
        let stream=output.fileHandleForReading
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            var buffer=Data()
            while true {
                let part=stream.availableData
                if part.isEmpty { break }
                buffer.append(part)
                if buffer.count>64*1024*1024 { break }
                while let end=buffer.firstIndex(of:10) {
                    let line=buffer[..<end]
                    buffer.removeSubrange(...end)
                    guard let event=(try? JSONSerialization.jsonObject(with:line)) as? JSON else { continue }
                    DispatchQueue.main.async { [weak self] in self?.receive(event) }
                }
            }
            DispatchQueue.main.async { [weak self] in self?.lost() }
        }
    }
    @MainActor func initialize(experimental:Bool=false) async throws {
        var params:JSON=["clientInfo":["name":"xing_xing","version":"2.4"]]
        if experimental { params["capabilities"]=["experimentalApi":true] }
        _=try await call("initialize",params,timeout:shared ? 4:15)
        write(["method":"initialized","params":JSON()])
    }
    @MainActor func call(_ method:String,_ params:JSON,timeout:Double=30) async throws -> JSON {
        try Task.checkCancellation()
        guard !closed else { throw PetError("Codex · disconnected") }
        next+=1
        let id=next
        return try await withCheckedThrowingContinuation { continuation in
            pending[id]={ continuation.resume(with:$0) }
            DispatchQueue.main.asyncAfter(deadline:.now()+timeout) { [weak self] in
                self?.pending.removeValue(forKey:id)?(.failure(PetError("Codex · "+method+" · timeout")))
            }
            write(["id":id,"method":method,"params":params])
        }
    }
    private func write(_ data:JSON) {
        guard !closed,var packet=try? JSONSerialization.data(withJSONObject:data) else { return }
        packet.append(10)
        let bytes=packet, handle=input.fileHandleForWriting
        writer.async { [weak self] in
            do { try handle.write(contentsOf:bytes) }
            catch { DispatchQueue.main.async { [weak self] in self?.lost() } }
        }
    }
    private func receive(_ event:JSON) {
        guard !closed else { return }
        if let method=event["method"] as? String {
            let params=event["params"] as? JSON ?? [:]
            guard let id=event["id"] else { notification?(method,params);return }
            if method=="item/tool/call",let tool {
                tool(params) { [weak self] text,ok in
                    let result:JSON=["success":ok,"contentItems":[["type":"inputText","text":text]]]
                    self?.write(["id":id,"result":result])
                }
            } else if !shared {
                write(["id":id,"error":["code":-32601,"message":"Unsupported by Xing Xing"] as JSON])
            }
            return
        }
        guard let id=event["id"] as? Int,let done=pending.removeValue(forKey:id) else { return }
        if let result=event["result"] as? JSON { done(.success(result)) }
        else {
            let error=event["error"] as? JSON
            done(.failure(PetError("Codex · "+String((error?["message"] as? String ?? "RPC error").prefix(240)))))
        }
    }
    private func lost() {
        guard !closed else { return }
        close()
        disconnected?()
    }
    func close() {
        guard !closed else { return }
        closed=true
        if process.isRunning { process.terminate() }
        writer.async { [input] in try? input.fileHandleForWriting.close() }
        let calls=pending
        pending.removeAll()
        for done in calls.values { done(.failure(CancellationError())) }
    }
    deinit { close() }
}
