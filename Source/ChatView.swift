import SwiftUI
import UniformTypeIdentifiers

struct ChatView: View {
    @ObservedObject var chat:Conversation
    @Environment(\.colorScheme) private var scheme
    @State private var preferences=false
    @State private var dropping=false
    @State private var showLatest=false
    @State private var jump=false
    @State private var confirmClear=false
    @FocusState private var focused:Bool
    private var dark:Bool { scheme == .dark }
    private var canvas:Color { Color(white:dark ? 0.095:0.989) }
    private var surface:Color { Color(white:dark ? 0.14:1) }
    private var edge:Color { Color.primary.opacity(dark ? 0.14:0.095) }
    private var muted:Color { Color.primary.opacity(dark ? 0.66:0.59) }
    private var canConfigure:Bool { !chat.busy && !chat.wake }
    private func tr(_ ru:String,_ en:String)->String { chat.tr(ru,en) }

    var body: some View {
        VStack(spacing:0) {
            header
            VStack(spacing:0) {
                feed
                composer
            }.frame(maxWidth:696).frame(maxWidth:.infinity)
        }.background(canvas).ignoresSafeArea(.container,edges:.top)
        .onAppear {
            focused=true
            chat.composing=true
            if !chat.api && chat.models.isEmpty { chat.refreshModels() }
        }
        .onChange(of:focused) { _,value in chat.composing=value && !preferences }
        .onChange(of:preferences) { _,value in chat.composing=focused && !value }
        .sheet(item:$chat.preview) { file in AttachmentPreview(file:file) }
        .onDrop(of:[UTType.fileURL,UTType.image],isTargeted:$dropping,perform:chat.drop)
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius:13).strokeBorder(Color.accentColor,style:StrokeStyle(lineWidth:2,dash:[5,4]))
                    .background(Color.accentColor.opacity(0.06)).padding(5).allowsHitTesting(false)
            }
        }
        .confirmationDialog(tr("Очистить чат и закрыть всех агентов?","Clear chat and end all agents?"),isPresented:$confirmClear) {
            Button(tr("Очистить","Clear"),role:.destructive,action:chat.clear)
        }
    }

    private func icon(_ symbol:String,_ hint:String,_ action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Image(systemName:symbol).font(.system(size:13,weight:.regular))
                .frame(width:27,height:27).contentShape(Rectangle())
        }.buttonStyle(QuietButton()).help(hint).accessibilityLabel(hint)
    }
    private var header:some View {
        HStack(spacing:4) {
            Text(tr("Син Син","Xing Xing")).font(.system(size:14,weight:.semibold))
            Spacer()
            if !chat.agents {
                icon(chat.voice ? "speaker.wave.2":"speaker.slash",tr("Озвучивать ответы","Read aloud")) {
                    chat.voice.toggle()
                    if !chat.voice && chat.phase == .speaking { chat.stop() }
                }
                icon(chat.wake ? "waveform.circle.fill":"waveform.circle",
                     tr("Слушать «Син Син» даже при закрытом чате","Listen for Xing Xing even with chat closed"),chat.toggleWake)
                    .foregroundStyle(chat.wake ? Color.accentColor:.primary).disabled(chat.busy && !chat.wake)
            }
            icon("rectangle.dashed.badge.record",tr("Снимок экрана","Screenshot"),chat.captureScreen)
                .disabled(chat.busy).keyboardShortcut("s",modifiers:[.command,.shift])
            Menu {
                Button(tr("Настройки","Settings")) { preferences=true }.disabled(!canConfigure)
                Divider()
                Button(tr("Очистить диалог","Clear messages"),role:.destructive) { confirmClear=true }
                    .disabled(chat.busy || (chat.lines.isEmpty && chat.draft.isEmpty && chat.attachments.isEmpty))
            } label: { Image(systemName:"ellipsis").frame(width:26,height:26) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel(tr("Действия","Actions"))
        }.font(.system(size:13)).padding(.leading,86).padding(.trailing,14).frame(height:46)
    }
    private var feed:some View {
        GeometryReader { bounds in
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing:22) {
                        ForEach(chat.lines) { line in
                            VStack(alignment:.leading,spacing:4) {
                                MessageView(line:line,chat:chat)
                                if let id=line.agent,let agent=chat.workers.first(where:{$0.id==id}),
                                   chat.lines.last(where:{$0.agent==id})?.id==line.id {
                                    AgentActivity(agent:agent,chat:chat)
                                }
                            }.id(line.id)
                        }
                    }.padding(.horizontal,24).padding(.top,15).padding(.bottom,8)
                        .onGeometryChange(for:CGFloat.self) { content in
                            content.frame(in:.scrollView).maxY-bounds.size.height
                        } action: { overflow in showLatest=overflow>38 }
                }
                    .overlay { if chat.lines.isEmpty { welcome } }
                    .onChange(of:jump) { _,_ in
                        if let id=chat.lines.last?.id { withAnimation { reader.scrollTo(id,anchor:.bottom) } }
                    }
                    .onChange(of:chat.lines.last?.id,initial:true) { _,id in
                        if let id { reader.scrollTo(id,anchor:chat.lines.last?.project == true ? .top:.bottom) }
                    }
            }
        }
    }
    private var welcome:some View {
        VStack(spacing:16) {
            Button(action:chat.toggleMic) {
                VoiceDots(chat:chat).frame(width:108,height:66).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel(tr("Поговорить с Син Син","Talk to Xing Xing"))
                .disabled(chat.busy && chat.phase != .listening)
            if chat.agents {
                Text(tr("Что поручить агенту? Папка нужна только для работы с файлами.","What should the agent do? Choose a folder only for file tasks."))
            } else {
                Text(chat.phase == .listening ? tr("Нажми, чтобы закончить","Tap to finish"):tr("Нажми и говори","Tap to speak"))
            }
        }.font(.system(size:14,weight:.medium)).foregroundStyle(muted)
            .multilineTextAlignment(.center).frame(maxWidth:305).padding(.horizontal,18)
    }
    private var composer:some View {
        VStack(spacing:9) {
            if chat.agents {
                HStack {
                    if let worker=chat.recipient {
                        Label(worker.label,systemImage:"person.crop.circle")
                        Spacer()
                        Text(worker.folder?.lastPathComponent ?? tr("Без проекта","No project")).foregroundStyle(muted)
                    } else {
                        Label(tr("Агент","Agent"),systemImage:"person.badge.plus")
                        Button(action:chat.chooseFolder) {
                            Label(chat.project?.lastPathComponent ?? tr("Папка","Folder"),systemImage:"folder")
                        }.lineLimit(1).help(chat.project?.path ?? "").buttonStyle(.plain)
                        Spacer(minLength:0)
                        if chat.project != nil {
                            Toggle(tr("Изменения","Allow edits"),isOn:$chat.edit).toggleStyle(.switch).controlSize(.small)
                        }
                    }
                    icon("xmark",tr("Убрать задачу","Remove project task")) { chat.agents=false }
                }.font(.system(size:12)).disabled(chat.busy).padding(.horizontal,6)
            }
            if chat.busy || chat.wake || !chat.status.isEmpty {
                HStack(spacing:7) {
                    if chat.busy {
                        VoiceDots(chat:chat).frame(width:24,height:22)
                    } else { Image(systemName:"info.circle") }
                    Text(chat.status.isEmpty ? (chat.phase == .waiting ?
                        tr("Жду «Син Син» даже при закрытом чате","Listening for Xing Xing even with chat closed"):chat.caption):chat.status)
                        .textSelection(.enabled).lineLimit(3)
                    Spacer(minLength:0)
                }.font(.system(size:12)).foregroundStyle(muted).padding(.horizontal,6)
            }
            VStack(spacing:9) {
                if !chat.attachments.isEmpty {
                    SharedFilesView(files:chat.attachments,preview:{ chat.preview=$0 },remove:{ file in
                        chat.attachments.removeAll { $0.id==file.id }
                    })
                    if chat.attachments.contains(where:{$0.screen}) {
                        Text(tr("Проверь снимок перед отправкой в ","Review screenshot before sending to ")+chat.backend)
                            .font(.caption).foregroundStyle(muted).frame(maxWidth:.infinity,alignment:.leading)
                    }
                }
                TextField(chat.agents ? tr("Сообщение агенту…","Message the agent…") : tr("Спроси о чём угодно…","Ask anything…"),text:$chat.draft,axis:.vertical)
                    .lineLimit(2...6).textFieldStyle(.plain).font(.system(size:14)).focused($focused)
                    .padding(.horizontal,6).padding(.top,7)
                    .onKeyPress(.return, phases:.down) { press in
                        if press.modifiers.contains(.shift) { return .ignored }
                        chat.send(); return .handled
                    }
                HStack(spacing:10) {
                    Menu {
                        Button(action:chat.chooseFiles) {
                            Label(tr("Файлы и фотографии…","Files and photos…"),systemImage:"paperclip")
                        }.keyboardShortcut("o")
                        Button(action:chat.captureScreen) {
                            Label(tr("Снимок экрана","Screenshot"),systemImage:"display")
                        }
                        Divider()
                        if !chat.agents {
                            Button(action:chat.listAgents) {
                                Label(tr("Агенты Codex","Codex agents"),systemImage:"person.2")
                            }
                        }
                        Button(tr("Создать агента","Create agent")) {
                            chat.address()
                            focused=true
                        }
                        ForEach(chat.workers) { agent in
                            Button(tr("Написать","Message")+" · "+agent.label) {
                                chat.address(agent)
                                focused=true
                            }.disabled(!agent.canMessage)
                        }
                        if !chat.agents {
                            Toggle(tr("Слушать «Син Син»","Listen for Xing Xing"),
                                   isOn:Binding(get:{chat.wake},set:{ _ in chat.toggleWake() }))
                        }
                    } label: { Image(systemName:"plus").frame(width:25,height:25) }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .disabled(chat.busy).accessibilityLabel(tr("Действия","Actions"))
                    if showLatest && !chat.lines.isEmpty {
                        icon("arrow.down.circle",tr("К последнему сообщению","Scroll to end")) { jump.toggle() }
                    }
                    Spacer(minLength:0)
                    modelMenu
                    icon("slider.horizontal.3",tr("Настройки","Settings")) { preferences.toggle() }
                        .disabled(!canConfigure)
                        .popover(isPresented:$preferences,arrowEdge:.top) { settings }
                    icon(chat.phase == .listening ? "checkmark":"mic",
                         tr("Микрофон · ⌥ клик по Син Син","Microphone · ⌥ click Xing Xing"),chat.toggleMic)
                        .disabled(chat.busy && chat.phase != .listening)
                    sendButton
                }.font(.system(size:13))
            }.padding(9).background(surface,in:RoundedRectangle(cornerRadius:16))
                .overlay(RoundedRectangle(cornerRadius:16).stroke(edge))
                .shadow(color:.black.opacity(dark ? 0.15:0.045),radius:2,y:1)
        }.padding(.horizontal,21).padding(.top,6).padding(.bottom,17)
    }
    @ViewBuilder private var modelMenu:some View {
        if chat.agents || chat.api {
            Text(chat.backend).lineLimit(1).foregroundStyle(muted)
        } else {
            Menu {
                Button { chat.model="" } label:{
                    if chat.model.isEmpty { Label(tr("Авто · Codex","Auto · Codex"),systemImage:"checkmark") }
                    else { Text(tr("Авто · Codex","Auto · Codex")) }
                }
                Divider()
                ForEach(chat.models) { model in
                    Button { chat.model=model.id } label:{
                        if chat.model==model.id { Label(model.displayName,systemImage:"checkmark") }
                        else { Text(model.displayName) }
                    }
                }
                Divider()
                Button(chat.loadingModels ? tr("Загрузка…","Loading…"):tr("Обновить модели","Refresh models"),action:chat.refreshModels)
                    .disabled(chat.loadingModels)
            } label:{
                HStack(spacing:5) {
                    Text(chat.modelTitle).lineLimit(1).truncationMode(.middle)
                    Image(systemName:"chevron.down").font(.system(size:9))
                }
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize(horizontal:true,vertical:false)
                .disabled(chat.busy).help(tr("Модель Син Син","Xing Xing model"))
        }
    }
    private var sendButton:some View {
        let busy=chat.busy
        let disabled = !busy && !chat.canSend
        let hint=busy ? tr("Остановить","Stop"):tr("Отправить","Send")
        return Button(action:busy ? chat.stop:chat.send) {
            Image(systemName:busy ? "stop.fill":"arrow.up").font(.system(size:busy ? 10:15,weight:.bold))
                .foregroundStyle(busy || !dark ? Color.white:Color.black).frame(width:30,height:30)
                .background(busy ? Color.red:Color.primary.opacity(disabled ? 0.25:0.95),in:Circle())
        }.buttonStyle(.plain).disabled(disabled).help(hint).accessibilityLabel(hint)
    }
    private var settings:some View {
        VStack(alignment:.leading,spacing:12) {
            if chat.agents {
                Text(tr("Задачи проекта всегда выполняет Codex CLI.","Project tasks always use Codex CLI.")).font(.caption)
            }
            Text(tr("Русский голос","Russian voice")).font(.headline)
            HStack {
                Picker("",selection:$chat.speaker) {
                    ForEach(RussianVoice.allCases,id:\.self) { voice in
                        Text(voice.name+(voice == .milena ? " · macOS":" · Silero")).tag(voice)
                            .disabled(voice != .milena && !NeuralVoice.installed)
                    }
                }.labelsHidden().disabled(chat.busy)
                Button(chat.phase == .speaking ? tr("Стоп","Stop"):tr("Послушать","Preview")) {
                    if chat.phase == .speaking { chat.stop() } else { chat.previewVoice() }
                }.disabled(chat.busy && chat.phase != .speaking)
            }
            Picker(tr("Ждать ответ","Follow-up"),selection:$chat.silence) {
                Text(tr("Выключено","Off")).tag(0)
                ForEach([8,12,20,30],id:\.self) { sec in Text("\(sec) "+tr("с","s")).tag(sec) }
            }
            Text(tr("После голосового ответа слушаю без имени. Скажи «стоп» или помолчи, чтобы закончить.","After a voice turn, speak without my name. Say “stop” or wait in silence to finish."))
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            Toggle(tr("Сохранять чат на этом Mac","Keep chat on this Mac"),
                   isOn:Binding(get:{chat.rememberChat},set:chat.setRememberChat))
            Text(chat.rememberChat
                 ? tr("Текст и сводка хранятся без шифрования и вложений. Выключи, чтобы удалить копию.","Saves plain text and summaries without attachments. Turn off to delete the local copy.")
                 : tr("Пока помню чат до выхода. Если включить, сохраню текст и сводку на диске без шифрования.","Chat lasts until quit. Enable to keep the transcript and summary as plain text on disk."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Divider()
            Text(tr("Подключение","Connection")).font(.headline)
            Picker("",selection:$chat.api) {
                Text("Codex CLI").tag(false)
                Text("OpenAI API").tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            if chat.api {
                SecureField("OpenAI API key",text:$chat.key)
                Text(tr("Ключ хранится до выхода. Сводки тоже расходуют токены API. При смене сервиса очисти чат, если не хочешь передавать контекст.","Key is kept in memory until quit. API billing includes summaries. Clear chat before switching to avoid sharing prior messages.")).font(.caption)
            } else {
                Text(tr("Авторизация через codex login. Сводку делает выбранная модель.","Uses codex login. The selected model summarizes long chats.")).font(.caption)
            }
            Text(tr("HTTP-прокси","HTTP proxy")).font(.headline)
            TextField("http://127.0.0.1:8080",text:$chat.proxy)
            Text(tr("Оставь пустым для системных настроек. Распознавание GigaAM и озвучка macOS работают локально.","Leave blank to use defaults. GigaAM and macOS speech run locally.")).font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button(tr("Готово","Done")) { preferences=false }.keyboardShortcut(.defaultAction)
            }
        }.padding(18).frame(width:338).fixedSize(horizontal:false,vertical:true)
        .onDisappear { chat.saveConnection() }
    }
}

// A single voice control for the empty conversation and the status row.
// Animate only while active, with the same playback clock as the pet's jaw.
private struct VoiceDots:View {
    @ObservedObject var chat:Conversation
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View {
        TimelineView(.animation(minimumInterval:1.0/25,paused:reduce || !chat.busy)) { timeline in
            let time=timeline.date.timeIntervalSinceReferenceDate
            let speaking=chat.phase == .speaking
            let amount=reduce || !chat.busy ? 0:Double(speaking ? chat.level:0.5)
            Canvas { context,size in
                let unit=size.width/5
                for i in 0..<4 {
                    let x=unit*(1+CGFloat(i))
                    let wave=0.54+0.46*sin(time*8-Double(i)*1.8)
                    let w=unit*0.72
                    let h=w+unit*2.7*amount*wave
                    let rect=CGRect(x:x-w/2,y:(size.height-h)/2,width:w,height:h)
                    context.fill(Path(roundedRect:rect,cornerRadius:w/2),with:.foreground)
                }
            }
        }.foregroundStyle(Color.primary)
    }
}

private struct QuietButton:ButtonStyle {
    func makeBody(configuration:Configuration)->some View {
        HoverLabel(configuration:configuration)
    }
    private struct HoverLabel:View {
        let configuration:ButtonStyle.Configuration
        @State var hover=false
        @Environment(\.isEnabled) var enabled
        var body:some View {
            configuration.label
                .background(Color.primary.opacity(configuration.isPressed ? 0.12:hover && enabled ? 0.055:0),
                            in:RoundedRectangle(cornerRadius:6))
                .opacity(enabled ? 1:0.42)
                .onHover { hover=$0 }
        }
    }
}

private struct MessageView:View {
    let line:ConversationLine
    @ObservedObject var chat:Conversation
    private var ru:Bool { chat.ru }
    @State private var hover=false
    @State private var copied=false
    var body:some View {
        VStack(alignment:line.user ? .trailing:.leading,spacing:4) {
            if line.project {
                Label(line.agent.map { (ru ? "Агент ":"Agent ")+String($0) } ?? (ru ? "Поручение":"Task"),systemImage:"person.crop.circle")
                    .font(.system(size:11,weight:.medium)).foregroundStyle(.secondary)
            }
            if !line.files.isEmpty {
                SharedFilesView(files:line.files,preview:{chat.preview=$0},reuse:{ chat.reattach($0) })
            }
            if line.user {
                Text(verbatim:line.text).padding(.vertical,11).padding(.horizontal,13)
                    .background(Color.primary.opacity(0.068),in:RoundedRectangle(cornerRadius:16))
                    .padding(.leading,42)
            } else {
                RichReply(source:line.text,ru:ru,refs:line.references,preview:{chat.preview=$0})
            }
            HStack(spacing:7) {
                Text(line.date,style:.time)
                Button {
                    chat.draft="> "+String(line.text.prefix(1400)).replacingOccurrences(of:"\n",with:"\n> ")+"\n\n"+chat.draft
                } label:{ Image(systemName:"quote.bubble").frame(width:20,height:18) }
                    .buttonStyle(QuietButton()).help(ru ? "Цитировать":"Quote")
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(line.text,forType:.string)
                    copied=true
                    DispatchQueue.main.asyncAfter(deadline:.now()+1.4) { copied=false }
                } label: {
                    Image(systemName:copied ? "checkmark":"doc.on.doc").frame(width:20,height:18)
                }.buttonStyle(QuietButton()).help(ru ? "Скопировать":"Copy message")
            }.font(.system(size:11)).foregroundStyle(.secondary).opacity(hover || copied ? 1:0)
        }.font(.system(size:14)).lineSpacing(5).textSelection(.enabled)
            .frame(maxWidth:.infinity,alignment:line.user ? .trailing:.leading)
            .contentShape(Rectangle()).onHover { hover=$0 }
    }
}

private struct AgentActivity:View {
    @ObservedObject var agent:Agent
    @ObservedObject var chat:Conversation
    @State private var expanded=false
    var body:some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(spacing:8) {
                Circle().fill(agent.busy ? Color.accentColor:Color.secondary).frame(width:6,height:6)
                Text(agent.status).lineLimit(1).foregroundStyle(.secondary)
                Spacer(minLength:2)
                if !agent.output.isEmpty || !agent.log.isEmpty {
                    Button(chat.tr("Вывод","Output")) { expanded.toggle() }
                }
                if agent.canMessage {
                    Button(chat.tr("Написать","Message")) { chat.address(agent) }.disabled(chat.busy)
                }
                if agent.busy {
                    Button(chat.tr("Стоп","Stop"),action:agent.stop).disabled(agent.state == .stopping)
                } else if agent.state == .ready {
                    Button(chat.tr("Закрыть","Close"),action:agent.close)
                }
            }.controlSize(.small)
            if expanded {
                Text(verbatim:agent.log+agent.output).font(.system(size:12,design:.monospaced))
                    .textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                    .padding(9).background(Color.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:9))
            }
        }.font(.system(size:12))
    }
}
