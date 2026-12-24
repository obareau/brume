import Foundation

/// Une scène : les réglages et ses trois prises, dans un dossier lisible.
final class Scenes {
    let root: URL
    init(_ root: URL) { self.root = root }
    private struct Card: Codable { var name: String, takes: [String?], licences: [String?] }
    private func folder(_ name: String) -> URL { root.appendingPathComponent(name.replacingOccurrences(of: "/", with: "∕").replacingOccurrences(of: ":", with: "∶")) }

    func names() -> [String] {
        let d = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return d.compactMap { card($0)?.name }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
    private func card(_ u: URL) -> Card? { (try? Data(contentsOf: u.appendingPathComponent("scene.json"))).flatMap { try? JSONDecoder().decode(Card.self, from: $0) } }

    func save(_ name: String, _ p: Params, _ takes: [Take?]) throws {
        let fm = FileManager.default, to = folder(name), tmp = root.appendingPathComponent(".\(UUID().uuidString)")
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true); defer { try? fm.removeItem(at: tmp) }
        for (i, t) in takes.enumerated() { try t?.save(tmp.appendingPathComponent("prise-\(i + 1).wav")) }
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try e.encode(p).write(to: tmp.appendingPathComponent("reglages.json"))
        try e.encode(Card(name: name, takes: takes.map { $0?.name }, licences: takes.map { $0?.licence })).write(to: tmp.appendingPathComponent("scene.json"))
        if fm.fileExists(atPath: to.path) { _ = try fm.replaceItemAt(to, withItemAt: tmp) } else { try fm.moveItem(at: tmp, to: to) }
    }
    func load(_ name: String) -> (params: Params, takes: [Take?])? {
        let u = folder(name)
        guard let c = card(u), let d = try? Data(contentsOf: u.appendingPathComponent("reglages.json")), let p = decodeTolerant(d, over: Params()) else { return nil }
        return (p, (0..<3).map { i in i < c.takes.count && c.takes[i] != nil ? Take.load(u.appendingPathComponent("prise-\(i + 1).wav"), name: c.takes[i]!, raw: true, licence: c.licences[i] ?? "") : nil })
    }
    func trash(_ name: String) throws { try FileManager.default.trashItem(at: folder(name), resultingItemURL: nil) }
}
