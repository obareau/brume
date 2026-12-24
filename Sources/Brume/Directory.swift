import Foundation

/// Une station de l'aiguille : une radio, ou un enregistrement de terrain.
struct Station: Codable, Equatable, Identifiable {
    var id: String, name: String, url: String, place = "", tags = "", licence = "", field = false
    /// Sans la qualité entre parenthèses : « Groove Salad (128k MP3) » et « (256k MP3) » sont la même radio.
    static func plain(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s*\((?=[^)]*(\d+\s*k|mp3|aac))[^)]*\)\s*$"#, with: "", options: [.regularExpression, .caseInsensitive])
    }
}

/// Radio Browser (annuaire libre), la liste officielle de SomaFM et radio aporee maps (sons de terrain, via archive.org).
enum Directory {
    /// Un genre : son nom et ce qu'on demande, dans l'ordre, séparé par « | ».
    /// Un mot seul est une étiquette de l'annuaire ; « nom: » cherche dans les noms ; « soma: » prend la liste de SomaFM, entière ou quelques chaînes.
    static let genres: [(String, String)] = [("SomaFM", "soma:"), ("Ambient", "ambient"),
        ("Dark ambient", "soma:darkzone,doomed,dronezone|nom:dark ambient|dark ambient|nom:ritual ambient|nom:drone ambient|nom:dark / doom"),
        ("Drone", "drone"), ("Industrial", "industrial"), ("Gothic", "gothic"), ("Rock", "rock"), ("Soul", "soul"), ("Électro", "electronic"), ("Reggae", "reggae"), ("Classique", "classical"), ("Voix", "talk"), ("Infos", "news"),
        ("Opéra", "opera"), ("Chants sacrés", "gregorian"), ("Jazz", "jazz"), ("Folk", "folk"), ("Expérimental", "experimental"), ("Techno", "techno"), ("Au hasard", "")]
    static let places: [(String, String)] = [("Pluie", "rain"), ("Oiseaux", "birds"), ("Eau", "water"), ("Mer", "sea"), ("Vent", "wind"), ("Forêt", "forest"),
        ("Orage", "thunder"), ("Ville", "street"), ("Trains", "train"), ("Machines", "machine"), ("Cloches", "bells"), ("Souterrain", "underground")]
    static let countries: [(String, String)] = [("Tous pays", ""), ("France", "FR"), ("Belgique", "BE"), ("Suisse", "CH"), ("Canada", "CA"), ("Allemagne", "DE"), ("Royaume-Uni", "GB"),
        ("Italie", "IT"), ("Espagne", "ES"), ("Portugal", "PT"), ("Norvège", "NO"), ("Islande", "IS"), ("Pologne", "PL"), ("Grèce", "GR"), ("Turquie", "TR"), ("Maroc", "MA"), ("Mali", "ML"),
        ("Sénégal", "SN"), ("Égypte", "EG"), ("Iran", "IR"), ("Inde", "IN"), ("Japon", "JP"), ("Corée du Sud", "KR"), ("Mongolie", "MN"), ("Indonésie", "ID"), ("Brésil", "BR"), ("Argentine", "AR"), ("États-Unis", "US"), ("Australie", "AU")]
    static let page = 24
    private static let hosts = ["de1.api.radio-browser.info", "fi1.api.radio-browser.info", "all.api.radio-browser.info"]
    private static var lastPages: [String: Int] = [:]

    private static func get(_ url: URL, _ done: @escaping (Data?) -> Void) {
        var r = URLRequest(url: url, timeoutInterval: 12); r.setValue("radio-client/1.0", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: r) { d, h, _ in
            done((h as? HTTPURLResponse)?.statusCode == 200 ? d : nil)
        }.resume()
    }

    /// Toutes les stations d'un genre, sans doublons. Rien (nil) seulement si aucune demande n'a abouti.
    static func genre(_ query: String, country: String, done: @escaping ([Station]?) -> Void) {
        var left = query.components(separatedBy: "|"), all: [Station] = [], reached = false
        func next() {
            guard !left.isEmpty else { done(reached ? merge(all) : nil); return }
            let q = left.removeFirst(), take: ([Station]?) -> Void = { l in if let l { reached = true; all += l }; next() }
            if q.hasPrefix("soma:") { soma(q.dropFirst(5).split(separator: ",").map(String.init), take) }
            else if q.hasPrefix("nom:") { radios(tag: "", country: country, text: String(q.dropFirst(4)), done: take) }
            else { radios(tag: q, country: country, text: "", done: take) }
        }
        next()
    }
    static func merge(_ l: [Station]) -> [Station] { var seen = Set<String>(); return l.filter { seen.insert(Station.plain($0.name).lowercased()).inserted } }

    /// La liste officielle de SomaFM, les chaînes les plus écoutées d'abord.
    private static func soma(_ only: [String], _ done: @escaping ([Station]?) -> Void) {
        get(URL(string: "https://somafm.com/channels.json")!) { d in done(latest(d, spare: spare).map { l in only.isEmpty ? l : only.compactMap { id in l.first { $0.id == "soma:" + id } } }) }
    }
    /// Où garder la dernière bonne liste de SomaFM.
    static var spare: URL?
    /// La liste reçue si elle se lit (on la garde), sinon la dernière bonne.
    static func latest(_ d: Data?, spare: URL?) -> [Station]? {
        if let d, let l = parseSoma(d), !l.isEmpty { if let spare { try? d.write(to: spare, options: .atomic) }; return l }
        return spare.flatMap { try? Data(contentsOf: $0) }.flatMap(parseSoma)
    }
    static func parseSoma(_ d: Data) -> [Station]? {
        // Un titre de morceau contient parfois une tabulation ou un autre caractère de contrôle, interdit en JSON.
        let clean = Data(d.map { $0 < 32 ? 32 : $0 })
        guard let j = try? JSONSerialization.jsonObject(with: clean) as? [String: Any], let a = j["channels"] as? [[String: Any]] else { return nil }
        func ears(_ c: [String: Any]) -> Int { (c["listeners"] as? Int) ?? Int(c["listeners"] as? String ?? "") ?? 0 }
        return a.sorted { ears($0) > ears($1) }.compactMap { c in
            guard let id = c["id"] as? String, !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }), let t = c["title"] as? String else { return nil }
            return Station(id: "soma:" + id, name: t.hasPrefix("SomaFM") ? t : "SomaFM " + t, url: "https://ice1.somafm.com/\(id)-128-mp3", place: "San Francisco", tags: c["genre"] as? String ?? "")
        }
    }

    static func radios(tag: String, country: String, text: String, done: @escaping ([Station]?) -> Void) { radios(tag, country, text, hosts, done) }
    private static func radios(_ tag: String, _ country: String, _ text: String, _ left: [String], _ done: @escaping ([Station]?) -> Void) {
        guard let host = left.first else { done(nil); return }
        var c = URLComponents(string: "https://\(host)/json/stations/search")!
        c.queryItems = [("limit", "120"), ("hidebroken", "true"), ("order", tag.isEmpty && text.isEmpty ? "random" : "clickcount"), ("reverse", "true"),
                        ("tag", tag), ("countrycode", country), ("name", text)].filter { !$0.1.isEmpty }.map { URLQueryItem(name: $0.0, value: $0.1) }
        get(c.url!) { d in
            guard let d, let list = parseRadios(d) else { radios(tag, country, text, Array(left.dropFirst()), done); return }
            done(merge(list))
        }
    }
    static func parseRadios(_ d: Data) -> [Station]? {
        guard let a = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { return nil }
        var seen = Set<String>()
        return a.compactMap { s in
            let codec = (s["codec"] as? String ?? "").uppercased(), url = s["url_resolved"] as? String ?? ""
            let name = (s["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard ["MP3", "AAC", "AAC+"].contains(codec), (s["hls"] as? Int ?? 0) == 0, !url.contains(".m3u"), !url.contains(".pls"),
                  let u = URL(string: url), ["http", "https"].contains(u.scheme ?? ""), !name.isEmpty, seen.insert(name.lowercased()).inserted else { return nil }
            return Station(id: s["stationuuid"] as? String ?? url, name: name, url: url, place: s["country"] as? String ?? "",
                           tags: (s["tags"] as? String ?? "").split(separator: ",").prefix(3).joined(separator: ", "))
        }
    }

    static func fields(theme: String, done: @escaping ([Station]?) -> Void) {
        let q = "collection:radio-aporee-maps AND \(theme)", pages = max(1, min(lastPages[theme] ?? 1, 200))
        var c = URLComponents(string: "https://archive.org/advancedsearch.php")!
        c.queryItems = [("q", q), ("rows", "\(page)"), ("page", "\(Int.random(in: 1...pages))"), ("output", "json")].map { URLQueryItem(name: $0.0, value: $0.1) }
            + ["identifier", "title", "licenseurl", "creator"].map { URLQueryItem(name: "fl[]", value: $0) }
        get(c.url!) { d in
            guard let d, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let r = j["response"] as? [String: Any], let docs = r["docs"] as? [[String: Any]] else { done(nil); return }
            let n = (r["numFound"] as? Int ?? 0) / page
            DispatchQueue.main.async { lastPages[theme] = n }
            done(docs.compactMap { x in
                guard let id = x["identifier"] as? String else { return nil }
                let who = (x["creator"] as? String) ?? (x["creator"] as? [String])?.first ?? ""
                return Station(id: id, name: x["title"] as? String ?? id, url: "", place: who, licence: licence(x["licenseurl"] as? String ?? ""), field: true)
            })
        }
    }
    static func licence(_ url: String) -> String {
        if url.contains("publicdomain") { return "domaine public" }
        let p = url.split(separator: "/").map(String.init)
        guard let i = p.firstIndex(of: "licenses"), i + 1 < p.count else { return "licence à vérifier" }
        return "CC " + p[i + 1].uppercased()
    }

    /// L'adresse du son : directe pour une radio, à demander à archive.org pour le terrain.
    static func resolve(_ s: Station, done: @escaping (URL?) -> Void) {
        guard s.field else { done(URL(string: s.url)); return }
        get(URL(string: "https://archive.org/metadata/")!.appendingPathComponent(s.id)) { d in
            guard let d, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let files = j["files"] as? [[String: Any]],
                  let f = files.compactMap({ $0["name"] as? String }).first(where: { $0.lowercased().hasSuffix(".mp3") }) else { done(nil); return }
            done(URL(string: "https://archive.org/download/")!.appendingPathComponent(s.id).appendingPathComponent(f))
        }
    }
}
