import Foundation

enum Headwear: Int, CaseIterable {
    case blossom, straw, bare, bow, crown
    var title: String { ["Blossom","Straw hat","None","Red bow","Golden crown"][rawValue] }
}
enum HandItem: Int, CaseIterable {
    case empty, apple, daisy, bamboo, teddy
    var title: String { ["Empty","Red apple","Pink daisy","Bamboo sprig","Teddy bear"][rawValue] }
}
enum Temperament: Int, CaseIterable {
    case mellow, curious, playful
    var title: String { ["Mellow","Curious","Playful"][rawValue] }
    var pause: ClosedRange<Double> {
        switch self {
        case .mellow: return 10...18
        case .curious: return 4...9
        case .playful: return 2.5...6
        }
    }
}

enum Habit: CaseIterable {
    case groom, study, content, listen, bob, reach, toes, hello, snarl
    var title: String {
        switch self {
        case .groom: return "Grooming"
        case .study: return "Taking a closer look"
        case .content: return "Happy belly"
        case .listen: return "Listening"
        case .bob: return "Nodding along"
        case .reach: return "Reaching out"
        case .toes: return "Stretching her feet"
        case .hello: return "Saying hello"
        case .snarl: return "Baring her teeth"
        }
    }
}

// One short activity at a time. Never use the interaction clock to schedule
// autonomous activities; she should still get sleepy when left on her own.
struct Personality {
    private(set) var current: Habit?
    private var last: Habit?
    private var start=0.0, duration=0.0, next=3.0
    private var side: Float=1
    private var pending: Habit?
    private var nextSnarl = Double.random(in:80...145)
    private var requestedSnarl = false
    private var lastHello = -90.0
    private var lastNearby = 0.0
    private(set) var lap = true

    mutating func interrupt(at time: Double, then habit: Habit? = nil, delay: Double = 4) {
        current=nil
        pending=habit
        next=time+delay
    }

    mutating func bareTeeth(at t: Double, requested: Bool) {
        current = .snarl
        last = .snarl
        requestedSnarl = requested
        pending = nil
        start = t
        side = Bool.random() ? 1 : -1
        duration = 2.75
        next = t + duration + 5
        nextSnarl = t + Double.random(in:145...270)
    }

    mutating func update(at t: Double, temperament: Temperament, item: HandItem,
                         near: Bool, available: Bool) -> Habit? {
        // An explicit menu command still works with reduced motion.
        if current == .snarl && requestedSnarl && t-start < duration { return nil }
        guard available else {
            if current != nil { interrupt(at:t) }
            next=max(next,t+0.9)
            return nil
        }
        if current != nil && t-start>=duration { current=nil }
        // Recognize a returning pointer once, without reacting to every movement.
        if near {
            if current == nil && pending == nil && t-lastNearby>14 && t-lastHello>70 &&
                temperament != .mellow && item == .empty {
                pending = .hello
                next=t+0.38
            }
            lastNearby=t
        }
        guard t>=next else { return nil }
        if pending == nil && t >= nextSnarl && last != .snarl {
            bareTeeth(at:t,requested:false)
            return .snarl
        }
        var pool: [Habit]
        switch temperament {
        case .mellow: pool=[.listen,.listen,.groom,.content,.toes,.study]
        case .curious: pool=[.study,.study,.listen,.groom,.reach,.toes,.bob]
        case .playful: pool=[.reach,.reach,.bob,.bob,.groom,.toes,.study]
        }
        if item != .empty {
            pool.removeAll { $0 == .groom || $0 == .content }
            pool += [.study,.reach]
        }
        if near { pool += [.listen,.reach] }
        if temperament != .mellow && t-lastHello>70 && item == .empty {
            pool += near || temperament == .playful ? [.hello,.hello]:[.hello]
        }
        pool.removeAll { $0 == last }
        let choice=pending ?? (last==nil ? (item == .empty ? .content:.study) : pool.randomElement()!)
        pending=nil
        last=choice
        current=choice
        if choice == .hello { lastHello=t }
        lap.toggle()
        start=t
        side=Bool.random() ? 1:-1
        duration=Double.random(in:3.3...4.9)
        next=t+duration+Double.random(in:temperament.pause)
        return choice
    }

    struct Motion {
        var grooming: Float=0, inspect: Float=0, belly: Float=0, rhythm: Float=0
        var lean: Float=0, nod: Float=0, close: Float=0, smile: Float=0
        var focus = SIMD2<Float>.zero
        var attention: Float=0
        var snarl = SIMD4<Float>.zero
    }
    func motion(at time: Double) -> Motion {
        var m=Motion()
        guard let current else { return m }
        let age=Float(time-start)
        let f=ease(age/0.85)*ease((Float(duration)-age)/0.88)
        let beat=sin(age*6.2)
        m.rhythm=beat*f
        switch current {
        case .groom:
            m.grooming=f
            m.close=f*0.86
            m.lean=0.10*f
            m.nod=0.04*f+0.032*m.rhythm
        case .study:
            m.rhythm=sin(age*3.1)*f
            m.inspect=f
            m.focus=SIMD2(-0.74,-0.94)
            m.attention=f
            m.lean = -0.084*f
        case .content:
            m.rhythm=sin(age*4.8)*f
            m.belly=f
            m.close=f*0.91
            m.nod=0.095*f
            m.smile=f
        case .listen:
            m.focus=SIMD2(0.94*side,0.46)
            m.attention=f
            m.lean = -0.186*side*f
        case .bob:
            m.nod=0.105*m.rhythm
            m.lean=0.055*side*f
            m.smile=0.85*f
        case .reach:
            m.rhythm=sin(age*3.8)*f
            m.inspect=0.64*f
            m.focus=SIMD2(-0.81,-0.37)
            m.attention=f
            m.lean=0.10*f
            m.nod=0.046*m.rhythm
        case .toes: m.nod = -0.08*f
        case .hello: m.smile=f
        case .snarl:
            // Fix the gaze, wrinkle the bridge, lift one corner, then drop
            // the jaw a beat later. The lips close before the stare softens.
            let stare=ease(age/0.32)*ease((2.61-age)/0.67)
            let lip=ease((age-0.27)/0.37)*ease((2.18-age)/0.49)
            let lower=ease((age-0.46)/0.38)*ease((2.04-age)/0.43)
            let pulse=sin((age-0.7)*7.4)
            m.snarl=SIMD4(lip*(0.951+0.049*pulse),lower*(0.91+0.09*pulse),stare,side*lip)
            m.attention=stare
            m.focus=SIMD2(0.17*side,0.12)
            m.nod = -0.084*stare+0.178*lip+0.024*pulse*lower
            m.lean=0.082*side*stare
        }
        return m
    }
}
