import Foundation

// All three paths (voice, typed commands and the optional project picker)
// use the same registry. A number is never a position in the latest list.
extension Conversation {
    @MainActor private func describe(_ ids:[Int],spoken:Bool=false,internalSearch:Bool=false)->String {
        let rows=ids.compactMap { id -> String? in
            guard let e=directory.entries[id] else { return nil }
            let local=workers.first(where:{$0.id==id && $0.state != .closed})
            let state:String
            if let local { state=local.status }
            else if e.archived { state=tr("архив","archived") }
            else if e.state=="active" { state=tr("работает","running") }
            else if e.state=="idle" { state=tr("ждёт","idle") }
            else {
                switch directory.outcomes[id] {
                case "completed":state=tr("завершён","completed")
                case "failed":state=tr("ошибка","failed")
                case "interrupted":state=tr("прерван","interrupted")
                case "inProgress":state=tr("в работе","in progress")
                default:state=tr("сохранён","saved")
                }
            }
            let title=String(e.title.prefix(spoken ? 48:90))
            let stamp=CodexEntry.stamp(e.updated)
            let when=internalSearch ? "updated "+stamp+", created "+CodexEntry.stamp(e.created):stamp
            return [tr("Агент ","Agent ")+String(id),when,e.folder.lastPathComponent,state,title].joined(separator:" · ")
        }
        if internalSearch {return rows.isEmpty ? "No matches":rows.joined(separator:"\n")}
        let label:String
        switch directory.period {
        case .both:
            let today=directory.todayCount, yesterday=directory.resultCount-today
            label=tr("Вчера — \(yesterday), сегодня — \(today)","Yesterday — \(yesterday), today — \(today)")
        case .today:label=tr("Сегодня","Today")
        case .yesterday:label=tr("Вчера","Yesterday")
        case nil:label=tr("Агенты","Agents")
        }
        let header=directory.period == .both
            ? tr("По последнему обновлению. ","By last update. ")+label
            : label+tr(" по последнему обновлению"," by last update")+" · "+String(directory.resultCount)
        guard !rows.isEmpty else { return header+"\n"+tr("Совпадений нет.","No matches.") }
        let more=directory.more.isEmpty ? "":tr("\nСкажи «ещё агентов», чтобы продолжить.","\nSay “more agents” to continue.")
        return header+"\n"+rows.joined(separator:"\n")+more
    }

    @MainActor func agentContext(_ previous:[ConversationLine])->CodexRPC.JSON {
        var context:CodexRPC.JSON=["history":Dialogue.previous(previous),"localTime":CodexEntry.stamp(Date()),
                                   "timeZone":TimeZone.current.identifier,"visibleList":directory.displayed]
        context["focusedAgent"]=directory.focus
        context["visibleTitles"]=directory.displayed.compactMap { n -> CodexRPC.JSON? in
            guard let entry=directory.entries[n] else {return nil}
            return ["id":n,"title":entry.title,"updated":CodexEntry.stamp(entry.updated)]
        }
        context["period"]=directory.period?.rawValue
        return context
    }

    @MainActor func perform(_ command:AgentDirective,text:String,spoken:Bool,files:[SharedContent],
                            previous:[ConversationLine]=[]) async throws -> String {
        directory.proxy=try Dialogue.proxyURL(proxy)
        let count=spoken ? 3:12
        let missing=PetError(tr("Уточни номер агента. Скажи «Покажи агентов».","Which agent? Say “List agents”."))
        func resolve(_ id:Int?) throws -> Int {
            guard let n=id ?? directory.focus,directory.entries[n] != nil else { throw missing }
            return n
        }
        switch command {
        case .status(nil):
            return describe(try await directory.list(limit:count),spoken:spoken)
        case .dated(let period,let source):
            return describe(try await directory.list(limit:12,source:source,period:period),spoken:spoken)
        case .recap:
            if directory.displayed.isEmpty {
                return tr("В чате пока нет списка агентов. Скажи «Покажи агентов».","There is no list in chat yet. Say “List agents”.")
            }
            return tr("Здесь, в чате Син Син. Повторю список.\n","Here in Xing Xing’s chat. Here’s the list again.\n")+describe(directory.displayed)
        case .source(let source):
            return describe(try await directory.list(limit:count,source:source),spoken:spoken)
        case .list(let query,let archive):
            let matches=try await directory.list(query,archived:archive,limit:count)
            return describe(matches,spoken:spoken)
        case .more:
            if directory.more.isEmpty {return tr("Это конец списка.","End of the list.")}
            return describe(try await directory.page(count),spoken:spoken)
        case .status(let id):
            let n=try resolve(id)
            let (entry,history)=try await directory.inspect(n,ru:ru,count:1)
            directory.focus=n
            var state=tr("Сохранён","Saved")
            switch history.status {
            case "inProgress":state=tr("В работе","Working")
            case "completed":state=tr("Задача завершена","Completed")
            case "failed":state=tr("Ошибка","Failed")
            case "interrupted":state=tr("Прерван","Interrupted")
            default:break
            }
            return "#\(n) · "+state+" · "+entry.title
        case .read(let id),.history(let id,_):
            let n=try resolve(id)
            let (_,history)=try await directory.inspect(n,olderPage:command == .history(id,true),ru:ru)
            directory.focus=n
            let body:String
            if case .read=command {
                let active=workers.first(where:{$0.id==n && $0.busy})
                body=active.map{$0.output.isEmpty ? $0.status:$0.output} ?? history.lastAnswer ?? tr("Ответа пока нет.","No answer yet.")
            } else {
                body=String(history.messages.joined(separator:"\n\n").suffix(32000))
            }
            return tr("Агент ","Agent ")+"\(n)\n\n"+body
        case .stop(let id):
            let n=try resolve(id)
            guard let worker=workers.first(where:{$0.id==n && $0.busy}) else {
                return tr("У меня нет активной задачи этого агента.","No task running here for this agent.")
            }
            worker.stop()
            return worker.label+" · "+worker.status
        case .create(let message),.send(_,let message):
            var target:Int?
            if case .send(let id,_)=command { target=try resolve(id) }
            if message.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                pendingAssignment=target.map { .send($0,"") } ?? .create("")
                return target==nil ? tr("Что поручить новому агенту?","What should the new agent do?"):tr("Что передать агенту?","What should I send?")
            }
            return try await dispatchAgent(message,to:target,files:files,spoken:spoken,discussion:text)
        case .plan,.activity,.follow:
            let coordinator=AgentTools()
            planner=coordinator
            defer { if planner === coordinator { planner=nil } }
            let prepared=try await prepareMemory(previous,question:text,proxy:directory.proxy,model:model)
            var context=agentContext(prepared)
            if command == .activity {
                let plural=text.range(of:#"\b(они|каждый|they)\b"#,options:[.regularExpression,.caseInsensitive]) != nil
                let selected=plural ? directory.displayed:directory.focus.map{[$0]} ?? []
                if !selected.isEmpty {context["activity"]=try await directory.activity(selected,ru:ru)}
            }
            try Task.checkCancellation()
            var permitted=Set(directory.displayed)
            if let n=directory.focus { permitted.insert(n) }
            var searched=Set<Int>()
            let answer=try await coordinator.run(text,context:context,readOnly:command != .plan,
                                                  model:model,proxy:directory.proxy,ru:ru,spoken:spoken) { [weak self] name,args in
                guard let self else { throw CancellationError() }
                try Task.checkCancellation()
                let n=args["id"] as? Int ?? 0
                switch name {
                case "list_agents":
                    let scope=CodexDirectory.Source(rawValue:args["source"] as? String ?? "") ?? .all
                    let period=AgentPeriod(rawValue:args["period"] as? String ?? "")
                    let ids=try await self.directory.list(args["query"] as? String ?? "",archived:args["archived"] as? Bool ?? false,
                                                          source:scope,period:period,publish:false)
                    permitted.formUnion(ids)
                    searched.formUnion(ids)
                    return self.describe(ids,internalSearch:true)
                case "read_agent":
                    guard permitted.contains(n) else { throw missing }
                    let (_,page)=try await self.directory.inspect(n,ru:self.ru,trackPage:false)
                    return String(page.messages.joined(separator:"\n\n").suffix(16000))
                case "send_agent","create_agent":
                    guard let goal=args["message"] as? String,!goal.isEmpty else { throw missing }
                    let to=name=="send_agent" ? n:0
                    let project=name=="create_agent" ? (args["projectFrom"] as? Int ?? 0):0
                    guard (to==0 || permitted.contains(to)),(project==0 || permitted.contains(project)),
                          name != "send_agent" || to>0 else { throw missing }
                    return try await self.dispatchAgent(goal,to:to>0 ? to:nil,folder:self.directory.entries[project]?.folder,files:files,spoken:spoken)
                default:throw missing
                }
            }
            try Task.checkCancellation()
            directory.recordMentions(in:answer,candidates:searched)
            return answer
        }
    }

    @MainActor func dispatchAgent(_ goal:String,to target:Int?,folder:URL?=nil,edit:Bool=false,
                                  files:[SharedContent],spoken:Bool,discussion:String?=nil) async throws -> String {
        let route=try Dialogue.proxyURL(proxy)
        directory.proxy=route
        let n=target ?? directory.reserve()
        let existing=workers.first(where:{$0.id==n && $0.state != .closed})
        var resume:CodexEntry?
        if target != nil && existing==nil {
            let (record,latest)=try await directory.inspect(n,ru:ru,count:1)
            guard !record.archived,record.acceptsInput else {
                throw PetError(tr("Этот диалог доступен только для чтения.","This conversation is read-only."))
            }
            if latest.turn != nil && !record.live {
                throw PetError(tr("Агент занят в другом процессе Codex. Подключиться к его ходу не получилось. Сообщение не отправлено.","That turn belongs to a separate Codex process. Message not sent."))
            }
            resume=record
        }
        try Task.checkCancellation()
        let worker=existing ?? Agent(id:n,folder:resume?.folder ?? folder,edit:edit,ru:ru)
        if worker.edit && !edit {
            throw PetError(tr("У этого агента есть право на запись. Подтверди поручение в режиме проекта.","Confirm in project mode for this write-enabled agent."))
        }
        if spoken { spokenAgents.insert(n) }
        if existing==nil {
            workers.removeAll { $0.id==n }
            workers.append(worker)
            worker.onOpen={ [weak self] entry in self?.directory.remember(entry,as:n) }
            let receive:(String)->Void={ [weak self,weak worker] text in
                guard let self,let worker,self.workers.contains(where:{ $0 === worker }) else { return }
                let refs=self.lines.last(where:{$0.user && $0.agent==n})?.files ?? []
                self.lines.append(.init(user:false,text:text,project:true,agent:n,references:refs,
                                        discussion:"В чат пришёл ответ агента №\(n)."))
                // Release the writer lock so the CLI can immediately resume it.
                if !worker.edit { worker.close() }
                self.agentDidFinish(n,text:text)
            }
            worker.finished=receive
            worker.notice=receive
        }
        let line=ConversationLine(user:true,text:goal,project:true,agent:n,files:files,discussion:discussion)
        lines.append(line)
        do {
            if existing != nil { try await worker.message(goal,files:files) }
            else { try await worker.start(goal,proxy:route,files:files,resume:resume) }
        } catch {
            if existing==nil { worker.close();workers.removeAll{$0===worker} }
            lines.removeAll{$0.id==line.id}
            spokenAgents.remove(n)
            throw error
        }
        directory.focus=n
        return worker.label+tr(" принял поручение."," accepted the task.")
    }
}
