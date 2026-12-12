import Foundation
import simd

func ease(_ value: Float) -> Float {
    let v = min(1, max(0, value))
    return v*v*(3-2*v)
}

// Exact critically damped spring with a target held fixed over a frame.
// Both the position and velocity survive an interruption, including a fast wake.
private struct Spring {
    var value: Float = 0
    var velocity: Float = 0
    mutating func follow(_ goal: Float, rate: Float, dt: Float) -> Float {
        let offset = value - goal
        let impulse = velocity + rate * offset
        let decay = exp(-rate * dt)
        value = goal + (offset + impulse * dt) * decay
        velocity = (velocity - rate * impulse * dt) * decay
        return value
    }
}

enum Treat: Int, CaseIterable {
    case mandarin, strawberry, banana
    var title: String {
        switch self {
        case .mandarin: return "Mandarin"
        case .strawberry: return "Strawberry"
        case .banana: return "Banana slice"
        }
    }
}

final class Companion {
    private let prefs: UserDefaults
    var headwear: Headwear { didSet {
        prefs.set(headwear.rawValue,forKey:"headwear")
        prefs.set(hat,forKey:"hat")
    } }
    var hat: Bool { headwear == .straw }
    var orange: Bool { didSet { prefs.set(orange,forKey:"orange") } }
    var temperament: Temperament { didSet {
        prefs.set(temperament.rawValue,forKey:"temperament")
        personality.interrupt(at:lastTime,delay:1)
    } }
    private(set) var item: HandItem
    private(set) var personality=Personality()
    private var upperLip=Spring(), lowerJaw=Spring(), brow=Spring(), sneer=Spring()
    private var lap=Spring(), cheek=Spring(), study=Spring(), belly=Spring(), grip=Spring()
    private var leanHead=Spring(), nodHead=Spring(), softEyes=Spring(), grin=Spring()
    func give(_ newItem: HandItem, at time: Double) {
        item=newItem
        prefs.set(item.rawValue,forKey:"handItem")
        if asleep && newItem != .teddy { rest(false,at:time) }
        lastTouch=time
        personality.interrupt(at:time,then:newItem == .empty ? nil:.study,delay:0.9)
    }
    var autoNap: Bool { didSet { prefs.set(autoNap, forKey:"autoNap"); lastTouch = lastTime } }
    var followPointer: Bool { didSet { prefs.set(followPointer, forKey:"followPointer") } }
    var quiet: Bool { didSet { prefs.set(quiet, forKey:"quiet") } }
    private(set) var asleep: Bool
    private(set) var lastMeal: Date
    private(set) var lastPat: Date
    private(set) var treat: Treat
    private var waveTime = -100.0, footTime = -100.0
    private var handLift = Spring(), toeA = Spring(), toeB = Spring()
    private var patTime = -100.0, eatTime = -100.0, playTime = -100.0
    private var wakeTime = -100.0, yawnTime = -100.0, nextYawn = 56.0
    private(set) var ballGame: BallGame?
    private var ballNext=false
    private var nextVisitor=Double.random(in:68...110)
    private var blinkTime = 2.4, nextGlance = 4.0, glanceUntil = 0.0
    private var blinkAgain = false
    private var lastTime = 0.0, lastTouch = 0.0, lastMove = -100.0
    private var aim = SIMD2<Float>.zero, glance = SIMD2<Float>.zero
    private var breathPhase: Float = 0
    private var eyes = SIMD2<Float>.zero
    private var neckX = Spring(), neckY = Spring(), tilt = Spring(), sleepBlend = Spring()
    private var affection = Spring(), lift = Spring(), roll = Spring()
    private var speakingJaw = Spring(), earTurn = Spring(), micPulse = Spring()
    private(set) var listeningLevel:Float?
    private var jaw = Spring(), shoulders = Spring()
    private var pointerWave=PointerWave()
    private var highFiveTime = -100.0, lastStroke = -100.0
    private var tickle=Spring()
    private var scratchSide: Float = 0
    private(set) var scratching = false
    private(set) var dragging = false
    private var lastDrop = -100.0, lastDrag = -100.0
    private var lean: Float = 0
    var isEating: Bool { lastTime-eatTime < 2.4 }
    var isPlaying: Bool { lastTime-playTime < 12 }
    var active: Bool {
        if asleep { return dragging || settling || lastTime-lastDrop < 0.65 }
        return ballGame != nil || personality.current != nil || lastTime-waveTime<3 || lastTime-footTime<3 || dragging || scratching || settling || isEating || isPlaying ||
        lastTime-lastTouch < 2.6 || lastTime-yawnTime < 2.6 ||
        (followPointer && lastTime-lastMove < 0.9) || abs(lastTime-blinkTime) < 0.31 ||
        abs(neckX.velocity)+abs(neckY.velocity)+abs(tilt.velocity)>0.16
    }
    func canWander(at t: Double) -> Bool {
        !quiet && !asleep && !active && t-lastTouch>30 && t-lastMove>4 && (!autoNap || t-lastTouch<1190)
    }
    var settling: Bool { abs(sleepBlend.value-(asleep ? 1:0)) > 0.005 }

    init(_ defaults: UserDefaults) {
        prefs = defaults
        let oldHat=defaults.bool(forKey:"hat")
        headwear=Headwear(rawValue:defaults.object(forKey:"headwear") as? Int ?? (oldHat ? 1:0)) ?? .blossom
        orange=defaults.object(forKey:"orange") as? Bool ?? oldHat
        if defaults.object(forKey:"orange")==nil { defaults.set(oldHat,forKey:"orange") }
        item=HandItem(rawValue:defaults.integer(forKey:"handItem")) ?? .empty
        temperament=Temperament(rawValue:defaults.object(forKey:"temperament") as? Int ?? 1) ?? .curious
        asleep = defaults.bool(forKey:"sleep")
        sleepBlend.value = asleep ? 1 : 0
        autoNap = defaults.object(forKey:"autoNap") as? Bool ?? true
        followPointer = defaults.object(forKey:"followPointer") as? Bool ?? true
        quiet = defaults.bool(forKey:"quiet")
        treat = Treat(rawValue:defaults.integer(forKey:"treat")) ?? .mandarin
        lastMeal = defaults.object(forKey:"lastMeal") as? Date ?? .distantPast
        lastPat = defaults.object(forKey:"lastPat") as? Date ?? .distantPast
    }
    var mood: String {
        if asleep { return item == .teddy ? "Cuddling her bear":"Napping" }
        if lastTime-highFiveTime<1.6 { return "High five!" }
        if tickle.value>0.32 { return "Ticklish!" }
        if scratching { return "Enjoying scratches" }
        if ballGame != nil { return "Playing catch" }
        if isPlaying { return "Watching a butterfly" }
        if isEating { return "Enjoying a snack" }
        if let habit=personality.current { return habit.title }
        if Date().timeIntervalSince(lastPat) < 120 { return "Feeling loved" }
        if Date().timeIntervalSince(lastMeal) > 4*3600 { return "Ready for a snack" }
        return "Feeling content"
    }
    func prepareMovement(at t: Double) {
        rest(false,at:t)
        eatTime = -100; patTime = -100; playTime = -100; yawnTime = -100
        waveTime = -100; footTime = -100
    }
    func bareTeeth(at t: Double) {
        prepareMovement(at:t)
        personality.bareTeeth(at:t,requested:true)
    }
    func wave(at t: Double) {
        prepareMovement(at:t)
        waveTime=t
    }
    func highFive(at t: Double) {
        guard !asleep && ballGame==nil else { return }
        prepareMovement(at:t)
        highFiveTime=t
        waveTime=t-1.42
        lastPat=Date()
        prefs.set(lastPat,forKey:"lastPat")
        personality.interrupt(at:t,then:.bob,delay:1.75)
    }
    func stretchLegs(at t: Double) {
        prepareMovement(at:t)
        footTime=t
    }
    func rest(_ sleep: Bool, at t: Double) {
        lastTouch = t
        highFiveTime = -100
        ballGame=nil
        personality.interrupt(at:t)
        guard sleep != asleep else { return }
        waveTime = -100; footTime = -100
        asleep = sleep
        prefs.set(sleep,forKey:"sleep")
        scratching = false
        eatTime = -100; patTime = -100; playTime = -100; yawnTime = -100
        wakeTime = -100
        if !sleep {
            wakeTime = t; blinkTime = t + 2.2
            nextYawn = t + 55
        }
    }
    func pat(at t: Double, side: Float = 0) {
        lastTouch = t
        if asleep { rest(false,at:t); return }
        personality.interrupt(at:t,then:.bob,delay:1.75)
        ballGame=nil
        scratchSide = side
        patTime = t
        yawnTime = -100
        lastPat = Date()
        prefs.set(lastPat, forKey:"lastPat")
    }
    func beginScratch(at t: Double, side: Float) {
        prepareMovement(at:t)
        pat(at:t,side:side)
        scratching = true
    }
    func stroke(side: Float, belly: Bool, at t: Double) {
        guard scratching else { return }
        scratchSide=side
        if belly { lastStroke=t }
    }
    func endScratch() { scratching = false; lastStroke = -100 }
    func drag(horizontalSpeed: Float, at t: Double) {
        scratching = false
        if !dragging { personality.interrupt(at:t) }
        ballGame=nil
        dragging = true
        lastDrag = t
        lastTouch = t
        lean = min(0.062, max(-0.062,horizontalSpeed * 0.00009))
    }
    func drop(at t: Double) {
        dragging = false
        lean = 0
        lastDrop = t
    }
    func feed(at t: Double, fruit: Treat? = nil) {
        prepareMovement(at:t)
        if let fruit {
            treat = fruit
            prefs.set(fruit.rawValue,forKey:"treat")
        }
        scratching = false
        wakeTime = -100
        eatTime = t
        personality.interrupt(at:t,then:item == .empty ? .content:.bob,delay:2.7)
        lastMeal = Date()
        prefs.set(lastMeal,forKey:"lastMeal")
    }
    func playBall(at time: Double, reduced: Bool=false) {
        let stop=ballGame != nil
        prepareMovement(at:time)
        if !stop { ballGame=BallGame(at:time,reduced:reduced || quiet) }
    }
    func grabBall(_ point: SIMD2<Float>, at time: Double) {
        guard ballGame != nil else { return }
        lastTouch=time
        ballGame?.grab(point,at:time)
    }
    func moveBall(_ point: SIMD2<Float>, at time: Double) {
        ballGame?.move(point,at:time)
    }
    func releaseBall(at time: Double) {
        lastTouch=time
        ballGame?.release(at:time)
    }
    func play(at t: Double) {
        rest(false,at:t)
        waveTime = -100; eatTime = -100; yawnTime = -100; patTime = -100
        playTime = t-playTime < 12 ? -100 : t
        nextVisitor=t+Double.random(in:115...190)
    }
    func stretch(at t: Double) {
        rest(false,at:t)
        waveTime = -100; playTime = -100; eatTime = -100; patTime = -100
        startYawn(at:t)
    }
    private func startYawn(at t: Double) {
        yawnTime = t
        wakeTime = -100
        nextYawn = t + Double.random(in: 55...105)
    }

    private func blink(at t: Double) -> Float {
        if t > blinkTime + 0.26 {
            blinkTime = t + (blinkAgain ? 0.085 : Double.random(in: 2.6...6.4))
            blinkAgain = !blinkAgain && Int.random(in: 0..<6) == 0
        }
        let age = Float(t-blinkTime)
        return ease(age/0.084) * (1-ease((age-0.108)/0.15))
    }

    // One visitor, contained within the existing transparent window. Coordinates
    // are in sculpt space so the eyes can track the exact same flight path.
    private func visit(_ age: Float, reduced: Bool, pose p: inout Pose) -> SIMD2<Float> {
        let arrive = ease(age/0.54)
        let leave = ease((age-10)/2)
        let hover = ease((age-4.1)/1.5) * (1-ease((age-7.6)/1.25))
        let phase = age * (reduced ? 0.72 : 1.16)
        let radius: Float = reduced ? 38 : 51
        let x = radius * cos(phase) * (1-hover) + 36*hover + leave*8
        // Arc over her brow when crossing the face, then linger by her cheek.
        let low = 79 + 14*sin(phase*1.65) + (reduced ? 0 : 3.4*sin(age*4.4))
        let high = 115 + 3*sin(phase*1.8)
        let arc = ease((abs(x)-19)/24)
        let z = high + (low-high)*arc
        let point = SIMD2<Float>(x,z*(1-hover) + (96+1.6*sin(age*2.7))*hover)
        p.visitor = SIMD4<Float>(point.x,point.y,0.38*sin(phase+0.6),arrive*(1-leave))
        let speed: Float = reduced ? 8 : 22
        p.detail.x = 0.57 + (0.51-0.18*hover)*sin(age*speed+0.65*sin(age*4))
        p.detail.y = -0.46*sin(phase)
        return SIMD2<Float>(point.x/45,(point.y-88)/29)
    }
    func pose(time t: Double, cursor: SIMD2<Float>, reduceMotion: Bool, walking: Bool = false, conversing: Bool = false, level: Float = 0, microphone: Float? = nil) -> Pose {
        let dt = Float(min(0.2,max(0,t-lastTime)))
        lastTime = t
        let now = Float(t)
        if conversing || dragging || scratching || ballGame?.phase == .held { lastTouch=t }
        if autoNap && !asleep && t-lastTouch > 1200 { rest(true,at:t) }
        let reduced = reduceMotion || quiet
        let motion: Float = reduced ? 0.23 : 1
        if simd_length(cursor-aim) > 0.008 {
            aim = cursor
            if simd_length(cursor)<2.9 { lastMove = t }
        }
        let waveEnabled = followPointer && !reduced && !walking && !dragging && !scratching &&
            !isEating && !isPlaying && ballGame==nil && !asleep && t-waveTime>3 && t-lastTouch>1
        if pointerWave.recognize(cursor,at:t,enabled:waveEnabled) { wave(at:t) }
        if t > nextGlance && !asleep && !isPlaying && !isEating && !scratching {
            nextGlance = t + Double.random(in: 5...11)
            glanceUntil = t + Double.random(in: 1.35...2.6)
            glance = SIMD2<Float>(Bool.random() ? 0.72 : -0.72,Float.random(in:-0.36...0.52))
        }
        let near = followPointer && t-lastMove < 3.5 && simd_length(cursor)<2.9
        if ballGame == nil && personality.current == nil && !walking && t >= nextYawn && !near && !asleep && !isEating && !isPlaying && !reduced && t-lastTouch>12 {
            startYawn(at:t)
        }
        let nap = sleepBlend.follow(asleep ? 1:0,rate:asleep ? 5.4:8,dt:dt)
        let awake = 1-nap
        let pat = Float(t-patTime), bite = Float(t-eatTime), drop = Float(t-lastDrop)
        let yawn = Float(t-yawnTime), waking = Float(t-wakeTime)
        let stretch = ease(yawn/0.86)*(1-ease((yawn-1.42)/0.98))
        let gape = ease((yawn-0.37)/0.59)*(1-ease((yawn-1.25)/0.62))
        let reach = shoulders.follow(stretch,rate:24,dt:dt)
        let opening = jaw.follow(gape,rate:32,dt:dt)
        let perk = ease(waking/0.51)*(1-ease((waking-0.6)/0.86))
        let caress = (scratching ? 1 : 1-ease((pat-0.48)/0.62))*awake
        let joy = affection.follow(caress, rate:14, dt:dt)
        let eating = ease(bite*3)*(1-ease((bite-1.8)*1.8))
        let chewing = ease((bite-1.15)*6)*(1-ease((bite-2.03)*3))
        let chew = pow(sin(bite*10),2)*chewing
        var p = Pose()
        let clap=Float(t-highFiveTime)
        let hit=ease(clap/0.105)*(1-ease((clap-0.13)/0.31))
        let delight=ease(clap/0.16)*(1-ease((clap-0.54)/0.74))
        let laugh=tickle.follow(scratching && t-lastStroke<0.34 ? 1:0,rate:15,dt:dt)
        let giggle=sin(12*now)*laugh*motion
        p.social=SIMD4(hit*motion,laugh*(0.78+0.21*giggle),max(delight,laugh),0)
        let free = !conversing && ballGame == nil && !walking && !dragging && !scratching && !asleep && !reduced &&
            !isPlaying && !isEating && yawn>2.65 && waking>1.55 && pat>1.1 && drop>1.3 &&
            (t-waveTime>2.8 || personality.current == .hello) &&
            (t-footTime>2.8 || personality.current == .toes)
        if free && personality.current == nil && temperament == .playful && t>=nextVisitor &&
            t-lastTouch>16 && (!autoNap || t-lastTouch<1186) {
            if ballNext { ballGame=BallGame(at:t,automatic:true) }
            else { playTime=t }
            ballNext.toggle()
            nextVisitor=t+Double.random(in:115...190)
        }
        ballGame?.update(at:t,pose:&p)
        if ballGame?.phase == .done { ballGame=nil }
        let started=personality.update(at:t,temperament:temperament,item:item,near:near,available:free && !isPlaying && ballGame == nil)
        if started == .hello { waveTime=t }
        if started == .toes { footTime=t }
        let habit=personality.motion(at:t)
        let face=habit.snarl
        p.snarl=SIMD4(upperLip.follow(face.x,rate:24,dt:dt),
                      lowerJaw.follow(face.y,rate:23,dt:dt),
                      brow.follow(face.z,rate:20,dt:dt),
                      sneer.follow(face.w,rate:22,dt:dt))
        // Let interrupted expressions decay without drawing teeth forever.
        if p.snarl.x < 0.015 { p.snarl=SIMD4(0,0,p.snarl.z,0) }
        if p.snarl.z < 0.005 { p.snarl.z=0 }
        let toLap = !reduced && (personality.lap || asleep)
        p.idle=SIMD4(lap.follow(toLap ? 1:0,rate:5,dt:dt),
                     cheek.follow(habit.grooming,rate:13,dt:dt),
                     study.follow(habit.inspect,rate:13,dt:dt),
                     belly.follow(habit.belly,rate:13,dt:dt))
        p.detail.w=habit.rhythm
        p.social.w = item == .teddy ? nap:0
        let holding=ballGame == nil && item != .empty && !walking && (!asleep || item == .teddy) && !isEating && !isPlaying && t-waveTime>2.65
        p.gear=SIMD4(Float(headwear.rawValue),Float(item.rawValue),orange ? 1:0,
                     grip.follow(holding ? 1:0,rate:13,dt:dt))
        let tiltExtra=leanHead.follow(habit.lean,rate:11,dt:dt)
        let pitchExtra=nodHead.follow(habit.nod,rate:13,dt:dt)
        let lids=softEyes.follow(habit.close,rate:12,dt:dt)
        let smile=grin.follow(habit.smile,rate:12,dt:dt)
        let legAge=Float(t-footTime)
        func extend(_ age: Float) -> Float { ease(age/0.55)*(1-ease((age-0.8)/0.6)) }
        let waveAge=Float(t-waveTime)
        let greeting=ease(waveAge/0.59)*(1-ease((waveAge-1.94)/0.64))
        let watching=Float(t-playTime)
        let reachOut=ease((watching-1.77)/0.63)*(1-ease((watching-2.65)/0.77))
        let liftHand=max(greeting,reachOut*0.68)
        p.action.x=handLift.follow(liftHand,rate:24,dt:dt)
        p.action.y=motion*sin(8.7*(waveAge-0.5))*greeting*(1-delight)
        p.action.z=toeA.follow(extend(legAge)+0.22*reach,rate:21,dt:dt)*motion
        p.action.w=toeB.follow(extend(legAge-1.04)+0.32*reach,rate:21,dt:dt)*motion
        p.action.z+=0.22*max(0,giggle)
        p.action.w+=0.22*max(0,-giggle)
        var goal = near ? cursor : (t < glanceUntil ? glance : .zero)
        goal += (habit.focus-goal)*habit.attention
        if isPlaying { goal = visit(Float(t-playTime),reduced:reduced,pose:&p) }
        if isEating { goal = SIMD2(-0.48*(1-ease(bite/1.26)), -0.86) * eating }
        if ballGame != nil { goal=SIMD2(p.ball.x/52,(p.ball.y-83)/54) }
        if dragging || asleep || scratching { goal = .zero }
        goal = simd_clamp(goal, SIMD2(repeating:-1), SIMD2(repeating:1))
        eyes += (goal-eyes)*(1-exp(-dt*21))
        let look = goal * awake * (1-joy) * (1-reach)
        let yaw = (0.28*look.x + 0.032*sin(now*0.71) + 0.065)*awake
        let nod = 0.155*look.y + 0.022*sin(1.81*now)*awake
        let chin = 0.12*delight+0.06*giggle+nod + 0.1*p.catchHand.w + pitchExtra + 0.175*joy + 0.22*reach + 0.13*perk - 0.315*nap
        let snuggle = joy*(-0.14*scratchSide + 0.056*sin(5.4*pat))
        let curious = t < glanceUntil && !near && !isPlaying && !isEating
        let headTilt: Float = curious ? 0.17 : 0.071
        let angle = 0.1*p.social.w + (0.024*sin(now*0.85) - headTilt*look.x)*awake + snuggle + tiltExtra + 0.15*nap
        p.head.x = (hat ? 0.82 : 1)*neckX.follow(yaw,rate:8,dt:dt)*motion
        let pitch = neckY.follow(chin,rate:10,dt:dt)
        p.head.y = (hat ? 0.12 : 0.04) + (pitch-0.047*chew)*motion*(hat ? 0.74 : 1)
        p.head.z = (hat ? 0.78 : 1)*tilt.follow(angle,rate:7.5,dt:dt)*motion
        p.head.w = max(nap,lids,delight*0.93,blink(at:t),joy*0.98,chewing*0.75,opening*0.99)
        breathPhase += dt * (1.38+awake*0.56+0.14*sin(now*0.26))
        p.body.x = (sin(breathPhase)+0.13*sin(2*breathPhase))*(0.9+nap*0.35)*motion
        if t-lastDrag > 0.075 { lean=0 }
        let pickup = lift.follow(dragging ? 1:0,rate:12,dt:dt)
        let land: Float = drop < 1 ? exp(-drop*6.4)*sin(drop*14) : 0
        p.body.y = motion*(pickup*2.25 + 0.83*land + 3.2*hit + 1.1*giggle)
        p.body.z = motion*roll.follow(lean+0.013*sin(now*1.04)*awake,rate:13,dt:dt)
        p.body.w = isEating ? bite/2 : -1
        p.gaze = SIMD4<Float>(eyes.x*0.93,eyes.y*0.56,chew,hat ? 1:0)
        p.expression = SIMD4<Float>(opening,max(joy,smile,p.catchHand.w,delight),reach+0.56*perk,land-pickup*0.35)*motion
        // The jaw follows the speech waveform, including pauses.
        // Reuse the jaw deformation without triggering the yawn animation.
        let audible=conversing && !asleep && !isEating && !scratching && !walking && p.snarl.x==0
        let strength=audible ? max(0,min(1,level)):0
        let speech=speakingJaw.follow(strength,rate:strength>speakingJaw.value ? 54:38,dt:dt)
        if audible {
            p.head.z+=0.068*(1-speech)*motion
            p.head.y+=0.041*speech*motion
            p.expression.x=max(p.expression.x,speech*(reduced ? 0.41:0.91))
        }
        // Open mic only. Background wake detection stays visually quiet.
        let listening=microphone != nil
        let liftEar=earTurn.follow(listening && audible ? 1:0,rate:13,dt:dt)
        p.head.x-=0.105*liftEar*motion
        p.head.z+=0.078*liftEar*motion
        p.head.y+=0.045*liftEar*motion
        let pulse=micPulse.follow(microphone ?? 0,rate:30,dt:dt)
        listeningLevel=listening ? (reduced ? 0.22:pulse):nil
        p.detail.z = Float(treat.rawValue)
        return p
    }
}
