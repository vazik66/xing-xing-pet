import Foundation

// One local transcript, saved by default. Persist the same text projection used
// in conversation, never a worker's raw transcript or an attachment payload.
struct ChatArchive {
    let url:URL
    static var local:ChatArchive {
        let root=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
        return ChatArchive(url:root.appendingPathComponent("Xing Xing/Chat/history.json"))
    }
    private struct Entry:Codable {
        let user:Bool
        let date:Date
        let text:String
        let project:Bool
    }
    private struct Archive:Codable {
        let entries:[Entry]
        let checkpoint:ConversationMemory.Checkpoint?
    }

    func read() throws -> ([ConversationLine],ConversationMemory.Checkpoint?) {
        guard FileManager.default.fileExists(atPath:url.path) else {return ([],nil)}
        let state=try JSONDecoder().decode(Archive.self,from:Data(contentsOf:url))
        let lines=state.entries.map { entry in
            ConversationLine(date:entry.date,user:entry.user,text:entry.text,project:entry.project,
                             discussion:entry.project ? entry.text:nil)
        }
        return (lines,state.checkpoint)
    }
    func save(_ lines:[ConversationLine],checkpoint:ConversationMemory.Checkpoint?) throws {
        let entries=lines.compactMap { line -> Entry? in
            guard let item=line.contextualLine else {return nil}
            return Entry(user:item.user,date:line.date,text:item.text,project:line.project)
        }
        guard !entries.isEmpty else {try erase();return}
        let data=try JSONEncoder().encode(Archive(entries:entries,checkpoint:checkpoint))
        let fm=FileManager.default
        try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try data.write(to:url,options:.atomic)
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
    }
    func erase() throws {
        if FileManager.default.fileExists(atPath:url.path) {try FileManager.default.removeItem(at:url)}
    }
}
