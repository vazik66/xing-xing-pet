import SwiftUI

enum ReplyPart {
    case paragraph(String), heading(Int,String), quote(String), bullet(String,String)
    case code(String,String), table([[String]]), divider

    static func parse(_ reply:String)->[Self] {
        let lines=reply.replacingOccurrences(of:"\r\n",with:"\n").components(separatedBy:"\n")
        var parts=[Self](), paragraph=[String](), n=0
        func flush() {
            if !paragraph.isEmpty { parts.append(.paragraph(paragraph.joined(separator:"\n"))); paragraph=[] }
        }
        func cells(_ line:String)->[String] {
            line.trimmingCharacters(in:CharacterSet(charactersIn:" |\t"))
                .components(separatedBy:"|").map { $0.trimmingCharacters(in:.whitespaces) }
        }
        while n<lines.count {
            let raw=lines[n]
            let line=raw.trimmingCharacters(in:.whitespaces)
            n+=1
            if line.isEmpty { flush(); continue }
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                flush()
                let fence=String(line.prefix(3)), title=String(line.dropFirst(3)).trimmingCharacters(in:.whitespaces)
                let start=n
                while n<lines.count && !lines[n].trimmingCharacters(in:.whitespaces).hasPrefix(fence) { n+=1 }
                parts.append(.code(title,lines[start..<n].joined(separator:"\n")))
                n+=1; continue
            }
            if line.contains("|"),n<lines.count,lines[n].contains("|"),
               cells(lines[n]).allSatisfy({ $0.range(of:#"^:?-{2,}:?$"#,options:.regularExpression) != nil }) {
                flush()
                var rows=[cells(line)]
                n+=1
                while n<lines.count && lines[n].contains("|") { rows.append(cells(lines[n])); n+=1 }
                parts.append(.table(rows)); continue
            }
            let hashes=line.prefix(while:{$0=="#"}).count
            if (1...6).contains(hashes),line.dropFirst(hashes).first==" " {
                flush(); parts.append(.heading(hashes,String(line.dropFirst(hashes+1)))); continue
            }
            if line=="---" || line=="***" { flush(); parts.append(.divider); continue }
            if line.hasPrefix("> ") { flush(); parts.append(.quote(String(line.dropFirst(2)))); continue }
            if let range=line.range(of:#"^(?:[-*+]|\d+[.)])\s+"#,options:.regularExpression) {
                flush()
                let marker=line.first?.isNumber==true ? String(line[range]):"•"
                parts.append(.bullet(marker,String(line[range.upperBound...]))); continue
            }
            paragraph.append(raw)
        }
        flush()
        return parts
    }
}

extension Dialogue {
    static func readable(_ reply:String)->String {
        let text=ReplyPart.parse(reply).compactMap { part -> String? in
            switch part {
            case .paragraph(let value),.heading(_,let value),.bullet(_,let value),.quote(let value):return value
            default:return nil
            }
        }.joined(separator:"\n")
        return text.replacingOccurrences(of:#"\[([^\]]+)\]\([^)]+\)"#,with:"$1",options:.regularExpression)
            .replacingOccurrences(of:#"https?://\S+|\[\d+\]|[`*_~]"#,with:"",options:.regularExpression)
            .trimmingCharacters(in:.whitespacesAndNewlines)
    }
}

struct RichReply:View {
    let source:String
    let ru:Bool
    let refs:[SharedContent]
    let preview:(SharedContent)->Void

    private func inline(_ string:String)->Text {
        var input=string
        if !refs.isEmpty {
            input=input.replacingOccurrences(of:#"\[([1-6])\](?!\()"#,with:"[［$1］](xing-ref://$1)",options:.regularExpression)
        }
        // Plain URLs also work when the model did not use Markdown link syntax.
        if !input.contains("`") {
            input=input.replacingOccurrences(of:#"(?<![<(])(https?://[^\s<>]+[\w/=#-])"#,with:"<$1>",options:.regularExpression)
        }
        let text=try? AttributedString(markdown:input,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace))
        return Text(text ?? AttributedString(string))
    }
    var body:some View {
        let parts=ReplyPart.parse(source)
        VStack(alignment:.leading,spacing:9) {
            ForEach(parts.indices,id:\.self) { i in
                switch parts[i] {
                case let .paragraph(text):inline(text)
                case let .heading(level,text):
                    inline(text).font(.system(size:level==1 ? 20:level==2 ? 17:15,weight:.semibold)).padding(.top,i==0 ? 0:5)
                case let .quote(text):
                    inline(text).foregroundStyle(.secondary).padding(.leading,11)
                        .overlay(alignment:.leading) { Capsule().fill(.tertiary).frame(width:3) }
                case let .bullet(mark,text):
                    HStack(alignment:.firstTextBaseline,spacing:6) { Text(mark).foregroundStyle(.secondary);inline(text) }
                case let .code(label,text): CodeSnippet(label:label,text:text,ru:ru)
                case let .table(rows):
                    ScrollView(.horizontal) {
                        Grid(alignment:.topLeading,horizontalSpacing:17,verticalSpacing:9) {
                            ForEach(rows.indices,id:\.self) { r in
                                GridRow {
                                    ForEach(rows[r].indices,id:\.self) { c in
                                        inline(rows[r][c]).fontWeight(r==0 ? .semibold:.regular)
                                            .frame(maxWidth:240,alignment:.leading).fixedSize(horizontal:false,vertical:true)
                                    }
                                }
                                Divider().gridCellUnsizedAxes(.horizontal)
                            }
                        }.font(.system(size:13)).padding(.vertical,4)
                    }
                case .divider: Divider()
                }
            }
        }.environment(\.openURL,OpenURLAction { url in
            if url.scheme=="xing-ref",let n=Int(url.host ?? ""),refs.indices.contains(n-1) {
                preview(refs[n-1]);return .handled
            }
            guard ["https","http"].contains(url.scheme?.lowercased()),url.host?.isEmpty==false else { return .discarded }
            return .systemAction
        })
    }
}

private struct CodeSnippet:View {
    let label:String
    let text:String
    let ru:Bool
    @State private var copied=false
    @State private var error=""
    var body:some View {
        VStack(spacing:6) {
            HStack {
                Text(label.isEmpty ? "text":label.replacingOccurrences(of:"file:",with:"")).lineLimit(1)
                Spacer()
                Button { save() } label:{ Image(systemName:"arrow.down.to.line") }.help(ru ? "Сохранить файл":"Save file")
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text,forType:.string)
                    copied=true
                    DispatchQueue.main.asyncAfter(deadline:.now()+1.3) { copied=false }
                } label:{ Image(systemName:copied ? "checkmark":"doc.on.doc") }.help(ru ? "Копировать код":"Copy code")
            }.font(.system(size:12)).foregroundStyle(.secondary).buttonStyle(.plain)
            if !error.isEmpty { Text(error).font(.caption).foregroundStyle(.red) }
            ScrollView(.horizontal) {
                Text(verbatim:text).font(.system(size:12,design:.monospaced))
                    .textSelection(.enabled).fixedSize().padding(.vertical,6)
            }
        }.padding(11).background(Color.primary.opacity(0.048),in:RoundedRectangle(cornerRadius:11))
    }
    private func save() {
        let dialog=NSSavePanel()
        let name=String(label.dropFirst(5))
        dialog.nameFieldStringValue=label.hasPrefix("file:") && !name.isEmpty && !name.hasPrefix(".") &&
            name.rangeOfCharacter(from:CharacterSet(charactersIn:"/:").union(.controlCharacters))==nil ? name:"snippet.txt"
        guard dialog.runModal() == .OK,let url=dialog.url else { return }
        do { try text.write(to:url,atomically:true,encoding:.utf8) }
        catch { self.error=error.localizedDescription }
    }
}

struct SharedFilesView:View {
    let files:[SharedContent]
    let preview:(SharedContent)->Void
    var remove:((SharedContent)->Void)?
    var reuse:((SharedContent)->Void)?
    var body:some View {
        ScrollView(.horizontal,showsIndicators:false) {
            HStack(spacing:8) {
                ForEach(Array(files.enumerated()),id:\.element.id) { index,file in
                    HStack(spacing:6) {
                        Button { preview(file) } label:{
                            HStack(spacing:6) {
                                if let data=file.jpeg,let image=NSImage(data:data) {
                                    Image(nsImage:image).resizable().scaledToFill().frame(width:40,height:36).clipShape(RoundedRectangle(cornerRadius:5))
                                } else {
                                    Image(systemName:"doc.text").font(.system(size:18)).frame(width:27,height:36)
                                }
                                VStack(alignment:.leading,spacing:2) {
                                    Text(verbatim:file.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                                    Text("[\(index+1)]  "+(file.jpeg==nil ? "\(file.text.count) · TXT":"JPEG"))
                                        .font(.system(size:10,design:.monospaced)).foregroundStyle(.secondary)
                                }.frame(maxWidth:125,alignment:.leading)
                            }
                        }.help(file.name)
                        if let remove {
                            Button { remove(file) } label: { Image(systemName:"xmark.circle.fill").foregroundStyle(.secondary) }
                        }
                        if let reuse {
                            Button { reuse(file) } label: { Image(systemName:"plus.circle").foregroundStyle(.secondary) }
                        }
                    }.font(.system(size:12)).buttonStyle(.plain).padding(6)
                        .background(Color.primary.opacity(0.055),in:RoundedRectangle(cornerRadius:10))
                }
            }
        }
    }
}

struct AttachmentPreview:View {
    let file:SharedContent
    @State private var zoom=false
    @Environment(\.dismiss) private var dismiss
    var body:some View {
        VStack(spacing:12) {
            HStack {
                Text(verbatim:file.name).lineLimit(1).truncationMode(.middle).font(.headline)
                Spacer()
                if file.jpeg != nil {
                    Button { zoom.toggle() } label: { Image(systemName:zoom ? "minus.magnifyingglass":"plus.magnifyingglass") }
                }
                Button { dismiss() } label: { Image(systemName:"xmark") }.keyboardShortcut(.cancelAction)
            }
            if let data=file.jpeg,let image=NSImage(data:data) {
                if zoom {
                    ScrollView([.horizontal,.vertical]) {
                        Image(nsImage:image).resizable().frame(width:image.size.width,height:image.size.height)
                    }
                } else {
                    Image(nsImage:image).resizable().scaledToFit().frame(maxWidth:.infinity,maxHeight:.infinity)
                }
            } else {
                ScrollView { Text(verbatim:file.text).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }
            }
        }.padding(16).frame(width:620,height:460)
    }
}
