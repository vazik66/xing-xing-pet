import AppKit
import simd

enum Diagnostics {
    // Especially at small sizes, coverage must survive premultiplied-alpha
    // compositing over both white and black desktop backgrounds.
    private static func checkCoat(_ renderer: Renderer) {
        var pose = Pose()
        pose.action.x = 1
        pose.head = SIMD4(-0.2,0.12,0.04,0)
        for size in [144,292,420,584,800] {
            let frame = renderer.draw(pose,hat:false,size:size)
            var soft = 0
            frame.pixels.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
                for i in stride(from:0,to:bytes.count,by:4) {
                    let alpha = bytes[i+3]
                    let rgb = max(bytes[i],bytes[i+1],bytes[i+2])
                    precondition(rgb <= alpha, "Unassociated colour at coat edge")
                    if alpha > 1 && alpha < 60 { soft += 1 }
                    if alpha != 0 {
                        let x = i/4 % size, y = i/4 / size
                        precondition(min(x,y) > 0 && max(x,y) < size-1, "Clipped wave at size \(size)")
                    }
                }
            }
            precondition(soft > size, "Missing fine hairs")
            // A costume switch and resize must not reseed the fur.
            _ = renderer.draw(pose,hat:true,size:256)
            precondition(renderer.draw(pose,hat:false,size:size).pixels == frame.pixels)
        }
    }

    static func run(_ renderer: Renderer, _ output: String) throws {
        let suite="local.xingxing.tests."+UUID().uuidString
        let prefs=UserDefaults(suiteName:suite)!
        defer { prefs.removePersistentDomain(forName:suite) }
        prefs.set(MenuLanguage.english.rawValue,forKey:"menuLanguage")
        // The general diagnostics must never open or clear the user's archive.
        prefs.set(false,forKey:"rememberChat")
        let desktop=Desktop(renderer,prefs)
        desktop.setup()
        try checkVoice(renderer,desktop)
        let panel=desktop.panel!
        let view=desktop.view
        let pet=desktop.pet
        precondition(!panel.hasShadow && !panel.isOpaque && !panel.canBecomeKey && panel.styleMask.contains(.nonactivatingPanel))
        precondition(!panel.styleMask.contains(.titled) && panel.backgroundColor.alphaComponent==0)
        let center=NSPoint(x:view.bounds.midX,y:view.bounds.midY)
        precondition(desktop.frame!.covers(center,in:view.bounds))
        precondition(!desktop.frame!.covers(NSPoint(x:4,y:4),in:view.bounds))
        let visible=panel.screen!.visibleFrame
        panel.setFrameOrigin(NSPoint(x:visible.midX-100,y:visible.midY-100))
        let origin=panel.frame.origin
        func event(_ type:NSEvent.EventType,_ p:NSPoint,clicks:Int=1)->NSEvent {
            NSEvent.mouseEvent(with:type,location:p,modifierFlags:[],timestamp:0,windowNumber:panel.windowNumber,context:nil,eventNumber:1,clickCount:clicks,pressure:1)!
        }
        view.mouseDown(with:event(.leftMouseDown,center))
        view.mouseDragged(with:event(.leftMouseDragged,NSPoint(x:center.x+80,y:center.y+43)))
        view.mouseUp(with:event(.leftMouseUp,center))
        precondition(abs(panel.frame.minX-origin.x-80)<1 && abs(panel.frame.minY-origin.y-43)<1)
        precondition(!view.mouseHeld && !pet.dragging && pet.lastPat == Date.distantPast)
        view.mouseDown(with:event(.leftMouseDown,center))
        view.mouseUp(with:event(.leftMouseUp,center))
        precondition(pet.mood=="Feeling loved")
        view.mouseDown(with:event(.leftMouseDown,center))
        view.advanceHold(at:desktop.time+0.35)
        precondition(pet.scratching)
        view.mouseUp(with:event(.leftMouseUp,center))
        precondition(!pet.scratching && !pet.isEating)
        view.mouseDown(with:event(.leftMouseDown,center,clicks:2))
        view.mouseUp(with:event(.leftMouseUp,center,clicks:2))
        precondition(pet.isEating)
        let menu=desktop.makeMenu()
        let languages=menu.item(withTitle:"Language / Язык")!.submenu!
        desktop.changeLanguage(languages.items[2])
        let ru=desktop.makeMenu()
        precondition(ru.item(withTitle:"Показать зубы")?.action == #selector(Desktop.bareTeeth))
        precondition(ru.item(withTitle:"Поиграть в мяч") != nil)
        precondition(ru.item(withTitle:"В лапке")?.submenu?.item(withTitle:"Плюшевый мишка") != nil)
        precondition(ru.item(withTitle:"Как играть")?.submenu?.items.count==6)
        precondition(ru.items[0].title.hasPrefix("Син Син"))
        desktop.changeLanguage(languages.items[1])
        desktop.resizePet(menu.item(withTitle:"Size")!.submenu!.items[2])
        precondition(Int(panel.frame.width)==292)
        desktop.changePose(menu.item(withTitle:"Look")!.submenu!.items[1])
        precondition(pet.hat)
        desktop.nap()
        precondition(pet.asleep)
        let restored=Companion(prefs)
        precondition(restored.hat && restored.asleep && restored.lastMeal != Date.distantPast)
        desktop.togglePointer()
        desktop.toggleNaps()
        desktop.toggleMotion()
        desktop.feed(menu.item(withTitle:"Give a treat")!.submenu!.items[1])
        let saved=Companion(prefs)
        precondition(saved.quiet && !saved.followPointer && !saved.autoNap && saved.treat == .strawberry)
        precondition(!saved.asleep && pet.isEating)
        desktop.toggleNaps()
        desktop.toggleMotion()
        desktop.togglePointer()
        precondition(!prefs.bool(forKey:"wander"))
        desktop.toggleWander()
        precondition(prefs.bool(forKey:"wander"))
        desktop.toggleWander()
        precondition(MemoryLayout<Pose>.stride==224)
        // Exercise the real panel movement, stop-on-click and saved destination.
        panel.setFrameOrigin(NSPoint(x:visible.minX,y:visible.minY))
        desktop.walk()
        let trip=desktop.stroll!
        var gait=Pose()
        desktop.updateWalk(at:trip.start+2.10,pose:&gait)
        precondition(panel.frame.minX>visible.minX && gait.walk.x==1)
        precondition(desktop.makeMenu().item(withTitle:"Sit down") != nil)
        view.mouseDown(with:event(.leftMouseDown,NSPoint(x:146,y:146)))
        precondition(desktop.stroll==nil)
        let stopped=panel.frame.minX
        view.mouseDragged(with:event(.leftMouseDragged,NSPoint(x:160,y:162)))
        view.mouseUp(with:event(.leftMouseUp,NSPoint(x:160,y:162)))
        precondition(abs(panel.frame.minX-stopped-14)<1)
        desktop.walk()
        let complete=desktop.stroll!
        desktop.updateWalk(at:complete.start+complete.duration+0.01,pose:&gait)
        precondition(desktop.stroll==nil && gait.walk.x==0 && visible.contains(panel.frame))
        precondition(NSPointFromString(prefs.string(forKey:"location")!)==panel.frame.origin)
        try testGait()
        try checkSnarl(renderer,output)
        checkCoat(renderer)
        try wardrobe(renderer,output,desktop)
        testAutonomy()
        try catchGame(renderer,output,desktop)
        try gestures(renderer,output)


        let neutral=Pose(head:SIMD4<Float>(0.062,0.06,0.01,0))
        try renderer.draw(neutral,hat:false,size:1024).save(output+"/icon.png")

        for hat in [false,true] {
            let actor=Companion(prefs)
            actor.headwear=hat ? .straw:.blossom
            actor.orange=hat
            var clock=0.0
            let prefix=output+(hat ? "/hat-" : "/flower-")
            @discardableResult
            func advance(_ seconds: Double, cursor: SIMD2<Float> = .zero) -> Pose {
                let steps=max(1,Int(ceil(seconds*30)))
                var pose=Pose()
                for _ in 0..<steps {
                    clock+=seconds/Double(steps)
                    pose=actor.pose(time:clock,cursor:cursor,reduceMotion:false)
                }
                return pose
            }
            var previous: Data?
            func check(_ pose: Pose, _ name: String? = nil) throws {
                let n = name==nil ? 256 : 512
                let frame=renderer.draw(pose,hat:hat,size:n)
                if let previous { precondition(previous != frame.pixels) }
                previous=frame.pixels
                for j in 0..<n {
                    for k in [j,(n-1)*n+j,j*n,j*n+n-1] {
                        precondition(frame.pixels[k*4+3]==0,"clipped figure at \(clock)")
                    }
                }
                if let name { try frame.save(prefix+name+".png") }
            }
            try check(advance(0.01),"rest")
            actor.rest(true,at:clock)
            let falling=advance(0.18)
            precondition(falling.head.w>0 && falling.head.w<0.7)
            let nap=advance(1.7)
            precondition(nap.head.w>0.999 && !actor.settling)
            try check(nap,"nap")
            actor.pat(at:clock)
            let awake=advance(1.7,cursor:SIMD2(-1,1))
            precondition(!actor.asleep && awake.head.w<0.01 && awake.head.x<0)
            try check(awake,"awake")
            actor.beginScratch(at:clock,side:-1)
            let hugged=advance(1.2)
            precondition(hugged.expression.y>0.95 && hugged.head.z>0)
            try check(hugged,"scratch")
            actor.endScratch()
            advance(0.8)
            actor.stretch(at:clock)
            let yawn=advance(1.1)
            precondition(yawn.expression.x>0.99 && yawn.expression.z>0.99)
            try check(yawn,"yawn")
            actor.pat(at:clock)
            let interrupted=advance(1.0/30)
            precondition(interrupted.expression.x > 0.5 && interrupted.expression.x < yawn.expression.x)
            precondition(advance(1.5).expression.x < 0.001)
            for fruit in Treat.allCases {
                actor.feed(at:clock,fruit:fruit)
                let meal=advance(0.84)
                precondition(meal.body.w>0 && meal.detail.z==Float(fruit.rawValue))
                try check(meal,"\(fruit)")
                try check(advance(0.56),"\(fruit)-bite")
                advance(1.1)
                precondition(!actor.isEating)
            }
            actor.play(at:clock)
            for step in 1...48 {
                let flight=advance(0.25)
                if step==4 { precondition(flight.visitor.w==1) }
                try check(flight,[4,11,26].contains(step) ? "play-\(step)" : nil)
            }
            let done=advance(0.1)
            precondition(!actor.isPlaying && done.visitor.w==0)
            actor.wave(at:clock)
            for i in 1...14 {
                let pose=advance(0.2)
                if i==5 { precondition(pose.action.x>0.95) }
                try check(pose,"wave-\(i)")
            }
            actor.stretchLegs(at:clock)
            for i in 1...13 {
                let pose=advance(0.2)
                if i==4 { precondition(pose.action.z>0.95 && pose.action.w==0) }
                if i==9 { precondition(pose.action.w>0.95 && pose.action.z<0.05) }
                try check(pose,"feet-\(i)")
            }
            for dir: Float in [-1,1] {
                for sample in 1...28 {
                    var stride=Pose()
                    let f=Float(sample)/16
                    stride.gear.z=hat ? 1:0
                    stride.walk=SIMD4(min(1,f*2),max(0,f-0.5),dir,ease((f-0.38)/0.12))
                    stride.head.x = -0.19*dir*stride.walk.x
                    stride.head.y = 0.18*stride.walk.x
                    try check(stride, "walk-\(Int(dir))-\(sample)")
                }
            }
            actor.stretch(at:clock)
            advance(0.8)
            for _ in 0..<8 {
                actor.drag(horizontalSpeed:-800,at:clock)
                try check(advance(0.05))
            }
            try check(advance(0.1),"lift")
            actor.drop(at:clock)
            try check(advance(0.12),"land")
            actor.play(at:clock)
            advance(0.8)
            actor.play(at:clock)
            precondition(!actor.isPlaying)
            actor.play(at:clock)
            advance(0.8)
            actor.feed(at:clock)
            precondition(!actor.isPlaying && actor.isEating)
            _=actor.pose(time:clock+1201,cursor:.zero,reduceMotion:false)
            precondition(actor.asleep)
            actor.rest(false,at:clock+1202)
            actor.autoNap=false
            _=actor.pose(time:clock+2600,cursor:.zero,reduceMotion:true)
            precondition(!actor.asleep)
            actor.autoNap=true
        }
        print("PASS · autonomous snarl, enamel, stable coat, premultiplied alpha, high five, tickles, ball physics and throwing, wardrobe, hand placement, autonomous behavior, nap timer, gait, screen bounds, stop on drag, wave, feet, both looks, alpha edges and hit testing, panel, drag, hold, pat, three snacks, sleep, wake, play, yawn, settings and interruptions.")
    }

    static func wardrobe(_ renderer: Renderer,_ output: String,_ desktop: Desktop) throws {
        let menu=desktop.makeMenu()
        desktop.setHand(menu.item(withTitle:"In her hand")!.submenu!.items[2])
        desktop.setTemperament(menu.item(withTitle:"Personality")!.submenu!.items[2])
        desktop.toggleOrange()
        desktop.changePose(menu.item(withTitle:"Look")!.submenu!.items[3])
        let pet=Companion(desktop.prefs)
        precondition(pet.item == .daisy && pet.headwear == .bow && pet.orange && pet.temperament == .playful)
        var clock=0.0
        func advance(_ seconds: Double) -> Pose {
            var p=Pose()
            for _ in 0..<Int(seconds*30) {
                clock+=1.0/30
                p=pet.pose(time:clock,cursor:.zero,reduceMotion:false)
            }
            return p
        }
        func save(_ pose: Pose,_ name: String) throws {
            let frame=renderer.draw(pose,hat:pet.hat,size:480)
            try frame.save(output+"/"+name+".png")
            for i in 0..<480 {
                for pixel in [i,i+479*480,i*480,i*480+479] {
                    precondition(frame.pixels[4*pixel+3]==0,"\(name) clipped")
                }
            }
        }
        for look in Headwear.allCases {
            pet.headwear=look
            pet.orange=pet.hat
            for item in HandItem.allCases {
                pet.give(item,at:clock)
                let rest=advance(0.82)
                let z=Rig(rest).bones[3].columns.3.z
                precondition(z<42,"Hand must settle below the chest")
                try save(rest,"\(look)-\(item)")
                if item != .empty {
                    let close=advance(1.48)
                    precondition(close.idle.z>0.95)
                    try save(close,"\(look)-\(item)-study")
                }
            }
        }
        pet.headwear = .straw
        pet.orange=true
        pet.rest(true,at:clock)
        let cuddle=advance(2)
        precondition(cuddle.gear.w>0.95 && cuddle.social.w>0.99)
        try save(cuddle,"cuddle")
        pet.rest(false,at:clock)
        pet.give(.empty,at:clock)
        let fresh=Companion(desktop.prefs)
        for i in 0...210 {
            let p=fresh.pose(time:Double(i)/30,cursor:.zero,reduceMotion:false)
            if i==40 || i==135 { try save(p,"self-\(i)") }
            if i==135 { precondition(p.idle.w>0.95) }
        }
        var groom=Pose()
        groom.gear=SIMD4(1,0,1,0)
        groom.gaze.w=1
        groom.idle.y=1
        try save(groom,"cheek")
        pet.feed(at:clock)
        try save(advance(4.4),"after-meal")
        pet.temperament = .curious
    }

    static func gestures(_ renderer: Renderer,_ output: String) throws {
        let suite="local.xingxing.gestures."+UUID().uuidString
        let prefs=UserDefaults(suiteName:suite)!
        defer { prefs.removePersistentDomain(forName:suite) }
        // The general diagnostics must never open or clear the user's archive.
        prefs.set(false,forKey:"rememberChat")
        let desktop=Desktop(renderer,prefs)
        desktop.setup()
        let actor=desktop.pet
        let panel=desktop.panel!, view=desktop.view
        let origin=panel.frame.origin
        var recognizer=PointerWave()
        for i in 0..<90 {
            precondition(!recognizer.recognize(SIMD2(Float(i%2)*0.07,0),at:Double(i)/30,enabled:true))
        }
        let model=Companion(prefs)
        for (i,x) in [Float(-0.3),0.3,-0.3,0.3].enumerated() {
            _=model.pose(time:1.2+Double(i)*0.16,cursor:SIMD2(x,0),reduceMotion:false)
        }
        var greeting=Pose()
        for i in 1...27 { greeting=model.pose(time:1.68+Double(i)/30,cursor:.zero,reduceMotion:false) }
        let frame=renderer.draw(greeting,hat:false,size:480)
        precondition(greeting.action.x>0.95 && frame.palm != nil)
        desktop.present(frame)
        let palm=frame.palm!
        func click(_ x: Float,_ y: Float) {
            let location=CGPoint(x:view.bounds.width*(0.5+CGFloat(x+1.6)/frameSpan),
                                 y:view.bounds.height*(0.5+CGFloat(y-64)/frameSpan))
            let event=NSEvent.mouseEvent(with:.leftMouseDown,location:location,modifierFlags:[],timestamp:0,
                                         windowNumber:panel.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
            view.mouseDown(with:event)
        }
        click(palm.x,palm.y)
        view.end(clicks:1)
        precondition(actor.mood=="High five!")
        let response=actor.pose(time:desktop.time+0.14,cursor:.zero,reduceMotion:false)
        precondition(response.social.x>0.94 && response.body.y>2)
        try renderer.draw(response,hat:false,size:480).save(output+"/high-five.png")
        click(0,42)
        view.advanceHold(at:desktop.time+0.35)
        let point=NSPoint(x:origin.x+view.bounds.width*0.57,y:origin.y+view.bounds.height*0.35)
        view.drag(to:point)
        precondition(actor.scratching && !actor.dragging && panel.frame.origin==origin)
        let base=desktop.time
        for i in 1...8 {
            let time=base+Double(i)/20
            actor.stroke(side:0.25,belly:true,at:time)
            _=actor.pose(time:time,cursor:.zero,reduceMotion:false)
        }
        let tickled=actor.pose(time:base+0.45,cursor:.zero,reduceMotion:false)
        precondition(tickled.social.y>0.45 && tickled.action.x<0.08)
        try renderer.draw(tickled,hat:false,size:480).save(output+"/tickled.png")
        view.end(clicks:1)
        precondition(!actor.scratching)
        let relaxed=actor.pose(time:desktop.time+1,cursor:.zero,reduceMotion:false)
        precondition(relaxed.social.y<0.24)
    }

    static func catchGame(_ renderer: Renderer,_ output: String,_ desktop: Desktop) throws {
        for rate in [15,30,60] {
            var game=BallGame(at:0)
            var catches=0, bounces=0
            for i in 1...rate*16 {
                let previous=game.phase
                var pose=Pose()
                game.update(at:Double(i)/Double(rate),pose:&pose)
                precondition((-63...60).contains(game.position.x) && (8...125).contains(game.position.y))
                if game.phase == .caught && previous != .caught {
                    catches+=1
                    bounces+=game.bounces
                }
            }
            precondition(catches==2 && bounces==2 && game.phase == .done,"Failed to catch the rebound")
        }
        let pet=desktop.pet
        pet.give(.daisy,at:0)
        pet.headwear = .straw
        pet.orange=true
        pet.playBall(at:0)
        for i in 0...108 {
            let p=pet.pose(time:Double(i)/30,cursor:.zero,reduceMotion:false)
            if i%6==0 {
                let frame=renderer.draw(p,hat:true,size:480)
                try frame.save(output+"/ball-\(i).png")
                if i==108 { desktop.present(frame) }
            }
        }
        // Click the rendered ball in AppKit, drag it beyond the panel and throw it.
        let ball=desktop.frame!.ball, view=desktop.view, panel=desktop.panel!
        let origin=panel.frame.origin
        let hit=CGPoint(x:view.bounds.width*(0.5+CGFloat(ball.x+1.6)/frameSpan),
                        y:view.bounds.height*(0.5+CGFloat(ball.y-64)/frameSpan))
        let event=NSEvent.mouseEvent(with:.leftMouseDown,location:hit,modifierFlags:[],timestamp:0,
                                    windowNumber:panel.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        view.mouseDown(with:event)
        precondition(pet.ballGame?.phase == .held)
        view.advanceHold(at:desktop.time+1)
        view.drag(to:NSPoint(x:origin.x+600,y:origin.y+600))
        precondition(pet.ballGame?.position==SIMD2(60,125) && panel.frame.origin==origin && !pet.scratching)
        view.end(clicks:1)
        precondition(pet.ballGame?.phase == .flying && !view.mouseHeld)
        pet.feed(at:4)
        precondition(pet.isEating && pet.ballGame==nil)
        pet.playBall(at:5)
        pet.rest(true,at:5.2)
        precondition(pet.ballGame==nil)
        pet.rest(false,at:6)
        pet.give(.empty,at:6)
        pet.temperament = .curious
    }

    private static func checkSnarl(_ renderer: Renderer, _ output: String) throws {
        let suite="local.xingxing.snarl."+UUID().uuidString
        let prefs=UserDefaults(suiteName:suite)!
        defer { prefs.removePersistentDomain(forName:suite) }
        let pet=Companion(prefs)
        var clock=0.0
        func advance(_ frames: Int, reduced: Bool = false) -> Pose {
            var p=Pose()
            for _ in 0..<frames {
                clock+=1.0/30
                p=pet.pose(time:clock,cursor:.zero,reduceMotion:reduced)
            }
            return p
        }
        for hat in [false,true] {
            pet.headwear=hat ? .straw:.bare
            pet.bareTeeth(at:clock)
            let start=advance(9)
            precondition(start.snarl.z>0.45 && start.snarl.x<0.1)
            let peak=advance(21)
            precondition(pet.mood=="Baring her teeth" && peak.snarl.x>0.9 && peak.snarl.y>0.78)
            let frame=renderer.draw(peak,hat:hat,size:640)
            try frame.save(output+(hat ? "/hat-snarl.png":"/bare-snarl.png"))
            // The enamel should be visible inside the mouth. Lock the camera
            // and compare to the very same pose with the lips closed.
            var closed=peak
            closed.snarl = .zero
            let neutral=renderer.draw(closed,hat:hat,size:640)
            var ivory=0
            for y in 210..<353 {
                for x in 238..<402 {
                    let i=4*(640*y+x)
                    if frame.pixels[i+2]>154 && frame.pixels[i+1]>132 &&
                       Int(frame.pixels[i+1])>Int(frame.pixels[i])+20 && Int(frame.pixels[i+1])-Int(neutral.pixels[i+1])>52 {
                        ivory+=1
                    }
                }
            }
            precondition(ivory>38,"Missing enamel")
            if hat {
                pet.feed(at:clock)
                let bite=advance(17)
                precondition(bite.snarl.x==0 && pet.isEating)
            } else {
                let calm=advance(61)
                precondition(calm.snarl == .zero && pet.personality.current==nil)
            }
        }
        pet.rest(true,at:clock)
        precondition(advance(45).snarl == .zero)
        pet.bareTeeth(at:clock)
        precondition(advance(30,reduced:true).snarl.x>0.9)
        pet.pat(at:clock)
        precondition(advance(20).snarl.x==0 && pet.personality.current==nil)
    }

    static func testAutonomy() {
        let suite="local.xingxing.autonomy."+UUID().uuidString
        let prefs=UserDefaults(suiteName:suite)!
        defer { prefs.removePersistentDomain(forName:suite) }
        prefs.set(true,forKey:"hat")
        let upgraded=Companion(prefs)
        precondition(upgraded.orange && upgraded.hat && upgraded.temperament == .curious)
        upgraded.headwear = .bare
        precondition(Companion(prefs).orange)
        for style in Temperament.allCases {
            prefs.set(false,forKey:"sleep")
            prefs.set(style.rawValue,forKey:"temperament")
            let actor=Companion(prefs)
            actor.headwear = .straw
            var previous: Habit?
            var changes=0, visits=0, snarls=0
            var lastSnarl = -300.0
            var playing=false
            for tick in 0...12020 {
                let t=Double(tick)/10
                let pose=actor.pose(time:t,cursor:.zero,reduceMotion:false)
                if actor.isPlaying && !playing { visits+=1 }
                playing=actor.isPlaying
                if let activity=actor.personality.current, activity != previous {
                    if activity == .snarl {
                        precondition(t-lastSnarl>=144.9 && !actor.isPlaying && !actor.isEating)
                        lastSnarl=t
                        snarls+=1
                    }
                    changes+=1
                    previous=activity
                }
                let hand=Rig(pose).bones[3].columns.3
                precondition(hand.z.isFinite && hand.z<86,"Idle hand reached forehead")
                if tick<12000 { precondition(!actor.asleep) }
            }
            precondition((3...8).contains(snarls))
            precondition(changes>40 && actor.asleep && actor.lastPat == .distantPast)
            precondition((visits>0) == (style == .playful))
            actor.rest(false,at:1203)
            for tick in 0...3000 {
                let p=actor.pose(time:1203+Double(tick)/10,cursor:.zero,reduceMotion:true)
                precondition(actor.personality.current==nil && p.visitor.w==0 && p.snarl == .zero)
            }
        }
        let actor=Companion(prefs)
        actor.give(.daisy,at:0)
        for tick in 0...30 { _=actor.pose(time:Double(tick)/15,cursor:.zero,reduceMotion:false) }
        precondition(actor.personality.current == .study)
        actor.feed(at:2.1)
        for tick in 0..<12 { _=actor.pose(time:2.1+Double(tick)/15,cursor:.zero,reduceMotion:false) }
        let snack=actor.pose(time:2.9,cursor:.zero,reduceMotion:false)
        precondition(actor.personality.current==nil && snack.gear.w<0.01)
        for tick in 0...40 { _=actor.pose(time:3+Double(tick)/15,cursor:.zero,reduceMotion:false) }
        let returned=actor.pose(time:5.8,cursor:.zero,reduceMotion:false)
        precondition(returned.gear.w>0.95 && actor.item == .daisy)
    }

    static func testGait() throws {
        for size: CGFloat in [144,210,292,400] {
            for origin: CGFloat in [-1800,-500] {
                let bounds=CGRect(x:-1800,y:0,width:1800,height:1000)
                let rect=CGRect(x:origin,y:40,width:size,height:size)
                let trip=Stroll(time:0,frame:rect,bounds:bounds)!
                var planted=[Int:CGFloat]()
                var wrist: SIMD4<Float>?
                for i in 0...Int(ceil(trip.duration*60)) {
                    let sample=trip.sample(Double(i)/60)
                    precondition(sample.x>=bounds.minX && sample.x+size<=bounds.maxX)
                    var pose=Pose()
                    pose.walk=sample.pose
                    pose.gaze.w=origin == -500 ? 1:0
                    pose.gear.z=pose.gaze.w
                    let rig=Rig(pose)
                    for m in rig.bones { precondition(m.determinant.isFinite && m.determinant>0.7) }
                    let palm=rig.bones[3].columns.3
                    if let wrist { precondition(distance(wrist,palm)<6) }
                    wrist=palm
                    if sample.pose.x==1 && sample.pose.w==1 {
                        for (bone,offset) in [(3,Float(0.21)),(6,0),(9,0.5)] {
                            let phase=sample.pose.y+offset
                            if phase-floor(phase)>0.62 { planted.removeValue(forKey:bone);continue }
                            let a=1.22*trip.direction
                            let point=rig.bones[bone].columns.3
                            let projected=cos(a)*point.x+sin(a)*(point.y-26)
                            let x=sample.x+size*CGFloat(projected*Stroll.scale)/frameSpan
                            if let old=planted[bone] { precondition(abs(old-x)<0.02) }
                            planted[bone]=x
                        }
                    }
                }
            }
        }
    }
}
