import Accelerate
import Foundation

typealias Buf = UnsafeMutablePointer<Float>
func buf(_ n: Int) -> Buf { let p = Buf.allocate(capacity: n); p.initialize(repeating: 0, count: n); return p }

struct Dice {
    var s: UInt64
    init(_ seed: UInt64 = .random(in: 1 ... .max)) { s = seed | 1 }
    mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }
    mutating func unit() -> Double { Double(next() >> 11) / 9007199254740992 }
    mutating func bi() -> Double { unit() * 2 - 1 }
}

/// La partie choisie d'une prise, recollée en boucle sans couture, et ses attaques.
final class Loop {
    let n: Int, l: Buf, r: Buf
    private(set) var onsets: [(at: Int, force: Double)] = []

    init?(_ t: Take, from: Double, to: Double) {
        let a = Int(max(0, min(from, 1)) * Double(t.l.count)), b = Int(max(0, min(to, 1)) * Double(t.l.count))
        let len = b - a
        guard len > 1200 else { return nil }
        let x = min(2400, len / 4)
        n = len - x; l = buf(len - x); r = buf(len - x)
        for (src, dst) in [(t.l, l), (t.r, r)] {
            src.withUnsafeBufferPointer { s in
                dst.update(from: s.baseAddress! + a, count: n)
                for i in 0..<x {       // la fin se fond dans le début
                    let f = Float(i) / Float(x)
                    dst[i] = s[a + i] * f.squareRoot() + s[a + n + i] * (1 - f).squareRoot()
                }
            }
        }
        var slow = 1e-5, last = -9999
        for k in 0..<(n / 256) {
            var e = 1e-9
            for i in (k * 256)..<(k * 256 + 256) { e += Double(l[i] * l[i] + r[i] * r[i]) }
            e /= 512
            let db = 10 * log10(e / slow)
            if db > 5, e > 1e-5, k - last > 12 { onsets.append((k * 256, min(1, db / 18))); last = k }
            slow = slow * 0.93 + e * 0.07
        }
    }
    deinit { l.deallocate(); r.deallocate() }

    /// Lecture entre deux échantillons (Hermite), en boucle.
    @inline(__always) func read(_ b: Buf, _ x: Double) -> Float {
        var i = Int(x); let f = Float(x - Double(i))
        i %= n
        let p0 = b[i == 0 ? n - 1 : i - 1], p1 = b[i], p2 = b[(i + 1) % n], p3 = b[(i + 2) % n]
        let c1 = 0.5 * (p2 - p0), c2 = p0 - 2.5 * p1 + 2 * p2 - 0.5 * p3, c3 = 0.5 * (p3 - p0) + 1.5 * (p1 - p2)
        return ((c3 * f + c2) * f + c1) * f + p1
    }
}

/// L'étirement à la PaulStretch : de très grandes fenêtres dont on garde le spectre
/// et dont on tire les phases au sort. Réécrit d'après le principe, sans son code.
final class Stretcher {
    let n: Int, h: Int
    var pos: Double
    private(set) var dead = false
    var ending = false
    private let half: Int, log2n: vDSP_Length, setup: FFTSetup
    private let ana: Buf, syn: Buf, re: Buf, im: Buf, pL: Buf, pR: Buf, q: Buf, mask: Buf
    private let tailL: Buf, tailR: Buf, outL: Buf, outR: Buf
    private var at: Int
    private var maskKey: [Int] = []
    private var dice = Dice()
    private static let wave: [Float] = (0..<5120).map { Float(sin(2 * Double.pi * Double($0) / 4096)) }

    static func size(_ seconds: Double) -> Int { 1 << max(11, min(17, Int(log2(seconds * SR).rounded()))) }

    init(size: Int, pos: Double) {
        n = size; h = size / 2; half = size / 2; self.pos = pos; at = h
        log2n = vDSP_Length(size.trailingZeroBitCount)
        setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        ana = buf(n); syn = buf(n); re = buf(n); im = buf(n); pL = buf(half); pR = buf(half); q = buf(half); mask = buf(half)
        tailL = buf(h); tailR = buf(h); outL = buf(h); outR = buf(h)
        for i in 0..<n {
            let x = (Double(i) + 0.5) / Double(n)
            ana[i] = Float(0.5 - 0.5 * cos(2 * Double.pi * x))
            syn[i] = Float(sin(Double.pi * x))      // sin² + cos² = 1 : niveau constant avec des phases au hasard
        }
    }
    deinit {
        vDSP_destroy_fftsetup(setup)
        for p in [ana, syn, re, im, pL, pR, q, mask, tailL, tailR, outL, outR] { p.deallocate() }
    }

    /// Ajoute `count` échantillons. `speed` : part de la vitesse réelle.
    func run(_ L: Buf, _ R: Buf, _ count: Int, _ loop: Loop, _ p: LayerParams, speed: Double, tonic: Int, scale: Int, width: Double) {
        var i = 0
        while i < count && !dead {
            if at == h {
                if ending {
                    outL.update(from: tailL, count: h); outR.update(from: tailR, count: h)
                    tailL.update(repeating: 0, count: h); tailR.update(repeating: 0, count: h)
                } else { frame(loop, p, tonic, scale, width); pos = (pos + Double(h) * speed).truncatingRemainder(dividingBy: Double(loop.n)) }
                at = 0
            }
            let m = min(count - i, h - at)
            for k in 0..<m { L[i + k] += outL[at + k]; R[i + k] += outR[at + k] }
            i += m; at += m
            if ending && at == h { dead = true }
        }
    }

    private func frame(_ loop: Loop, _ p: LayerParams, _ tonic: Int, _ scale: Int, _ width: Double) {
        var j = Int(pos) % loop.n
        for i in 0..<n { re[i] = loop.l[j] * ana[i]; im[i] = loop.r[j] * ana[i]; j += 1; if j == loop.n { j = 0 } }
        var z = DSPSplitComplex(realp: re, imagp: im)
        vDSP_fft_zip(setup, &z, 1, log2n, FFTDirection(FFT_FORWARD))
        // Gauche et droite sortent d'une seule transformée.
        pL[0] = 0; pR[0] = 0
        var before: Float = 1e-12
        for k in 1..<half {
            let a = re[k], b = im[k], c = re[n - k], d = im[n - k]
            pL[k] = 0.25 * ((a + c) * (a + c) + (b - d) * (b - d))
            pR[k] = 0.25 * ((b + d) * (b + d) + (c - a) * (c - a))
            before += pL[k] + pR[k]
        }
        if p.chord > 0.001 { tune(p.chord, tonic, scale) }
        var after: Float = 1e-12
        for P in [pL, pR] {
            shape(P, p)
            if p.chord > 0.001 { vDSP_vmul(P, 1, mask, 1, P, 1, vDSP_Length(half)) }
            var s: Float = 0; vDSP_sve(P, 1, &s, vDSP_Length(half)); after += s
        }
        // L'énergie de départ est rendue, puis la compression rapproche d'un niveau fixe.
        var gain = min(6, (before / after).squareRoot())
        let rms = (2 * before / Float(n) / Float(n) / 0.375 / 2).squareRoot()
        if rms > 1e-5 { gain *= min(12, pow(0.126 / rms, Float(p.body))) }
        gain *= 2 / Float(n) / 0.375.squareRootF
        let w = width * 0.5
        synth(pL, outL, tailL, gain, p.shift + p.beat / 2, 0, seed: dice.s)
        synth(pR, outR, tailR, gain, p.shift - p.beat / 2, w, seed: dice.s)
        _ = dice.next()
    }

    /// Spectre signal → phases tirées au sort → son. La même graine à gauche et à droite garde l'image stéréo ;
    /// `apart` écarte les phases, donc élargit.
    private func synth(_ P: Buf, _ out: Buf, _ tail: Buf, _ gain: Float, _ hz: Double, _ apart: Double, seed: UInt64) {
        var common = Dice(seed), own = Dice(seed ^ 0x9E37_79B9_7F4A_7C15)
        let low = hz < 0 ? Int(-hz * Double(n) / SR) + 1 : 0
        re.update(repeating: 0, count: n); im.update(repeating: 0, count: n)
        Stretcher.wave.withUnsafeBufferPointer { wave in
            for k in 1..<half {
                let a = common.next() >> 20
                let m = k <= low ? 0 : P[k].squareRoot()
                var t = Int(a & 4095)
                if apart > 0 { t = (t + Int(own.bi() * apart * 2048) + 4096) & 4095 }
                im[k] = m * wave[t]; re[k] = m * wave[t + 1024]
            }
        }
        var z = DSPSplitComplex(realp: re, imagp: im)
        vDSP_fft_zip(setup, &z, 1, log2n, FFTDirection(FFT_INVERSE))
        if abs(hz) > 0.0001 {          // signal analytique : on décale toutes les fréquences d'un nombre fixe de hertz
            let da = 2 * Double.pi * hz / SR, cr = cos(da), ci = sin(da)
            var x = 1.0, y = 0.0
            for i in 0..<n { re[i] = re[i] * Float(x) - im[i] * Float(y); let nx = x * cr - y * ci; y = x * ci + y * cr; x = nx }
        }
        for i in 0..<h {
            out[i] = tail[i] + re[i] * syn[i] * gain
            tail[i] = re[i + h] * syn[i + h] * gain
        }
    }

    private func shape(_ P: Buf, _ p: LayerParams) {
        // Hauteur et tirettes : chaque octave est une copie du spectre, dilatée.
        let bars = p.bars, plain = abs(p.pitch) < 0.001 && bars.enumerated().allSatisfy { $0 == 2 ? $1 == 1 : $1 < 0.001 }
        if !plain {
            q.update(repeating: 0, count: half)
            for (i, w) in bars.enumerated() where w > 0.001 {
                let r = pow(2, (p.pitch + LayerParams.octaves[i]) / 12), g = Float(w * w)
                if r <= 1 {
                    for k in 1..<half { q[Int(Double(k) * r)] += P[k] * g }
                } else {
                    let inv = 1 / r, gi = g * Float(inv)
                    for k in 1..<half {
                        let x = Double(k) * inv, i = Int(x), f = Float(x - Double(i))
                        q[k] += (P[i] * (1 - f) + (i + 1 < half ? P[i + 1] : 0) * f) * gi
                    }
                }
            }
            q[0] = 0
            P.update(from: q, count: half)
        }
        if p.spread > 0.001 {
            let s = p.spread * p.spread * 0.4
            blur(P, P) { 1 + $0 * s }
        }
        if abs(p.tonal) > 0.01 {
            blur(P, q) { 6 + $0 * 0.04 }
            let t = Float(p.tonal)
            for k in 0..<half {
                if t > 0 { P[k] = max(0, P[k] - q[k] * 1.6 * t) }
                else { P[k] += (min(P[k], q[k]) - P[k]) * -t }
            }
        }
    }

    /// Flou dont la largeur grandit avec la fréquence, à l'aller puis au retour.
    private func blur(_ src: Buf, _ dst: Buf, _ width: (Double) -> Double) {
        var s: Float = 0, a: Float = 0
        for k in 0..<half { if k & 15 == 0 { a = Float(exp(-1 / width(Double(k)))) }; s = a * s + (1 - a) * src[k]; dst[k] = s }
        s = 0
        for k in stride(from: half - 1, through: 0, by: -1) { if k & 15 == 15 { a = Float(exp(-1 / width(Double(k)))) }; s = a * s + (1 - a) * dst[k]; dst[k] = s }
    }

    /// Le peigne de l'accord : ne laisse passer que ses notes, à toutes les octaves.
    private func tune(_ force: Double, _ tonic: Int, _ scale: Int) {
        let key = [Int(force * 1000), tonic, scale]
        if key == maskKey { return }
        maskKey = key
        let steps = Chords.steps(scale)
        mask[0] = 0
        for k in 1..<half {
            let f = Double(k) * SR / Double(n), note = 69 + 12 * log2(f / 440) - Double(tonic)
            var d = 12.0
            for s in steps { let x = abs((note - Double(s)).remainder(dividingBy: 12)); d = min(d, x) }
            let wide = max(0.22, 12 * log2(1 + SR / Double(n) / f) * 0.6)
            let g = (f < 40 ? f / 40 : 1) * exp(-d * d / (2 * wide * wide))
            let amp = pow(1 - force, 1.5) + force * g
            mask[k] = Float(amp * amp)
        }
    }
}

private extension Double { var squareRootF: Float { Float(self.squareRoot()) } }
