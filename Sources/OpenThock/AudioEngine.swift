import AVFoundation
import OpenThockCore

/// Low-latency playback of pre-rendered keystroke samples.
///
/// Built-in packs are synthesized ahead of time. Custom packs are decoded from
/// their audio files on first use. Either way, the playback path only picks a
/// buffer and hands it to an `AVAudioPlayerNode`; a pool of nodes lets rapid
/// keystrokes overlap without cutting each other off.
final class AudioEngine {
    private struct PackBuffers {
        var down: [KeyGroup: [StrikeTier: [AVAudioPCMBuffer]]] = [:]
        var upByGroup: [KeyGroup: [AVAudioPCMBuffer]] = [:]
        var globalUp: [AVAudioPCMBuffer] = []

        func downPool(group: KeyGroup, tier: StrikeTier) -> [AVAudioPCMBuffer] {
            if let pool = down[group]?[tier], !pool.isEmpty {
                return pool
            }
            if let pool = down[group]?[.medium], !pool.isEmpty {
                return pool
            }
            if let pool = down[.alpha]?[tier], !pool.isEmpty {
                return pool
            }
            if let pool = down[.alpha]?[.medium], !pool.isEmpty {
                return pool
            }
            for tiers in down.values {
                if let pool = tiers[tier], !pool.isEmpty {
                    return pool
                }
            }
            return allDown
        }

        func upPool(group: KeyGroup) -> [AVAudioPCMBuffer] {
            if let pool = upByGroup[group], !pool.isEmpty {
                return pool
            }
            if !globalUp.isEmpty {
                return globalUp
            }
            return upByGroup.values.first ?? []
        }

        var allDown: [AVAudioPCMBuffer] {
            down.values.flatMap { $0.values.flatMap { $0 } }
        }
    }

    private let engine = AVAudioEngine()
    private let format: AVAudioFormat
    private var players: [AVAudioPlayerNode] = []
    private var cursor = 0
    private var cache: [String: PackBuffers] = [:]
    private var volume: Float = 0.5
    private var engineStarted = false

    init() {
        format = AVAudioFormat(
            standardFormatWithSampleRate: Synthesizer.sampleRate,
            channels: 1
        )!

        for _ in 0..<16 {
            let player = AVAudioPlayerNode()
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: format)
            players.append(player)
        }

        engine.mainMixerNode.outputVolume = 0
        engine.prepare()
    }

    func setVolume(_ value: Double) {
        volume = Float(min(1, max(0, value)))
        engine.mainMixerNode.outputVolume = pow(volume, 1.6)
    }

    /// Renders or decodes and caches every variant for a pack. Safe to call
    /// often; the work only happens the first time a pack is used.
    func prepare(_ pack: SoundPack) {
        guard cache[pack.id] == nil else { return }

        if let profile = pack.profile {
            cache[pack.id] = synthesizedBuffers(for: profile)
        } else {
            cache[pack.id] = customBuffers(for: pack)
        }
    }

    func play(
        _ pack: SoundPack,
        keyUp: Bool,
        group: KeyGroup = .alpha,
        tier: StrikeTier = .medium,
        variation: Bool,
        spatial: Bool,
        preview: Bool = false
    ) {
        prepare(pack)
        guard let packBuffers = cache[pack.id] else { return }

        let pool = keyUp
            ? packBuffers.upPool(group: group)
            : packBuffers.downPool(group: group, tier: tier)
        guard !pool.isEmpty else { return }

        let index: Int
        if variation && pool.count > 1 {
            index = Int.random(in: 0..<pool.count)
        } else {
            index = pool.count / 2
        }

        startEngineIfNeeded()
        guard engine.isRunning else { return }

        let player = players[cursor]
        cursor = (cursor + 1) % players.count

        player.stop()
        if spatial {
            player.pan = Float.random(in: -0.32...0.32)
            player.volume = Float.random(in: 0.90...1.0)
        } else {
            player.pan = 0
            player.volume = 1
        }
        player.scheduleBuffer(pool[index], at: nil, options: [], completionHandler: nil)
        player.play()

        if preview {
            // The node is reused after 16 hits; nothing else to do.
        }
    }

    func clearCache() {
        cache.removeAll()
    }

    func invalidate(packID: String) {
        cache.removeValue(forKey: packID)
    }

    func stop() {
        for player in players {
            player.stop()
        }
        if engine.isRunning {
            engine.stop()
        }
        engineStarted = false
    }

    // MARK: - Built-in synthesis

    private func synthesizedBuffers(for profile: SwitchProfile) -> PackBuffers {
        let scales = Synthesizer.pitchScales(variation: true)
        let baseSeed = Synthesizer.seed(for: profile.id)

        var down: [AVAudioPCMBuffer] = []
        var up: [AVAudioPCMBuffer] = []

        for (index, scale) in scales.enumerated() {
            let seed = baseSeed &+ UInt64(index &* 7_919)

            let downSamples = Synthesizer.render(
                profile: profile,
                keyUp: false,
                pitchScale: scale,
                seed: seed
            )
            if let buffer = makeBuffer(from: downSamples) {
                down.append(buffer)
            }

            let upSamples = Synthesizer.render(
                profile: profile,
                keyUp: true,
                pitchScale: scale,
                seed: seed &+ 1_013
            )
            if let buffer = makeBuffer(from: upSamples) {
                up.append(buffer)
            }
        }

        var buffers = PackBuffers()
        buffers.down[.alpha] = [.medium: down]
        buffers.globalUp = up
        return buffers
    }

    // MARK: - Custom samples

    private func customBuffers(for pack: SoundPack) -> PackBuffers {
        var buffers = PackBuffers()

        for url in pack.downFiles {
            let tier = StrikeTier.detect(in: url.lastPathComponent) ?? .medium
            let group = KeyGroup.detect(in: url.lastPathComponent) ?? .alpha

            if let buffer = loadAudioFile(url) {
                var tiers = buffers.down[group] ?? [:]
                tiers[tier, default: []].append(buffer)
                buffers.down[group] = tiers
            }
        }

        for url in pack.upFiles {
            let group = KeyGroup.detect(in: url.lastPathComponent)

            if let buffer = loadAudioFile(url) {
                if let group {
                    buffers.upByGroup[group, default: []].append(buffer)
                } else {
                    buffers.globalUp.append(buffer)
                }
            }
        }

        if buffers.globalUp.isEmpty && buffers.upByGroup.isEmpty {
            buffers.globalUp = buffers.allDown.compactMap(deriveRelease)
        }

        return buffers
    }

    private func loadAudioFile(_ url: URL) -> AVAudioPCMBuffer? {
        do {
            let file = try AVAudioFile(forReading: url)
            let sourceFormat = file.processingFormat
            let maxFrames = AVAudioFrameCount(
                min(file.length, Int64(sourceFormat.sampleRate * 3.0))
            )
            guard maxFrames > 0,
                  let input = AVAudioPCMBuffer(
                      pcmFormat: sourceFormat,
                      frameCapacity: maxFrames
                  ) else {
                return nil
            }

            try file.read(into: input, frameCount: maxFrames)
            guard input.frameLength > 0 else { return nil }

            let buffer: AVAudioPCMBuffer
            if sourceFormat.sampleRate == format.sampleRate,
               sourceFormat.channelCount == 1 {
                buffer = input
            } else {
                buffer = try convert(input, from: sourceFormat)
            }

            finalize(buffer)
            return buffer
        } catch {
            NSLog("OpenThock: could not load \(url.lastPathComponent): \(error)")
            return nil
        }
    }

    private func convert(
        _ input: AVAudioPCMBuffer,
        from sourceFormat: AVAudioFormat
    ) throws -> AVAudioPCMBuffer {
        guard let converter = AVAudioConverter(from: sourceFormat, to: format) else {
            throw ConversionError.unsupported
        }

        let ratio = format.sampleRate / sourceFormat.sampleRate
        let capacity = AVAudioFrameCount(Double(input.frameLength) * ratio) + 1_024
        guard let output = AVAudioPCMBuffer(
            pcmFormat: format,
            frameCapacity: capacity
        ) else {
            throw ConversionError.allocation
        }

        var supplied = false
        var conversionError: NSError?
        let status = converter.convert(to: output, error: &conversionError) { _, outStatus in
            if supplied {
                outStatus.pointee = .endOfStream
                return nil
            }
            supplied = true
            outStatus.pointee = .haveData
            return input
        }

        if let conversionError {
            throw conversionError
        }
        guard status != .error, output.frameLength > 0 else {
            throw ConversionError.failed
        }
        return output
    }

    /// Trim peaks, add short fades and keep custom recordings from clipping.
    private func finalize(_ buffer: AVAudioPCMBuffer) {
        guard let samples = buffer.floatChannelData?[0] else { return }
        let count = Int(buffer.frameLength)
        guard count > 1 else { return }

        var peak: Float = 0
        for index in 0..<count {
            peak = max(peak, abs(samples[index]))
        }
        if peak > 0.98 {
            let scale = 0.9 / peak
            for index in 0..<count {
                samples[index] *= scale
            }
        }

        let fadeIn = min(count, Int(0.0005 * format.sampleRate))
        if fadeIn > 1 {
            for index in 0..<fadeIn {
                samples[index] *= Float(index) / Float(fadeIn)
            }
        }

        let fadeOut = min(count, Int(0.005 * format.sampleRate))
        if fadeOut > 1 {
            for index in 0..<fadeOut {
                samples[count - 1 - index] *= Float(index) / Float(fadeOut)
            }
        }
    }

    /// Build a softer, shorter release from a key-down recording when the
    /// imported pack has no key-up samples.
    private func deriveRelease(from source: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let frames = max(1, Int(Double(source.frameLength) * 0.55))
        guard let output = AVAudioPCMBuffer(
            pcmFormat: format,
            frameCapacity: AVAudioFrameCount(frames)
        ), let sourceSamples = source.floatChannelData?[0],
           let outputSamples = output.floatChannelData?[0] else {
            return nil
        }

        output.frameLength = AVAudioFrameCount(frames)
        for index in 0..<frames {
            outputSamples[index] = sourceSamples[index] * 0.5
        }

        let fadeOut = max(2, frames / 3)
        for index in 0..<min(fadeOut, frames) {
            outputSamples[frames - 1 - index] *= Float(index) / Float(fadeOut)
        }
        return output
    }

    // MARK: - Engine

    private func startEngineIfNeeded() {
        guard !engineStarted else {
            if !engine.isRunning {
                do {
                    try engine.start()
                } catch {
                    NSLog("OpenThock: audio engine failed to restart: \(error)")
                }
            }
            return
        }

        do {
            try engine.start()
            engineStarted = true
        } catch {
            NSLog("OpenThock: audio engine failed to start: \(error)")
        }
    }

    private func makeBuffer(from samples: [Float]) -> AVAudioPCMBuffer? {
        guard !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(
                  pcmFormat: format,
                  frameCapacity: AVAudioFrameCount(samples.count)
              ),
              let channel = buffer.floatChannelData?[0] else {
            return nil
        }

        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { pointer in
            guard let base = pointer.baseAddress else { return }
            channel.update(from: base, count: samples.count)
        }
        return buffer
    }
}

private enum ConversionError: LocalizedError {
    case unsupported
    case allocation
    case failed

    var errorDescription: String? {
        switch self {
        case .unsupported: return "The audio converter does not support this format."
        case .allocation: return "Could not allocate the converted audio buffer."
        case .failed: return "The audio file could not be converted."
        }
    }
}
