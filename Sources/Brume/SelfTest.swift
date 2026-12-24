import Accelerate
import Foundation

/// `Brume --selftest` vérifie le son sans interface ; `--selftest-reseau` écoute de vraies stations.
enum SelfTest {
    private static var bad = 0
    private static func check(_ ok: Bool, _ s: String) { print(ok ? "✓" : "✗", s); if !ok { bad += 1 } }

    static func tone(_ hz: Double, _ seconds: Double, amp: Float = 0.3) -> [Float] { (0..<Int(seconds * SR)).map { amp * Float(sin(2 * Double.pi * hz * Double($0) / SR)) } }
    static func noise(_ seconds: Double) -> [Float] { var d = Dice(7); return (0..<Int(seconds * SR)).map { _ in Float(d.bi()) * 0.2 } }

    static func play(_ p: Params, _ takes: [Take?], _ seconds: Double, skip: Double = 4) -> (l: [Float], r: [Float]) {
        let e = Engine(); e.set(p); for (i, t) in takes.enumerated() { e.set(t, at: i) }; e.set(playing: true)
        let l = buf(Engine.block), r = buf(Engine.block); defer { l.deallocate(); r.deallocate() }
        var a: [Float] = [], b: [Float] = []
        for k in 0..<Int((seconds + skip) * SR / Double(Engine.block)) {
            e.render(l, r, Engine.block)
            if Double(k * Engine.block) >= skip * SR { a += UnsafeBufferPointer(start: l, count: Engine.block); b += UnsafeBufferPointer(start: r, count: Engine.block) }
        }
        return (a, b)
    }
    static func rms(_ x: [Float]) -> Double { (x.reduce(0.0) { $0 + Double($1 * $1) } / Double(max(1, x.count))).squareRoot() }
    static func power(_ x: [Float], _ hz: Double) -> Double {      // moyenne sur des tranches : les phases changent sans cesse
        let n = 9600; var s = 0.0, m = 0.0
        for k in 0..<(x.count / n) {
            var a = 0.0, b = 0.0
            for i in 0..<n { let t = 2 * Double.pi * hz * Double(i) / SR, w = 0.5 - 0.5 * cos(2 * Double.pi * Double(i) / Double(n)); a += Double(x[k * n + i]) * cos(t) * w; b += Double(x[k * n + i]) * sin(t) * w }
            s += (a * a + b * b) / Double(n * n) * 16; m += 1
        }
        return (s / m).squareRoot()
    }
    static func dry() -> Params {
        var p = Params(); p.drift = 0; p.radio = 0
        for i in 0..<3 { p.layers[i].reverb = 0; p.layers[i].body = 0; p.layers[i].stretch = 50 }
        return p
    }

    static func run() -> Int32 {
        let a440 = Take(l: tone(440, 3), r: tone(440, 3), name: "la")
        var p = dry()
        var s = play(p, [a440, nil, nil], 4)
        check(power(s.l, 440) > 10 * power(s.l, 660) && rms(s.l) > 0.05, "étirement ×50 : le la reste un la (niveau \(String(format: "%.3f", rms(s.l))))")
        p.layers[0].pitch = 12; s = play(p, [a440, nil, nil], 3); check(power(s.l, 880) > 10 * power(s.l, 440), "hauteur +12 : une octave plus haut")
        p.layers[0].pitch = 0; p.layers[0].bars = [0, 1, 0, 0, 0, 0]; s = play(p, [a440, nil, nil], 3); check(power(s.l, 220) > 10 * power(s.l, 440), "tirette −1 : une octave plus bas")
        p = dry(); p.layers[0].shift = 100; s = play(p, [a440, nil, nil], 3); check(power(s.l, 540) > 10 * power(s.l, 440), "décalage de 100 Hz")
        p.layers[0].shift = -100; s = play(p, [a440, nil, nil], 3); check(power(s.r, 340) > 10 * power(s.r, 440), "décalage de −100 Hz")
        p = dry(); p.layers[0].shift = 0; p.layers[0].beat = 40; s = play(p, [a440, nil, nil], 3); check(power(s.l, 460) > 4 * power(s.l, 420) && power(s.r, 420) > 4 * power(s.r, 460), "battement : gauche et droite s'écartent")

        let hiss = Take(l: noise(3), r: noise(3), name: "bruit")
        // Sur un son riche : une note pure, elle, ondule toujours avec des phases au hasard.
        s = play(dry(), [hiss, nil, nil], 8)
        let parts = stride(from: 0, to: s.l.count - 24000, by: 24000).map { rms(Array(s.l[$0..<($0 + 24000)])) }
        check(parts.max()! < 1.15 * parts.min()!, "niveau régulier d'une demi-seconde à l'autre")
        p = dry(); p.tonic = 9; p.scale = 1; p.layers[0].chord = 1; p.layers[0].window = 1.36
        s = play(p, [hiss, nil, nil], 6)
        check(power(s.l, 440) > 4 * power(s.l, 466.16) && power(s.l, 659.26) > 4 * power(s.l, 587.33), "accord : du bruit devient la + mi")
        for (i, name) in ["étirer", "grains", "boucle"].enumerated() {
            p = dry(); p.layers[0].mode = i; s = play(p, [hiss, nil, nil], 3)
            check(rms(s.l) > 0.03 && rms(s.l) < 0.5 && s.l.allSatisfy(\.isFinite), "mode \(name) (niveau \(String(format: "%.3f", rms(s.l))))")
        }
        p = dry(); p.layers[0].mode = 1; s = play(p, [a440, nil, nil], 3); check(power(s.l, 440) > 5 * power(s.l, 660), "les grains gardent la hauteur")

        // Boucle : pas de claquement à la couture.
        p = dry(); p.layers[0].mode = 2; let clean = Take(l: tone(100, 1.234), r: tone(100, 1.234), name: "couture")
        s = play(p, [clean, nil, nil], 4)
        let jump = zip(s.l, s.l.dropFirst()).map { abs($0 - $1) }.max()!
        check(jump < 0.02, "boucle sans claquement (saut max \(String(format: "%.4f", jump)))")

        // Attaques.
        var click = [Float](repeating: 0.0005, count: Int(2 * SR)); for i in 0..<4800 { click[48000 + i] = 0.8 * Float(sin(Double(i) * 0.2)) * (1 - Float(i) / 4800) }
        let hit = Take(l: click, r: click, name: "coup"); check(Loop(hit, from: 0, to: 1)!.onsets.count == 1, "une attaque trouvée sur une")
        func crest(_ x: [Float]) -> Double { Double(x.map(abs).max()!) / rms(x) }
        p = dry(); p.layers[0].stretch = 2; p.layers[0].window = 1.36; let soft = play(p, [hit, nil, nil], 8).l; p.layers[0].attack = 1; let sharp = play(p, [hit, nil, nil], 8).l
        check(crest(sharp) > crest(soft) * 1.15, "attaques : le coup ressort (\(String(format: "%.1f → %.1f", crest(soft), crest(sharp))))")

        // Pires réglages : jamais de saturation, de nombre invalide ni de silence.
        var worst: Float = 0, fine = true
        for k in 0..<Mood.all.count { let q = Mood.apply(k, to: Params()); s = play(q, [hiss, a440, hit], 3); worst = max(worst, (s.l + s.r).map(abs).max()!); if rms(s.l) < 0.005 || !s.l.allSatisfy(\.isFinite) { fine = false; print("  muet :", Mood.all[k].0) } }
        check(fine && worst <= 0.971, "les \(Mood.all.count) atmosphères sonnent, crête \(worst)")
        fine = true
        for _ in 0..<12 { var q = Mood.dice(Params()); q.volume = 1; q.delayBack = 0.95; q.reso = 1; q.revFreeze = Bool.random(); s = play(q, [hiss, a440, hit], 2, skip: 1); if (s.l + s.r).contains(where: { !$0.isFinite || abs($0) > 0.971 }) { fine = false } }
        check(fine, "douze coups de dés poussés à fond restent propres")

        // Changer de prise, de mode et de fenêtre en jouant.
        let e = Engine(), l = buf(512), r = buf(512); e.set(playing: true); fine = true
        for k in 0..<1500 { var q = Params(); q.layers[0].mode = (k / 100) % 3; q.layers[0].window = [0.04, 2.7, 0.3][(k / 37) % 3]; q.layers[0].from = Double(k % 50) / 100; e.set(q); if k % 60 == 0 { e.set([hiss, a440, nil, hit][(k / 60) % 4], at: 0) }
            e.render(l, r, 512); for i in 0..<512 where !l[i].isFinite || abs(l[i]) > 0.971 { fine = false } }
        check(fine, "on change tout en jouant")
        // Une boucle du taux maximal, les trois nappes à la plus grande fenêtre.
        p = Params(); for i in 0..<3 { p.layers[i].window = 2.73; p.layers[i].chord = 0.5; p.layers[i].bars = [1, 1, 1, 1, 1, 1]; p.layers[i].tonal = 0.5; p.layers[i].spread = 0.4; p.layers[i].beat = 1 }
        p.dustLevel = 0.5; e.set(p); for i in 0..<3 { e.set(hiss, at: i) }
        var slow = 0.0; let t0 = Date(); for _ in 0..<1875 { let t = Date(); e.render(l, r, 512); slow = max(slow, -t.timeIntervalSinceNow) }
        let load = -t0.timeIntervalSinceNow / 20
        check(load < 0.35 && slow < 0.12, "charge : \(Int(load * 100)) % d'un cœur, pire bloc \(Int(slow * 1000)) ms (réserve : 128 ms)")

        // Bande.
        let tape = RadioTape(), n = tone(300, 5); n.withUnsafeBufferPointer { tape.write($0.baseAddress!, $0.baseAddress!, n.count) }
        for _ in 0..<(Int(3 * SR) / 512) { tape.pull(l, r, 512) }
        let got = tape.last(2); check(got.l.count == Int(2 * SR) && abs(rms(got.l) - 0.212) < 0.01 && abs(tape.ahead - 2) < 0.02, "la bande rend les 2 dernières secondes entendues")
        check(Take.make(l: [Float](repeating: 0, count: 9600), r: [Float](repeating: 0, count: 9600), name: "rien") == nil, "une prise muette est refusée")

        // Disque.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("brume-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let u = dir.appendingPathComponent("a.wav"); try a440.save(u)
            let back = Take.load(u, raw: true); check(back?.l.count == a440.l.count && abs(rms(back!.l) - rms(a440.l)) < 1e-4, "prise écrite puis relue à l'identique")
            let x = dir.appendingPathComponent("rendu.wav"), t = Date(); let ok = try Output.export(Params(), [hiss, a440, nil], seconds: 20, to: x) { _ in true }
            check(ok && abs((Take.load(x, raw: true)?.seconds ?? 0) - 20) < 0.01, "rendu de 20 s en \(String(format: "%.1f", -t.timeIntervalSinceNow)) s")
            check(try FileManager.default.contentsOfDirectory(atPath: dir.path).count == 2, "aucun fichier de travail laissé")
            var q = Params(); q.layers[1].pitch = 7; q.cutoff = 900
            let sc = Scenes(dir.appendingPathComponent("scenes")); try sc.save("Essai / 1", q, [a440, nil, hit])
            let b = sc.load("Essai / 1"); check(b?.params == q && b?.takes[0]?.name == "la" && b?.takes[1] == nil && b?.takes[2]?.l.count == hit.l.count && sc.names() == ["Essai / 1"], "scène gardée puis rouverte")
        } catch { check(false, "disque : \(error)") }
        let old = #"{"cutoff":500,"layers":[{"pitch":3},{},{}]}"#.data(using: .utf8)!, back = decodeTolerant(old, over: Params())
        check(back?.cutoff == 500 && back?.layers[0].pitch == 3 && back?.layers[1].stretch == 40, "un ancien fichier incomplet s'ouvre")
        check(Directory.licence("http://creativecommons.org/licenses/by-nc/3.0/") == "CC BY-NC", "licence lue")
        let twins = ["Groove (128k MP3)", "Groove (256k AAC)", "FIP (Paris)", "FIP (Lyon)"].map { Station(id: $0, name: $0, url: "") }
        check(Directory.merge(twins).map(\.name) == ["Groove (128k MP3)", "FIP (Paris)", "FIP (Lyon)"], "une radio en plusieurs qualités compte une fois")
        let spare = FileManager.default.temporaryDirectory.appendingPathComponent("brume-\(UUID().uuidString).json"); defer { try? FileManager.default.removeItem(at: spare) }
        let odd = Data("{\"channels\":[{\"id\":\"a\",\"title\":\"Un\",\"lastPlaying\":\"x\u{01}\ty\"}]}".utf8)
        check(Directory.latest(odd, spare: spare)?.map(\.name) == ["SomaFM Un"], "titre SomaFM mal formé : la liste se lit quand même")
        check([Data("{cassé".utf8), nil].allSatisfy { Directory.latest($0, spare: spare)?.count == 1 } && Directory.latest(nil, spare: nil) == nil, "liste SomaFM illisible ou absente : la dernière bonne sert")
        l.deallocate(); r.deallocate()
        print(bad == 0 ? "Tout est bon." : "\(bad) échec(s)."); return bad == 0 ? 0 : 1
    }

    /// Ouvre chaque carte son, muette, et vérifie qu'elle demande bien des échantillons.
    static func outputs() -> Int32 {
        print("sortie du Mac :", Device.standard()?.name ?? "aucune")
        let o = Output(Engine()); o.start(silent: true)
        for d in Device.all() {
            do { try o.use(d); let a = o.pulled, m = o.misses; RunLoop.main.run(until: Date().addingTimeInterval(1.5)); check(o.pulled - a > 40000 && o.misses - m < 3, "\(d.name) : \(o.pulled - a) échantillons en 1,5 s, \(o.misses - m) manque(s)") }
            catch { check(false, "\(d.name) : \(error)") }
        }
        o.stop(); return bad == 0 ? 0 : 1
    }

    static func network() -> Int32 {
        func wait(_ s: Double, _ until: () -> Bool) { let e = Date().addingTimeInterval(s); while Date() < e, !until() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) } }
        func listen(_ s: Station) -> Bool {
            let tape = RadioTape(); var state = RadioStream.State.tuning, title = "", url: URL?, asked = false
            Directory.resolve(s) { u in DispatchQueue.main.async { url = u; asked = true } }; wait(15) { asked }
            guard let url else { print("   pas d'adresse :", s.name); return false }
            let st = RadioStream(url, tape: tape, report: { x in DispatchQueue.main.async { state = x } }, title: { t in DispatchQueue.main.async { title = t } })
            wait(20) { tape.ahead > 4 || { if case .failed = state { return true }; return false }() }
            let l = buf(512), r = buf(512); for _ in 0..<300 { tape.pull(l, r, 512) }
            let x = tape.last(3); st.stop()
            print("  ", s.name.prefix(44), "|", s.place, s.licence, "| \(state) |", String(format: "%.1f s, niveau %.3f", tape.heard, rms(x.l)), "|", title); return rms(x.l) > 0.0005
        }
        let new = ["SomaFM", "Dark ambient", "Industrial", "Gothic"].map { g in (g, { d in Directory.genre(Directory.genres.first { $0.0 == g }!.1, country: "", done: d) }) } as [(String, (@escaping ([Station]?) -> Void) -> Void)]
        for (name, ask) in new + [("ambient", { d in Directory.radios(tag: "ambient", country: "", text: "", done: d) }), ("France", { d in Directory.radios(tag: "", country: "FR", text: "", done: d) }),
                            ("pluie", { d in Directory.fields(theme: "rain", done: d) })] as [(String, (@escaping ([Station]?) -> Void) -> Void)] {
            var list: [Station]?, back = false
            ask { l in DispatchQueue.main.async { list = l; back = true } }; wait(40) { back }
            check((list?.count ?? 0) > 5, "\(name) : \(list?.count ?? 0) stations")
            let ok = (list ?? []).prefix(6).filter(listen).count; check(ok >= 4, "\(name) : \(ok) sur 6 donnent du son")
        }
        return bad == 0 ? 0 : 1
    }
}
