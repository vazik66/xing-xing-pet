import Foundation

enum AgentPeriod:String {
    case today, yesterday, both
    static func parse(_ text:String)->Self? {
        let words=Set(text.lowercased().split(whereSeparator:{!$0.isLetter}).map(String.init))
        let today=words.contains("сегодня") || words.contains("today")
        let yesterday=words.contains("вчера") || words.contains("yesterday")
        if today && yesterday {return .both}
        if today {return .today}
        return yesterday ? .yesterday:nil
    }
    func range(now:Date=Date(),calendar:Calendar = .current)->Range<Date> {
        let today=calendar.startOfDay(for:now)
        let start=self == .today ? today:calendar.date(byAdding:.day,value:-1,to:today)!
        let end=self == .yesterday ? today:calendar.date(byAdding:.day,value:1,to:today)!
        return start..<end
    }
}

struct CodexEntry {
    typealias JSON=CodexRPC.JSON
    let uuid:String
    let folder:URL
    let title:String
    let created:Date?
    let updated:Date?
    let state:String
    let acceptsInput:Bool
    let archived:Bool
    let nickname:String
    static func stamp(_ value:Date?)->String {
        guard let value else { return "—" }
        let format=Date.VerbatimFormatStyle(
            format:"\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
            timeZone:.current,calendar:.init(identifier:.gregorian))
        return value.formatted(format)
    }
    var live:Bool { state=="active" || state=="idle" }
    init?(_ row:JSON,archived:Bool=false) {
        guard let id=row["id"] as? String,UUID(uuidString:id) != nil,
              let cwd=row["cwd"] as? String,cwd.hasPrefix("/"),row["ephemeral"] as? Bool != true else { return nil }
        uuid=id
        created=(row["createdAt"] as? NSNumber).map { Date(timeIntervalSince1970:$0.doubleValue) }
        updated=(row["updatedAt"] as? NSNumber).map { Date(timeIntervalSince1970:$0.doubleValue) }
        folder=URL(fileURLWithPath:cwd)
        nickname=row["agentNickname"] as? String ?? ""
        let parts=[row["name"] as? String,nickname,row["preview"] as? String]
        let text=parts.compactMap{$0}.first(where:{!$0.isEmpty}) ?? "Codex"
        title=String(text.prefix(160)).split(whereSeparator:{$0.isWhitespace}).joined(separator:" ")
        state=(row["status"] as? JSON)?["type"] as? String ?? "notLoaded"
        acceptsInput=row["canAcceptDirectInput"] as? Bool != false
        self.archived=archived
    }
    func matches(_ query:String)->Bool {
        let text=[title,nickname,folder.lastPathComponent,uuid].joined(separator:" ")
        return query.split(whereSeparator:{$0.isWhitespace}).allSatisfy{ text.localizedStandardContains(String($0)) }
    }
}

struct CodexHistory {
    let messages:[String]
    let lastAnswer:String?
    let lastQuestion:String?
    let turn:String?
    let status:String
    let cursor:String?
    init(_ page:CodexRPC.JSON,ru:Bool) {
        typealias JSON=CodexRPC.JSON
        let turns=page["data"] as? [JSON] ?? []
        cursor=page["nextCursor"] as? String
        status=turns.first?["status"] as? String ?? ""
        turn=status=="inProgress" ? turns.first?["id"] as? String:nil
        var rows=[String](),answer:String?,question:String?
        for t in turns.reversed() {
            for item in t["items"] as? [JSON] ?? [] {
                switch item["type"] as? String {
                case "userMessage":
                    let body=(item["content"] as? [JSON] ?? []).compactMap { part -> String? in
                        guard part["type"] as? String=="text" else { return nil }
                        return part["text"] as? String
                    }.joined(separator:"\n")
                    if !body.isEmpty { question=body; rows.append((ru ? "Вы · ":"You · ")+String(body.suffix(6000))) }
                case "agentMessage":
                    if let text=item["text"] as? String,!text.isEmpty {
                        answer=String(text.suffix(12000))
                        rows.append("Codex · "+String(text.suffix(6000)))
                    }
                default:break // exclude reasoning, shell output, hidden instructions and binary data
                }
            }
        }
        messages=rows
        lastAnswer=answer
        lastQuestion=question
    }
}

// Numbers are stable for the whole pet session. Filtering or sorting a list
// must never redirect a spoken instruction to a different conversation.
final class CodexDirectory {
    typealias JSON=CodexRPC.JSON
    private var ids=[String:Int]()
    private var next=1
    private(set) var entries=[Int:CodexEntry]()
    var focus:Int?
    private(set) var displayed=[Int]()
    private(set) var period:AgentPeriod?
    private(set) var resultCount=0
    private(set) var todayCount=0
    var more=[CodexEntry]()
    var outcomes=[Int:String]()
    var older=[Int:String]()
    var proxy:URL?
    func reserve()->Int { defer { next+=1 }; return next }
    @discardableResult func remember(_ entry:CodexEntry,as preferred:Int?=nil)->Int {
        let n=ids[entry.uuid] ?? preferred ?? reserve()
        ids[entry.uuid]=n
        entries[n]=entry
        return n
    }
    // A coordinator can run several searches and mention only a subset
    // in the actual answer. Resolve references against that subset only.
    func recordMentions(in answer:String,candidates:Set<Int>) {
        guard !candidates.isEmpty else {return}
        let pattern=#"(?i)(?:№|#|\bагент(?:а|у|ом)?\s+|\bagent\s+)\s*(\d{1,5})\b"#
        guard let regex=try? NSRegularExpression(pattern:pattern) else {return}
        var visible=[Int]()
        for match in regex.matches(in:answer,range:NSRange(answer.startIndex...,in:answer)) {
            guard let range=Range(match.range(at:1),in:answer),let n=Int(answer[range]),
                  candidates.contains(n),entries[n] != nil,!visible.contains(n) else {continue}
            visible.append(n)
        }
        guard !visible.isEmpty else {return}
        displayed=visible
        resultCount=visible.count
        period=nil
        more=[]
        focus=visible.count==1 ? visible.first:nil
    }
    @MainActor private func connect() async throws -> CodexRPC {
        for shared in [true,false] {
            let client=CodexRPC()
            do {
                try client.open(cwd:FileManager.default.temporaryDirectory,proxy:proxy,shared:shared)
                try await client.initialize()
                return client
            } catch {
                client.close()
                if !shared || Task.isCancelled { throw error }
            }
        }
        throw PetError("Codex · offline")
    }
    enum Source:String {
        case all,cli,children
        var kinds:[String] {
            let child=["subAgent","subAgentThreadSpawn","subAgentOther","subAgentReview","subAgentCompact"]
            switch self {
            case .all:return ["cli","vscode","appServer","exec","unknown"]+child
            case .cli:return ["cli"]
            case .children:return child
            }
        }
    }
    @MainActor func list(_ query:String="",archived:Bool=false,limit:Int=12,source:Source = .all,
                         period:AgentPeriod?=nil,publish:Bool=true) async throws -> [Int] {
        let client=try await connect()
        defer { client.close() }
        var params:JSON=["limit":100,"sortKey":"updated_at","modelProviders":[String](),"archived":archived,
                         "sourceKinds":source.kinds]
        let now=Date()
        let interval=period?.range(now:now)
        var matches=[CodexEntry](),seen=Set<String>()
        repeat {
            let result=try await client.call("thread/list",params)
            try Task.checkCancellation()
            for row in result["data"] as? [JSON] ?? [] {
                guard let entry=CodexEntry(row,archived:archived),entry.matches(query),seen.insert(entry.uuid).inserted else { continue }
                if let interval,entry.updated.map(interval.contains) != true { continue }
                matches.append(entry)
            }
            guard let next=result["nextCursor"] as? String,next != params["cursor"] as? String else { break }
            params["cursor"]=next
        } while true
        // A private tool search is not a list that the user has seen.
        let values=try await load(Array(matches.prefix(limit)),client:client)
        if publish {
            self.period=period
            resultCount=matches.count
            let today=AgentPeriod.today.range(now:now)
            todayCount=matches.filter { $0.updated.map(today.contains)==true }.count
            more=Array(matches.dropFirst(values.count))
            displayed=values
            focus=values.count==1 && more.isEmpty ? values[0]:nil
        }
        return values
    }
    @MainActor func page(_ count:Int=12) async throws -> [Int] {
        guard !more.isEmpty else {return []}
        let client=try await connect()
        defer { client.close() }
        let values=try await load(Array(more.prefix(count)),client:client)
        more.removeFirst(values.count)
        displayed=values
        focus=nil
        return values
    }
    @MainActor private func load(_ matches:[CodexEntry],client:CodexRPC) async throws -> [Int] {
        let values=matches.map { remember($0) }
        // notLoaded means the daemon has no live handle, not that the last
        // request succeeded. Fetch the latest turn state without loading text.
        for n in values {
            guard let entry=entries[n],!entry.live,!entry.archived else {continue}
            let params:JSON=["threadId":entry.uuid,"limit":1,"itemsView":"notLoaded"]
            let data=try? await client.call("thread/turns/list",params,timeout:5)
            try Task.checkCancellation()
            outcomes[n]=(data?["data"] as? [JSON])?.first?["status"] as? String
        }
        return values
    }
    // One small text-only excerpt per visible agent. Don't change selection
    // or the paging cursor while answering a question about a group.
    @MainActor func activity(_ numbers:[Int],ru:Bool) async throws -> [JSON] {
        let client=try await connect()
        defer { client.close() }
        var result=[JSON]()
        for n in numbers {
            guard let entry=entries[n] else {continue}
            let params:JSON=["threadId":entry.uuid,"limit":1,"itemsView":"summary","sortDirection":"desc"]
            var item:JSON=["id":n,"title":entry.title]
            if let raw=try? await client.call("thread/turns/list",params,timeout:6) {
                let latest=CodexHistory(raw,ru:ru)
                item["status"]=latest.status
                item["request"]=latest.lastQuestion.map {String($0.prefix(480))}
                item["reply"]=latest.lastAnswer.map {String($0.suffix(900))}
            } else { item["status"]="unavailable" }
            try Task.checkCancellation()
            result.append(item)
        }
        return result
    }
    @MainActor func inspect(_ n:Int,olderPage:Bool=false,ru:Bool=true,count:Int=6,trackPage:Bool=true) async throws -> (CodexEntry,CodexHistory) {
        guard let entry=entries[n] else { throw PetError("Codex · #\(n)?") }
        let client=try await connect()
        defer { client.close() }
        let result=try await client.call("thread/read",["threadId":entry.uuid])
        guard let row=result["thread"] as? JSON,let latest=CodexEntry(row,archived:entry.archived),
              latest.uuid==entry.uuid else { throw PetError("Codex · thread/read") }
        _=remember(latest)
        var params:JSON=["threadId":entry.uuid,"limit":count,"itemsView":"summary","sortDirection":"desc"]
        if olderPage {
            guard let cursor=older[n] else { throw PetError(ru ? "Это начало переписки.":"No earlier messages.") }
            params["cursor"]=cursor
        }
        let page=try await client.call("thread/turns/list",params)
        let history=CodexHistory(page,ru:ru)
        if trackPage && count>1 { older[n]=history.cursor }
        return (latest,history)
    }
}
