import Foundation

extension Diagnostics {
    // Bridge the asynchronous compactor into the synchronous --check runner.
    static func checkMemory(_ desktop:Desktop) throws {
        var completion:Result<Void,Error>?
        Task { @MainActor in
            do {
                try await checkLongChat(desktop)
                completion = .success(())
            } catch {completion = .failure(error)}
        }
        let deadline=Date().addingTimeInterval(10)
        while completion==nil && Date()<deadline {
            RunLoop.main.run(until:Date().addingTimeInterval(0.01))
        }
        guard let completion else {throw PetError("Chat memory check timed out")}
        try completion.get()
        print("PASS · full dialogue, compaction, recall, failed summary, cancellation, autosave by default, restore and opt-out")
    }

    @MainActor private static func checkLongChat(_ desktop:Desktop) async throws {
        let fm=FileManager.default
        let dir=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store=ChatArchive(url:dir.appendingPathComponent("history.json"))
        let previous=desktop.prefs.object(forKey:"rememberChat")
        desktop.prefs.removeObject(forKey:"rememberChat")
        defer {
            desktop.prefs.set(previous,forKey:"rememberChat")
            try? fm.removeItem(at:dir)
        }
        let chat=Conversation(desktop,resources:dir,archive:store)
        precondition(chat.rememberChat)
        chat.lines=[.init(user:true,text:"Сохрани автоматически")]
        let deadline=Date().addingTimeInterval(3)
        while !fm.fileExists(atPath:store.url.path) && Date()<deadline {
            try await Task.sleep(nanoseconds:50_000_000)
        }
        let restored=Conversation(desktop,resources:dir,archive:store)
        precondition(restored.rememberChat && restored.lines.first?.text=="Сохрани автоматически")
        let padding=String(repeating:"лес 🌲 ",count:770)
        let log=padding+" код метеостанции КЕДР-51 "+padding
        chat.lines=[.init(user:true,text:log,files:[.init(name:"sample.txt",text:"PRIVATE_FILE")]),
                    .init(user:false,text:"PRIVATE_WORKER",project:true),
                    .init(user:false,text:"PRIVATE_TRANSCRIPT",project:true,discussion:"Отчёт за среду")]
        chat.lines+=(0..<140).map { ConversationLine(user:$0%2==0,text:"Вопрос или ответ №\($0)") }
        let question="Какой код метеостанции?"
        let full=try await chat.memory.prepare(chat.lines,question:question) { _ in
            throw PetError("Unexpected compaction")
        }
        precondition(!full.degraded && full.history.count==142 && full.history.first?.text==log)
        precondition(ConversationMemory.pieces([chat.lines[0]]).map(\.text).joined()==log)
        let filler=(0..<170).map { ConversationLine(user:$0%2==0,text:String(repeating:"пример ",count:62)) }
        chat.lines+=filler
        chat.lines.append(.init(user:true,text:"Переносим на пятницу"))
        var calls=0
        func summarize(_ json:String) throws -> String {
            precondition(!json.contains("PRIVATE_"))
            let page=try JSONSerialization.jsonObject(with:Data(json.utf8)) as! [String:Any]
            precondition(page["memory"] as? String == (calls==0 ? "":"Встреча"))
            calls+=1
            return Dialogue.json(["through":page["through"] as! Int,"notes":"Встреча"])
        }
        let result=try await chat.memory.prepare(chat.history,question:question,summarize:summarize)
        precondition(!result.degraded && calls>=2 && result.history.first!.text.contains("КЕДР-51"))
        precondition(result.history.last!.text=="Переносим на пятницу" && chat.lines.first!.text==log)
        chat.flushChat()
        let data=try Data(contentsOf:store.url)
        precondition(!String(decoding:data,as:UTF8.self).contains("PRIVATE_"))
        let resumed=Conversation(desktop,resources:dir,archive:store)
        precondition(resumed.history.map(\.text)==chat.history.map(\.text))
        let memory=resumed.memory
        let saved=memory.checkpoint
        precondition(saved != nil && saved==chat.memory.checkpoint)
        let cached=try await memory.prepare(resumed.history,question:question) { _ in throw PetError("Unexpected resummary") }
        precondition(!cached.degraded && cached.history.first!.text.contains("КЕДР-51"))
        let longer=resumed.history+filler
        let failed=try await memory.prepare(longer,question:question) { _ in
            Dialogue.json(["through":-1,"notes":"Invalid"])
        }
        precondition(failed.degraded && memory.checkpoint==saved && failed.history.first!.text.contains("КЕДР-51"))
        let retry=try await memory.prepare(longer,question:question) { json in
            precondition(!json.contains("КЕДР-51"))
            return try summarize(json)
        }
        precondition(!retry.degraded && memory.checkpoint!.through>saved!.through)
        do {
            _=try await memory.prepare(longer+filler,question:question) { json in
                resumed.clear()
                return try summarize(json)
            }
            throw PetError("Cleared memory accepted a stale summary")
        } catch is CancellationError {}
        precondition(memory.checkpoint==nil && !fm.fileExists(atPath:store.url.path))
        resumed.lines=[.init(user:true,text:"тест")]
        resumed.flushChat()
        precondition(fm.fileExists(atPath:store.url.path))
        resumed.setRememberChat(false)
        precondition(!fm.fileExists(atPath:store.url.path))
        let optedOut=Conversation(desktop,resources:dir,archive:store)
        precondition(!optedOut.rememberChat && optedOut.lines.isEmpty)
        optedOut.lines=[.init(user:true,text:"Только в памяти")]
        optedOut.flushChat()
        precondition(!fm.fileExists(atPath:store.url.path))
        optedOut.setRememberChat(true)
        let enabled=Conversation(desktop,resources:dir,archive:store)
        precondition(enabled.rememberChat && enabled.lines.first?.text=="Только в памяти")
    }
}
