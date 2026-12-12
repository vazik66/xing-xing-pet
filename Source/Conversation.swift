import AppKit
import SwiftUI
import UniformTypeIdentifiers

// LSUIElement has no main menu to dispatch the standard edit shortcuts.
private final class ChatWindow: NSWindow {
    weak var chat:Conversation?
    override func performKeyEquivalent(with event:NSEvent) -> Bool {
        guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              let key=event.charactersIgnoringModifiers else { return super.performKeyEquivalent(with:event) }
        if key=="v",let chat,chat.composing,chat.pasteFiles() { return true }
        if key=="w" { performClose(nil); return true }
        let actions=["a":#selector(NSText.selectAll(_:)), "c":#selector(NSText.copy(_:)),
                     "x":#selector(NSText.cut(_:)), "v":#selector(NSText.paste(_:))]
        if let action=actions[key],NSApp.sendAction(action,to:nil,from:self) { return true }
        return super.performKeyEquivalent(with:event)
    }
}

final class Conversation: NSObject, ObservableObject, NSWindowDelegate {
    enum Phase { case idle, waiting, listening, decoding, thinking, speaking, importing }
    @Published var phase=Phase.idle
    @Published var draft=""
    @Published var lines=[ConversationLine]() {
        didSet { scheduleSave() }
    }
    @Published private(set) var rememberChat=false
    private let archive:ChatArchive
    private var saveWork:DispatchWorkItem?
    @Published var attachments=[SharedContent]()
    @Published var preview:SharedContent?
    @Published var models=[PetModel]()
    @Published var loadingModels=false
    @Published var model:String { didSet { prefs.set(model,forKey:"petModel") } }
    var composing=false
    private var screenDraft=false
    var canSend:Bool { !draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || !attachments.isEmpty }
    var modelTitle:String {
        if api && !agents { return "OpenAI API" }
        if agents || model.isEmpty { return "Codex" }
        return models.first(where:{$0.model==model})?.displayName ?? model
    }
    let memory=ConversationMemory()
    var history:[ConversationLine] { lines.compactMap(\.contextualLine) }
    @Published var workers=[Agent]()
    var directory=CodexDirectory()
    var planner:AgentTools?
    private var assignmentDeadline=Date.distantPast
    var pendingAssignment:AgentDirective? {
        didSet { assignmentDeadline=Date().addingTimeInterval(60) }
    }
    var spokenAgents=Set<Int>()
    private var agentSpeech=[String]()
    @Published var recipient:Agent?
    @Published var agents=false {
        didSet {
            guard oldValue != agents else { return }
            stop()
            edit=false
            if !agents { recipient=nil; project=nil }
        }
    }
    @Published var status=""
    @Published var wake=false { didSet { sound.keepReady(wake && voice && speaker != .milena) } }
    @Published var voice: Bool { didSet { prefs.set(voice,forKey:"readAloud"); voiceChanged() } }
    @Published var speaker:RussianVoice { didSet { prefs.set(speaker.rawValue,forKey:"speaker"); voiceChanged() } }
    @Published var silence:Int { didSet { prefs.set(silence,forKey:"dialogueTimeout") } }
    @Published private(set) var followUp=false
    private var spokenTurn=false
    @Published var proxy:String
    @Published var key=""
    @Published var api=false
    @Published var project:URL?
    @Published var edit=false
    private let prefs:UserDefaults
    private let input:VoiceInput
    private let sound=VoiceOutput()
    private var task:Task<Void,Never>?
    private var window:NSWindow?
    private var passive=false
    private var generation=0
    private weak var desktop:Desktop?
    var ru:Bool { (MenuLanguage(rawValue:prefs.integer(forKey:"menuLanguage")) ?? .automatic).useRussian }
    func tr(_ russian:String,_ english:String)->String { ru ? russian:english }
    var busy:Bool { phase != .idle && phase != .waiting }
    var engaging:Bool { busy && !passive }
    var level:Float { sound.amplitude }
    var micLevel:Float? { phase == .listening ? input.meter:nil }
    var backend:String { agents ? "Codex" : (api ? "OpenAI API":"Codex CLI") }
    var caption:String {
        switch phase {
        case .importing: return tr("Готовлю вложение…","Preparing attachment…")
        case .idle: return tr("На связи","Ready")
        case .waiting: return tr("Жду «Син Син»","Listening for “Xing Xing”")
        case .listening:
            return followUp ? tr("Слушаю без имени · \(silence) с тишины","Listening · \(silence)s of silence"):tr("Слушаю…","Listening…")
        case .decoding: return tr("Распознаю на Mac…","Transcribing locally…")
        case .thinking: return tr("Думаю…","Thinking…")
        case .speaking: return tr("Говорю","Speaking")
        }
    }

    init(_ desktop:Desktop,resources:URL,archive:ChatArchive = .local) {
        self.archive=archive
        self.desktop=desktop
        prefs=desktop.prefs
        input=VoiceInput(resources:resources)
        model=prefs.string(forKey:"petModel") ?? ""
        let saved=RussianVoice(rawValue:prefs.string(forKey:"speaker") ?? "")
        speaker=NeuralVoice.installed ? (saved ?? .preferred):.milena
        let seconds=prefs.object(forKey:"dialogueTimeout") as? Int ?? 12
        silence=[0,8,12,20,30].contains(seconds) ? seconds:12
        proxy=prefs.string(forKey:"chatProxy") ?? ""
        voice=prefs.object(forKey:"readAloud") as? Bool ?? true
        super.init()
        if (prefs.object(forKey:"rememberChat") as? Bool) ?? true {
            do {
                let (saved,summary)=try archive.read()
                lines=saved
                memory.reset(to:summary)
                rememberChat=true
            } catch {
                status=tr("Не удалось открыть сохранённый диалог.","Could not load the saved conversation.")
            }
        }
        input.activity={ [weak self] in self?.phase = .decoding }
        input.phrase={ [weak self] in self?.recognized($0) }
        input.failure={ [weak self] code in
            guard let self else { return }
            self.wake=false
            self.stop()
            switch code {
            case "permission": self.status=self.tr("Разреши доступ в настройках macOS → Конфиденциальность и безопасность → Микрофон.","Allow access in System Settings → Privacy & Security → Microphone.")
            case "input": self.status=self.tr("Проверь микрофон в настройках звука.","Check the microphone in Sound settings.")
            default: self.status=self.tr("GigaAM не смог распознать речь.","GigaAM could not decode the audio.")
            }
            self.show()
        }
        sound.done={ [weak self] ok in
            guard let self else { return }
            if !ok {
                self.status=self.tr("Ошибка озвучки. Выбери другой голос в настройках.","Speech failed. Try another voice in settings.")
                self.show()
            }
            self.ready(continueSpeech:ok)
        }
    }
    func setRememberChat(_ enabled:Bool) {
        saveWork?.cancel()
        do {
            if enabled { try archive.save(lines,checkpoint:memory.checkpoint) }
            else { try archive.erase() }
            prefs.set(enabled,forKey:"rememberChat")
            rememberChat=enabled
        } catch { status=error.localizedDescription }
    }
    private func scheduleSave() {
        guard rememberChat else {return}
        saveWork?.cancel()
        let work=DispatchWorkItem { [weak self] in self?.flushChat() }
        saveWork=work
        DispatchQueue.main.asyncAfter(deadline:.now()+0.5,execute:work)
    }
    func flushChat() {
        saveWork?.cancel()
        saveWork=nil
        guard rememberChat else {return}
        do { try archive.save(lines,checkpoint:memory.checkpoint) }
        catch { status=error.localizedDescription }
    }
    func warmVoice() {
        if voice && speaker != .milena { sound.warm() }
    }
    private func voiceChanged() {
        sound.keepReady(wake && voice && speaker != .milena)
        warmVoice()
    }
    func previewVoice() {
        guard !busy,!wake else { return }
        spokenTurn=false
        attend()
        phase = .speaking
        sound.speak("Привет! Я Син Син. Давай теперь просто поболтаем? Я тебя слушаю.",voice:speaker)
    }
    func saveConnection() {
        do { _=try Dialogue.proxyURL(proxy); prefs.set(proxy,forKey:"chatProxy") }
        catch { status=error.localizedDescription }
    }
    func show() {
        warmVoice()
        if window==nil {
            let win=ChatWindow(contentRect:NSRect(x:0,y:0,width:538,height:618),
                             styleMask:[.titled,.closable,.resizable,.miniaturizable,.fullSizeContentView],
                             backing:.buffered,defer:false)
            win.chat=self
            win.title="Xing Xing"
            win.titleVisibility = .hidden
            win.titlebarAppearsTransparent=true
            win.isReleasedWhenClosed=false
            win.contentView=NSHostingView(rootView:ChatView(chat:self))
            win.minSize=NSSize(width:370,height:420)
            win.delegate=self
            win.center()
            window=win
        }
        NSApp.activate(ignoringOtherApps:true)
        window?.makeKeyAndOrderFront(nil)
    }
    func windowWillClose(_ notification:Notification) {
        spokenTurn=false
        if phase == .listening || phase == .decoding || phase == .importing || followUp { stop() }
    }
    func stop() {
        generation+=1
        task?.cancel(); task=nil
        planner?.cancel(); planner=nil
        pendingAssignment=nil
        agentSpeech.removeAll()
        spokenAgents.removeAll()
        input.stop(release:!wake)
        sound.stop()
        status=""
        ready()
    }
    func shutdown() {
        wake=false
        stop()
    }
    func clear() {
        stop()
        closeAgents()
        memory.reset()
        lines.removeAll()
        flushChat()
        preview=nil; attachments.removeAll(); screenDraft=false
        agents=false
        project=nil
        draft=""
    }
    private func ready(continueSpeech:Bool=false) {
        task=nil
        passive=false
        followUp=continueSpeech && spokenTurn && silence>0 && !agents
        spokenTurn=false
        phase = .idle
        if speakAgentIfReady() { return }
        guard (wake || followUp) && !agents else {
            input.releaseWhenIdle()
            return
        }
        let id=generation
        DispatchQueue.main.asyncAfter(deadline:.now()+0.38) { [weak self] in
            guard let self,self.generation==id,self.phase == .idle,!self.agents else { return }
            if self.followUp { self.listen(background:false,continuing:true) }
            else if self.wake { self.listen(background:true) }
        }
    }
    func agentDidFinish(_ n:Int,text:String) {
        guard spokenAgents.remove(n) != nil,voice else { return }
        let summary=String(Dialogue.readable(text).prefix(600))
        agentSpeech.append(tr("Ответ агента ","Agent ")+String(n)+". "+summary)
        _=speakAgentIfReady()
    }
    private func speakAgentIfReady()->Bool {
        guard !agentSpeech.isEmpty,voice,!agents,phase == .idle || phase == .waiting ||
                (phase == .listening && followUp && !input.hasSpeech) else { return false }
        input.stop()
        generation+=1
        passive=false
        followUp=false
        spokenTurn=true
        attend()
        phase = .speaking
        sound.speak(agentSpeech.removeFirst(),voice:speaker)
        return true
    }
    func toggleWake() {
        if wake { shutdown(); return }
        guard !busy && !agents else { return }
        wake=true
        listen(background:true)
    }
    func toggleMic() {
        if phase == .listening { input.finish(); return }
        if busy { stop(); return }
        listen(background:false)
    }
    private func listen(background:Bool,continuing:Bool=false) {
        warmVoice()
        followUp=continuing
        generation+=1
        passive=background
        phase=background ? .waiting:.listening
        status=""
        if !background { attend() }
        input.start(wake:background,silence:continuing ? Double(silence):26)
    }
    private func attend() {
        guard let desktop else { return }
        desktop.stopWalking()
        desktop.pet.prepareMovement(at:desktop.time)
    }
    private func recognized(_ text:String) {
        var question=text
        if passive {
            guard wake,let rest=CallName.remainder(text) else { return }
            passive=false
            if rest.isEmpty {
                phase = .listening
                attend()
                input.followUp(silence>0 ? Double(silence):10)
                return
            }
            question=rest
        }
        if followUp { question=CallName.remainder(text) ?? text }
        if !agents && (Self.endsDialogue(question) || (followUp && question.isEmpty)) {
            pendingAssignment=nil
            ready()
        } else if question.isEmpty {
            status=tr("Не расслышала. Нажми микрофон ещё раз.","I missed that. Try the microphone again.")
            ready()
            if !wake { show() }
        } else if agents || !attachments.isEmpty {
            draft=draft.isEmpty ? question:draft+" "+question
            show()
            ready()
        } else {
            ask(question,spoken:true)
        }
    }
    static func endsDialogue(_ text:String)->Bool {
        let words=text.lowercased().components(separatedBy:CharacterSet.letters.inverted).filter { !$0.isEmpty }.joined(separator:" ")
        return ["стоп","хватит","всё спасибо","все спасибо","спасибо всё","спасибо все","конец разговора","stop","that s all"].contains(words)
    }
    func send() {
        guard !busy,canSend else { return }
        var q=draft.trimmingCharacters(in:.whitespacesAndNewlines)
        if q.isEmpty { q=tr("Что во вложениях?","What’s in the attachments?") }
        if agents { confirm(q); return }
        if !api && attachments.contains(where:{$0.jpeg != nil}) &&
            models.first(where:{$0.model==model})?.acceptsImages==false {
            status=tr("Выбери модель с поддержкой изображений.","Select a model with image support.")
            return
        }
        let files=attachments
        attachments=[]
        draft=""
        let fromVoice=screenDraft && files.contains(where:{$0.screen})
        screenDraft=false
        ask(q,spoken:fromVoice,files:files)
    }
    private func ask(_ text:String,spoken:Bool=false,files:[SharedContent]=[]) {
        guard let desktop else { return }
        input.stop()
        if files.isEmpty,SharedContent.screenRequest(CallName.remainder(text) ?? text) {
            draft=draft.isEmpty ? text:draft+" "+text
            screenDraft=spoken
            // A queued phrase can finish decoding just after the wake word.
            // End the voice turn before opening the same import flow as the toolbar.
            phase = .idle
            captureScreen()
            return
        }
        warmVoice()
        let request=CallName.remainder(text) ?? text
        var directive=AgentDirective.parse(request,focused:directory.focus != nil)
        if assignmentDeadline<Date() { pendingAssignment=nil }
        if let pending=pendingAssignment {
            pendingAssignment=nil
            if ["отмена","отмени","не надо","не отправляй","передумал","cancel","стоп"].contains(request.lowercased().trimmingCharacters(in:.punctuationCharacters)) { ready();return }
            if directive==nil {
                if case .send(let n,_)=pending { directive = .send(n,request) }
                else { directive = .create(request) }
            }
        }
        if directive==nil,files.isEmpty,lines.last?.project==true {
            directive=AgentDirective.followUp(request)
        }
        if let directive {
            manage(directive,text:request,spoken:spoken,files:files)
            return
        }
        followUp=false
        spokenTurn=spoken
        attend()
        phase = .thinking
        status=""
        generation+=1
        let id=generation
        let previous=history
        let current=ConversationLine(user:true,text:text,files:files)
        lines.append(current)
        let style=desktop.pet.temperament
        let route=proxy, useAPI=api, token=key, selected=model
        task=Task { @MainActor [weak self] in
            do {
                let url=try Dialogue.proxyURL(route)
                guard let self,id==self.generation else {return}
                if useAPI && token.isEmpty { throw PetError("OpenAI API · key?") }
                let context=try await self.prepareMemory(previous,question:text,proxy:url,model:selected,apiKey:useAPI ? token:nil)
                let history=context+[current]
                let reply: String
                if useAPI {
                    reply=try await Dialogue.api(history,style:style,key:token,proxy:url,spoken:spoken)
                } else {
                    reply=try await CodexJob().ask(Dialogue.prompt(history,style,spoken:spoken),proxy:url,model:selected,images:files.compactMap(\.jpeg))
                }
                guard id==self.generation else { return }
                self.lines.append(.init(user:false,text:reply,references:files))
                let speech=Dialogue.readable(reply)
                if self.voice && !speech.isEmpty {
                    self.phase = .speaking
                    self.sound.speak(speech,voice:self.speaker)
                } else { self.show(); self.ready(continueSpeech:true) }
            } catch {
                guard let self,id==self.generation else { return }
                self.status=error.localizedDescription
                self.lines.removeAll { $0.id==current.id }
                if self.draft.isEmpty { self.draft=text }
                if self.attachments.isEmpty { self.attachments=files }
                self.ready(); self.show()
            }
        }
    }
    @MainActor func prepareMemory(_ previous:[ConversationLine],question:String,proxy:URL?,
                                  model:String,apiKey:String?=nil) async throws -> [ConversationLine] {
        let ticket=generation
        let result=try await memory.prepare(previous,question:question) { input in
            self.status=self.tr("Собираю сводку разговора…","Summarizing conversation…")
            let instructions=ConversationMemory.instructions
            if let key=apiKey {
                return try await Dialogue.requestAPI([["role":"user","content":input]],instructions:instructions,key:key,proxy:proxy)
            }
            return try await CodexJob().ask(instructions+"\n"+input,proxy:proxy,model:model)
        }
        try Task.checkCancellation()
        guard generation==ticket else {throw CancellationError()}
        status=result.degraded ? tr("Сводка не обновилась. Использую недавние реплики и поиск по чату.","Summary unavailable. Using recent messages and chat search."):""
        return result.history
    }

    func chooseFolder() {
        let dialog=NSOpenPanel()
        dialog.canChooseFiles=false
        dialog.canChooseDirectories=true
        dialog.allowsMultipleSelection=false
        if dialog.runModal() == .OK { project=dialog.url; edit=false }
    }
    func closeAgents() {
        workers.forEach { $0.close() }
        workers.removeAll()
        directory=CodexDirectory()
    }
    func address(_ worker:Agent?=nil) {
        guard !busy else { return }
        agents=true
        recipient=worker
        project=nil
        edit=false
    }
    func listAgents() {
        guard !busy,!agents else { return }
        input.stop()
        manage(.status(nil),text:tr("Покажи агентов","List agents"),spoken:false,files:[])
    }
    private func manage(_ command:AgentDirective,text:String,spoken:Bool,files:[SharedContent]) {
        generation+=1
        let ticket=generation
        passive=false
        followUp=false
        spokenTurn=spoken
        phase = .thinking
        status=""
        attend()
        let previous=history
        switch command {
        case .create(let message) where !message.isEmpty: break
        case .send(_,let message) where !message.isEmpty: break
        default:lines.append(.init(user:true,text:text,project:true,discussion:text))
        }
        task=Task { @MainActor [weak self] in
            guard let self else { return }
            let reply:String
            do {
                reply=try await self.perform(command,text:text,spoken:spoken,files:files,previous:previous)
            } catch {
                guard ticket==self.generation else { return }
                if self.attachments.isEmpty { self.attachments=files }
                if !spoken && self.draft.isEmpty {self.draft=text}
                reply=error.localizedDescription
            }
            guard ticket==self.generation else { return }
            let discussion:String?
            switch command {
            case .read,.history:
                discussion=self.directory.focus.map { "В чате открыт ответ или переписка агента №\($0)." }
            default:discussion=reply
            }
            self.lines.append(.init(user:false,text:reply,project:true,discussion:discussion))
            var readable=Dialogue.readable(reply)
            switch command {
            case .dated,.recap,.more,.list,.source,.status(nil):
                // Keep precise timestamps in the chat without reading ISO dates aloud.
                readable=readable.replacingOccurrences(of:#" · \d{4}-\d{2}-\d{2} \d{2}:\d{2} · "#,with:", ",options:.regularExpression)
            default:break
            }
            let speech:String
            if case .history=command,readable.count>950 {
                speech=self.tr("Последние сообщения. ","Most recent messages. ")+String(readable.suffix(900))
            } else { speech=String(readable.prefix(950)) }
            if spoken && self.voice && !speech.isEmpty {
                self.phase = .speaking
                self.sound.speak(speech,voice:self.speaker)
            } else {
                self.ready(continueSpeech:spoken)
                if spoken { self.show() }
            }
        }
    }

    private func confirm(_ goal:String) {
        let folder=recipient?.folder ?? project
        let writing=recipient?.edit ?? (edit && folder != nil)
        let alert=NSAlert()
        alert.messageText=recipient.map { $0.label+" · "+tr("Передать сообщение?","Send message?") }
            ?? tr("Создать агента Codex?","Create a Codex agent?")
        let mode=folder==nil ? tr("Без проекта и команд оболочки.","No project or shell commands.")
            : writing ? tr("Агент может выполнять команды и изменять файлы проекта.","May run commands and edit project files.")
            : tr("Только чтение. Код проекта может быть передан Codex.","Read-only. Project code may be sent to Codex.")
        alert.informativeText=[mode,folder?.path,attachments.isEmpty ? nil:attachments.map(\.name).joined(separator:", "),String(goal.prefix(500))].compactMap{$0}.joined(separator:"\n\n")
        alert.addButton(withTitle:tr("Отмена","Cancel"))
        alert.addButton(withTitle:tr("Подтвердить","Confirm"))
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        let target=recipient?.id,files=attachments
        generation+=1
        let ticket=generation
        phase = .thinking
        task=Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                _=try await self.dispatchAgent(goal,to:target,folder:folder,edit:writing,files:files,spoken:false)
                guard self.generation==ticket else {return}
                self.attachments=[]; self.screenDraft=false
                self.draft=""
                self.agents=false
            } catch {
                guard self.generation==ticket else {return}
                self.status=error.localizedDescription
                self.ready()
            }
        }
    }
}

extension Conversation {
    func refreshModels() {
        guard !loadingModels else { return }
        loadingModels=true
        let route=proxy
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result { try PetModel.list(proxy:Dialogue.proxyURL(route)) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.loadingModels=false
                switch result {
                case .success(let list): self.models=list
                case .failure(let e): self.status=e.localizedDescription
                }
            }
        }
    }

    private func importContent(_ work:@escaping () async throws -> [SharedContent]) {
        guard !busy else { return }
        followUp=false
        input.stop()
        generation+=1
        let ticket=generation
        phase = .importing
        status=""
        task=Task { @MainActor [weak self] in
            do {
                try Task.checkCancellation()
                let files=try await work()
                guard let self,self.generation==ticket else { return }
                let all=self.attachments+files
                guard all.count<=SharedContent.maxCount,
                      all.reduce(0,{$0+$1.text.count})<=SharedContent.maxText else {
                    throw PetError(self.tr("До 6 вложений и 80 000 символов за раз.","Up to 6 files and 80,000 characters at once."))
                }
                self.attachments=all
            } catch {
                guard let self,self.generation==ticket else { return }
                self.status=error.localizedDescription
            }
            guard let self,self.generation==ticket else { return }
            self.ready()
            self.show()
        }
    }
    func captureScreen() {
        let russian=ru
        importContent { [try await SharedContent.capture(ru:russian)] }
    }
    func chooseFiles() {
        let dialog=NSOpenPanel()
        dialog.allowsMultipleSelection=true
        dialog.canChooseDirectories=false
        if dialog.runModal() == .OK { loadFiles(dialog.urls) }
    }
    func loadFiles(_ urls:[URL]) {
        guard urls.count<=SharedContent.maxCount else { status=tr("До 6 вложений.","Up to 6 attachments.");return }
        importContent { try urls.map(SharedContent.file) }
    }
    func reattach(_ file:SharedContent) {
        guard !attachments.contains(where:{$0.id==file.id}) else { return }
        importContent { [file] }
    }
    func pasteFiles()->Bool {
        guard !busy else { return false }
        let board=NSPasteboard.general
        if let urls=board.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL],!urls.isEmpty {
            loadFiles(urls); return true
        }
        guard let data=board.data(forType:.png) ?? board.data(forType:.tiff) else { return false }
        importContent { [try SharedContent.load(data,name:"Clipboard.png")] }
        return true
    }
    func drop(_ providers:[NSItemProvider])->Bool {
        guard !busy,!providers.isEmpty else { return false }
        guard providers.count<=SharedContent.maxCount else { status=tr("До 6 вложений.","Up to 6 attachments.");return false }
        importContent {
            var files=[SharedContent]()
            for item in providers {
                let isURL=item.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
                let type=isURL ? UTType.fileURL.identifier:UTType.image.identifier
                let data:Data=try await withCheckedThrowingContinuation { resume in
                    item.loadDataRepresentation(forTypeIdentifier:type) { data,error in
                        if let data { resume.resume(returning:data) }
                        else { resume.resume(throwing:error ?? PetError("Drop failed")) }
                    }
                }
                if isURL,let url=URL(dataRepresentation:data,relativeTo:nil) {
                    files.append(try SharedContent.file(url))
                } else { files.append(try SharedContent.load(data,name:item.suggestedName ?? "Image")) }
            }
            return files
        }
        return true
    }
}
