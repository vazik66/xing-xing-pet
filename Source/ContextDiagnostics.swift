import Foundation

extension Diagnostics {
    static func checkConversationContext(_ chat:Conversation) throws {
        let request="Покажи агентов за сегодня и вчера."
        let response="Агент 3 · Каталог"
        let follow="Что они сделали?"
        precondition(AgentDirective.parse(request) == .dated(.both,.all))
        precondition(AgentDirective.followUp(follow) == .activity)
        precondition(AgentDirective.followUp("А вчера?") == .dated(.yesterday,.all))
        precondition(AgentDirective.parse("Сравни результаты агентов.") == .plan)
        precondition(AgentDirective.followUp("Покажи список снова.") == .recap)
        precondition(AgentDirective.followUp("Поиграем в мяч?")==nil)

        let file=SharedContent(name:"private.txt",text:"private-file-456")
        chat.lines=[
            .init(user:true,text:request,project:true,discussion:request),
            .init(user:false,text:response,project:true,discussion:response),
            .init(user:true,text:follow,project:true,discussion:follow),
            .init(user:false,text:"private-worker-123",project:true,agent:3,discussion:"Ответ агента №3"),
            .init(user:false,text:"private-raw-789",project:true),
            .init(user:true,text:"Орбита",files:[file]),
            .init(user:false,text:"Ты про агента?")
        ]
        let memory=Dialogue.previous(chat.history)
        let prior=Dialogue.json(memory)
        precondition(memory.count==6 && prior.contains(response) && prior.contains(follow) && prior.contains("Орбита"))
        precondition(!prior.contains("private-"))
        let prompt=Dialogue.prompt(chat.history+[.init(user:true,text:"Покажи список снова.")],.curious)
        precondition(prompt.contains(response) && !prompt.contains("private-"))
        let book=chat.directory
        var cal=Calendar(identifier:.gregorian)
        cal.timeZone=TimeZone(secondsFromGMT:19800)!
        let now=cal.date(from:DateComponents(year:2024,month:3,day:1,hour:8))!
        let today=AgentPeriod.today.range(now:now,calendar:cal)
        let yesterday=AgentPeriod.yesterday.range(now:now,calendar:cal)
        let both=AgentPeriod.both.range(now:now,calendar:cal)
        precondition(yesterday.upperBound==today.lowerBound && both.lowerBound==yesterday.lowerBound)
        precondition(both.contains(today.lowerBound) && !both.contains(today.upperBound))
        let row:CodexRPC.JSON=["id":UUID().uuidString,"cwd":"/tmp/test","name":"1 января",
                               "createdAt":0,"updatedAt":today.lowerBound.timeIntervalSince1970]
        guard let entry=CodexEntry(row),let updated=entry.updated else { throw PetError("Codex date") }
        precondition(today.contains(updated) && !yesterday.contains(updated))
        let n=book.remember(entry)
        book.recordMentions(in:"Поиск завершён.",candidates:[n])
        precondition(book.displayed.isEmpty)
        book.recordMentions(in:"№\(n) и №999",candidates:[n])
        precondition(book.displayed==[n] && book.focus==n)
        chat.clear()
        precondition(chat.history.isEmpty && chat.directory.displayed.isEmpty && chat.directory.focus==nil)
        print("PASS · shared conversation, date boundaries, visible references and project privacy")
    }
}
