import Foundation
import simd

// The ball lives in the same projection as the figure. Mouse input
// and the simulation use points in that plane, independent of Retina scale.
struct BallGame {
    typealias Point = SIMD2<Float>
    enum Phase { case ready, flying, held, returning, caught, done }
    static let home=Point(-31,44)
    static let radius: Float=10.4
    private(set) var phase: Phase = .ready
    private(set) var position=home
    private(set) var velocity=Point.zero
    private(set) var bounces=0
    private var start: Double
    private var last: Double
    private var spin: Float=0
    private var squash: Float=0
    private var releasePoint=home
    private var pickup=home
    private var samplesAt=0.0
    private var throwsLeft: Int
    private var lastThrow=0.0
    private var speed: Double

    init(at time: Double, automatic: Bool=false, reduced: Bool=false) {
        start=time
        last=time
        throwsLeft=automatic || reduced ? 1:2
        speed=reduced ? 0.65:1
    }
    private static func clamp(_ point: Point) -> Point {
        simd_clamp(point,Point(-63,8),Point(60,125))
    }
    mutating func grab(_ point: Point, at time: Double) {
        phase = .held
        position=Self.clamp(point)
        samplesAt=time
        velocity = .zero
        throwsLeft=0
    }
    mutating func move(_ point: Point, at time: Double) {
        guard phase == .held else { return }
        let next=Self.clamp(point)
        let dt=Float(max(0.008,time-samplesAt))
        let delta=next-position
        velocity=0.33*velocity+0.67*delta/dt
        spin-=delta.x/Self.radius
        position=next
        samplesAt=time
    }
    mutating func release(at time: Double) {
        guard phase == .held else { return }
        if time-samplesAt>0.1 { velocity = .zero }
        if simd_length(velocity)<28 {
            velocity=Point(position.x>0 ? -110:110,147)
        }
        let magnitude=simd_length(velocity)
        launch(velocity*min(1,245/magnitude),at:time)
        last=time
    }
    private mutating func launch(_ v: Point, at time: Double) {
        velocity=v
        phase = .flying
        start=time
        lastThrow=time
        bounces=0
    }
    private mutating func flight(dt: Float, time: Double) {
        velocity.y-=350*dt
        position+=velocity*dt
        spin-=velocity.x*dt/Self.radius
        if position.x < -63 || position.x > 60 {
            velocity.x *= -0.85
            squash=0.45
        }
        if position.y>125 { velocity.y = -abs(velocity.y)*0.7 }
        if position.y<8 {
            velocity.y=abs(velocity.y)*0.74
            velocity.x*=0.91
            bounces+=1
            squash=1
        }
        position=Self.clamp(position)
        // She can only catch within reach of her right hand. A missed throw
        // rolls back to her when it loses energy.
        if simd_distance(position,Self.home)<14 && velocity.y<0 && time-lastThrow>0.36 {
            pickup=position
            phase = .caught
            start=time
        } else if bounces>=4 || (bounces>0 && abs(velocity.y)<10 && position.y<9) {
            releasePoint=position
            start=time
            phase = .returning
        }
    }
    mutating func update(at time: Double, pose: inout Pose) {
        // Integrate small steps even when macOS coalesces timer callbacks.
        var clock=max(last,time-0.25)
        while clock<time {
            let end=min(time,clock+1.0/120)
            let dt=Float((end-clock)*speed)
            clock=end
            let age=Float((clock-start)*speed)
            squash*=exp(-dt*17)
            switch phase {
            case .ready:
                let windup=ease((age-0.56)/0.28)
                let toss=ease((age-0.84)/0.24)
                position=Self.home+Point(-7,-9)*windup+Point(12,21)*toss
                if age>=1.08 {
                    throwsLeft-=1
                    launch(Point(125,110),at:clock)
                }
            case .flying: flight(dt:dt,time:clock)
            case .returning:
                let before=position.x
                position.x=releasePoint.x+(-32-releasePoint.x)*ease(age/0.85)
                spin-=(position.x-before)/Self.radius
                if age>=0.85 { phase = .caught; pickup=position; start=clock }
            case .caught:
                position=pickup+(Self.home-pickup)*ease(age/0.53)
                if throwsLeft>0 && age>0.76 { phase = .ready; start=clock }
                else if age>1.8 { phase = .done }
            case .held, .done: break
            }
        }
        last=time
        guard phase != .done else { return }
        let age=Float((time-start)*speed)
        var size: Float=1
        if phase == .ready && lastThrow==0 { size=ease((age-0.14)/0.39) }
        if phase == .caught && throwsLeft==0 { size=1-ease((age-1.28)/0.52) }
        pose.ball=SIMD4(position.x,position.y,spin,size)
        let contact: Float
        switch phase {
        case .flying, .held: contact=1-ease((simd_distance(position,Self.home)-13)/37)
        case .returning: contact=ease(age/0.75)
        default: contact=1
        }
        let target=Point(-36,37)+(position-Point(-36,37))*contact
        pose.catchHand=SIMD4(min(-16,max(-47,target.x)),min(70,max(14,target.y)),squash,
                             phase == .caught ? ease(age/0.22)*(1-ease((age-0.76)/0.4)):0)
    }
}
