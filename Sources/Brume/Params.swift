import Foundation

let SR = 48000.0

/// Tout ce que les boutons règlent. Valeurs simples : le moteur en prend une copie à chaque bloc.
struct LayerParams: Codable, Equatable {
    var mode = 0                       // 0 étirer, 1 grains, 2 boucle
    var stretch = 40.0                 // 1…1000 fois plus lent
    var window = 0.68                  // secondes, arrondi à une puissance de deux
    var pitch = 0.0                    // demi-tons
    var attack = 0.0                   // laisse passer les attaques nettes
    var body = 0.3                     // compression du spectre
    var spread = 0.0, tonal = 0.0      // étalement ; −1 souffle … +1 notes
    var chord = 0.0                    // force de l'accord
    var shift = 0.0, beat = 0.0        // décalage et battement, en hertz
    var bars: [Double] = [0, 0, 1, 0, 0, 0]   // −2 −1 0 +1 +1½ +2 octaves
    var grain = 0.18, density = 18.0, mess = 0.3
    var level = 0.7, pan = 0.0, tone = 0.0, delay = 0.0, reverb = 0.35
    var from = 0.0, to = 1.0           // partie jouée de la prise
    var mute = false, freeze = false

    static let octaves: [Double] = [-24, -12, 0, 12, 19, 24]
}

struct Params: Codable, Equatable {
    var layers = [LayerParams(), LayerParams(), LayerParams()]
    var tonic = 9, scale = 1
    var dustLevel = 0.0, dustRate = 2.0, dustPitch = 1.0, dustSize = 0.15
    var cutoff = 20000.0, reso = 0.0
    var delayTime = 0.55, delayBack = 0.5
    var revTime = 7.0, revTone = 0.55, revFreeze = false
    var width = 1.0, drift = 0.25, driftRate = 0.05
    var volume = 0.8, radio = 0.6, radioReverb = 0.0
}

enum Chords {
    static let notes = ["Do", "Do♯", "Ré", "Mi♭", "Mi", "Fa", "Fa♯", "Sol", "La♭", "La", "Si♭", "Si"]
    static let all: [(String, [Int])] = [
        ("Unisson", [0]), ("Quinte", [0, 7]), ("Majeur", [0, 4, 7]), ("Mineur", [0, 3, 7]),
        ("Suspendu 2", [0, 2, 7]), ("Suspendu 4", [0, 5, 7]), ("Mineur 7", [0, 3, 7, 10]), ("Majeur 7", [0, 4, 7, 11]),
        ("Pentatonique", [0, 3, 5, 7, 10]), ("Dorien", [0, 2, 3, 5, 7, 9, 10]), ("Hirajōshi", [0, 2, 3, 7, 8]),
    ]
    static func steps(_ i: Int) -> [Int] { all[min(max(0, i), all.count - 1)].1 }
}

/// Lit un JSON même ancien : les champs absents gardent leur valeur d'origine.
func decodeTolerant<T: Codable>(_ data: Data, over base: T) -> T? {
    func merge(_ a: Any, _ b: Any) -> Any {
        if var x = a as? [String: Any], let y = b as? [String: Any] {
            for (k, v) in y { x[k] = x[k].map { merge($0, v) } ?? v }
            return x
        }
        if let x = a as? [Any], let y = b as? [Any], x.count == y.count { return zip(x, y).map { merge($0, $1) } }
        return b
    }
    guard let d = try? JSONEncoder().encode(base), let a = try? JSONSerialization.jsonObject(with: d),
          let b = try? JSONSerialization.jsonObject(with: data),
          let m = try? JSONSerialization.data(withJSONObject: merge(a, b)) else { return nil }
    return try? JSONDecoder().decode(T.self, from: m)
}

/// Des réglages de départ : ils changent la machine, jamais les prises.
enum Mood {
    static let all: [(String, (inout Params) -> Void)] = [
        ("Brume", { p in
            for i in 0..<3 { p.layers[i].stretch = [40, 90, 200][i]; p.layers[i].window = [0.34, 0.68, 1.36][i]; p.layers[i].pan = [-0.4, 0.4, 0][i]
                p.layers[i].bars = [[0, 0, 1, 0, 0, 0], [0, 0.6, 1, 0, 0, 0], [0.4, 1, 0.5, 0, 0, 0]][i] }
        }),
        ("Orgue", { p in
            p.revTime = 9
            for i in 0..<3 { p.layers[i].chord = 0.9; p.layers[i].tonal = 0.4; p.layers[i].window = 1.36; p.layers[i].stretch = [30, 60, 120][i]
                p.layers[i].bars = [[0, 0.8, 1, 0.5, 0.3, 0.2], [0.6, 1, 0.4, 0, 0, 0], [0, 0, 0.6, 1, 0.5, 0.4]][i]; p.layers[i].pan = [0, -0.5, 0.5][i] }
        }),
        ("Fonds marins", { p in
            p.cutoff = 1100; p.reso = 0.25; p.revTime = 14; p.drift = 0.6
            for i in 0..<3 { p.layers[i].pitch = [-12, -5, -24][i]; p.layers[i].stretch = [60, 150, 300][i]; p.layers[i].window = 1.36
                p.layers[i].bars = [0.4, 1, 0.8, 0, 0, 0]; p.layers[i].spread = 0.35; p.layers[i].reverb = 0.6 }
        }),
        ("Essaim", { p in
            p.dustLevel = 0.6; p.dustRate = 7; p.delayBack = 0.65
            p.layers[0].mode = 1; p.layers[0].density = 45; p.layers[0].grain = 0.07; p.layers[0].mess = 0.7; p.layers[0].bars = [0, 0.2, 1, 0.6, 0.3, 0.4]
            p.layers[1].mode = 1; p.layers[1].density = 14; p.layers[1].grain = 0.35; p.layers[1].mess = 0.4; p.layers[1].delay = 0.5
            p.layers[2].stretch = 120; p.layers[2].window = 0.68; p.layers[2].level = 0.45
        }),
        ("Glacier", { p in
            p.revTime = 22; p.revTone = 0.85; p.driftRate = 0.02
            for i in 0..<3 { p.layers[i].stretch = [300, 600, 1000][i]; p.layers[i].window = 2.73; p.layers[i].tone = 0.25; p.layers[i].reverb = 0.7
                p.layers[i].bars = [0, 0, 0.7, 1, 0.3, 0.6]; p.layers[i].pan = [-0.7, 0.7, 0][i] }
        }),
        ("Radio fantôme", { p in
            p.radioReverb = 0.7; p.radio = 0.25; p.delayTime = 0.33; p.delayBack = 0.6
            p.layers[0].stretch = 6; p.layers[0].window = 0.085; p.layers[0].attack = 0.6; p.layers[0].delay = 0.4
            p.layers[1].mode = 1; p.layers[1].stretch = 8; p.layers[1].grain = 0.12; p.layers[1].density = 22; p.layers[1].pitch = -12
            p.layers[2].stretch = 80; p.layers[2].beat = 0.4; p.layers[2].tonal = -0.6
        }),
        ("Veilleuse", { p in
            p.cutoff = 2200; p.drift = 0.35; p.driftRate = 0.02; p.scale = 4; p.revTime = 12; p.volume = 0.65
            for i in 0..<3 { p.layers[i].chord = 0.75; p.layers[i].stretch = [100, 180, 260][i]; p.layers[i].window = 1.36; p.layers[i].spread = 0.15
                p.layers[i].beat = [0.2, 0.35, 0.1][i]; p.layers[i].bars = [[0, 0.7, 1, 0, 0, 0], [0, 1, 0.5, 0, 0.2, 0], [0.8, 0.6, 0, 0, 0, 0]][i] }
        }),
        ("Tempête", { p in
            p.drift = 0.9; p.driftRate = 0.25; p.width = 1.6
            for i in 0..<3 { p.layers[i].tonal = -0.8; p.layers[i].spread = 0.6; p.layers[i].stretch = 25; p.layers[i].window = 0.17; p.layers[i].pan = [-0.8, 0, 0.8][i]
                p.layers[i].pitch = [0, -12, 5][i] }
        }),
    ]

    /// Garde le découpage des prises, le volume et l'accord choisi.
    static func apply(_ i: Int, to old: Params) -> Params {
        var p = Params()
        p.tonic = old.tonic; p.scale = old.scale; p.volume = old.volume; p.radio = old.radio
        all[i].1(&p)
        for k in 0..<3 { p.layers[k].from = old.layers[k].from; p.layers[k].to = old.layers[k].to; p.layers[k].mute = old.layers[k].mute }
        return p
    }

    static func dice(_ old: Params) -> Params {
        var p = old
        func r(_ a: Double, _ b: Double) -> Double { .random(in: a...b) }
        for i in 0..<3 {
            var l = p.layers[i]
            l.mode = [0, 0, 0, 1].randomElement()!
            l.stretch = pow(10, r(0.8, 2.8)); l.window = [0.17, 0.34, 0.68, 1.36, 2.73].randomElement()!
            l.pitch = [0, 0, 0, -12, -5, 7, 12, -7].randomElement()!
            l.spread = r(0, 1) < 0.5 ? 0 : r(0, 0.5); l.tonal = r(-0.7, 0.7); l.chord = r(0, 1) < 0.4 ? 0 : r(0.3, 1)
            l.shift = 0; l.beat = r(0, 1) < 0.6 ? 0 : r(0, 1.5); l.attack = r(0, 1) < 0.7 ? 0 : r(0.2, 0.8)
            l.bars = (0..<6).map { _ in r(0, 1) < 0.5 ? 0 : r(0.2, 1) }; l.bars[2] = max(l.bars[2], r(0.3, 1))
            l.grain = r(0.04, 0.5); l.density = r(6, 50); l.mess = r(0, 0.8)
            l.level = r(0.45, 0.8); l.pan = r(-0.7, 0.7); l.tone = r(-0.35, 0.3); l.delay = r(0, 0.4); l.reverb = r(0.2, 0.7); l.freeze = false
            p.layers[i] = l
        }
        p.dustLevel = r(0, 1) < 0.5 ? 0 : r(0.2, 0.6); p.dustRate = pow(10, r(-0.5, 1)); p.dustPitch = Double(Int(r(0, 2.99)))
        p.cutoff = r(0, 1) < 0.5 ? 20000 : pow(10, r(3, 4)); p.reso = r(0, 0.4)
        p.delayTime = r(0.15, 1.2); p.delayBack = r(0.2, 0.7); p.revTime = r(3, 18); p.drift = r(0.1, 0.7); p.driftRate = pow(10, r(-1.8, -0.7)); p.width = r(0.8, 1.5)
        return p
    }
}
