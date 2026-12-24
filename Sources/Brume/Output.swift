import AVFoundation

/// Anneau stéréo entre le fil qui calcule et la carte son.
final class Ring {
    private let cap = 32768, l = buf(32768), r = buf(32768)
    private var w = 0, rd = 0
    private let lock: os_unfair_lock_t = { let p = os_unfair_lock_t.allocate(capacity: 1); p.initialize(to: os_unfair_lock()); return p }()
    deinit { l.deallocate(); r.deallocate(); lock.deallocate() }
    var filled: Int { os_unfair_lock_lock(lock); defer { os_unfair_lock_unlock(lock) }; return w - rd }
    func write(_ a: Buf, _ b: Buf, _ n: Int) {
        os_unfair_lock_lock(lock); let at = w; os_unfair_lock_unlock(lock)
        for i in 0..<n { l[(at + i) & (cap - 1)] = a[i]; r[(at + i) & (cap - 1)] = b[i] }
        os_unfair_lock_lock(lock); w = at + n; os_unfair_lock_unlock(lock)
    }
    func read(_ a: Buf, _ b: Buf, _ n: Int) -> Bool {
        os_unfair_lock_lock(lock); let at = rd, m = min(n, w - rd); os_unfair_lock_unlock(lock)
        for i in 0..<m { a[i] = l[(at + i) & (cap - 1)]; b[i] = r[(at + i) & (cap - 1)] }
        if m < n { for i in m..<n { a[i] = 0; b[i] = 0 } }
        os_unfair_lock_lock(lock); rd = at + m; os_unfair_lock_unlock(lock)
        return m == n
    }
}

/// Le moteur calcule un peu en avance (≈ 130 ms) sur son propre fil : les grandes
/// transformées ne peuvent donc pas faire craquer la sortie.
final class Output {
    let engine: Engine
    private let ring = Ring(), av = AVAudioEngine(), queue = DispatchQueue(label: "brume.disque")
    private var node: AVAudioSourceNode?, alive = true
    private let lock = NSLock(); private var wav: WavFile?
    private(set) var misses = 0, pulled = 0
    private(set) var device: Device?

    init(_ e: Engine) { engine = e }

    var running: Bool { av.isRunning }

    func start(silent: Bool) {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: SR, channels: 2)!
        let node = AVAudioSourceNode(format: fmt) { [ring, weak self] _, _, n, abl in
            let b = UnsafeMutableAudioBufferListPointer(abl)
            self?.pulled += Int(n)
            guard b.count > 1, let l = b[0].mData, let r = b[1].mData else { return noErr }
            if !ring.read(l.assumingMemoryBound(to: Float.self), r.assumingMemoryBound(to: Float.self), Int(n)) { self?.misses += 1 }
            return noErr
        }
        self.node = node
        av.attach(node); av.connect(node, to: av.mainMixerNode, format: fmt)
        av.mainMixerNode.outputVolume = silent ? 0 : 1
        let t = Thread { [weak self] in
            let l = buf(Engine.block), r = buf(Engine.block)
            while let s = self, s.alive {
                if s.ring.filled < 6144 { s.step(l, r) } else { usleep(3000) }
            }
            l.deallocate(); r.deallocate()
        }
        t.qualityOfService = .userInteractive; t.stackSize = 1 << 21; t.name = "brume.moteur"; t.start()
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: av, queue: .main) { [weak self] _ in
            guard let self, self.alive, let d = self.device else { return }
            try? self.use(d)
        }
    }

    /// Branche la machine sur une carte son.
    func use(_ d: Device) throws {
        av.stop()
        var id = d.id
        guard let unit = av.outputNode.audioUnit else { throw NSError(domain: "Brume", code: 3, userInfo: [NSLocalizedDescriptionKey: "aucune sortie"]) }
        let e = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        guard e == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(e)) }
        // Toujours en stéréo, sur les deux premières voies : une interface à 18 sorties ne brouille rien.
        let rate = av.outputNode.outputFormat(forBus: 0).sampleRate
        av.connect(av.mainMixerNode, to: av.outputNode, format: AVAudioFormat(standardFormatWithSampleRate: rate > 0 ? rate : SR, channels: 2))
        av.prepare(); try av.start()
        device = d
    }

    private func step(_ l: Buf, _ r: Buf) {
        engine.render(l, r, Engine.block)
        ring.write(l, r, Engine.block)
        lock.lock(); let w = wav; lock.unlock()
        if let w {
            let a = Array(UnsafeBufferPointer(start: l, count: Engine.block)), b = Array(UnsafeBufferPointer(start: r, count: Engine.block))
            queue.async { w.write(a, b, a.count) }
        }
    }

    func record(_ url: URL) throws { let w = try WavFile(url); lock.lock(); wav = w; lock.unlock() }
    /// Rend vrai si tout est bien sur le disque.
    func stopRecording() -> Bool { lock.lock(); let w = wav; wav = nil; lock.unlock(); queue.sync {}; return w.map { !$0.failed && $0.frames > 0 } ?? false }
    func stop() { alive = false; av.stop() }

    /// Rend la scène plus vite que le temps réel, sans la radio, avec un début et une fin fondus.
    static func export(_ p: Params, _ takes: [Take?], seconds: Double, to url: URL, progress: (Double) -> Bool) throws -> Bool {
        let e = Engine(); e.set(p); for i in 0..<3 { e.set(takes[i], at: i) }; e.set(playing: true)
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).wav")
        let l = buf(Engine.block), r = buf(Engine.block); defer { l.deallocate(); r.deallocate(); try? FileManager.default.removeItem(at: tmp) }
        do {
            let f = try WavFile(tmp), total = Int(seconds * SR), edge = min(6 * SR, seconds * SR / 4)
            for _ in 0..<Int(4 * SR / Double(Engine.block)) { e.render(l, r, Engine.block) }      // la machine se remplit
            var at = 0
            while at < total {
                e.render(l, r, Engine.block)
                let n = min(Engine.block, total - at)
                for i in 0..<n { let t = Double(at + i), g = Float(min(1, t / edge, (Double(total) - t) / edge)); l[i] *= g; r[i] *= g }
                f.write(l, r, n); at += n
                if f.failed { throw NSError(domain: "Brume", code: 2, userInfo: [NSLocalizedDescriptionKey: "le disque a refusé l'écriture"]) }
                if (at / Engine.block) % 64 == 0, !progress(Double(at) / Double(total)) { return false }
            }
        }
        if FileManager.default.fileExists(atPath: url.path) { _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp) } else { try FileManager.default.moveItem(at: tmp, to: url) }
        return true
    }
}
