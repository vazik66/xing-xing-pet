import AppKit
import QuartzCore

final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class PetView: NSView {
    weak var owner: Desktop?
    private var anchor: NSPoint?
    private var start: NSPoint = .zero
    private var previous: NSPoint = .zero
    private var holdingBall=false, palmTap=false
    private var moved = false, held = false
    private var downTime = 0.0, previousTime = 0.0
    private var side: Float = 0
    var mouseHeld: Bool { anchor != nil }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        guard let window, let owner else { return }
        if event.modifierFlags.contains(.control) { rightMouseDown(with:event); return }
        let location = convert(event.locationInWindow,from:nil)
        guard owner.frame?.covers(location,in:bounds) == true else { return }
        if event.modifierFlags.contains(.option) { owner.talk(); return }
        if event.modifierFlags.contains(.command) { owner.chat(); return }
        if let ball=owner.frame?.ball, ball.w>0.45, owner.pet.ballGame != nil {
            let point=scenePoint(location)
            let center=SIMD2(ball.x,ball.y)
            let d=point-center
            let radius=BallGame.radius*ball.w+1
            if d.x*d.x+d.y*d.y<=radius*radius {
                holdingBall=true
                anchor=window.convertPoint(toScreen:event.locationInWindow)
                owner.pet.grabBall(point,at:owner.time)
                return
            }
        }
        begin(at:window.convertPoint(toScreen:event.locationInWindow))
        if let palm=owner.frame?.palm {
            let d=scenePoint(location)-palm
            palmTap=d.x*d.x+d.y*d.y<14*14
        }
    }
    private func scenePoint(_ p: NSPoint) -> SIMD2<Float> {
        SIMD2(Float((p.x-bounds.midX)*frameSpan/bounds.width)-1.6,
              Float((p.y-bounds.midY)*frameSpan/bounds.height)+64)
    }
    func begin(at screen: NSPoint) {
        owner?.stopWalking()
        palmTap=false
        anchor=screen
        previous=screen
        start=window?.frame.origin ?? .zero
        moved=false
        held=false
        downTime=owner?.time ?? 0
        previousTime=downTime
        side=Float(min(1,max(-1,(screen.x-start.x-bounds.midX)/(bounds.width*0.22))))
    }
    func advanceHold(at t: Double) {
        guard mouseHeld, !holdingBall, !moved, !held, t-downTime >= 0.32 else { return }
        held=true
        owner?.pet.beginScratch(at:t,side:side)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        drag(to:window.convertPoint(toScreen:event.locationInWindow))
    }
    func drag(to point: NSPoint) {
        guard let window, let owner, let anchor else { return }
        if holdingBall {
            owner.pet.moveBall(scenePoint(convert(window.convertPoint(fromScreen:point),from:nil)),at:owner.time)
            return
        }
        if held {
            let delta=NSPoint(x:point.x-previous.x,y:point.y-previous.y)
            let local=scenePoint(convert(window.convertPoint(fromScreen:point),from:nil))
            if abs(delta.x)+abs(delta.y)>0.9 {
                let onBelly=abs(local.x)<30 && local.y>22 && local.y<61
                owner.pet.stroke(side:min(1,max(-1,local.x/32)),belly:onBelly,at:owner.time)
                previous=point
            }
            return
        }
        let dx=point.x-anchor.x, dy=point.y-anchor.y
        guard moved || dx*dx+dy*dy > 9 else { return }
        moved=true
        let now=owner.time
        let speed=Float((point.x-previous.x)/max(0.008,now-previousTime))
        owner.pet.drag(horizontalSpeed:speed,at:now)
        previousTime=now
        previous=point
        window.setFrameOrigin(NSPoint(x:start.x+dx,y:start.y+dy))
    }
    override func mouseUp(with event: NSEvent) { end(clicks:event.clickCount) }
    func end(clicks: Int) {
        guard anchor != nil, let owner else { return }
        anchor=nil
        if holdingBall {
            holdingBall=false
            owner.pet.releaseBall(at:owner.time)
            return
        }
        owner.pet.endScratch()
        if moved {
            owner.pet.drop(at:owner.time)
            owner.fitOnScreen()
        } else if held { return }
        else if palmTap { owner.pet.highFive(at:owner.time) }
        else if clicks>=2 { owner.pet.feed(at:owner.time) }
        else { owner.pet.pat(at:owner.time,side:side) }
    }
    override func rightMouseDown(with event: NSEvent) {
        guard let owner else { return }
        owner.showMenu(event)
    }
}

final class Desktop: NSObject, NSApplicationDelegate {
    let prefs: UserDefaults
    let pet: Companion
    let view = PetView()
    lazy var conversation=Conversation(self,resources:Bundle.main.resourceURL!)
    private(set) var panel: PetPanel!
    private(set) var frame: Frame?
    private let renderer: Renderer
    private let worker = DispatchQueue(label:"Xing Xing · Animation",qos:.userInitiated)
    private var pending=false, suspended=false
    private var menuOpened: Double?
    private var timer: Timer?
    private var start = ProcessInfo.processInfo.systemUptime
    private(set) var stroll: Stroll?
    private var nextWalk=Double.random(in:150...300)
    private var wander: Bool { prefs.bool(forKey:"wander") }
    private var lastGait = SIMD4<Float>.zero
    private var sitTime = -100.0
    private var lastRender = -1.0
    var time: Double { (menuOpened ?? ProcessInfo.processInfo.systemUptime)-start }
    let sizes = [144,210,292,400]
    let sizeNames = ["Tiny","Small","Medium","Large"]
    private var sizeIndex: Int
    init(_ renderer: Renderer, _ prefs: UserDefaults = .standard) {
        self.renderer=renderer
        self.prefs=prefs
        self.pet=Companion(prefs)
        self.sizeIndex=min(3,max(0,prefs.object(forKey:"size") as? Int ?? 1))
        super.init()
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        setup()
        panel.orderFrontRegardless()
        conversation.warmVoice()
        let t=Timer(timeInterval:1.0/30.0,repeats:true) { [weak self] _ in self?.tick() }
        t.tolerance=0.004
        RunLoop.main.add(t,forMode:.common)
        timer=t
        NotificationCenter.default.addObserver(self,selector:#selector(changedScreen),name:NSApplication.didChangeScreenParametersNotification,object:nil)
        let notifications=NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification,NSWorkspace.sessionDidResignActiveNotification] {
            notifications.addObserver(self,selector:#selector(suspend),name:name,object:nil)
        }
        for name in [NSWorkspace.screensDidWakeNotification,NSWorkspace.sessionDidBecomeActiveNotification] {
            notifications.addObserver(self,selector:#selector(resume),name:name,object:nil)
        }
    }
    func setup() {
        let s=CGFloat(sizes[sizeIndex])
        let visible=NSScreen.main?.visibleFrame ?? NSRect(x:0,y:0,width:1280,height:800)
        var rect=NSRect(x:visible.maxX-s-22,y:visible.minY+8,width:s,height:s)
        if let location=prefs.string(forKey:"location") { rect.origin=NSPointFromString(location) }
        panel=PetPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.title="Xing Xing"
        panel.isOpaque=false
        panel.backgroundColor = .clear
        panel.hasShadow=false
        panel.hidesOnDeactivate=false
        panel.isFloatingPanel=true
        panel.isMovableByWindowBackground=false
        panel.level = .floating
        panel.isReleasedWhenClosed=false
        panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.stationary]
        panel.animationBehavior = .none
        view.owner=self
        view.wantsLayer=true
        view.layer?.isOpaque=false
        view.layer?.backgroundColor=NSColor.clear.cgColor
        view.layer?.contentsGravity = .resize
        view.layer?.magnificationFilter = .linear
        view.setAccessibilityLabel("Xing Xing")
        panel.contentView=view
        fitOnScreen()
        start=ProcessInfo.processInfo.systemUptime
        let first = pet.pose(time:0,cursor:.zero,reduceMotion:false)
        present(renderer.draw(first,hat:pet.hat,size:pixels))
        hitTestCursor()
    }
    private var pixels: Int { Int(panel.frame.width*panel.backingScaleFactor) }
    func present(_ next: Frame) {
        frame=next
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        view.layer?.contents=next.image
        CATransaction.commit()
    }
    func hitTestCursor() {
        guard menuOpened == nil && !view.mouseHeld else { return }
        let mouse=panel.convertPoint(fromScreen:NSEvent.mouseLocation)
        let ignore = !(frame?.covers(mouse,in:view.bounds) ?? false)
        if panel.ignoresMouseEvents != ignore { panel.ignoresMouseEvents=ignore }
    }
    private func tick() {
        guard !suspended && menuOpened == nil else { return }
        hitTestCursor()
        let now=time
        view.advanceHold(at:now)
        if !conversation.engaging && wander && now>=nextWalk && stroll==nil && !view.mouseHeld &&
            panel.occlusionState.contains(.visible) && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion &&
            !panel.frame.insetBy(dx:-60,dy:-60).contains(NSEvent.mouseLocation) && pet.canWander(at:now) {
            startWalk(automatic:true)
        }
        let interval = conversation.engaging || pet.active || stroll != nil || now-sitTime<0.7 ? 0.029 : (pet.asleep ? 0.112 : 0.061)
        guard !pending,now-lastRender >= interval, panel.occlusionState.contains(.visible) else { return }
        lastRender=now
        let f=panel.frame, mouse=NSEvent.mouseLocation
        let scale=max(138,f.width*0.9)
        let cursor=SIMD2<Float>(Float((mouse.x-f.midX)/scale),Float((mouse.y-f.midY-0.18*f.height)/scale))
        var pose=pet.pose(time:now,cursor:cursor,reduceMotion:NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,walking:stroll != nil,conversing:conversation.engaging,level:conversation.level,microphone:conversation.micLevel)
        updateWalk(at:now,pose:&pose)
        let snapshot=pose
        let hat=pet.hat, resolution=pixels, meter=pet.listeningLevel
        pending=true
        worker.async { [renderer] in
            let result=autoreleasepool { renderer.draw(snapshot,hat:hat,size:resolution,meter:meter) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.pending=false
                if self.menuOpened == nil && self.pet.hat==hat && self.pixels==resolution { self.present(result) }
            }
        }
    }
    @objc func walk() {
        if stroll != nil { stopWalking(); return }
        startWalk(automatic:false)
    }
    private func startWalk(automatic: Bool) {
        nextWalk=time+Double.random(in:150...300)
        guard let screen=panel.screen,
              let trip=Stroll(time:time,frame:panel.frame,bounds:screen.visibleFrame) else { return }
        if !automatic { pet.prepareMovement(at:time) }
        stroll=trip
        lastGait = .zero
    }
    func stopWalking() {
        guard stroll != nil else { return }
        stroll=nil
        sitTime=time
        fitOnScreen()
    }
    func updateWalk(at now: Double,pose: inout Pose) {
        if let trip=stroll {
            let frame=trip.sample(now)
            lastGait=frame.pose
            panel.setFrameOrigin(NSPoint(x:frame.x,y:panel.frame.minY))
            pose.walk=frame.pose
            if now-trip.start >= trip.duration {
                stroll=nil
                lastGait = .zero
                fitOnScreen()
            }
        } else if now-sitTime < 0.65 {
            pose.walk=lastGait
            pose.walk.x*=1-ease(Float(now-sitTime)/0.65)
            pose.walk.w*=1-ease(Float(now-sitTime)/0.38)
        }
        // Keep a forward gaze without letting the cursor twist her neck
        // as the window passes underneath it.
        let up=pose.walk.x
        pose.head.x += (-0.19*pose.walk.z-pose.head.x)*up
        pose.head.y += (0.18-pose.head.y)*up
        pose.head.z *= 1-up
        pose.gaze.x += (0.38*pose.walk.z-pose.gaze.x)*up
        pose.body.z *= 1-up
    }
    func fitOnScreen() {
        var f=panel.frame
        func score(_ screen: NSScreen) -> CGFloat {
            let r=screen.visibleFrame.intersection(f)
            return r.isNull ? 0 : r.width*r.height
        }
        guard let best=NSScreen.screens.max(by:{score($0)<score($1)}) else { return }
        let r=(score(best)>0 ? best : NSScreen.main ?? best).visibleFrame
        f.origin.x=min(max(f.minX,r.minX),max(r.minX,r.maxX-f.width))
        f.origin.y=min(max(f.minY,r.minY),max(r.minY,r.maxY-f.height))
        panel.setFrameOrigin(f.origin)
        prefs.set(NSStringFromPoint(f.origin),forKey:"location")
    }
    @objc private func changedScreen() { stopWalking(); fitOnScreen() }
    func applicationWillTerminate(_ notification: Notification) { conversation.shutdown(); conversation.flushChat(); conversation.closeAgents() }
    @objc private func suspend() { conversation.shutdown(); stopWalking(); suspended=true }
    @objc private func resume() { suspended=false;fitOnScreen() }
    @objc func resizePet(_ item: NSMenuItem) {
        guard sizes.indices.contains(item.tag) else { return }
        stopWalking()
        sizeIndex=item.tag
        prefs.set(sizeIndex,forKey:"size")
        let s=CGFloat(sizes[sizeIndex]), f=panel.frame
        panel.setFrame(NSRect(x:f.midX-s/2,y:f.minY,width:s,height:s),display:true)
        fitOnScreen()
    }
    @objc func changePose(_ item: NSMenuItem) {
        if let choice=Headwear(rawValue:item.tag) { pet.headwear=choice }
    }
    @objc func setHand(_ item: NSMenuItem) {
        if let choice=HandItem(rawValue:item.tag) { pet.give(choice,at:time) }
    }
    @objc func setTemperament(_ item: NSMenuItem) {
        if let choice=Temperament(rawValue:item.tag) { pet.temperament=choice }
    }
    @objc func toggleOrange() { pet.orange.toggle() }
    @objc func bareTeeth() { stopWalking(); pet.bareTeeth(at:time) }
    @objc func screenshot() { conversation.captureScreen() }
    @objc func chat() { conversation.show() }
    @objc func talk() {
        if conversation.agents { conversation.show() }
        conversation.toggleMic()
    }
    @objc func wakeWord() { conversation.toggleWake() }
    @objc func wave() { stopWalking(); pet.wave(at:time) }
    @objc func legs() { stopWalking(); pet.stretchLegs(at:time) }
    @objc func feed(_ item: NSMenuItem) { stopWalking(); pet.feed(at:time,fruit:Treat(rawValue:item.tag)) }
    @objc func ball() {
        stopWalking()
        pet.playBall(at:time,reduced:NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
    @objc func play() { stopWalking(); pet.play(at:time) }
    @objc func stretch() { stopWalking(); pet.stretch(at:time) }
    @objc func toggleNaps() { pet.autoNap.toggle() }
    @objc func togglePointer() { pet.followPointer.toggle() }
    @objc func toggleWander() {
        prefs.set(!wander,forKey:"wander")
        nextWalk=time+Double.random(in:150...300)
        if !wander { stopWalking() }
    }
    @objc func toggleMotion() { pet.quiet.toggle() }
    @objc func copyPortrait() {
        guard let frame else { return }
        let bitmap=NSBitmapImageRep(cgImage:frame.image)
        guard let data=bitmap.representation(using:.png,properties:[:]) else { return }
        let board=NSPasteboard.general
        board.clearContents()
        board.setData(data,forType:.png)
    }
    @objc func nap() { stopWalking(); pet.rest(!pet.asleep,at:time) }
    @objc func quit() { NSApp.terminate(nil) }

    @objc func changeLanguage(_ item: NSMenuItem) {
        prefs.set(item.tag,forKey:"menuLanguage")
    }
    func makeMenu() -> NSMenu {
        let language=MenuLanguage(rawValue:prefs.integer(forKey:"menuLanguage")) ?? .automatic
        let menu=NSMenu(title:"Xing Xing")
        func add(_ title: String, _ action: Selector?, in target: NSMenu, tag: Int = 0, selected: Bool = false) -> NSMenuItem {
            let i=target.addItem(withTitle:language.text(title),action:action,keyEquivalent:"")
            i.target=self; i.tag=tag; i.state=selected ? .on : .off
            return i
        }
        let mood=language.text(stroll == nil ? pet.mood : "Taking a walk")
        let status=add(language.text("Xing Xing")+"  ·  "+mood,nil,in:menu)
        status.isEnabled=false
        menu.addItem(.separator())
        _=add("Chat with Xing Xing",#selector(chat),in:menu)
        if !conversation.busy { _=add("Ask about the screen",#selector(screenshot),in:menu) }
        let micTitle=conversation.phase == .listening ? "Finish speaking" : (conversation.busy ? "Stop":"Talk to Xing Xing")
        _=add(micTitle,#selector(talk),in:menu)
        if !conversation.agents && (!conversation.busy || conversation.wake) {
            _=add("Listen for Xing Xing",#selector(wakeWord),in:menu,selected:conversation.wake)
        }
        menu.addItem(.separator())
        _=add(stroll == nil ? "Take a walk" : "Sit down",#selector(walk),in:menu)
        _=add("Wave hello",#selector(wave),in:menu)
        _=add("Bare teeth",#selector(bareTeeth),in:menu)
        _=add("Stretch legs",#selector(legs),in:menu)
        let treats=NSMenu()
        add("Give a treat",nil,in:menu).submenu=treats
        for fruit in Treat.allCases {
            _=add(fruit.title,#selector(feed(_:)),in:treats,tag:fruit.rawValue,selected:pet.treat==fruit)
        }
        _=add(pet.ballGame == nil ? "Play catch" : "Put ball away",#selector(ball),in:menu)
        _=add(pet.isPlaying ? "End play" : "Play with a butterfly",#selector(play),in:menu)
        _=add("Stretch and yawn",#selector(stretch),in:menu)
        _=add(pet.asleep ? "Wake up" : "Take a nap",#selector(nap),in:menu)
        menu.addItem(.separator())
        let looks=NSMenu()
        add("Look",nil,in:menu).submenu=looks
        for choice in Headwear.allCases {
            _=add(choice.title,#selector(changePose(_:)),in:looks,tag:choice.rawValue,selected:choice==pet.headwear)
        }
        looks.addItem(.separator())
        _=add("Orange in lap",#selector(toggleOrange),in:looks,selected:pet.orange)
        let items=NSMenu()
        add("In her hand",nil,in:menu).submenu=items
        for choice in HandItem.allCases {
            _=add(choice.title,#selector(setHand(_:)),in:items,tag:choice.rawValue,selected:choice==pet.item)
        }
        let personality=NSMenu()
        add("Personality",nil,in:menu).submenu=personality
        for choice in Temperament.allCases {
            _=add(choice.title,#selector(setTemperament(_:)),in:personality,tag:choice.rawValue,selected:choice==pet.temperament)
        }
        let size=NSMenu()
        add("Size",nil,in:menu).submenu=size
        for (i,title) in sizeNames.enumerated() {
            _=add(title,#selector(resizePet(_:)),in:size,tag:i,selected:sizeIndex==i)
        }
        let behavior=NSMenu()
        add("Behavior",nil,in:menu).submenu=behavior
        _=add("Wander occasionally",#selector(toggleWander),in:behavior,selected:wander)
        _=add("Follow pointer",#selector(togglePointer),in:behavior,selected:pet.followPointer)
        _=add("Nap after 20 minutes",#selector(toggleNaps),in:behavior,selected:pet.autoNap)
        _=add("Reduce motion",#selector(toggleMotion),in:behavior,selected:pet.quiet)
        let languages=NSMenu()
        add("Language / Язык",nil,in:menu).submenu=languages
        for choice in MenuLanguage.allCases {
            _=add(choice.name,#selector(changeLanguage(_:)),in:languages,tag:choice.rawValue,selected:language==choice)
        }
        let tips=NSMenu()
        add("Gestures",nil,in:menu).submenu=tips
        for hint in MenuLanguage.tips {
            let item=add(hint,nil,in:tips)
            item.isEnabled=false
        }
        _=add("Copy portrait",#selector(copyPortrait),in:menu)
        menu.addItem(.separator())
        _=add("Quit Xing Xing",#selector(quit),in:menu)
        return menu
    }
    func showMenu(_ event: NSEvent) {
        // Keep the frame the user clicked available for Copy portrait.
        let opened=ProcessInfo.processInfo.systemUptime
        menuOpened=opened
        NSMenu.popUpContextMenu(makeMenu(),with:event,for:view)
        start+=ProcessInfo.processInfo.systemUptime-opened
        menuOpened=nil
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard panel != nil else { return true }
        fitOnScreen()
        panel.orderFrontRegardless()
        return true
    }
}
