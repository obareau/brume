import Accelerate
import AppKit

/// La brume : le vrai spectre du son qui sort, en trame 1 bit. Grave en bas, aigu en haut.
final class Fog {
    static let cols = 420, rows = 56
    private let n = 4096, setup = vDSP_create_fftsetup(12, FFTRadix(kFFTRadix2))!
    private let re = buf(4096), im = buf(4096), win = buf(4096), raw = buf(4096)
    private var cells = [UInt8](repeating: 0, count: cols * rows), smooth = [Float](repeating: 0, count: rows), head = 0, top: Float = 0
    private static let bayer: [Double] = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
    private var pixels = [UInt8](repeating: 0, count: cols * rows * 4)
    init() { vDSP_hann_window(win, 4096, Int32(vDSP_HANN_NORM)) }
    deinit { vDSP_destroy_fftsetup(setup); for p in [re, im, win, raw] { p.deallocate() } }

    func step(_ e: Engine) {
        e.recent(n, into: raw)
        for i in 0..<n { re[i] = raw[i] * win[i]; im[i] = 0 }
        var z = DSPSplitComplex(realp: re, imagp: im); vDSP_fft_zip(setup, &z, 1, 12, FFTDirection(FFT_FORWARD))
        var loud: Float = 0          // l'échelle suit doucement le plus fort : une pluie lointaine se voit aussi
        for y in 0..<Fog.rows {
            let lo = 45 * pow(300, Double(y) / Double(Fog.rows)) / SR * Double(n), hi = 45 * pow(300, Double(y + 1) / Double(Fog.rows)) / SR * Double(n)
            var p: Float = 0
            for k in Int(lo.rounded())...max(Int(lo.rounded()), Int(hi)) { p = max(p, re[k] * re[k] + im[k] * im[k]) }
            let db = 10 * log10(p + 1e-9) + Float(y) * 0.28              // on relève un peu l'aigu, plus faible par nature
            loud = max(loud, db)
            smooth[y] += (max(0, min(1, (db - top + 52) / 54)) - smooth[y]) * 0.5
            let v = Double(smooth[y]), x = head
            var h = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263); h = (h ^ (h >> 13)) &* 1_274_126_177
            let th = 0.55 * (Fog.bayer[(y & 3) * 4 + (x & 3)] + 0.5) / 16 + 0.45 * Double((h ^ (h >> 16)) & 0xFFFF) / 65535
            cells[(Fog.rows - 1 - y) * Fog.cols + x % Fog.cols] = pow(v, 2.2) * 1.1 > th ? (v > 0.88 ? 2 : 1) : 0
        }
        top = max(6, loud > top ? top + (loud - top) * 0.3 : top - 0.12)
        head += 1
    }
    func draw(_ r: CGRect) {
        for y in 0..<Fog.rows { for x in 0..<Fog.cols {
            let c = cells[y * Fog.cols + (head + x) % Fog.cols], i = (y * Fog.cols + x) * 4
            let v: (UInt8, UInt8, UInt8) = c == 0 ? (10, 10, 10) : c == 1 ? (232, 228, 220) : (249, 115, 22)
            pixels[i] = v.0; pixels[i + 1] = v.1; pixels[i + 2] = v.2; pixels[i + 3] = 255
        } }
        guard let ctx = NSGraphicsContext.current?.cgContext, let d = CGDataProvider(data: Data(pixels) as CFData),
              let img = CGImage(width: Fog.cols, height: Fog.rows, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: Fog.cols * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: d, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return }
        ctx.saveGState(); ctx.interpolationQuality = .none; ctx.translateBy(x: 0, y: r.height); ctx.scaleBy(x: 1, y: -1); ctx.draw(img, in: r); ctx.restoreGState()
        for (hz, s) in [(100.0, "100"), (1000, "1 k"), (10000, "10 k")] {
            let y = r.height * CGFloat(1 - log(hz / 45) / log(300)), t = Ink.text(s, 8, Ink.paper, bold: true)
            Draw.fill(Ink.black, CGRect(x: 0, y: y - 6, width: t.size().width + 8, height: 12)); t.draw(at: CGPoint(x: 4, y: y - 5))
        }
    }
}
