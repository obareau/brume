// Icône Brume — pylône et nappes en trame (charte Robōtariis).
// Rendu en basse résolution (128×128) puis agrandi au plus proche (×8),
// Usage : swift make_icon.swift sortie.png
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let N = 128, scale = 8, S = N * scale
let bayer: [[Double]] = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]

func noise(_ x: Int, _ y: Int) -> Double {
    var h = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263)
    h = (h ^ (h >> 13)) &* 1_274_126_177
    return Double((h ^ (h >> 16)) & 0xFFFF) / 65535.0
}

func threshold(_ x: Int, _ y: Int) -> Double {
    0.55 * (bayer[y % 4][x % 4] + 0.5) / 16 + 0.45 * noise(x, y)
}

typealias RGB = (Double, Double, Double)
let bg: RGB = (0x0A / 255.0, 0x0A / 255.0, 0x0A / 255.0)
let ink: RGB = (0xF2 / 255.0, 0xF2 / 255.0, 0xF2 / 255.0)
let orange: RGB = (0xF9 / 255.0, 0x73 / 255.0, 0x16 / 255.0)

var low = [RGB?](repeating: nil, count: N * N)  // nil = transparent (hors squircle)
let c = Double(N) / 2

// Un pylône radio dont l'onde se défait en brume.
for y in 0..<N {
    for x in 0..<N {
        let px = (Double(x) + 0.5 - c) / (c * 0.80)
        let py = (Double(y) + 0.5 - c) / (c * 0.80)
        if pow(abs(px), 5) + pow(abs(py), 5) > 1 { continue }
        var col = bg
        // Halo orange en bas, dithéré
        let glow = max(0, (py - 0.1)) * 0.35
        if glow > threshold(x, y) { col = (bg.0 + orange.0 * 0.45, bg.1 + orange.1 * 0.45, bg.2 + orange.2 * 0.45) }
        // Nappes de brume : trois ondes dont le bas se dissout
        for k in 0..<3 {
            let top = 0.16 + Double(k) * 0.27 + 0.055 * sin(px * 5.2 + Double(k) * 2.1)
            let d = py - top
            if d > 0 && d < 0.24 && (1 - d / 0.24) * (1.12 - abs(px) * 0.45) > threshold(x, y) { col = k == 1 ? orange : ink }
        }
        // Pylône et balise
        let h = (py + 0.62) / 0.80
        if h > 0 && h < 1 {
            let w = 0.03 + 0.17 * h, edge = abs(abs(px) - w) < 0.022
            let brace = abs((h * 5).truncatingRemainder(dividingBy: 1) - (px / w + 1) / 2) < 0.10 && abs(px) < w
            if edge || brace { col = ink }
        }
        let r = (px * px + (py + 0.66) * (py + 0.66)).squareRoot()
        if r < 0.075 { col = orange } else if r < 0.34 && (1 - r / 0.34) * 0.6 > threshold(x, y) { col = orange }
        low[y * N + x] = col
    }
}
// Agrandissement au plus proche
var pixels = [UInt8](repeating: 0, count: S * S * 4)
for y in 0..<S {
    for x in 0..<S {
        guard let p = low[(y / scale) * N + (x / scale)] else { continue }
        let i = (y * S + x) * 4
        pixels[i] = UInt8(min(255, p.0 * 255))
        pixels[i + 1] = UInt8(min(255, p.1 * 255))
        pixels[i + 2] = UInt8(min(255, p.2 * 255))
        pixels[i + 3] = 255
    }
}

let ctx = CGContext(data: &pixels, width: S, height: S, bitsPerComponent: 8, bytesPerRow: S * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let image = ctx.makeImage()!
let out = URL(fileURLWithPath: CommandLine.arguments[1])
let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, image, nil)
CGImageDestinationFinalize(dest)
print("icône : \(out.path)")
