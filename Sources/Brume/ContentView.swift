import SwiftUI
import UniformTypeIdentifiers

private func pct(_ v: Double) -> String { "\(Int((v * 100).rounded())) %" }
private func sec(_ v: Double) -> String { v < 0.995 ? "\(Int((v * 1000).rounded())) ms" : v < 10 ? String(format: "%.1f s", v).replacingOccurrences(of: ".", with: ",") : "\(Int(v.rounded())) s" }
private func num(_ v: Double) -> String { v < 10 ? String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",") : "\(Int(v.rounded()))" }
private func signed(_ v: Double, _ unit: String) -> String { abs(v) < 0.05 ? "0" + unit : (v > 0 ? "+" : "−") + num(abs(v)) + unit }

struct ContentView: View {
    @ObservedObject var store: Store
    var body: some View {
        VStack(spacing: 8) {
            TopBar(store: store)
            HStack(spacing: 8) { RadioPanel(store: store); TapePanel(store: store).frame(width: 470) }.frame(height: 172)
            Live(fps: 20, paint: { r in store.fog.step(store.engine); store.fog.draw(r) })
                .frame(minHeight: 90).clipShape(RoundedRectangle(cornerRadius: 5)).overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.line, lineWidth: 1.5))
                .help("La brume : le spectre du son qui sort. Grave en bas, aigu en haut.").accessibilityLabel("Spectre du son")
            HStack(spacing: 8) { ForEach(0..<3, id: \.self) { LayerPanel(store: store, i: $0) } }
            MasterPanel(store: store)
        }
        .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 10).background(Theme.bg).preferredColorScheme(.dark)
    }
}

struct TopBar: View {
    @ObservedObject var store: Store
    var body: some View {
        HStack(spacing: 8) {
            Text("BRUME").font(Theme.mono(20, .bold)).foregroundColor(Theme.ink).padding(.leading, 70)
            Button(store.playing ? "■ ARRÊT" : "▶ JOUER") { store.playing.toggle() }.buttonStyle(KeyCap(lit: store.playing, wide: 84)).help("Lance ou arrête les nappes (espace)")
            RecKey(store: store)
            if let x = store.exporting {
                Button("RENDU \(Int(x * 100)) % ✕") { store.stopExport() }.buttonStyle(KeyCap(lit: true)).help("Arrêter le rendu")
            } else {
                PopKey(title: "RENDU", help: "Calcule la scène en WAV, où tu veux, plus vite que le temps réel. La radio directe n'y est pas.") {
                    [1.0, 5, 15, 30, 60].map { m in ("\(Int(m)) minute\(m > 1 ? "s" : "")", false, { store.export(m) }) }
                }
            }
            PopKey(title: "ATMOSPHÈRES", help: "Règle toute la machine d'un coup. Les prises ne changent pas.") {
                Mood.all.indices.map { k in (Mood.all[k].0, false, { store.params = Mood.apply(k, to: store.params) }) }
            }
            Button("⚄ DÉS") { store.params = Mood.dice(store.params) }.buttonStyle(KeyCap()).help("Tire tous les réglages au hasard. Les prises ne changent pas.")
            PopKey(title: "SCÈNES", help: "Garder et rouvrir réglages et prises") {
                [("Garder la scène…", false, { store.saveScene() })] + store.sceneNames.map { n in (n, false, { store.openScene(n) }) } + store.sceneNames.map { n in ("Jeter « \(n) »…", false, { store.trashScene(n) }) }
            }
            PopKey(title: "♪ " + String((store.device?.name ?? "aucune sortie").prefix(16)), lit: store.device == nil, help: "SORTIE : la carte son qui joue Brume. Actuelle : \(store.device?.name ?? "aucune")") {
                [("Sortie du Mac\(Device.standard().map { " (\($0.name))" } ?? "")", store.wanted.isEmpty, { store.choose(output: "") })] + store.devices.map { d in (d.name, store.wanted == d.uid, { store.choose(output: d.uid) }) }
            }
            Spacer(minLength: 4)
            if !store.message.isEmpty {
                Text(store.message).font(Theme.mono(10)).foregroundColor(Theme.accent).lineLimit(2).multilineTextAlignment(.trailing)
                if let u = store.file { Button("VOIR") { NSWorkspace.shared.activateFileViewerSelecting([u]) }.buttonStyle(KeyCap()) }
            }
            ForEach(0..<2, id: \.self) { k in
                Live(paint: { r in Draw.needle(r, k == 0 ? store.engine.peakL : store.engine.peakR, k == 0 ? "GAUCHE" : "DROITE") })
                    .frame(width: 104, height: 52).clipShape(RoundedRectangle(cornerRadius: 4)).accessibilityLabel(k == 0 ? "Niveau gauche" : "Niveau droit")
            }
            Knob(label: "volume", value: $store.params.volume, range: 0...1, normal: 0.8, text: pct, help: "Volume général").frame(height: 60)
        }.frame(height: 62)
    }
}

private struct RecKey: View {
    @ObservedObject var store: Store
    var body: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { t in
            Button { store.toggleRecord() } label: {
                if let d = store.recording { let s = max(0, Int(t.date.timeIntervalSince(d))); Text(String(format: "● %d:%02d", s / 60, s % 60)) } else { Text("● ENREG.") }
            }.buttonStyle(KeyCap(lit: store.recording != nil, wide: 84))
        }.help("Enregistre ce qui sort, en WAV 24 bits dans Musique/Brume (R)")
    }
}

struct RadioPanel: View {
    @ObservedObject var store: Store
    var body: some View {
        Plate {
            HStack(spacing: 6) {
                Button("RADIOS") { store.field = false; store.find() }.buttonStyle(KeyCap(lit: !store.field && !store.starry)).help("70 000 radios du monde (annuaire Radio Browser)")
                Button("TERRAIN") { store.field = true; store.find() }.buttonStyle(KeyCap(lit: store.field && !store.starry)).help("Des sons de lieux réels (radio aporee maps)")
                Button("★") { store.showStars() }.buttonStyle(KeyCap(lit: store.starry)).help("Les favoris")
                Rectangle().fill(Theme.line).frame(width: 1, height: 20)
                if store.field {
                    PopKey(title: Directory.places[store.theme].0, help: "Ce qu'on entend sur place") { Directory.places.indices.map { k in (Directory.places[k].0, k == store.theme, { store.theme = k; store.find() }) } }
                } else {
                    PopKey(title: Directory.genres[store.shelf].0, help: "Le genre") { Directory.genres.indices.map { k in (Directory.genres[k].0, k == store.shelf, { store.shelf = k; store.words = ""; store.find() }) } }
                    PopKey(title: Directory.countries[store.land].0, help: "Le pays") { Directory.countries.indices.map { k in (Directory.countries[k].0, k == store.land, { store.land = k; store.find() }) } }
                        .disabled(!store.starry && store.words.isEmpty && Directory.genres[store.shelf].1 == "soma:")
                    TextField("nom d'une radio", text: $store.words).textFieldStyle(.plain).font(Theme.mono(11)).padding(.horizontal, 8).frame(height: 24)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.black)).overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.dim)).onSubmit { store.find(); NSApp.keyWindow?.makeFirstResponder(nil) }
                }
                if store.pages > 1 { Button("\(store.page + 1)/\(store.pages) ▸") { store.turn(to: store.page + 1) }.buttonStyle(KeyCap()).help("La suite des stations") }
                Button("↻") { store.find() }.buttonStyle(KeyCap()).help("Chercher de nouveau. En terrain et « Au hasard », d'autres sons viennent.")
            }
            Live(fps: 15, paint: { r in
                if !store.dragging { store.needle += (store.needleGoal - store.needle) * 0.22 }
Draw.lamp(r, needle: store.needle, glow: store.onAir ? 0.45 + 0.55 * pow(Double(min(1, store.tape.level)), 0.5) : 0.1)
            }, mouse: { phase, p, size in
                if phase == .down { store.pressed = p }
                let click = abs(p.x - store.pressed.x) < 4
                store.dragging = phase != .up && !click
                if !click { store.needle = min(1, max(0, p.x / size.width)) }
                if phase == .up, let i = Draw.pick(p, store.stations.count, size, click: click) { store.tune(i) }
            })
            .overlay { Live(fps: 0, paint: { r in Draw.glass(r, store.stations, current: store.current, note: store.dialNote, stars: Set(store.stars.map(\.id))) }).allowsHitTesting(false) }
            .clipShape(RoundedRectangle(cornerRadius: 4)).overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color(hex: 0x4A3F37), lineWidth: 1.5))
            .help("Clique une station ou glisse l'aiguille (← →)").accessibilityLabel("Cadran des stations")
            HStack(spacing: 6) {
                Button(store.onAir ? "COUPER" : "ÉCOUTER") { store.toggleRadio() }.buttonStyle(KeyCap(lit: store.onAir, wide: 70))
                Button(store.stars.contains { $0.id == store.station?.id } ? "★" : "☆") { store.star() }.buttonStyle(KeyCap()).disabled(store.station == nil).help("Garder cette station en favori")
                Circle().fill(store.onAir ? Theme.accent : Theme.dim).frame(width: 7, height: 7)
                Text(line).font(Theme.mono(10)).foregroundColor(Theme.ink).lineLimit(1).truncationMode(.tail).help(line)
                Spacer(minLength: 0)
                Text(store.air).font(Theme.mono(10, .bold)).foregroundColor(Theme.accent).fixedSize()
            }
        }
    }
    private var line: String {
        guard let s = store.station else { return "choisis une station sur le cadran" }
        return [s.name, store.song, s.place, s.licence].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct TapePanel: View {
    @ObservedObject var store: Store
    var body: some View {
        Plate {
            Live(fps: store.onAir ? 20 : 3, paint: { r in let t = store.tape.trace(); Draw.tape(r, t.peaks, turned: t.turned, grab: store.grab, heard: store.tape.heard) }, mouse: { _, p, size in
                let b = Draw.tapeArea(size); store.grab = min(RadioTape.memory, max(1, Double((b.maxX - p.x) / b.width) * RadioTape.memory)).rounded()
            })
            .clipShape(RoundedRectangle(cornerRadius: 4)).help("Les 30 dernières secondes entendues. Glisse pour choisir combien en prendre.").accessibilityLabel("Bande, \(Int(store.grab)) secondes à prendre")
            HStack(alignment: .center, spacing: 6) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text("PRENDRE").font(Theme.mono(9, .bold)).foregroundColor(Theme.muted)
                        ForEach(0..<3, id: \.self) { i in Button("▼ \(i + 1)") { store.capture(i) }.buttonStyle(KeyCap(wide: 50)).help("Met les \(Int(store.grab)) dernières secondes dans la nappe \(i + 1) (touche \(i + 1))") }
                    }
                    HStack(spacing: 6) {
                        PopKey(title: store.relay == 0 ? "RELÈVE" : "RELÈVE \(sec(store.relay))", lit: store.relay > 0, help: "Prend toute seule un nouveau morceau de radio, nappe après nappe") {
                            [("Arrêtée", 0.0), ("Toutes les 15 s", 15), ("Toutes les 30 s", 30), ("Chaque minute", 60), ("Toutes les 2 minutes", 120), ("Toutes les 5 minutes", 300)].map { n, v in (n, store.relay == v, { store.relay = v }) }
                        }
                        Button("VOYAGE") { store.travel.toggle() }.buttonStyle(KeyCap(lit: store.travel)).help("Avec la relève : change de station après chaque prise")
                    }
                }
                Spacer(minLength: 0)
                Knob(label: "radio", value: $store.params.radio, range: 0...1, normal: 0.6, text: pct, help: "Niveau de la radio telle quelle. À zéro, elle défile sans s'entendre et reste prenable.")
                Knob(label: "réverbe", value: $store.params.radioReverb, range: 0...1, normal: 0, text: pct, help: "Envoie la radio dans la réverbe")
            }.frame(height: 66)
        }
    }
}

struct LayerPanel: View {
    @ObservedObject var store: Store
    let i: Int
    @Local private var over = false
    @Local private var grip = 0
    private var p: LayerParams { store.params.layers[i] }
    private func b<T>(_ k: WritableKeyPath<LayerParams, T>) -> Binding<T> { Binding(get: { store.params.layers[i][keyPath: k] }, set: { store.params.layers[i][keyPath: k] = $0 }) }

    var body: some View {
        Plate {
            HStack(spacing: 6) {
                Text("\(i + 1)").font(Theme.mono(20, .bold)).foregroundColor(Theme.accent)
                Text(store.takes[i].map { "\($0.name)\($0.licence.isEmpty ? "" : " · " + $0.licence)" } ?? "—").font(Theme.mono(10)).foregroundColor(Theme.ink).lineLimit(1).truncationMode(.tail).help(store.takes[i]?.name ?? "Aucune prise")
                Spacer(minLength: 0)
                Button("↶") { store.undo(i) }.buttonStyle(KeyCap()).disabled(!store.canUndo[i]).help("Remet la prise précédente")
                Button("FICHIER") { store.choose(i) }.buttonStyle(KeyCap()).help("Charger un son du Mac")
                Button("✕") { store.put(nil, i) }.buttonStyle(KeyCap()).disabled(store.takes[i] == nil).help("Vider la nappe (↶ pour la retrouver)")
            }
            Live(fps: store.playing && store.takes[i] != nil ? 14 : 2, paint: { r in let l = store.engine.layers[i]; Draw.wave(r, store.takes[i], store.params.layers[i], place: l.place, level: l.level, playing: store.playing) }, mouse: { ph, pt, size in
                guard store.takes[i] != nil else { return }
                let x = min(1, max(0, Double(pt.x / (size.width - 10)))), q = store.params.layers[i]
                if ph == .down { grip = abs(x - q.from) < abs(x - q.to) ? 1 : 2 }
                if grip == 1 { store.params.layers[i].from = min(x, q.to - 0.03) } else if grip == 2 { store.params.layers[i].to = max(x, q.from + 0.03) }
                if ph == .up { grip = 0 }
            })
            .frame(height: 44).clipShape(RoundedRectangle(cornerRadius: 3)).overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(over ? Theme.accent : .clear, lineWidth: 2))
            .help("Glisse les deux repères pour ne jouer qu'une partie de la prise").accessibilityLabel("Prise de la nappe \(i + 1)")
            HStack(spacing: 6) {
                ForEach(Array(["ÉTIRER", "GRAINS", "BOUCLE"].enumerated()), id: \.offset) { k, n in
                    Button(n) { store.params.layers[i].mode = k }.buttonStyle(KeyCap(lit: p.mode == k))
                        .help(["Étire le son jusqu'à 1000 fois sans le faire baisser", "Le découpe en petits grains superposés", "Le joue tel quel, en boucle"][k])
                }
                Spacer(minLength: 0)
                Button("GEL") { store.params.layers[i].freeze.toggle() }.buttonStyle(KeyCap(lit: p.freeze)).help("Arrête l'avancée : le son reste suspendu. La relève épargne une nappe gelée.")
                Button("MUET") { store.params.layers[i].mute.toggle() }.buttonStyle(KeyCap(lit: p.mute))
            }
            HStack(alignment: .top, spacing: 4) {
                VStack(spacing: 5) {
                    HStack(spacing: 0) {
                        if p.mode == 1 {
                            Knob(label: "lenteur", value: b(\.stretch), range: 1...1000, log: true, normal: 40, text: { "×" + num($0) }, help: "Vitesse à laquelle les grains parcourent la prise")
                            Knob(label: "taille", value: b(\.grain), range: 0.02...1, log: true, normal: 0.18, text: sec, help: "Durée d'un grain")
                            Knob(label: "hauteur", value: b(\.pitch), range: -24...24, normal: 0, text: { signed($0, "") }, help: "En demi-tons")
                            Knob(label: "désordre", value: b(\.mess), range: 0...1, normal: 0.3, text: pct, help: "Disperse les grains dans la prise et dans le temps")
                            Knob(label: "densité", value: b(\.density), range: 0.5...80, log: true, normal: 18, text: { num($0) + "/s" }, help: "Grains par seconde")
                        } else {
                            let s = p.mode == 0
                            Knob(label: "étirement", value: b(\.stretch), range: 1...1000, log: true, normal: 40, text: { "×" + num($0) }, help: "Combien de fois plus lent", active: s)
                            Knob(label: "fenêtre", value: b(\.window), range: 0.043...2.73, log: true, normal: 0.68, text: { sec(Double(Stretcher.size($0)) / SR) }, help: "Courte : on reconnaît le son. Longue : il devient brume.", active: s)
                            Knob(label: "hauteur", value: b(\.pitch), range: -24...24, normal: 0, text: { signed($0, "") }, help: "En demi-tons")
                            Knob(label: "attaques", value: b(\.attack), range: 0...1, normal: 0, text: pct, help: "Laisse passer les coups nets au-dessus de la nappe", active: s)
                            Knob(label: "corps", value: b(\.body), range: 0...1, normal: 0.3, text: pct, help: "Remonte les passages faibles", active: s)
                        }
                    }
                    HStack(spacing: 0) {
                        let s = p.mode == 0
                        Knob(label: "étalement", value: b(\.spread), range: 0...1, normal: 0, text: pct, help: "Élargit chaque note jusqu'au souffle", active: p.mode != 2)
                        Knob(label: "souf./note", value: b(\.tonal), range: -1...1, normal: 0, text: { abs($0) < 0.01 ? "tout" : ($0 < 0 ? "souf. " : "note ") + "\(Int(abs($0) * 100))" }, help: "À gauche, ne garde que le souffle ; à droite, que les notes", active: s)
                        Knob(label: "accord", value: b(\.chord), range: 0...1, normal: 0, text: pct, help: "Ne laisse sonner que les notes de l'accord choisi en bas", active: p.mode != 2)
                        Knob(label: "décalage", value: b(\.shift), range: -300...300, normal: 0, text: { signed($0, " Hz") }, help: "Décale toutes les fréquences d'autant : le son devient métallique", active: s)
                        Knob(label: "battement", value: b(\.beat), range: 0...12, normal: 0, text: { num($0) + " Hz" }, help: "Écarte un peu gauche et droite : au casque, le son bat", active: s)
                    }
                    HStack(spacing: 0) {
                        Knob(label: "niveau", value: b(\.level), range: 0...1, normal: 0.7, text: pct, help: "Niveau de la nappe")
                        Knob(label: "place", value: b(\.pan), range: -1...1, normal: 0, text: { abs($0) < 0.01 ? "centre" : ($0 < 0 ? "G " : "D ") + "\(Int(abs($0) * 100))" }, help: "Gauche ou droite")
                        Knob(label: "timbre", value: b(\.tone), range: -1...1, normal: 0, text: { abs($0) < 0.02 ? "plein" : ($0 < 0 ? "somb. " : "clair ") + "\(Int(abs($0) * 100))" }, help: "À gauche on coupe l'aigu, à droite le grave")
                        Knob(label: "écho", value: b(\.delay), range: 0...1, normal: 0, text: pct, help: "Envoi vers l'écho")
                        Knob(label: "réverbe", value: b(\.reverb), range: 0...1, normal: 0.35, text: pct, help: "Envoi vers la réverbe")
                    }
                }
                Live(fps: 0, paint: { r in Draw.bars(r, p.bars) }, mouse: { _, pt, size in
                    let k = min(5, max(0, Int(pt.x / size.width * 6))), v = 1 - Double((pt.y - 9) / (size.height - 28))
                    store.params.layers[i].bars[k] = v < 0.04 ? 0 : min(1, v)
                })
                .frame(minWidth: 84).clipShape(RoundedRectangle(cornerRadius: 3)).opacity(p.mode == 2 ? 0.28 : 1).allowsHitTesting(p.mode != 2)
                .help("Tirettes d'octaves : chacune ajoute une copie plus grave ou plus aiguë").accessibilityLabel("Tirettes d'octaves")
            }.frame(height: 212)
        }
        .onDrop(of: [.fileURL], isTargeted: $over) { ps in
            guard let q = ps.first else { return false }
            _ = q.loadObject(ofClass: URL.self) { u, _ in if let u { DispatchQueue.main.async { store.open(u, i) } } }
            return true
        }
    }
}

struct MasterPanel: View {
    @ObservedObject var store: Store
    var body: some View {
        HStack(spacing: 8) {
            Plate(title: "poussières") { HStack(spacing: 0) {
                Knob(label: "niveau", value: $store.params.dustLevel, range: 0...1, normal: 0, text: pct, help: "De petits éclats tirés des prises, accordés, qui tombent au hasard")
                Knob(label: "densité", value: $store.params.dustRate, range: 0.1...20, log: true, normal: 2, text: { num($0) + "/s" }, help: "Éclats par seconde")
                Knob(label: "octave", value: Binding(get: { store.params.dustPitch }, set: { store.params.dustPitch = $0.rounded() }), range: -1...3, normal: 1, text: { signed($0.rounded(), "").replacingOccurrences(of: ",0", with: "") }, help: "Hauteur des éclats")
                Knob(label: "taille", value: $store.params.dustSize, range: 0.03...1.2, log: true, normal: 0.15, text: sec, help: "Durée d'un éclat")
            } }
            Plate(title: "accord") {
                VStack(spacing: 7) {
                    PopKey(title: Chords.notes[store.params.tonic], wide: 122, help: "La note de base") { Chords.notes.indices.map { k in (Chords.notes[k], k == store.params.tonic, { store.params.tonic = k }) } }
                    PopKey(title: Chords.all[store.params.scale].0, wide: 122, help: "L'accord que suivent les poussières et les potards ACCORD") { Chords.all.indices.map { k in (Chords.all[k].0, k == store.params.scale, { store.params.scale = k }) } }
                }.frame(height: 64)
            }
            Plate(title: "filtre") { HStack(spacing: 0) {
                Knob(label: "coupure", value: $store.params.cutoff, range: 60...20000, log: true, normal: 20000, text: { $0 > 19000 ? "ouvert" : $0 < 1000 ? "\(Int($0)) Hz" : num($0 / 1000) + " kHz" }, help: "Passe-bas à quatre pôles sur toutes les nappes")
                Knob(label: "résonance", value: $store.params.reso, range: 0...1, normal: 0, text: pct, help: "Fait siffler la coupure")
            } }
            Plate(title: "écho") { HStack(spacing: 0) {
                Knob(label: "temps", value: $store.params.delayTime, range: 0.02...2.4, log: true, normal: 0.55, text: sec, help: "Le temps glisse comme sur une bande")
                Knob(label: "retour", value: $store.params.delayBack, range: 0...0.95, normal: 0.5, text: pct, help: "Combien de fois il revient")
            } }
            Plate(title: "réverbe") { HStack(spacing: 4) {
                Knob(label: "durée", value: $store.params.revTime, range: 0.5...40, log: true, normal: 7, text: sec, help: "Durée de la traîne")
                Knob(label: "clarté", value: $store.params.revTone, range: 0...1, normal: 0.55, text: pct, help: "Traîne sombre ou claire")
                Button("GEL") { store.params.revFreeze.toggle() }.buttonStyle(KeyCap(lit: store.params.revFreeze)).help("Suspend la traîne pour toujours")
            } }
            Plate(title: "mouvement") { HStack(spacing: 0) {
                Knob(label: "dérive", value: $store.params.drift, range: 0...1, normal: 0.25, text: pct, help: "Niveaux, places, vitesses et filtre se mettent à flâner")
                Knob(label: "allure", value: $store.params.driftRate, range: 0.01...1, log: true, normal: 0.05, text: { sec(1 / $0) }, help: "Temps d'un mouvement")
                Knob(label: "largeur", value: $store.params.width, range: 0...2, normal: 1, text: pct, help: "Largeur stéréo")
            } }
        }.fixedSize(horizontal: false, vertical: true)
    }
}
