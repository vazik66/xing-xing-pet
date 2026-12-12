import AppKit
import AVFoundation

extension Diagnostics {
    // All checks are offline and use synthetic input. No microphone permission,
    // playback, Codex login, project access or OpenAI key is required.
    static func checkVoice(_ renderer:Renderer, _ desktop:Desktop) throws {
        let chat=desktop.conversation
        precondition(!chat.wake && !chat.api && !chat.agents && !chat.edit && !chat.busy)
        precondition(chat.speaker == (NeuralVoice.installed ? .baya:.milena))
        let opening="Конечно, давай посмотрим вместе."
        let details=String(repeating:" В версии 2.3.1 есть 3,14 и файл отчёт.txt.",count:22)
        let phrases=VoiceOutput.phrases(opening+details)
        precondition(phrases.first==opening && phrases.count>2 && phrases.joined(separator:" ")==opening+details)
        precondition(VoiceOutput.phrases("Привет! Я здесь.")==["Привет! Я здесь."])
        precondition(VoiceOutput.phrases("   … ").isEmpty)
        let unbroken=String(repeating:"я",count:310)
        precondition(VoiceOutput.phrases(unbroken)==[unbroken])
        let prose=String(repeating:"утром ",count:160)
        let proseChunks=VoiceOutput.phrases(prose)
        precondition(proseChunks.first!.count<=86 && proseChunks.joined(separator:" ")+" "==prose)
        print("PASS · voice default, short opening, sentence boundaries, numbers and long text")
        let menu=desktop.makeMenu()
        for title in ["Chat with Xing Xing","Talk to Xing Xing","Listen for Xing Xing","Ask about the screen"] {
            precondition(menu.item(withTitle:title)?.action != nil)
            precondition(MenuLanguage.russian.text(title) != title)
        }
        chat.draft="voice"
        chat.agents=true
        precondition(chat.draft=="voice" && !chat.edit && !chat.wake)
        chat.edit=true
        chat.lines.append(.init(user:true,text:"chat"))
        chat.lines.append(.init(user:false,text:"project notes",project:true))
        chat.agents=false
        precondition(!chat.edit && chat.lines.count==2 && chat.draft=="voice")
        precondition(chat.history.map(\.text)==["chat"])
        chat.clear()
        precondition(chat.lines.isEmpty && chat.draft.isEmpty)

        for name in ["Син Син","эй, Синь-Синь","Сим-син","Xing Xing","Hey, Xingxing"] {
            precondition(CallName.remainder(name+"!")=="")
            precondition(CallName.remainder(name+", привет!")=="привет!")
        }
        for other in ["", "привет", "Син", "Обсудим Син Син", "син синяя", "xing xings"] {
            precondition(CallName.remainder(other)==nil)
        }
        precondition(chat.silence==12 && !chat.followUp)
        precondition(Conversation.endsDialogue("Стоп!") && Conversation.endsDialogue("Спасибо, всё."))
        precondition(!Conversation.endsDialogue("Стоп, я хотел другое."))
        precondition(AgentDirective.parse("Создай агента: проверь тесты")==AgentDirective.create("проверь тесты"))
        precondition(AgentDirective.parse("Передай агенту номер два, проверь ещё")==AgentDirective.send(2,"проверь ещё"))
        precondition(AgentDirective.parse("Прочитай ответ агента 1.")==AgentDirective.read(1))
        precondition(AgentDirective.parse("Останови агента 1.")==AgentDirective.stop(1))
        precondition(AgentDirective.parse("Что делает агент?")==AgentDirective.status(nil))
        precondition(AgentDirective.parse("Что значит «создай агента»?")==nil)
        precondition(AgentDirective.parse("Agent status")==AgentDirective.status(nil))
        precondition(AgentDirective.parse("Agent 3: hello")==AgentDirective.send(3,"hello"))
        precondition(AgentDirective.parse("Покажи агентов в кодексе.") == .status(nil))
        precondition(AgentDirective.parse("Прочитай переписку агента три") == .history(3,false))
        precondition(AgentDirective.parse("Покажи более ранние сообщения",focused:true) == .history(nil,true))
        precondition(AgentDirective.parse("Передай ему, проверь ещё",focused:true) == .send(nil,"проверь ещё"))
        precondition(AgentDirective.parse("Передай ему, проверь ещё")==nil)
        precondition(AgentDirective.parse("Найди агента по проекту лимон и попроси проверить тесты") == .plan)
        precondition(AgentDirective.parse("Покажи агентов из терминала") == .source(.cli))
        precondition(AgentDirective.parse("Покажи дочерних агентов") == .source(.children))
        precondition(AgentDirective.parse("Покажи архивных агентов") == .list("",true))
        precondition(AgentTools.allowed("Не отправляй ничего, прочитай переписку агента") == ["list_agents","read_agent"])
        precondition(AgentTools.allowed("Попроси агента проверить тесты").contains("send_agent"))
        precondition(!AgentTools.allowed("Скажи, что делает агент").contains("send_agent"))
        let book=CodexDirectory()
        let row:CodexRPC.JSON=["id":UUID().uuidString,"cwd":"/tmp/lemon","name":"Demo","status":["type":"notLoaded"]]
        let entry=CodexEntry(row)!
        let number=book.remember(entry)
        _=book.reserve()
        precondition(book.remember(entry)==number && entry.matches("LEMON") && !entry.live)
        let items:[CodexRPC.JSON]=[["type":"userMessage","content":[["type":"text","text":"Hello"]]],
                                   ["type":"reasoning","text":"hidden"],["type":"commandExecution","aggregatedOutput":"log"],
                                   ["type":"agentMessage","text":"World"]]
        let turn:CodexRPC.JSON=["id":"sample","items":items,"status":"inProgress"]
        let page=CodexHistory(["data":[turn],"nextCursor":"older"],ru:false)
        precondition(page.messages==["You · Hello","Codex · World"] && page.turn=="sample" && page.cursor=="older")
        print("PASS · native Codex identities, private history filtering, spoken routing and tool selection")
        try checkConversationContext(chat)
        try checkMemory(desktop)
        var detector=PhraseDetector()
        let silence=[Float](repeating:0,count:320)
        for _ in 0..<90 { precondition(detector.push(silence)==nil) }
        precondition(!detector.started && detector.finish()==nil)
        for _ in 0..<20 { precondition(detector.push([Float](repeating:0.1,count:320))==nil) }
        precondition(detector.started && detector.energy>0.5)
        for _ in 0..<36 { precondition(detector.push(silence)==nil) }
        precondition(detector.push(silence) != nil && !detector.started)

        let proxy=try Dialogue.proxyURL("http://localhost:8080")
        precondition(proxy?.port==8080)
        for invalid in ["http://user:pass@localhost:8080","file:///tmp/x","http://host:99999","http://host:8080/path"] {
            precondition((try? Dialogue.proxyURL(invalid))==nil)
        }
        let response=Data(#"{"output":[{"type":"reasoning"},{"content":[{"type":"output_text","text":"Пять."}]}]}"#.utf8)
        let answer=try Dialogue.responseText(response)
        precondition(answer=="Пять.")
        precondition(Dialogue.personality(.curious) != Dialogue.personality(.playful))
        let lines=(0..<40).map { ConversationLine(user:true,text:"turn_\($0)") }
        let prompt=Dialogue.prompt(lines,.mellow)
        precondition(prompt.contains("turn_39") && prompt.contains("turn_7") && prompt.contains("turn_0"))
        precondition(Dialogue.turns(lines).count==lines.count)

        for command in ["Посмотри на экран, что за ошибка?", "Глянь, что у меня на экране", "Что ты видишь на экране?", "What's on my screen?"] {
            precondition(SharedContent.screenRequest(command))
        }
        for question in ["Как сделать снимок экрана?", "Объясни слово экран", "Не смотри на экран", "Look at the screenplay"] {
            precondition(!SharedContent.screenRequest(question))
        }
        let doc=try SharedContent.load(Data("jasmine-012".utf8),name:"notes.md")
        precondition((try? SharedContent.load(Data([0,255]),name:"bad"))==nil)
        let request=ConversationLine(user:true,text:"Read",files:[doc])
        precondition(Dialogue.prompt([request],.mellow).contains("jasmine-012"))
        let next=[request,ConversationLine(user:false,text:"Done",references:[doc]),ConversationLine(user:true,text:"Thanks")]
        precondition(!Dialogue.prompt(next,.mellow).contains("jasmine-012"))
        let markup="## Fruit\n- **Honey** [1]\n> [Link](https://example.org)\n~~~file:palette.swift\nlet n=1\n~~~\n| x | y |\n|---|---|\n| 1 | 2 |"
        let parts=ReplyPart.parse(markup)
        precondition(parts.count==5)
        guard case .code("file:palette.swift","let n=1")=parts[3], case .table(let rows)=parts[4],rows.count==2 else {
            throw PetError("Markdown attachments")
        }
        let read=Dialogue.readable(markup)
        precondition(read.contains("Honey") && read.contains("Link") && !read.contains("https") && !read.contains("let n"))
        print("PASS · screen intent, attachment isolation, Markdown tables, code and spoken text")

        let pet=Companion(desktop.prefs)
        var pose=Pose()
        for i in 1...8 {
            pose=pet.pose(time:Double(i)/30,cursor:.zero,reduceMotion:false,conversing:true,level:0.95)
        }
        precondition(pose.expression.x>0.75 && pose.snarl.x==0)
        let speaking=renderer.draw(pose,hat:pet.hat,size:292)
        pose.expression.x=0
        let closed=renderer.draw(pose,hat:pet.hat,size:292)
        precondition(speaking.pixels != closed.pixels)
        for i in 9...18 {
            pose=pet.pose(time:Double(i)/30,cursor:.zero,reduceMotion:false,conversing:true,level:0)
        }
        precondition(pose.expression.x<0.01)
        precondition(pet.listeningLevel==nil)
        for i in 19...36 {
            pose=pet.pose(time:Double(i)/30,cursor:.zero,reduceMotion:false,conversing:true,microphone:0.9)
        }
        precondition((pet.listeningLevel ?? 0)>0.7)
        let listening=renderer.draw(pose,hat:pet.hat,size:292,meter:pet.listeningLevel)
        let quiet=renderer.draw(pose,hat:pet.hat,size:292,meter:0)
        precondition(listening.pixels != quiet.pixels && quiet.pixels != renderer.draw(pose,hat:pet.hat,size:292).pixels)
        let sample=try SharedContent.picture(listening.image,name:"test",screen:true)
        precondition(sample.dataURL?.hasPrefix("data:image/jpeg;base64,")==true)
        _=pet.pose(time:1.3,cursor:.zero,reduceMotion:false)
        precondition(pet.listeningLevel==nil)
        print("PASS · rendered mic levels, JPEG encoding and return to idle")
        print("PASS · wake filtering, voice activity, chat isolation, proxies, Responses decoding and jaw animation")

        guard let resources=Bundle.main.resourceURL,
              FileManager.default.isExecutableFile(atPath:resources.deletingLastPathComponent().appendingPathComponent("MacOS/Recognize").path) else { return }
        let reply:SpokenReply
        let neural=NeuralVoice.installed && Bundle.main.url(forResource:"speech",withExtension:"py") != nil
        if neural {
            let ready=DispatchSemaphore(value:0)
            var speech:Result<SpokenReply,Error>?
            let synthesizer=NeuralVoice()
            synthesizer.warm()
            synthesizer.generate("Син Син, привет!",voice:.preferred) { result in
                speech=result
                ready.signal()
            }
            guard ready.wait(timeout:.now()+60) == .success,let speech else { throw PetError("Silero timeout") }
            reply=try speech.get()
        } else if let local=try? VoiceOutput.synthesize("Син Син, привет!",process:Process(),russian:true) {
            reply=local
        } else { print("SKIP · No local Russian voice"); return }
        let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+(neural ? ".wav":".aiff"))
        defer { try? FileManager.default.removeItem(at:url) }
        try reply.audio.write(to:url)
        let audio=try AVAudioFile(forReading:url)
        let converter=try SpeechConverter(audio.processingFormat)
        let frame=AVAudioPCMBuffer(pcmFormat:audio.processingFormat,frameCapacity:1024)!
        var samples=[Float]()
        while audio.framePosition<audio.length {
            try audio.read(into:frame,frameCount:1024)
            if let block=converter.convert(frame) { samples+=block }
        }
        let levels=(0..<samples.count/480).map { reply.level(at:Double($0)*0.03) }
        precondition(levels.contains(where:{$0>0.45}) && reply.level(at:60)==0)
        samples+=[Float](repeating:0,count:16000)
        for i in stride(from:0,to:samples.count-320,by:320) {
            if let clip=detector.push(Array(samples[i..<i+320])) {
                let text=try LocalRecognizer(resources).decode(clip)
                guard CallName.remainder(text)?.lowercased().contains("привет")==true else {
                    throw PetError("Wake phrase missed in synthetic voice test: "+text)
                }
                print("PASS · "+(neural ? "Silero "+RussianVoice.preferred.name:"Milena")+" → 16 kHz → bundled GigaAM · "+text)
                return
            }
        }
        throw PetError("No utterance detected in synthetic audio")
    }
}
