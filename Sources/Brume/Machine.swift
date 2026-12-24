import SwiftUI

/// Touche épaisse, qui s'enfonce ; orange quand elle est active.
struct KeyCap: ButtonStyle {
    var lit = false, wide: CGFloat? = nil, tall: CGFloat = 24
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration c: Configuration) -> some View {
        let down = lit || c.isPressed
        return c.label.font(Theme.mono(10, .bold)).lineLimit(1).padding(.horizontal, 8).frame(width: wide, height: tall)
            .foregroundColor(lit ? Theme.bg : Theme.ink).background(lit ? Theme.accent : Theme.cap)
            .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(down ? 0 : 0.16)).frame(height: 1) }
            .clipShape(RoundedRectangle(cornerRadius: 4)).offset(y: down ? 2 : 0)
            .background { RoundedRectangle(cornerRadius: 4).fill(lit ? Color(hex: 0x7A380B) : Color(hex: 0x3A3735)).offset(y: 3) }
            .opacity(enabled ? 1 : 0.4).padding(.bottom, 3).contentShape(Rectangle())
    }
}

/// Une touche qui ouvre une liste.
struct PopKey: View {
    let title: String
    var lit = false, wide: CGFloat? = nil
    var help = ""
    let items: () -> [(String, Bool, () -> Void)]
    @Local private var open = false
    var body: some View {
        Button { open.toggle() } label: { HStack(spacing: 5) { Text(title); Text("▾").foregroundColor(lit ? Theme.bg : Theme.accent) } }
            .buttonStyle(KeyCap(lit: lit, wide: wide)).help(help)
            .popover(isPresented: $open, arrowEdge: .bottom) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(items().enumerated()), id: \.offset) { _, it in
                            Button { open = false; it.2() } label: {
                                HStack { Text(it.1 ? "●" : " ").foregroundColor(Theme.accent); Text(it.0).foregroundColor(Theme.ink); Spacer(minLength: 12) }
                                    .font(Theme.mono(11)).padding(.horizontal, 10).padding(.vertical, 5).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }.padding(.vertical, 6)
                }.frame(minWidth: 200, maxHeight: 420).background(Theme.plate)
            }
    }
}

/// Potard : glisser vers le haut ou le bas ; ⇧ pour régler fin ; double-clic pour revenir.
struct Knob: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var log = false
    let normal: Double
    let text: (Double) -> String
    let help: String
    var active = true
    @Local private var start: Double? = nil

    private func place(_ v: Double) -> Double {
        let x = log ? Foundation.log(v / range.lowerBound) / Foundation.log(range.upperBound / range.lowerBound) : (v - range.lowerBound) / (range.upperBound - range.lowerBound)
        return min(1, max(0, x))
    }
    private func at(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return log ? range.lowerBound * pow(range.upperBound / range.lowerBound, t) : range.lowerBound + (range.upperBound - range.lowerBound) * t
    }
    var body: some View {
        let p = place(value), zero = range.lowerBound < 0 ? place(0) : 0
        VStack(spacing: 1) {
            ZStack {
                Ticks(value: p, zero: zero).equatable()
                Circle().fill(Color.black).frame(width: 29, height: 29).offset(y: 2)
                Circle().fill(LinearGradient(colors: [Color(hex: 0x4A4643), Color(hex: 0x1D1B1A)], startPoint: .top, endPoint: .bottom))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 1)).frame(width: 28, height: 28)
                Capsule().fill(Theme.paper).frame(width: 2.5, height: 10).offset(y: -7.5).rotationEffect(.degrees(-135 + 270 * p))
            }.frame(width: 44, height: 42)
            Text(label.uppercased()).font(Theme.mono(8, .bold)).foregroundColor(Theme.muted).lineLimit(1).fixedSize()
            Text(text(value)).font(Theme.mono(9, .bold)).foregroundColor(Theme.ink).lineLimit(1).fixedSize()
        }
        .frame(width: 57).opacity(active ? 1 : 0.28).contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 1)
            .onChanged { v in
                if start == nil { start = p }
                let fine = NSEvent.modifierFlags.contains(.shift) ? 900.0 : 160.0
                value = at((start ?? p) + (v.translation.width - v.translation.height) / fine)
            }.onEnded { _ in start = nil })
        .simultaneousGesture(TapGesture(count: 2).onEnded { value = normal })
        .allowsHitTesting(active).help(help)
        .accessibilityElement().accessibilityLabel(label).accessibilityValue(text(value))
        .accessibilityAdjustableAction { value = at(p + ($0 == .increment ? 0.05 : -0.05)) }
    }
    private struct Ticks: View, Equatable {
        let value: Double, zero: Double
        var body: some View {
            Canvas { ctx, s in
                let c = CGPoint(x: s.width / 2, y: s.height / 2)
                for k in 0...16 {
                    let f = Double(k) / 16, a = (-225 + 270 * f) * Double.pi / 180, r = k % 4 == 0 ? 20.5 : 19.5
                    var p = Path(); p.move(to: CGPoint(x: c.x + 17 * cos(a), y: c.y + 17 * sin(a))); p.addLine(to: CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a)))
                    let on = abs(value - zero) > 0.004 && f >= min(value, zero) - 0.001 && f <= max(value, zero) + 0.001
                    ctx.stroke(p, with: .color(on ? Theme.accent : Theme.dim), lineWidth: 1.5)
                }
            }
        }
    }
}

struct Plate<C: View>: View {
    var title = ""
    @ViewBuilder let content: () -> C
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !title.isEmpty { Text(Theme.spaced(title)).font(Theme.mono(8, .bold)).foregroundColor(Theme.accent) }
            content()
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 5).fill(Theme.plate)).overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.line))
    }
}

/// Les dessins qui suivent le son.
enum Draw {
    static func fill(_ c: NSColor, _ r: CGRect) { c.setFill(); r.fill(using: .sourceOver) }
    static func line(_ c: NSColor, _ a: CGPoint, _ b: CGPoint, _ w: CGFloat = 1) { let p = NSBezierPath(); p.move(to: a); p.line(to: b); p.lineWidth = w; c.setStroke(); p.stroke() }

    static func needle(_ r: CGRect, _ level: Float, _ name: String) {
        let db = 20 * log10(max(1e-4, Double(level))), place = { (d: Double) in pow(max(0, min(1, (d + 60) / 60)), 1.6) }
        fill(Ink.paper, r)
        let c = CGPoint(x: r.midX, y: r.height * 1.2), R = r.height * 0.98
        func at(_ x: Double, _ rr: CGFloat) -> CGPoint { let a = (x * 2 - 1) * 0.72; return CGPoint(x: c.x + rr * CGFloat(sin(a)), y: c.y - rr * CGFloat(cos(a))) }
        for d in [-60.0, -30, -20, -12, -6, -3, 0] { line(d >= -3 ? Ink.orange : Ink.black, at(place(d), R), at(place(d), R + 5), d >= -3 ? 2.5 : 1.2) }
        line(Ink.black, c, at(place(db), R), 1.6)
        fill(Ink.black, CGRect(x: 0, y: r.height - 12, width: r.width, height: 12))
        Ink.text(name, 8, Ink.paper, bold: true).draw(at: CGPoint(x: 5, y: r.height - 11))
        let t = Ink.text(db <= -59 ? "-∞" : "\(Int(db.rounded())) dB", 8, db > -3 ? Ink.orange : Ink.c(0x9A9590)); t.draw(at: CGPoint(x: r.width - t.size().width - 5, y: r.height - 11))
    }

    /// Le fond du cadran, qui bouge : lueur de la lampe et aiguille.
    static func lamp(_ r: CGRect, needle: Double, glow: Double) {
        fill(Ink.c(0x140C06), r)
        let nx = r.width * needle, c = CGPoint(x: nx, y: r.height)
        NSGradient(colors: [Ink.c(0xF97316, 0.06 + 0.30 * glow), Ink.c(0xF97316, 0.0)])?.draw(fromCenter: c, radius: 0, toCenter: c, radius: r.width * 0.5, options: [])
        fill(Ink.c(0xF97316, 0.25), CGRect(x: nx - 3, y: 0, width: 6, height: r.height)); fill(Ink.orange, CGRect(x: nx - 1, y: 0, width: 2, height: r.height))
    }
    /// Le verre : graduations et noms, dessinés seulement quand la liste change.
    static func glass(_ r: CGRect, _ stations: [Station], current: Int?, note: String, stars: Set<String>) {
        for k in 0...120 { let x = r.width * CGFloat(k) / 120; line(Ink.c(0xE8E4DC, k % 10 == 0 ? 0.7 : 0.28), CGPoint(x: x, y: 0), CGPoint(x: x, y: k % 10 == 0 ? 9 : 5)) }
        if stations.isEmpty { let t = Ink.text(note, 11, Ink.c(0xE8E4DC, 0.8)); t.draw(at: CGPoint(x: r.midX - t.size().width / 2, y: r.midY - 7)); return }
        // Sur une page entière de SomaFM, le préfixe ne sert à rien.
        let soma = stations.allSatisfy { $0.name.hasPrefix("SomaFM ") }
        for (i, s) in stations.enumerated() {
            let b = label(i, stations.count, r.size), on = i == current
            line(on ? Ink.orange : Ink.c(0xE8E4DC, 0.22), CGPoint(x: b.minX, y: 9), CGPoint(x: b.minX, y: b.maxY - 4))
            var name = (stars.contains(s.id) ? "★" : "") + (soma ? String(s.name.dropFirst(7)) : s.name), t = Ink.text(name, 10, on ? Ink.orange : Ink.c(0xE8E4DC, 0.88), bold: on)
            while t.size().width > b.width - 9, name.count > 1 { name.removeLast(); t = Ink.text(name, 10, on ? Ink.orange : Ink.c(0xE8E4DC, 0.88), bold: on) }
            t.draw(at: CGPoint(x: b.minX + 4, y: b.minY + 2))
        }
    }

    /// La place d'une station sur le verre, et la case de son nom, sur quatre rangées.
    static func spot(_ i: Int, _ n: Int) -> Double { 0.008 + 0.90 * Double(i) / Double(max(1, n - 1)) }
    static func label(_ i: Int, _ n: Int, _ s: CGSize) -> CGRect {
        let x = s.width * spot(i, n), h = (s.height - 12) / 4
        return CGRect(x: x, y: 11 + CGFloat(i % 4) * h, width: i + 4 < n ? s.width * spot(i + 4, n) - x : s.width - x, height: h)
    }
    /// Un clic sur un nom choisit ce nom ; ailleurs, ou en glissant, la station la plus proche de l'aiguille.
    static func pick(_ p: CGPoint, _ n: Int, _ s: CGSize, click: Bool) -> Int? {
        if click, let i = (0..<n).first(where: { label($0, n, s).contains(p) }) { return i }
        return (0..<n).min { abs(spot($0, n) - p.x / s.width) < abs(spot($1, n) - p.x / s.width) }
    }

    /// Le magnétophone : les bobines tournent quand la radio défile, la bande montre les 30 dernières secondes.
    static func tape(_ r: CGRect, _ peaks: [Float], turned: Double, grab: Double, heard: Double) {
        fill(Ink.c(0x100E0D), r)
        let R = min(r.height / 2 - 5, 34), full = heard / RadioTape.memory
        for (i, x) in [R + 6, r.width - R - 6].enumerated() {
            let c = CGPoint(x: x, y: r.midY), wound = R * CGFloat(0.55 + 0.4 * (i == 0 ? 1 - full : full))
            Ink.c(0x3A3735).setFill(); NSBezierPath(ovalIn: CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R)).fill()
            Ink.c(0x5A2E12).setFill(); NSBezierPath(ovalIn: CGRect(x: c.x - wound, y: c.y - wound, width: 2 * wound, height: 2 * wound)).fill()
            Ink.paper.setFill(); NSBezierPath(ovalIn: CGRect(x: c.x - R * 0.42, y: c.y - R * 0.42, width: R * 0.84, height: R * 0.84)).fill()
            for k in 0..<3 { let a = turned * 2.2 + Double(k) * 2.094; line(Ink.black, CGPoint(x: c.x + 3 * CGFloat(cos(a)), y: c.y + 3 * CGFloat(sin(a))), CGPoint(x: c.x + R * 0.36 * CGFloat(cos(a)), y: c.y + R * 0.36 * CGFloat(sin(a))), 3) }
        }
        let b = tapeArea(r.size); fill(Ink.c(0x241710), b)
        let gx = b.maxX - b.width * CGFloat(grab / RadioTape.memory)
        fill(Ink.c(0xF97316, 0.20), CGRect(x: gx, y: b.minY, width: b.maxX - gx, height: b.height))
        let n = Int(b.width / 2)
        for k in 0..<n {
            let a = k * peaks.count / n, z = max(a + 1, (k + 1) * peaks.count / n), v = CGFloat(peaks[a..<min(z, peaks.count)].max() ?? 0), h = max(1, pow(v, 0.6) * (b.height - 8)), x = b.minX + CGFloat(k) * 2
            fill(x >= gx ? Ink.orange : Ink.c(0xE8E4DC, 0.65), CGRect(x: x, y: b.midY - h / 2, width: 1.2, height: h))
        }
        fill(Ink.orange, CGRect(x: gx - 1, y: b.minY - 4, width: 2, height: b.height + 8)); fill(Ink.orange, CGRect(x: gx - 4, y: b.minY - 6, width: 8, height: 6))
        let t = Ink.text("\(Int(grab.rounded())) S", 9, Ink.orange, bold: true); t.draw(at: CGPoint(x: min(gx + 7, b.maxX - 26), y: b.minY - 13))
    }
    static func tapeArea(_ s: CGSize) -> CGRect { let R = min(s.height / 2 - 5, 34); return CGRect(x: 2 * R + 14, y: 16, width: s.width - 4 * R - 28, height: s.height - 24) }

    /// La prise sur papier : la partie jouée, la fenêtre d'étirement qui avance, et le niveau à droite.
    static func wave(_ r: CGRect, _ t: Take?, _ p: LayerParams, place: Double, level: Float, playing: Bool) {
        let w = r.width - 10; fill(Ink.black, r)
        let lit = Int((pow(Double(min(1, level)), 0.45) * 10).rounded())
        for k in 0..<10 { fill(k < lit ? (k > 7 ? Ink.orange : Ink.paper) : Ink.c(0x2E2E2E), CGRect(x: w + 3, y: r.height - CGFloat(k + 1) * r.height / 10 + 1, width: 7, height: r.height / 10 - 1.5)) }
        guard let t else {
            fill(Ink.c(0x1C1A18), CGRect(x: 0, y: 0, width: w, height: r.height))
            let s = Ink.text("vide · prends la radio ou pose un fichier ici", 10, Ink.c(0xE8E4DC, 0.55)); s.draw(at: CGPoint(x: w / 2 - s.size().width / 2, y: r.midY - 7)); return
        }
        fill(Ink.paper, CGRect(x: 0, y: 0, width: w, height: r.height))
        let a = w * CGFloat(p.from), b = w * CGFloat(p.to), x = a + (b - a) * CGFloat(place)
        if playing {
            let sec = p.mode == 0 ? Double(Stretcher.size(p.window)) / SR : p.mode == 1 ? p.grain + p.mess * p.mess * t.seconds * (p.to - p.from) * 0.5 : 0
            let ww = min(b - a, w * CGFloat(sec / t.seconds)), left = p.mode == 0 ? x : x - ww / 2
            for off in [0, a - b] { let c = CGRect(x: left + off, y: 0, width: ww, height: r.height).intersection(CGRect(x: a, y: 0, width: b - a, height: r.height)); if !c.isNull { fill(Ink.c(0xF97316, 0.42), c) } }
        }
        let n = Int(w / 2)
        for k in 0..<n { let h = max(1, CGFloat(t.peaks[k * t.peaks.count / n]) * (r.height - 6)), px = CGFloat(k) * 2; fill(Ink.c(0x0A0A0A, px >= a && px <= b ? 1 : 0.22), CGRect(x: px, y: r.midY - h / 2, width: 1.3, height: h)) }
        if playing { fill(Ink.orange, CGRect(x: x - 1, y: 0, width: 2, height: r.height)) }
        for q in [a, b] { let c = min(w - 1, max(1, q)); fill(Ink.black, CGRect(x: c - 1, y: 0, width: 2, height: r.height)); fill(Ink.black, CGRect(x: q == a ? c : c - 6, y: r.height - 9, width: 6, height: 9)) }
    }

    static let barNames = ["−2", "−1", "0", "+1", "+1½", "+2"]
    /// Six tirettes, comme sur un orgue : chacune ajoute une octave de la prise.
    static func bars(_ r: CGRect, _ v: [Double]) {
        fill(Ink.black, r)
        let w = r.width / 6, h = r.height - 14
        for k in 0..<6 {
            let x = CGFloat(k) * w + w / 2, y = 5 + (h - 14) * CGFloat(1 - v[k])
            fill(Ink.c(0x2E2E2E), CGRect(x: x - 1, y: 3, width: 2, height: h - 4))
            if v[k] > 0.001 { fill(Ink.c(0xF97316, 0.8), CGRect(x: x - 1.5, y: y + 6, width: 3, height: h - y - 1)) }
            fill(.black, CGRect(x: x - w * 0.36, y: y + 2, width: w * 0.72, height: 10)); fill(v[k] > 0.001 ? Ink.paper : Ink.c(0x6A655F), CGRect(x: x - w * 0.36, y: y, width: w * 0.72, height: 9)); fill(Ink.black, CGRect(x: x - w * 0.36, y: y + 4, width: w * 0.72, height: 1))
            let t = Ink.text(barNames[k], 8, Ink.c(0x9A9590), bold: true); t.draw(at: CGPoint(x: x - t.size().width / 2, y: r.height - 11))
        }
    }
}
