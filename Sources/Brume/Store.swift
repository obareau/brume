import AppKit
import SwiftUI
import UniformTypeIdentifiers

final class Store: ObservableObject {
    static let shared = Store()
    let engine = Engine(), tape = RadioTape(), fog = Fog(), scenes: Scenes, music: URL
    private(set) var output: Output!
    private let support: URL, demo = ProcessInfo.processInfo.environment["BRUME_SUPPORT"]
    private var stream: RadioStream?, ticket = 0, search = 0, clock: Timer?, nextLayer = 0, sinceRelay = 0.0
    private var before = [Take?](repeating: nil, count: 3)
    private var cancelExport = false

    @Published var params = Params() { didSet { engine.set(params) } }
    @Published private(set) var takes = [Take?](repeating: nil, count: 3)
    @Published private(set) var canUndo = [false, false, false]
    @Published var playing = false { didSet { engine.set(playing: playing) } }
    @Published private(set) var stations: [Station] = []
    @Published private(set) var current: Int?
    @Published private(set) var station: Station?
    @Published private(set) var air = ""
    @Published private(set) var song = ""
    @Published private(set) var dialNote = "recherche…"
    @Published private(set) var onAir = false
    @Published var field = false
    @Published var shelf = Directory.genres.firstIndex { $0.0 == "Ambient" } ?? 0
    @Published var land = 0
    @Published var theme = 0
    @Published var words = ""
    @Published var stars: [Station] = [] { didSet { if let d = try? JSONEncoder().encode(stars) { try? d.write(to: support.appendingPathComponent("favoris.json"), options: .atomic) } } }
    @Published var starry = false
    @Published var grab = 8.0
    @Published var relay = 0.0 { didSet { sinceRelay = 0; if relay > 0, !playing, takes.contains(where: { $0 != nil }) { playing = true } } }
    @Published var travel = false
    @Published private(set) var recording: Date?
    @Published private(set) var exporting: Double?
    @Published private(set) var message = ""
    @Published private(set) var file: URL?
    @Published private(set) var sceneNames: [String] = []
    var needle = 0.5, needleGoal = 0.5, dragging = false, pressed = CGPoint.zero

    private init() {
        let fm = FileManager.default
        support = demo.map { URL(fileURLWithPath: $0) } ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Brume")
        music = demo.map { URL(fileURLWithPath: $0).appendingPathComponent("Musique") } ?? fm.urls(for: .musicDirectory, in: .userDomainMask)[0].appendingPathComponent("Brume")
        try? fm.createDirectory(at: support, withIntermediateDirectories: true)
        Directory.spare = support.appendingPathComponent("somafm.json")
        scenes = Scenes(support.appendingPathComponent("scenes"))
        if let d = try? Data(contentsOf: support.appendingPathComponent("favoris.json")), let s = try? JSONDecoder().decode([Station].self, from: d) { stars = s }
        sceneNames = scenes.names()
        params = Mood.apply(0, to: Params())
        if let s = Scenes(support).load("derniere") { params = s.params; takes = s.takes }
        engine.tape = tape; engine.set(params); for i in 0..<3 { engine.set(takes[i], at: i) }
        output = Output(engine)
        output.start(silent: ProcessInfo.processInfo.environment["BRUME_MUTE"] != nil)
        plug(); Device.watch { [weak self] in self?.plug() }
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }; RunLoop.main.add(t, forMode: .common); clock = t
        find()
    }

    func say(_ s: String, _ u: URL? = nil) {
        message = s; file = u
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) { [weak self] in if self?.message == s { self?.message = ""; self?.file = nil } }
    }

    // MARK: sortie

    @Published private(set) var devices: [Device] = []
    @Published private(set) var device: Device?
    /// La carte choisie ; vide = celle du Mac. Gardée même débranchée : elle reprend dès son retour.
    @Published private(set) var wanted = UserDefaults.standard.string(forKey: "sortie") ?? ""
    func choose(output uid: String) { wanted = uid; UserDefaults.standard.set(uid, forKey: "sortie"); plug() }
    private func plug() {
        devices = Device.all()
        guard let d = devices.first(where: { $0.uid == wanted }) ?? Device.standard() ?? devices.first else { device = nil; say("Aucune sortie audio sur ce Mac."); return }
        if d == device, output.running { return }
        do { try output.use(d); device = d } catch { device = nil; say("« \(d.name) » ne démarre pas (\((error as NSError).code)). Choisis une autre SORTIE.") }
    }

    // MARK: radio

    func find() {
        search += 1; let k = search; starry = false
        pool = []; page = 0; stations = []; current = nil; dialNote = field ? "les micros s'ouvrent…" : "recherche des stations…"
        let done: ([Station]?) -> Void = { [weak self] l in DispatchQueue.main.async {
            guard let self, k == self.search else { return }
            self.show(l ?? [])
            self.dialNote = l == nil ? "annuaire injoignable · vérifie la connexion" : "aucune station pour ce choix"
        } }
        if field { Directory.fields(theme: Directory.places[theme].1, done: done) }
        else {
            let w = words.trimmingCharacters(in: .whitespaces)
            let genre = Directory.genres[shelf].1, country = Directory.countries[land].1
            if w.isEmpty, !genre.isEmpty { Directory.genre(genre, country: country, done: done) } else { Directory.radios(tag: "", country: country, text: w, done: done) }
        }
    }
    private var pool: [Station] = []
    @Published private(set) var page = 0
    var pages: Int { max(1, (pool.count + Directory.page - 1) / Directory.page) }
    /// Une longue liste se range en pages de 24 ; on ouvre celle de la station écoutée.
    private func show(_ l: [Station]) { pool = l; turn(to: (l.firstIndex { $0.id == station?.id } ?? 0) / Directory.page) }
    func turn(to p: Int) {
        page = (p + pages) % pages; stations = Array(pool.dropFirst(page * Directory.page).prefix(Directory.page))
        current = stations.firstIndex { $0.id == station?.id }; if let c = current { needleGoal = spot(c) }
    }
    func showStars() { search += 1; starry = true; show(stars); dialNote = "aucun favori · ★ garde la station écoutée" }
    func star() { guard let s = station else { return }; if let i = stars.firstIndex(where: { $0.id == s.id }) { stars.remove(at: i) } else { stars.insert(s, at: 0) }; if starry { showStars() } }
    func spot(_ i: Int) -> Double { Draw.spot(i, stations.count) }

    func tune(_ i: Int) {
        guard stations.indices.contains(i) else { return }
        ticket += 1; let k = ticket, s = stations[i]
        stream?.stop(); stream = nil; tape.retune()
        current = i; station = s; needleGoal = spot(i); song = ""; air = "accord…"; onAir = false
        Directory.resolve(s) { [weak self] u in DispatchQueue.main.async {
            guard let self, k == self.ticket else { return }
            guard let u else { self.air = "son introuvable"; if self.travel { self.hop() }; return }
            self.stream = RadioStream(u, tape: self.tape, report: { st in DispatchQueue.main.async {
                guard k == self.ticket else { return }
                switch st {
                case .tuning: self.air = "accord…"
                case .playing: self.air = "à l'antenne"; self.onAir = true
                case .ended: self.air = "terminé"; self.onAir = false; if s.field { self.hop() }
                case .failed(let why): self.air = why; self.onAir = false; if self.travel { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if k == self.ticket { self.hop() } } }
                }
            } }, title: { t in DispatchQueue.main.async { if k == self.ticket { self.song = t } } })
        } }
    }
    func hush() { ticket += 1; stream?.stop(); stream = nil; tape.retune(); onAir = false; air = station == nil ? "" : "coupée" }
    func toggleRadio() { if stream != nil { hush() } else if let c = current ?? stations.indices.first { tune(c) } }
    func hop() { guard !stations.isEmpty else { return }; tune(stations.count == 1 ? 0 : (0..<stations.count).filter { $0 != current }.randomElement()!) }
    func move(_ d: Int) {
        guard !stations.isEmpty else { return }
        let i = (current ?? (d > 0 ? -1 : stations.count)) + d
        if stations.indices.contains(i) { tune(i) } else { turn(to: page + d); tune(d > 0 ? 0 : stations.count - 1) }
    }

    // MARK: prises

    func capture(_ i: Int, auto: Bool = false) {
        let (l, r) = tape.last(auto ? min(grab, tape.sinceTune) : grab)
        guard l.count > Int(0.5 * SR) else { if !auto { say("La bande est vide : choisis d'abord une station sur le cadran.") }; return }
        guard let t = Take.make(l: l, r: r, name: song.isEmpty ? (station?.name ?? "radio") : "\(song) · \(station?.name ?? "")", licence: station?.licence ?? "") else { if !auto { say("Rien à prendre : la bande est muette à cet endroit.") }; return }
        put(t, i)
    }
    func put(_ t: Take?, _ i: Int) {
        before[i] = takes[i]; canUndo[i] = before[i] != nil
        takes[i] = t; engine.set(t, at: i); params.layers[i].from = 0; params.layers[i].to = 1
        if t != nil { playing = true }
    }
    func undo(_ i: Int) { guard let b = before[i] else { return }; put(b, i) }
    func open(_ u: URL, _ i: Int) {
        say("Lecture de \(u.lastPathComponent)…")
        DispatchQueue.global(qos: .userInitiated).async {
            let t = Take.load(u)
            DispatchQueue.main.async { if let t { self.put(t, i); self.say(t.seconds >= Take.longest - 1 ? "Les 3 premières minutes sont chargées." : "") } else { self.say("Ce fichier n'a pas de son lisible.") } }
        }
    }
    func choose(_ i: Int) {
        let p = NSOpenPanel(); p.allowedContentTypes = [.audio, .movie]; p.message = "Un son pour la nappe \(i + 1)"
        if p.runModal() == .OK, let u = p.url { open(u, i) }
    }

    private func tick() {
        guard relay > 0, onAir, playing || takes.allSatisfy({ $0 == nil }) else { return }
        sinceRelay += 0.5
        guard sinceRelay >= relay, tape.sinceTune >= min(grab, relay) else { return }
        sinceRelay = 0
        let free = (0..<3).map { (nextLayer + $0) % 3 }.first { !params.layers[$0].freeze }
        guard let i = free else { return }
        nextLayer = (i + 1) % 3; capture(i, auto: true)
        if travel { hop() }
    }

    // MARK: enregistrer

    private func stamp(_ kind: String) -> URL {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd_HH'h'mm'm'ss"
        return music.appendingPathComponent("Brume_\(f.string(from: Date()))_\(kind).wav")
    }
    private var recordURL: URL?
    func toggleRecord() {
        if recording != nil {
            let ok = output.stopRecording(); recording = nil
            say(ok ? "Gardé : \(recordURL?.lastPathComponent ?? "")" : "L'enregistrement n'a pas pu être écrit en entier.", recordURL)
        } else {
            let u = stamp("jeu")
            do { try output.record(u); recordURL = u; recording = Date() } catch { say("Impossible d'enregistrer : \(error.localizedDescription)") }
        }
    }
    func export(_ minutes: Double) {
        guard exporting == nil else { return }
        guard takes.contains(where: { $0 != nil }) else { say("Aucune prise à rendre : remplis d'abord une nappe."); return }
        let auto = stamp("\(Int(minutes))min"), panel = NSSavePanel()
        try? FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)
        panel.title = "Enregistrer le rendu"; panel.prompt = "Rendre"; panel.message = "\(Int(minutes)) min · WAV stéréo 24 bits 48 kHz"
        panel.allowedContentTypes = [.wav]; panel.nameFieldStringValue = auto.lastPathComponent; panel.canCreateDirectories = true
        panel.directoryURL = UserDefaults.standard.string(forKey: "dossierRendu").map { URL(fileURLWithPath: $0) } ?? music
        guard panel.runModal() == .OK, let u = panel.url else { return }
        UserDefaults.standard.set(u.deletingLastPathComponent().path, forKey: "dossierRendu")
        let p = params, t = takes; exporting = 0; cancelExport = false
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Result { try Output.export(p, t, seconds: minutes * 60, to: u) { x in DispatchQueue.main.async { if self.exporting != nil { self.exporting = x } }; return !self.cancelExport } }
            DispatchQueue.main.async {
                self.exporting = nil
                switch r { case .success(true): self.say("Rendu : \(u.lastPathComponent)", u); case .success(false): self.say("Rendu arrêté."); case .failure(let e): self.say("Rendu impossible : \(e.localizedDescription)") }
            }
        }
    }
    func stopExport() { cancelExport = true }

    // MARK: scènes

    func ask(_ title: String, _ text: String, _ ok: String, field: String?) -> String? {
        let a = NSAlert(); a.messageText = title; a.informativeText = text; a.addButton(withTitle: ok); a.addButton(withTitle: "Annuler")
        let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24)); if let field { f.stringValue = field; a.accessoryView = f; a.window.initialFirstResponder = f }
        guard a.runModal() == .alertFirstButtonReturn else { return nil }
        return field == nil ? "oui" : f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    func saveScene() {
        guard let n = ask("Garder la scène", "Les réglages et les trois prises.", "Garder", field: "Scène \(sceneNames.count + 1)"), !n.isEmpty, !n.hasPrefix(".") else { return }
        if sceneNames.contains(n), ask("Remplacer « \(n) » ?", "L'ancienne scène de ce nom sera perdue.", "Remplacer", field: nil) == nil { return }
        do { try scenes.save(n, params, takes); sceneNames = scenes.names(); say("Scène « \(n) » gardée.") } catch { say("La scène n'a pas pu être gardée : \(error.localizedDescription)") }
    }
    func openScene(_ n: String) {
        guard let s = scenes.load(n) else { say("Cette scène ne s'ouvre pas."); return }
        for i in 0..<3 { put(s.takes[i], i) }
        params = s.params; playing = true; say("Scène « \(n) ».")
    }
    func trashScene(_ n: String) {
        guard ask("Mettre « \(n) » à la corbeille ?", "Elle reste récupérable dans la corbeille du Mac.", "Corbeille", field: nil) != nil else { return }
        do { try scenes.trash(n); sceneNames = scenes.names() } catch { say("Impossible : \(error.localizedDescription)") }
    }

    func quit() {
        if recording != nil { _ = output.stopRecording() }
        cancelExport = true; stream?.stop(); output.stop()
        try? Scenes(support).save("derniere", params, takes)
    }

    /// Vrai si la touche a servi.
    func key(_ e: NSEvent) -> Bool {
        if e.modifierFlags.intersection([.command, .control, .option]) != [] || NSApp.keyWindow?.firstResponder is NSText { return false }
        switch e.keyCode {
        case 49: playing.toggle()
        case 18: capture(0)
        case 19: capture(1)
        case 20: capture(2)
        case 15: toggleRecord()
        case 123: move(-1)
        case 124: move(1)
        default: return false
        }
        return true
    }
}
