import AVFoundation

/// Un morceau de son capté : radio, terrain ou fichier. Toujours en stéréo 48 kHz.
final class Take {
    let l: [Float], r: [Float]
    let name: String, licence: String, date: Date
    let peaks: [Float]
    var seconds: Double { Double(l.count) / SR }
    static let longest = 180.0

    init(l: [Float], r: [Float], name: String, licence: String = "", date: Date = Date()) {
        self.l = l; self.r = r; self.name = name; self.licence = licence; self.date = date
        let n = 300, w = max(1, l.count / n)
        peaks = (0..<n).map { k in
            var m: Float = 0
            for i in stride(from: min(l.count, k * w), to: min(l.count, (k + 1) * w), by: 3) { m = max(m, abs(l[i]), abs(r[i])) }
            return m
        }
    }

    /// Met la prise au bon niveau. Rien si elle est muette.
    static func make(l: [Float], r: [Float], name: String, licence: String = "") -> Take? {
        guard l.count > 2400, l.count == r.count else { return nil }
        var sum = 0.0, peak: Float = 0
        for i in 0..<l.count { sum += Double(l[i] * l[i] + r[i] * r[i]); peak = max(peak, abs(l[i]), abs(r[i])) }
        let rms = Float((sum / Double(2 * l.count)).squareRoot())
        guard peak > 0.003, rms.isFinite else { return nil }
        let g = min(0.126 / max(rms, 1e-6), 0.98 / peak)
        return Take(l: l.map { $0 * g }, r: r.map { $0 * g }, name: name, licence: licence)
    }

    static func load(_ url: URL, name: String? = nil, raw: Bool = false, licence: String = "") -> Take? {
        // AVAssetReader plutôt qu'AVAudioFile : il lit aussi l'Opus des M4A de Suno.
        let asset = AVURLAsset(url: url)
        guard let track = asset.tracks(withMediaType: .audio).first, let reader = try? AVAssetReader(asset: asset) else { return nil }
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: SR, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false])
        reader.add(out)
        reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: longest, preferredTimescale: 48000))
        guard reader.startReading() else { return nil }
        var l: [Float] = [], r: [Float] = []
        while let b = out.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(b) else { continue }
            let bytes = CMBlockBufferGetDataLength(block)
            var tmp = [Float](repeating: 0, count: bytes / 4)
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: tmp.count * 4, destination: &tmp)
            for i in 0..<(tmp.count / 2) { l.append(tmp[2 * i]); r.append(tmp[2 * i + 1]) }
        }
        let title = name ?? url.deletingPathExtension().lastPathComponent
        return raw ? (l.isEmpty ? nil : Take(l: l, r: r, name: title, licence: licence)) : make(l: l, r: r, name: title, licence: licence)
    }

    func save(_ url: URL) throws {
        let f = try WavFile(url)
        l.withUnsafeBufferPointer { a in r.withUnsafeBufferPointer { b in f.write(a.baseAddress!, b.baseAddress!, l.count) } }
        if f.failed { throw NSError(domain: "Brume", code: 1, userInfo: [NSLocalizedDescriptionKey: "écriture impossible"]) }
    }
}

/// Un WAV stéréo 24 bits 48 kHz.
final class WavFile {
    private let file: AVAudioFile
    private(set) var failed = false
    private(set) var frames = 0
    init(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: SR, AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 24, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false], commonFormat: .pcmFormatFloat32, interleaved: false)
    }
    func write(_ l: UnsafePointer<Float>, _ r: UnsafePointer<Float>, _ count: Int) {
        var at = 0
        while at < count {
            let n = min(65536, count - at)
            guard let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(n)) else { failed = true; return }
            b.frameLength = AVAudioFrameCount(n)
            b.floatChannelData![0].update(from: l + at, count: n); b.floatChannelData![1].update(from: r + at, count: n)
            do { try file.write(from: b) } catch { failed = true; return }
            at += n
        }
        frames += count
    }
}
