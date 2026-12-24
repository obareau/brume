import Foundation

/// Filtre à deux pôles, stable quand on tourne le bouton.
struct SVF {
    private var a = (0.0, 0.0), b = (0.0, 0.0)      // états gauche, droite
    private var g = 0.0, k = 1.4, d = 0.0
    mutating func set(_ hz: Double, _ damp: Double) { g = tan(Double.pi * min(hz, SR * 0.45) / SR); k = damp; d = 1 / (1 + g * (g + k)) }
    @inline(__always) private func step(_ x: Double, _ s: inout (Double, Double)) -> (low: Double, high: Double) {
        let hp = (x - (g + k) * s.0 - s.1) * d, bp = g * hp + s.0, lp = g * bp + s.1
        s.0 = g * hp + bp; s.1 = g * bp + lp
        return (lp, hp)
    }
    mutating func low(_ L: Buf, _ R: Buf, _ n: Int) { for i in 0..<n { L[i] = Float(step(Double(L[i]), &a).low); R[i] = Float(step(Double(R[i]), &b).low) } }
    mutating func high(_ L: Buf, _ R: Buf, _ n: Int) { for i in 0..<n { L[i] = Float(step(Double(L[i]), &a).high); R[i] = Float(step(Double(R[i]), &b).high) } }
}

struct Grain { var on = false, pos = 0.0, inc = 1.0, age = 0, len = 1, gl: Float = 0, gr: Float = 0, delay = 0, src = 0, pluck = false }

/// Une nappe : une prise, jouée étirée, en grains ou en boucle.
final class Layer {
    var loop: Loop?
    var pos = 0.0                         // place dans la boucle, en échantillons
    var level: Float = 0                  // crête, pour l'affichage
    private(set) var place = 0.0          // 0…1 dans la partie jouée, pour l'affichage
    private var take: Take?, trim = (-1.0, -1.0), mode = 0
    private var cur: Stretcher?, dying: Stretcher?
    private var grains = [Grain](repeating: Grain(), count: 96), hits = [Grain](repeating: Grain(), count: 6)
    private var wait = 0.0, gate: Float = 1, gl: Float = 0, gr: Float = 0
    private var tone = SVF(), toneNow = 0.0, dice = Dice()
    let L = buf(Engine.block), R = buf(Engine.block)
    deinit { L.deallocate(); R.deallocate() }

    func run(_ n: Int, _ p: LayerParams, _ g: Params, take newTake: Take?, driftSpeed: Double, driftLevel: Double, driftPan: Double) {
        L.update(repeating: 0, count: n); R.update(repeating: 0, count: n)
        // Prise, découpage ou mode changés : hors étirement, on baisse d'abord le son pour ne pas claquer.
        let changed = newTake !== take || trim != (p.from, p.to) || p.mode != mode
        var closing = false
        if changed {
            if gate <= 0.001 || loop == nil || (mode == 0 && p.mode == 0 && newTake != nil) { swap(newTake, p) } else { closing = true }
        }
        guard let loop else { level = 0; gl = 0; gr = 0; return }
        let speed = p.freeze ? 0 : driftSpeed / max(1, p.stretch)
        switch mode {
        case 1: runGrains(n, loop, p, g, speed)
        case 2:
            let inc = pow(2, p.pitch / 12)
            for i in 0..<n {
                L[i] = loop.read(loop.l, pos); R[i] = loop.read(loop.r, pos)
                if !p.freeze { pos += inc; if pos >= Double(loop.n) { pos -= Double(loop.n) } }
            }
        default: runStretch(n, loop, p, g, speed)
        }
        place = pos / Double(loop.n)
        // Timbre : à gauche on assombrit, à droite on allège.
        toneNow += (p.tone - toneNow) * 0.2
        if toneNow < -0.02 { tone.set(18000 * pow(2, toneNow * 8), 1.2); tone.low(L, R, n) }
        else if toneNow > 0.02 { tone.set(20 * pow(2, toneNow * 8), 1.2); tone.high(L, R, n) }
        let v = p.mute ? 0 : p.level * p.level * 1.2 * driftLevel, a = (max(-1, min(1, p.pan + driftPan)) + 1) * Double.pi / 4
        let tl = Float(v * cos(a) * 1.414), tr = Float(v * sin(a) * 1.414), dl = (tl - gl) / Float(n), dr = (tr - gr) / Float(n)
        let dg: Float = closing ? -1 / 480 : 1 / 480
        var peak: Float = 0
        for i in 0..<n {
            gl += dl; gr += dr; gate = max(0, min(1, gate + dg))
            L[i] *= gl * gate; R[i] *= gr * gate
            peak = max(peak, abs(L[i]), abs(R[i]))
        }
        level = max(peak, level * 0.9)
    }

    private func swap(_ t: Take?, _ p: LayerParams) {
        let old = loop.map { pos / Double($0.n) } ?? 0, same = t === take
        if !same || trim != (p.from, p.to) { loop = t.flatMap { Loop($0, from: p.from, to: p.to) } }
        take = t; trim = (p.from, p.to)
        if mode != p.mode || loop == nil {
            for i in grains.indices { grains[i].on = false }
            for i in hits.indices { hits[i].on = false }
            cur = nil; dying = nil
        }
        mode = p.mode
        pos = same ? old * Double(loop?.n ?? 0) : 0
        cur?.pos = pos
    }

    private func runStretch(_ n: Int, _ loop: Loop, _ p: LayerParams, _ g: Params, _ speed: Double) {
        let size = Stretcher.size(p.window)
        if cur == nil { cur = Stretcher(size: size, pos: pos) }
        else if cur!.n != size, dying == nil { cur!.ending = true; dying = cur; cur = Stretcher(size: size, pos: pos) }
        let w = min(1, g.width)
        cur!.run(L, R, n, loop, p, speed: speed, tonic: g.tonic, scale: g.scale, width: w)
        if let d = dying { d.run(L, R, n, loop, p, speed: speed, tonic: g.tonic, scale: g.scale, width: w); if d.dead { dying = nil } }
        // Attaques : quand la lecture en croise une, elle passe telle quelle au-dessus de la nappe.
        let next = pos + Double(n) * speed
        if p.attack > 0.01, speed > 0 {
            for o in loop.onsets where Double(o.at) >= pos && Double(o.at) < next && o.force > 1 - p.attack {
                if let k = hits.firstIndex(where: { !$0.on }) {
                    let v = Float(p.attack * 1.2)
                    hits[k] = Grain(on: true, pos: Double(max(0, o.at - 240)), inc: pow(2, p.pitch / 12), age: 0, len: 12000, gl: v, gr: v)
                }
            }
            for k in hits.indices where hits[k].on { play(&hits[k], loop, n, pluck: true) }
        }
        pos = next.truncatingRemainder(dividingBy: Double(loop.n))
    }

    private func runGrains(_ n: Int, _ loop: Loop, _ p: LayerParams, _ g: Params, _ speed: Double) {
        let total = p.bars.reduce(0, +)
        let gain = Float(1.3 / max(1, p.density * p.grain * 0.5).squareRoot())
        wait -= Double(n)
        while wait < 0 {
            wait += SR / max(0.2, p.density) * (1 + dice.bi() * min(0.9, p.mess))
            guard total > 0.001, let k = grains.firstIndex(where: { !$0.on }) else { continue }
            var pick = dice.unit() * total, oct = 0.0
            for (i, w) in p.bars.enumerated() { pick -= w; if pick <= 0 { oct = LayerParams.octaves[i]; break } }
            let steps = Chords.steps(g.scale)
            if dice.unit() < p.chord { oct += Double(steps[Int(dice.next() % UInt64(steps.count))]) }
            let inc = pow(2, (p.pitch + oct + p.spread * dice.bi() * 0.6) / 12)
            var at = pos + dice.bi() * p.mess * p.mess * Double(loop.n) * 0.5 + dice.bi() * 400
            at = at.truncatingRemainder(dividingBy: Double(loop.n)); if at < 0 { at += Double(loop.n) }
            let pan = dice.bi() * min(1, g.width) * 0.8, a = (pan + 1) * Double.pi / 4
            grains[k] = Grain(on: true, pos: at, inc: inc, age: 0, len: max(96, Int(p.grain * SR * (1 + dice.bi() * p.mess * 0.5))),
                              gl: Float(cos(a) * 1.414) * gain, gr: Float(sin(a) * 1.414) * gain, delay: Int(dice.unit() * Double(n)))
        }
        for k in grains.indices where grains[k].on { play(&grains[k], loop, n, pluck: false) }
        pos = (pos + Double(n) * speed).truncatingRemainder(dividingBy: Double(loop.n))
    }

    private func play(_ g: inout Grain, _ loop: Loop, _ n: Int, pluck: Bool) { Layer.play(&g, loop, L, R, n, pluck: pluck) }

    static func play(_ g: inout Grain, _ loop: Loop, _ L: Buf, _ R: Buf, _ n: Int, pluck: Bool) {
        var i = g.delay; g.delay = 0
        while i < n {
            if g.age >= g.len { g.on = false; return }
            let x = Float(g.age) / Float(g.len)
            let e: Float = pluck ? min(1, x * 40) * (1 - x) * (1 - x) : 0.5 - 0.5 * cosf(2 * .pi * x)
            L[i] += loop.read(loop.l, g.pos) * e * g.gl; R[i] += loop.read(loop.r, g.pos) * e * g.gr
            g.pos += g.inc; g.age += 1; i += 1
        }
    }
}

/// Réverbe : huit lignes bouclées les unes dans les autres, avec gel.
final class Reverb {
    private static let sizes = [2039, 2531, 3001, 3527, 4049, 4603, 5167, 5779], pre = [241, 389, 557, 811]
    private let lines = sizes.map { _ in buf(8192) }, aps = (0..<8).map { _ in buf(1024) }
    private var w = 0, damp = [Float](repeating: 0, count: 8), phase = 0.0, frozen: Float = 0
    private var cut = SVF()
    deinit { lines.forEach { $0.deallocate() }; aps.forEach { $0.deallocate() } }

    func run(_ inL: Buf, _ inR: Buf, _ outL: Buf, _ outR: Buf, _ n: Int, time: Double, tone: Double, freeze: Bool) {
        cut.set(90, 1.4); cut.high(inL, inR, n)
        let g = Reverb.sizes.map { Float(pow(10, -3 * Double($0) / (time * SR))) }
        let d = Float(exp(-2 * Double.pi * (800 * pow(20, tone)) / SR))
        lines.withUnsafeBufferPointer { ln in aps.withUnsafeBufferPointer { ap in
            var o = [Float](repeating: 0, count: 8)
            o.withUnsafeMutableBufferPointer { o in
                for i in 0..<n {
                    frozen += ((freeze ? 1 : 0) - frozen) * 0.0005
                    var x = (inL[i] * (1 - frozen), inR[i] * (1 - frozen))
                    for k in 0..<4 {
                        let s = Reverb.pre[k], a = ap[k], b = ap[k + 4], r0 = a[(w - s) & 1023], r1 = b[(w - s - 17) & 1023]
                        let u = x.0 + 0.6 * r0, v = x.1 + 0.6 * r1
                        a[w & 1023] = u; b[w & 1023] = v; x = (r0 - 0.6 * u, r1 - 0.6 * v)
                    }
                    phase += 0.7 / SR; if phase > 1 { phase -= 1 }
                    let m = Float(sin(2 * Double.pi * phase)) * 9 * (1 - frozen)
                    var sum: Float = 0
                    for k in 0..<8 {
                        let q = k == 0 ? m : k == 5 ? -m : 0
                        let f = Float(Reverb.sizes[k]) + 10 + q, j = Int(f), t = f - Float(j)
                        let y = ln[k][(w - j) & 8191] * (1 - t) + ln[k][(w - j - 1) & 8191] * t
                        damp[k] = y + (damp[k] - y) * d
                        o[k] = damp[k] + (y - damp[k]) * frozen
                        sum += o[k]
                    }
                    sum *= 0.25
                    for k in 0..<8 {
                        let loss = g[k] + (1 - g[k]) * frozen
                        ln[k][w & 8191] = (o[k] - sum) * loss + (k & 1 == 0 ? x.0 : x.1) * 0.5
                    }
                    outL[i] += (o[0] + o[2] - o[4] + o[6]) * 0.6; outR[i] += (o[1] - o[3] + o[5] + o[7]) * 0.6
                    w &+= 1
                }
            }
        } }
    }
}

/// Toute la machine. `render` ne dépend de rien d'autre : le même code joue en direct et exporte.
final class Engine {
    static let block = 512
    private let lock = NSLock()
    private var nextParams = Params(), nextTakes = [Take?](repeating: nil, count: 3), nextPlaying = false
    var tape: RadioTape?

    // Lus par l'affichage.
    private(set) var peakL: Float = 0, peakR: Float = 0
    let layers = [Layer(), Layer(), Layer()]
    private let scope = buf(8192); private var scopeAt = 0

    private var fade: Float = 0, clock = 0.0, dice = Dice()
    private var dust = [Grain](repeating: Grain(), count: 24), dustWait = 0.0
    private let L = buf(block), R = buf(block), dL = buf(block), dR = buf(block), rL = buf(block), rR = buf(block), xL = buf(block), xR = buf(block)
    private let echoL = buf(131072), echoR = buf(131072); private var echoAt = 0, echoTime = 0.5 * SR, echoLP: (Float, Float) = (0, 0)
    private let reverb = Reverb()
    private var lp1 = SVF(), lp2 = SVF(), cut = 14.3, wide: Float = 1, vol: Float = 0, rad: Float = 0
    private let look = 256, holdL = buf(256), holdR = buf(256); private var holdAt = 0, squeeze: Float = 1
    deinit { for p in [scope, L, R, dL, dR, rL, rR, xL, xR, echoL, echoR, holdL, holdR] { p.deallocate() } }

    func set(_ p: Params) { lock.lock(); nextParams = p; lock.unlock() }
    func set(_ t: Take?, at i: Int) { lock.lock(); nextTakes[i] = t; lock.unlock() }
    func set(playing: Bool) { lock.lock(); nextPlaying = playing; lock.unlock() }

    /// Une valeur qui flâne entre −1 et 1, propre à chaque réglage.
    private func wander(_ seed: Int, _ rate: Double) -> Double {
        let t = clock * rate * (1 + 0.13 * Double(seed % 5)) + Double(seed) * 17.3, i = t.rounded(.down), f = t - i
        func h(_ k: Double) -> Double { let s = sin(k * 127.1 + Double(seed) * 311.7) * 43758.5453; return (s - s.rounded(.down)) * 2 - 1 }
        let e = f * f * (3 - 2 * f)
        return h(i) * (1 - e) + h(i + 1) * e
    }

    func render(_ outL: Buf, _ outR: Buf, _ n: Int) {
        lock.lock(); let p = nextParams, takes = nextTakes, playing = nextPlaying; lock.unlock()
        for b in [L, R, dL, dR, rL, rR] { b.update(repeating: 0, count: n) }
        clock += Double(n) / SR
        let dr = p.drift

        let awake = playing || fade > 0.0001
        if awake {
            for (i, l) in layers.enumerated() {
                let q = p.layers[i]
                l.run(n, q, p, take: takes[i], driftSpeed: pow(2, 1.6 * dr * wander(i, p.driftRate)),
                      driftLevel: pow(10, (wander(i + 10, p.driftRate) - 0.4) * 9 * dr / 20), driftPan: 0.6 * dr * wander(i + 20, p.driftRate))
                let sd = Float(q.delay), sr = Float(q.reverb)
                for k in 0..<n {
                    L[k] += l.L[k]; R[k] += l.R[k]
                    dL[k] += l.L[k] * sd; dR[k] += l.R[k] * sd; rL[k] += l.L[k] * sr; rR[k] += l.R[k] * sr
                }
            }
            sprinkle(n, p)
            let df: Float = playing ? 1 / 9600 : -1 / 19200
            for k in 0..<n {
                fade = max(0, min(1, fade + df))
                L[k] *= fade; R[k] *= fade; dL[k] *= fade; dR[k] *= fade; rL[k] *= fade; rR[k] *= fade
            }
        } else { for l in layers { l.level = 0 } }

        // La radio telle quelle, si on veut l'entendre sous la nappe.
        xL.update(repeating: 0, count: n); xR.update(repeating: 0, count: n)
        tape?.pull(xL, xR, n)
        let rt = Float(p.radio * p.radio), rs = Float(p.radioReverb)
        for k in 0..<n { rad += (rt - rad) * 0.001; xL[k] *= rad; xR[k] *= rad; rL[k] += xL[k] * rs; rR[k] += xR[k] * rs }

        echo(n, p)
        reverb.run(rL, rR, L, R, n, time: p.revTime, tone: p.revTone, freeze: p.revFreeze)

        // Passe-bas à quatre pôles, qui flâne avec la dérive.
        cut += (log2(max(40, p.cutoff)) + (p.cutoff < 19000 ? 1.5 * dr * wander(40, p.driftRate) : 0) - cut) * 0.15
        if cut < 14.2 {
            let hz = pow(2, cut)
            lp1.set(hz, 1.85); lp2.set(hz, 0.77 * (1 - p.reso) + 0.06); lp1.low(L, R, n); lp2.low(L, R, n)
        }
        let v = Float(p.volume * p.volume * 1.4), wt = Float(p.width)
        var a: Float = 0, b: Float = 0
        for k in 0..<n {
            wide += (wt - wide) * 0.001; vol += (v - vol) * 0.001
            let m = (L[k] + R[k]) * 0.5, s = (L[k] - R[k]) * 0.5 * wide
            var x = (m + s + xL[k]) * vol, y = (m - s + xR[k]) * vol
            if !x.isFinite || !y.isFinite { x = 0; y = 0 }
            // Limiteur : il regarde 5 ms devant lui.
            let want = min(1, 0.88 / max(abs(x), abs(y), 1e-6))
            squeeze += (want - squeeze) * (want < squeeze ? 0.03 : 0.00006)
            let ox = holdL[holdAt] * squeeze, oy = holdR[holdAt] * squeeze
            holdL[holdAt] = x; holdR[holdAt] = y; holdAt = (holdAt + 1) % look
            outL[k] = max(-0.97, min(0.97, ox)); outR[k] = max(-0.97, min(0.97, oy))
            a = max(a, abs(outL[k])); b = max(b, abs(outR[k]))
            scope[scopeAt & 8191] = (outL[k] + outR[k]) * 0.5; scopeAt &+= 1
        }
        peakL = max(a, peakL * 0.93); peakR = max(b, peakR * 0.93)
    }

    /// Les derniers échantillons joués, pour dessiner le spectre.
    func recent(_ n: Int, into d: Buf) { let e = scopeAt; for i in 0..<n { d[i] = scope[(e - n + i) & 8191] } }

    /// Les poussières : de petits éclats tirés des prises, accordés, jetés dans l'écho et la réverbe.
    private func sprinkle(_ n: Int, _ p: Params) {
        xL.update(repeating: 0, count: n); xR.update(repeating: 0, count: n)
        if p.dustLevel > 0.001 {
            dustWait -= Double(n)
            while dustWait < 0 {
                dustWait += SR / p.dustRate * -log(max(1e-4, dice.unit()))
                let full = layers.indices.filter { layers[$0].loop != nil }
                guard !full.isEmpty, let k = dust.firstIndex(where: { !$0.on }) else { continue }
                let s = full[Int(dice.next() % UInt64(full.count))], loop = layers[s].loop!, steps = Chords.steps(p.scale)
                let semis = Double(steps[Int(dice.next() % UInt64(steps.count))]) + 12 * (p.dustPitch + (dice.unit() < 0.3 ? 1 : 0))
                let a = (dice.bi() * 0.9 + 1) * Double.pi / 4, v = p.dustLevel * p.dustLevel * (0.4 + dice.unit())
                dust[k] = Grain(on: true, pos: dice.unit() * Double(loop.n - 1), inc: pow(2, semis / 12), age: 0,
                                len: max(200, Int(p.dustSize * SR * (0.5 + dice.unit()))), gl: Float(v * cos(a) * 1.6), gr: Float(v * sin(a) * 1.6), delay: Int(dice.unit() * Double(n)), src: s)
            }
        }
        for k in dust.indices where dust[k].on {
            guard let loop = layers[dust[k].src].loop else { dust[k].on = false; continue }
            dust[k].pos = dust[k].pos.truncatingRemainder(dividingBy: Double(loop.n))
            Layer.play(&dust[k], loop, xL, xR, n, pluck: true)
        }
        for k in 0..<n { L[k] += xL[k] * 0.6; R[k] += xR[k] * 0.6; dL[k] += xL[k] * 0.5; dR[k] += xR[k] * 0.5; rL[k] += xL[k] * 0.7; rR[k] += xR[k] * 0.7 }
    }

    /// Écho croisé : ce qui part à gauche revient à droite.
    private func echo(_ n: Int, _ p: Params) {
        let fb = Float(min(0.95, p.delayBack)), target = p.delayTime * SR
        for k in 0..<n {
            echoTime += (target - echoTime) * 0.0002          // le temps glisse, comme sur une bande
            let i = Int(echoTime), f = Float(echoTime - Double(i)), a = echoAt
            let l = echoL[(a - i) & 131071] * (1 - f) + echoL[(a - i - 1) & 131071] * f
            let r = echoR[(a - i) & 131071] * (1 - f) + echoR[(a - i - 1) & 131071] * f
            echoLP.0 += (l - echoLP.0) * 0.45; echoLP.1 += (r - echoLP.1) * 0.45
            echoL[a & 131071] = dL[k] + echoLP.1 * fb; echoR[a & 131071] = dR[k] + echoLP.0 * fb
            L[k] += echoLP.0; R[k] += echoLP.1
            rL[k] += echoLP.0 * 0.25; rR[k] += echoLP.1 * 0.25
            echoAt &+= 1
        }
    }
}
