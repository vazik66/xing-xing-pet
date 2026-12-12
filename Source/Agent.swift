import Foundation
import Combine

final class Agent:ObservableObject,Identifiable {
    typealias JSON=[String:Any]
    enum State { case starting, running, stopping, ready, closed }
    let id:Int
    let folder:URL?
    let edit:Bool
    @Published private(set) var state=State.starting
    @Published private(set) var output=""
    @Published private(set) var activity=""
    @Published private(set) var log=""
    var canMessage:Bool { (state == .closed && entry != nil && !edit) || state == .ready || (state == .running && !turn.isEmpty) }
    var busy:Bool { state != .ready && state != .closed }
    var finished:((String)->Void)?
    var notice:((String)->Void)?
    private let rpc=CodexRPC()
    private(set) var thread=""
    private(set) var entry:CodexEntry?
    @Published private var turn=""
    private var workspace:URL?
    var onOpen:((CodexEntry)->Void)?
    var tool:((JSON,@escaping (String,Bool)->Void)->Void)?
    private var timeout:DispatchWorkItem?
    private var finalText=""
    private let ru:Bool
    private func tr(_ russian:String,_ english:String)->String { ru ? russian:english }
    init(id:Int,folder:URL?,edit:Bool,ru:Bool) {
        self.id=id; self.folder=folder; self.edit=edit && folder != nil; self.ru=ru
    }
    var label:String { tr("Агент ","Agent ")+String(id) }
    var status:String {
        switch state {
        case .starting: return tr("Запускается","Starting")
        case .running: return activity.isEmpty ? tr("Работает","Working"):activity
        case .stopping: return tr("Останавливается","Stopping")
        case .ready: return tr("Ждёт сообщения","Ready")
        case .closed: return tr("Завершён","Closed")
        }
    }

    // Only the tool-using coordinator is ephemeral. Work requested by the
    // user gets a native, resumable ID and a working directory that survives exit.
    @MainActor func start(_ prompt:String,proxy:URL?,files:[SharedContent]=[],resume:CodexEntry?=nil,
                          tools:[JSON]=[],instructions:String?=nil,model:String="") async throws {
        let routing = !tools.isEmpty
        let home=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        let defaultFolder=home.appendingPathComponent("Xing Xing/Agents")
        let cwd=folder ?? (routing ? FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                          : defaultFolder)
        if folder==nil {
            try FileManager.default.createDirectory(at:cwd,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            if routing { workspace=cwd }
        }
        let shared=resume?.live==true
        rpc.notification={ [weak self] method,params in
            guard let self,!self.thread.isEmpty,params["threadId"] as? String==self.thread else { return }
            self.handle(method,params)
        }
        rpc.disconnected={ [weak self] in self?.fail("Codex · disconnected") }
        rpc.tool=tool
        try rpc.open(cwd:cwd,proxy:proxy,shell:folder != nil && cwd.path != defaultFolder.path,shared:shared)
        try await rpc.initialize(experimental:routing)
        var params:JSON=["approvalPolicy":"never","sandbox":edit ? "workspace-write":"read-only"]
        let result:JSON
        if let resume {
            guard !resume.archived,resume.acceptsInput else { throw PetError(tr("Codex не принимает сообщения в этом диалоге.","Codex cannot accept input here.")) }
            // Never replace a live session's instructions or permissions.
            if shared { params=[:] }
            params["threadId"]=resume.uuid
            params["excludeTurns"]=true
            result=try await rpc.call("thread/resume",params)
        } else {
            params["cwd"]=cwd.path
            params["ephemeral"]=routing
            params["developerInstructions"]=instructions ?? "Отвечай на языке пользователя. Работай только над его задачей. Не делегируй, не отправляй сообщения, не публикуй данные, не делай коммитов. Не выходи за пределы рабочей папки. В конце кратко сообщи результат."
            if routing { params["dynamicTools"]=tools }
            if !model.isEmpty { params["model"]=model }
            result=try await rpc.call("thread/start",params)
        }
        guard let row=result["thread"] as? JSON,let uuid=row["id"] as? String,
              resume==nil || uuid==resume?.uuid else { throw PetError("Codex · thread") }
        thread=uuid
        if let record=CodexEntry(row) {
            guard record.acceptsInput else { throw PetError(tr("Этот агент не принимает прямые сообщения.","This agent does not accept direct input.")) }
            entry=record
            onOpen?(record)
        }
        if shared {
            let recent=try await rpc.call("thread/turns/list",["threadId":uuid,"limit":1,"itemsView":"notLoaded"])
            if let active=CodexHistory(recent,ru:ru).turn { turn=active; state = .running }
            else if resume?.state=="active" { throw PetError(tr("Задача уже сменилась. Уточни поручение.","The active turn changed. Please retry.")) }
        }
        if state == .starting { state = .ready }
        try await message(prompt,files:files)
    }
    private func expire(after seconds:Double) {
        timeout?.cancel()
        let deadline=DispatchWorkItem { [weak self] in self?.fail("Codex · timeout") }
        timeout=deadline
        DispatchQueue.main.asyncAfter(deadline:.now()+seconds,execute:deadline)
    }
    @MainActor func message(_ text:String,files:[SharedContent]=[]) async throws {
        var input: [JSON]=[["type":"text","text":SharedContent.request(text,files:files),"text_elements":[]]]
        input+=files.compactMap(\.dataURL).map { ["type":"image","url":$0] }
        if state == .running && !turn.isEmpty {
            _=try await rpc.call("turn/steer",["threadId":thread,"expectedTurnId":turn,"input":input])
        } else if state == .ready {
            state = .running
            finalText=""; output=""; activity=""; log=""
            expire(after:1200)
            var params:JSON=["threadId":thread,"input":input]
            if rpc.shared { params["sandboxPolicy"]=["type":"readOnly","networkAccess":false] as JSON;params["approvalPolicy"]="never" }
            do {
                let result=try await rpc.call("turn/start",params)
                if state == .running { turn=(result["turn"] as? JSON)?["id"] as? String ?? turn }
            } catch { close();throw error }
        } else { throw PetError(tr("Агент пока недоступен.","Agent unavailable.")) }
    }
    func stop() {
        guard state == .running && !turn.isEmpty else { close(); return }
        state = .stopping
        expire(after:8)
        Task { @MainActor in
            do { _=try await rpc.call("turn/interrupt",["threadId":thread,"turnId":turn]) }
            catch { fail(error.localizedDescription) }
        }
    }
    func close() {
        guard state != .closed else { return }
        timeout?.cancel()
        state = .closed
        rpc.close()
        if let workspace { try? FileManager.default.removeItem(at:workspace) }
    }
    deinit { close() }
    private func fail(_ message:String) {
        guard state != .closed else { return }
        close()
        notice?(message)
    }
    private func handle(_ method:String,_ params:JSON) {
        let info=params["turn"] as? JSON ?? [:]
        let item=params["item"] as? JSON ?? [:]
        if let id=params["turnId"] as? String, !turn.isEmpty,id != turn { return }
        switch method {
        case "turn/started":
            guard state == .running else { return }
            turn=info["id"] as? String ?? turn
        case "item/started":
            switch item["type"] as? String {
            case "commandExecution":
                activity=tr("Выполняет команду","Running command")
                if let command=item["command"] as? String { log=String((log+"$ "+command+"\n").suffix(16000)) }
            case "fileChange": activity=tr("Меняет файлы","Editing")
            case "agentMessage": activity=tr("Отвечает","Replying")
            default: activity=""
            }
        case "item/agentMessage/delta":
            if let part=params["delta"] as? String { output=String((output+part).suffix(24000)) }
        case "item/completed":
            if let stdout=item["aggregatedOutput"] as? String {
                log=String((log+stdout+"\n").suffix(16000))
            }
            if item["type"] as? String=="agentMessage",let text=item["text"] as? String {
                finalText=text
                if !output.hasSuffix(text) { output+=text }
                output+="\n"
            }
        case "turn/completed":
            guard (info["id"] as? String)==turn else { return }
            timeout?.cancel()
            state = .ready
            activity=""; turn=""
            switch info["status"] as? String {
            case "completed": finished?(finalText.isEmpty ? output:finalText)
            case "interrupted": notice?(tr("Остановлен","Stopped"))
            default: notice?(tr("Задача не выполнена. Проверь Codex и прокси.","Task failed. Check Codex and proxy."))
            }
        default: break
        }
    }
}

// Local fast path for direct requests. Only original user input reaches this parser.
enum AgentDirective:Equatable {
    case create(String), send(Int?,String), read(Int?), status(Int?), stop(Int?)
    case history(Int?,Bool), list(String,Bool), source(CodexDirectory.Source), more, plan

    case dated(AgentPeriod,CodexDirectory.Source), recap, follow, activity

    // A continuation can inspect the subject of the last exchange, but
    // cannot inherit permission to send a message from an earlier request.
    static func followUp(_ raw:String)->AgentDirective? {
        let q=raw.lowercased().split(whereSeparator:{!$0.isLetter && !$0.isNumber}).joined(separator:" ")
        func matches(_ pattern:String)->Bool { q.range(of:pattern,options:.regularExpression) != nil }
        if matches(#"\b(?:где (?:же )?(?:они|их|список)(?: показаны| показали| увидеть| найти| посмотреть)?|покажи (?:их|список) (?:снова|ещё раз|еще раз)|where (?:are|were) they (?:shown|listed))$"#) {return .recap}
        if let range=AgentPeriod.parse(q),matches(#"^(?:ну |а |и |за |только |что |было |был |про |на |как |what about |and |for )*(?:вчера|сегодня|yesterday|today)$"#) {return .dated(range,.all)}
        if matches(#"\b(?:они|он|каждый|they|he)\b"#),
           matches(#"\b(?:делал[аи]?|сделал[аи]?|занимал(?:ся|ись)|занят[ыа]?|работал[аи]?|выполнял[аи]?|do|doing|working)\b"#) {return .activity}
        if matches(#"\b(?:они|им|их|ними|них|он|его|него|ним|оба|второй|первый|последний|из списка|который|обоих|каждого|каждый|they|them|their|that one|the (?:first|second|last) one)\b"#) {return .follow}
        return nil
    }

    static func parse(_ raw:String,focused:Bool=false)->AgentDirective? {
        let text=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        if text.range(of:#"^(?:что значит|что означает|what does|как (?:мне )?(?:создать|написать|запустить)|how (?:to|do i))\b"#,options:[.regularExpression,.caseInsensitive]) != nil {return nil}
        func match(_ pattern:String)->[String]? {
            guard let regex=try? NSRegularExpression(pattern:pattern,options:[.caseInsensitive,.dotMatchesLineSeparators]),
                  let result=regex.firstMatch(in:text,range:NSRange(text.startIndex...,in:text)) else { return nil }
            return (1..<result.numberOfRanges).map { i in
                guard let range=Range(result.range(at:i),in:text) else { return "" }
                return String(text[range])
            }
        }
        let start=#"^(?:(?:пожалуйста|please)[, ]+)?(?:"#
        let words=["ноль","один","два","три","четыре","пять","шесть","семь","восемь","девять","десять","одиннадцать","двенадцать","тринадцать","четырнадцать","пятнадцать","шестнадцать","семнадцать","восемнадцать","девятнадцать","двадцать"]
        let number=#")(?:\s+(?:номер\s+|№\s*|#)?(\d{1,5}|"#+words.joined(separator:"|")+#")\b)?"#
        let body=#"[\s,:.!?—-]*(.*)$"#
        let end=#"[\s.!?]*$"#
        func index(_ s:String)->Int? { Int(s) ?? words.firstIndex(of:s.lowercased()) }
        if let m=match(start+#"(?:создай|запусти|заведи) (?:нового )?(?:кодекс |codex )?агента|(?:create|start) (?:an? )?(?:new )?agent)\b"#+body) {
            if m[0].range(of:#"^(?:в |для |из |по )?(?:проект|папк|репозитор)"#,options:[.regularExpression,.caseInsensitive]) != nil {return .plan}
            return .create(m[0])
        }
        if let m=match(start+#"(?:скажи|передай|напиши|отправь|ответь|поручи) агенту|спроси (?:у )?агента|агент(?=\s+\d+\s*:)|(?:ask|tell|message) agent|agent(?=\s+\d+\s*:)"#+number+#"(?=[\s,:.!?—-]|$)"#+body) {
            if m[0].isEmpty && m[1].range(of:#"^(?:номер|№|проекта|из|котор|с именем|по |в проект|двадцать|тридцать|сорок|пятьдесят|шестьдесят|семьдесят|восемьдесят|девяносто|сто |in |named |from )"#,options:[.regularExpression,.caseInsensitive]) != nil {return .plan}
            if m[0].lowercased()=="двадцать" && words[1...9].contains(where:{m[1].lowercased().hasPrefix($0+" ")}) {return .plan}
            return .send(index(m[0]),m[1])
        }
        if let m=match(start+#"(?:покажи|прочитай) (?:вывод|ответ|результат) агента|что ответил агент|show (?:output of )?agent"#+number+end) { return .read(index(m[0])) }
        if let m=match(start+#"(?:покажи|прочитай|открой) (?:переписку|историю|диалог) (?:агента|с агентом)|(?:read|show) (?:history of )?agent"#+number+end) { return .history(index(m[0]),false) }
        if let m=match(start+#"(?:покажи )?статус агента|что делает агент|статус агентов|(?:покажи|назови|перечисли) (?:всех |последних )?агентов(?: (?:в )?(?:кодекс[еа]?|codex))?|agent status|list agents"#+number+end) { return .status(index(m[0])) }
        if let m=match(start+#"останови агента|stop agent"#+number+end) { return .stop(index(m[0])) }
        if match(start+#"(?:покажи|перечисли|назови) (?:агентов|сессии|диалоги)(?: (?:кодекса|codex))? (?:из |в )?(?:терминала|консоли|терминале|cli)|list cli agents)"#+end) != nil {return .source(.cli)}
        if match(start+#"(?:покажи|перечисли) (?:дочерних агентов|субагентов)|list subagents)"#+end) != nil {return .source(.children)}
        if let m=match(start+#"(?:найди|покажи) агентов (?:по проекту |проекта |по |из )(.+?))"#+end) { return .list(m[0],false) }
        if match(start+#"покажи архивных агентов|покажи архив кодекса|list archived agents)"#+end) != nil {return .list("",true)}
        if match(start+#"ещё агентов|еще агентов|покажи ещё агентов|покажи еще агентов|more agents)"#+end) != nil {return .more}
        if focused {
            if let m=match(start+#"(?:скажи|передай|напиши|отправь|ответь|поручи) ему|спроси у него|tell him|ask him)"#+body) { return .send(nil,m[0]) }
            if match(start+#"что он ответил|прочитай его ответ|что ответил|его ответ)"#+end) != nil { return .read(nil) }
            if match(start+#"(?:покажи|прочитай) (?:его )?переписку)"#+end) != nil {return .history(nil,false)}
            if match(start+#"(?:покажи |прочитай )?(?:более ранние сообщения|начало переписки|что было раньше|предыдущие сообщения)|older messages)"#+end) != nil {return .history(nil,true)}
        }
        if match(start+#"(?:какие|какие сейчас|какие у меня|какие у меня есть|какие есть) (?:сейчас )?агенты(?: (?:в )?(?:кодексе|codex))?|покажи список агентов|покажи сессии (?:кодекса|codex))"#+end) != nil {return .status(nil)}
        if let period=AgentPeriod.parse(text),
           match(#"^.*\b(?:агенты|агентов|сессии|диалоги|agents|sessions)\b"#) != nil,
           match(#"^.*\b(?:какие|покажи|перечисли|назови|кто|which|list|show)\b"#) != nil,
           match(#"^.*\b(?:проект\w*|архив\w*|создан\w*|создавал\w*|делали|сделали|напиши|попроси|передай|пиши|найди|про|и что|отправь|from project|created|send|tell)\b"#)==nil {
            let cli=match(#"^.*\b(?:терминал\w*|консол\w*|cli)\b"#) != nil
            let children=match(#"^.*\bдочерн\w*"#) != nil
            return .dated(period,cli ? .cli:children ? .children:.all)
        }
        if match(#"^.*?\b(?:агент(?:а|у|ом|ы|ами|ов|ам|е)?|кодекс(?:е|а|у)?|codex|agents?|сессии кодекса)\b"#) != nil {return .plan}
        return nil
    }
}
