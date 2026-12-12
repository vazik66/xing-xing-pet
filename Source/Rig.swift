import simd
import Foundation

private typealias V = SIMD3<Float>
private typealias Matrix = simd_float4x4
private let xAxis=V(1,0,0), yAxis=V(0,1,0), zAxis=V(0,0,1)
private func rotation(_ axis: V,_ radians: Float) -> simd_quatf {
    simd_quatf(angle:radians,axis:axis)
}
private func frame(_ p: V, _ r: simd_quatf) -> Matrix {
    var m=Matrix(r)
    m.columns.3=SIMD4(p,1)
    return m
}
private func blend(_ a: V,_ b: V,_ amount: Float) -> V { a+(b-a)*amount }
private func shaft(_ root: V,_ end: V,_ length: Float) -> Matrix {
    // Smooth swing from the bind axis, without a change of roll near vertical.
    let axis=end-root
    var m=frame(root,simd_quatf(from:-zAxis,to:normalize(axis)))
    m.columns.2=SIMD4(-axis/length,0)
    return m
}

struct Rig {
    // One matrix per mesh group. Group zero is the portrait and trunk.
    var bones = Array(repeating:matrix_identity_float4x4,count:12)
    private mutating func solve(_ index: Int, _ root: V, _ end: V, _ pole: V,
                                _ upper: Float, _ lower: Float) {
        let delta=end-root
        let d=max(0.001,simd_length(delta)), axis=delta/d
        let plane=pole-axis*dot(pole,axis)
        let bend=simd_length_squared(plane)>0.00001 ? normalize(plane) : normalize(cross(axis,zAxis))
        let along=(d*d+upper*upper-lower*lower)/(2*d)
        let height=sqrt(max(0,upper*upper-along*along))
        let joint=root+axis*along+bend*height
        bones[index]=shaft(root,joint,upper)
        bones[index+1]=shaft(joint,end,lower)
    }

    init(_ p: Pose) {
        let hat=p.gaze.w>0, fruit=p.gear.z>0
        let up=p.walk.x, phase=p.walk.y, direction=p.walk.z, travel=p.walk.w
        let facing=direction*1.22*up
        let tilt=rotation(xAxis,-0.98*up)
        let pivot=V(0,0,25)
        let beat=phase*2*Float.pi
        let hip=V(-2.2*sin(beat)*travel,0,25+up*28+travel*(1.55*sin(2*beat)-1.4*cos(beat)))
        func trunk(_ point: V) -> V { hip + tilt.act(point-pivot) }
        bones[0]=frame(trunk(.zero),tilt)
        let look=rotation(zAxis,-p.head.x)*rotation(yAxis,-p.head.z)*rotation(xAxis,p.head.y)
        let neck=V(hat ? 2:0,11,hat ? 78:81)
        let rise=p.body.x+4.1*p.expression.z-3.8*p.expression.w
        func head(_ point: V) -> V { neck+look.act(point+zAxis*rise-neck) }
        // Each contact stays planted for 62% of a stride. During recovery
        // the toe clears the ground and the wrist swings past the shoulder.
        func step(_ offset: Float) -> V {
            let f=phase+offset-floor(phase+offset)
            let swing=ease((f-0.62)/0.38)
            let distance=(0.31-f+swing)*Stroll.stride*travel
            let height=sin(.pi*swing)*10.2*travel
            return V(direction*cos(facing)*distance,sin(abs(facing))*distance,height)
        }
        let kick=p.action.z
        for side: Float in [-1,1] {
            let index=side<0 ? 4:7
            let shift=step(side<0 ? 0:0.5)
            let toe=side<0 ? p.action.z:p.action.w
            let seated=V(side*(fruit ? 18:14),fruit ? 48:36,fruit ? 8:6)
            let out=V(side*14,12,11)*toe
            let ankle=blend(seated+out,V(side*23,-4,9)+shift,up)
            let knee=blend(V(side,0.6,0.03),V(side*0.42,1,0),up)
            solve(index,hip+V(side*26,0,0),ankle,knee,31,32)
            let yaw=side*((fruit ? 0.53:0.46)*(1-up)-0.25*toe-0.1*up)
            let pitch=(fruit ? 0.21:0)*(1-up)+0.66*toe-shift.z*0.02-up*0.16
            let roll=side*(fruit ? 1.04:0.1)*(1-up)
            bones[index+2]=frame(ankle,rotation(zAxis,yaw)*rotation(xAxis,pitch)*rotation(yAxis,roll))
        }
        // Carry the orange against the short arm while moving.
        let tuck=ease((up-0.235)/0.415)
        let orange=blend(V(0,54,12+2*kick),trunk(V(32,38,42)),tuck)+yAxis*(5*sin(.pi*tuck))
        bones[10]=frame(orange,rotation(xAxis,-up*3))
        let wave=p.action.x, sway=p.action.y
        let brace=ease(kick*2.7)*(1-p.social.y)
        // A low hand is the neutral pose for every outfit. Blend through the
        // knee or the lap before aiming at the cheek, belly or an object.
        let lap=p.idle.x, groom=p.idle.y, study=p.idle.z, rub=p.idle.w
        let rhythm=p.detail.w
        let knee=V(-35-18*brace,41-7*brace,7+2*brace)
        let resting=V(-34,44,26+0.6*p.body.x)
        var wrist=blend(knee,resting,lap*(1-brace))
        var palm=rotation(zAxis,0.36*brace-0.39-0.76*lap*(1-brace))
        wrist=blend(wrist,V(-24,48,38+3.1*rhythm),rub)
        palm=simd_slerp(palm,rotation(zAxis,-1.34)*rotation(xAxis,0.18),rub)
        let nearCheek=head(V(-29,46,(hat ? 60:64)+2.5*rhythm))
        wrist=blend(wrist,nearCheek,groom)
        let stroke=rotation(yAxis,0.26)*rotation(xAxis,1.69+0.13*rhythm)
        palm=simd_slerp(palm,stroke,groom)
        let holding=p.gear.w
        let lift=max(study,holding)
        let stem=p.gear.y>=2
        let liftHeight: Float=stem ? 14:19
        let across: Float=stem ? 4:8
        let examine=V(-34+across*study,53+4*study,30+liftHeight*study+1.6*rhythm)
        wrist=blend(wrist,examine,lift)
        let grasp=rotation(zAxis,p.gear.y==1 ? -0.18:0)*rotation(xAxis,1.22) *
                  rotation(yAxis,(p.gear.y==1 ? -2.02:-1.16)+0.15*rhythm)
        palm=simd_slerp(palm,grasp,lift)
        let teddy=p.gear.y==Float(HandItem.teddy.rawValue)
        let hug=p.social.w
        if teddy {
            let cradle=V(-34+8*hug,55,26+7*study+7*hug+p.body.x)
            wrist=blend(wrist,cradle,holding)
            let embrace=rotation(zAxis,-0.23)*rotation(xAxis,0.87)*rotation(yAxis,-2.02)
            palm=simd_slerp(palm,embrace,holding)
        }
        let strike=p.social.x
        wrist=blend(wrist,V(-48+4*sway+6*strike,44-10*strike,77+2*sway+6*strike),wave)
        wrist.y+=sin(.pi*wave)*11
        let waveRot=rotation(yAxis,sway*0.44*wave)*rotation(xAxis,1.45+0.38*strike)
        palm=simd_slerp(palm,waveRot,wave)
        let t=p.body.w
        if t>=0 {
            let pick=ease(t/0.28)
            let eat=ease((t-0.23)/0.49)
            let hold=1-ease((t-0.81)/0.36)
            let mouth=head(hat ? V(2.6,46,66.4):V(-2,48,75))
            let lap=V(-27,54,21)
            let bite=mouth+V(-13,10,-13)
            var aim=blend(lap,bite,eat)
            aim.y+=10*sin(.pi*eat)
            let amount=pick*hold
            wrist=blend(wrist,aim,amount)
            wrist.y+=9*sin(.pi*amount)
            palm=simd_slerp(palm,rotation(yAxis,0.79)*rotation(zAxis,-0.91)*rotation(xAxis,0.9+0.68*eat),amount)
        }
        if p.ball.w>0 {
            let intercept=V(p.catchHand.x-10,69,p.catchHand.y-8)
            wrist=blend(wrist,intercept,p.ball.w)
            let cup=rotation(xAxis,1.14)*rotation(yAxis,-1.92)
            palm=simd_slerp(palm,cup,p.ball.w)
        }
        let support=step(0.21)
        let ground=rotation(zAxis,-0.09)*rotation(xAxis,-support.z*0.017)
        if fruit {
            // Scoop the orange from her feet before planting the palm.
            let catchFruit=ease(sqrt(up/0.24))
            let plant=ease((up-0.62)/0.36)
            let under=orange+V(-19,4+10*tuck,7-8*tuck)
            wrist=blend(wrist,under,catchFruit)
            wrist.y+=12*sin(.pi*catchFruit)
            let cup=rotation(yAxis,1.15)*rotation(zAxis,-1.05)*rotation(xAxis,0.35)
            palm=simd_slerp(palm,cup,catchFruit)
            wrist=blend(wrist,V(-24,56,6)+support,plant)
            wrist.y+=11*sin(.pi*plant)
            palm=simd_slerp(palm,ground,plant)
        } else {
            wrist=blend(wrist,V(-24,56,6)+support,up)
            wrist.z+=4*sin(.pi*up)
            palm=simd_slerp(palm,ground,up)
        }
        let shoulder=trunk(V(-34,10,68+rise*0.82))
        let scoop: Float=fruit ? ease(sqrt(up/0.24))*(1-ease((up-0.64)/0.28)):0
        let elbow=blend(V(-1,0.15+brace*0.48,-1.2),V(-0.45,-1,-0.3),up)+yAxis*(1.9*scoop)
        solve(1,shoulder,wrist,elbow,35,37)
        bones[3]=frame(wrist,palm)
        let center=wrist+palm.act(V(0,12,p.gear.y==1 ? -11.3:-4.6))
        let turn=rotation(yAxis,-0.23+0.29*study+0.09*rhythm)
        if teddy {
            let rock=rotation(yAxis,-0.19+0.29*study-0.18*hug+0.07*p.body.x)
            bones[11]=frame(wrist+V(12,-5,9),rock*rotation(zAxis,0.14))
        } else {
            bones[11]=frame(center,turn)
        }
    }
}

// One finite walk. Keep screen travel and the foot cycle on the same clock.
struct Stroll {
    static let stride: Float=46
    static let scale: Float=0.83
    let start: Double
    let origin: CGFloat
    let direction: Float
    let cycles: Int
    let pointsPerCycle: CGFloat
    private let rise: Double = 1.64
    var duration: Double { 2*rise+Double(cycles)*0.92 }
    init?(time: Double, frame: CGRect, bounds: CGRect) {
        let left=frame.minX-bounds.minX, right=bounds.maxX-frame.maxX
        direction=right>=left ? 1:-1
        pointsPerCycle=frame.width*CGFloat(Self.stride*Self.scale)/frameSpan
        cycles=min(7,Int(max(left,right)/pointsPerCycle))
        guard cycles>0 else { return nil }
        origin=frame.minX
        start=time
    }
    func sample(_ time: Double) -> (x: CGFloat, pose: SIMD4<Float>) {
        let age=Float(time-start)
        let edge=max(0,min(age,Float(duration)-age))
        let up=ease(edge/Float(rise))
        let phase=min(Float(cycles),max(0,(age-Float(rise))/0.92))
        let travel=ease((edge-Float(rise)+0.4)/0.4)
        return (origin+CGFloat(phase*direction)*pointsPerCycle,SIMD4(up,phase,direction,travel))
    }
}
