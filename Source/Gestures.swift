import Foundation
import simd

// Count alternating horizontal sweeps, not individual mouse events. Cursor
// positions are measured in panel widths, so small and large pets behave alike.
struct PointerWave {
    private var extreme: Float?
    private var direction: Float=0
    private var strokes=0
    private var lastStroke = -10.0
    private var cooldown=0.0

    mutating func recognize(_ p: SIMD2<Float>, at t: Double, enabled: Bool) -> Bool {
        guard enabled, t>=cooldown, abs(p.x)<0.94, abs(p.y)<0.59 else {
            extreme=nil
            return false
        }
        guard let old=extreme, t-lastStroke<0.58 else {
            extreme=p.x
            strokes=0
            direction=0
            lastStroke=t
            return false
        }
        let dx=p.x-old
        if dx*direction>0 { extreme=p.x; return false }
        guard abs(dx)>0.21 else { return false }
        direction=dx>0 ? 1:-1
        extreme=p.x
        lastStroke=t
        strokes+=1
        guard strokes>=3 else { return false }
        cooldown=t+12
        extreme=nil
        return true
    }
}
