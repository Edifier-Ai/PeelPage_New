import AVFoundation
import Foundation
import SwiftUI

enum AmbientTrack: String, CaseIterable, Identifiable, Sendable {
    case fireplace
    case snowfall
    case pencil
    case glacierWind
    case cafe

    var id: String { rawValue }

    var nameKey: String {
        switch self {
        case .fireplace: "editor.sound.fireplace"
        case .snowfall: "editor.sound.snowfall"
        case .pencil: "editor.sound.pencil"
        case .glacierWind: "editor.sound.glacier"
        case .cafe: "editor.sound.cafe"
        }
    }

    var systemImage: String {
        switch self {
        case .fireplace: "flame"
        case .snowfall: "snowflake"
        case .pencil: "pencil.line"
        case .glacierWind: "wind"
        case .cafe: "cup.and.saucer"
        }
    }
}

enum EditorSFX: String, CaseIterable, Sendable {
    case pagePeel
    case stickerPeel
    case stickerDrop
    case gachaTick
    case stamp
    case fishMunch
    case snackCrunch
    case penguinChirp
    case chime
    case fishChime

    var resourceName: String {
        switch self {
        case .pagePeel: "sfx_page_peel"
        case .stickerPeel: "sfx_procedural_sticker_peel"
        case .stickerDrop: "sfx_sticker_drop"
        case .gachaTick: "sfx_gacha_tick"
        case .stamp: "sfx_stamp"
        case .fishMunch: "sfx_fish_munch"
        case .snackCrunch: "sfx_procedural_snack_crunch"
        case .penguinChirp: "sfx_procedural_penguin_chirp"
        case .chime, .fishChime: "sfx_chime"
        }
    }

    var defaultVolume: Float {
        switch self {
        case .pagePeel: 0.62
        case .stickerPeel: 0.54
        case .stickerDrop: 0.68
        case .gachaTick: 0.58
        case .stamp: 0.78
        case .fishMunch: 0.72
        case .snackCrunch: 0.68
        case .penguinChirp: 0.56
        case .chime, .fishChime: 0.70
        }
    }
}

@MainActor
@Observable
final class SoundPlayer {
    static let shared = SoundPlayer()
    static let sfxMasterGain: Float = 0.42

    static func effectiveSFXVolume(_ baseVolume: Float) -> Float {
        min(max(baseVolume * sfxMasterGain, 0.05), 1.0)
    }

    private(set) var activeAmbient: AmbientTrack?
    var sfxEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: "peel.sfx.enabled") == nil { return true }
            return UserDefaults.standard.bool(forKey: "peel.sfx.enabled")
        }
        set {
            UserDefaults.standard.set(newValue, forKey: "peel.sfx.enabled")
        }
    }

    @ObservationIgnored private var engine = AVAudioEngine()
    @ObservationIgnored private var ambientNode = AVAudioPlayerNode()
    @ObservationIgnored private var sfxNode = AVAudioPlayerNode()
    @ObservationIgnored private var isEngineConfigured = false
    @ObservationIgnored private var isAudioSessionConfigured = false
    @ObservationIgnored private var cachedSoundData: [String: Data] = [:]
    @ObservationIgnored private var cachedAmbientBuffers: [AmbientTrack: AVAudioPCMBuffer] = [:]
    @ObservationIgnored private var activeSFXPlayers: [AVAudioPlayer] = []
    @ObservationIgnored private var ambientBeforeDictation: AmbientTrack?
    @ObservationIgnored private let sampleRate: Double = 22050
    @ObservationIgnored private let audioFormat = AVAudioFormat(standardFormatWithSampleRate: 22050, channels: 1)!
    @ObservationIgnored private let ambientFormat = AVAudioFormat(standardFormatWithSampleRate: 22050, channels: 2)!

    private init() {}

    func toggleAmbient(_ track: AmbientTrack, quietMode: Bool) {
        if quietMode {
            stopAmbient()
            return
        }
        if activeAmbient == track {
            stopAmbient()
        } else {
            startAmbient(track)
        }
    }

    func stopAmbient() {
        ambientBeforeDictation = nil
        ambientNode.stop()
        activeAmbient = nil
    }

    func syncQuietMode(_ quietMode: Bool) {
        if quietMode {
            stopAmbient()
            for player in activeSFXPlayers {
                player.stop()
            }
            activeSFXPlayers.removeAll()
        }
    }

    func pauseForDictation() {
        if let current = activeAmbient {
            ambientBeforeDictation = current
        }
        ambientNode.stop()
        activeAmbient = nil
        for player in activeSFXPlayers {
            player.stop()
        }
        activeSFXPlayers.removeAll()
        if engine.isRunning {
            engine.stop()
        }
        isAudioSessionConfigured = false
    }

    func resumeAfterDictation(quietMode: Bool? = nil) {
        let trackToResume = ambientBeforeDictation
        ambientBeforeDictation = nil
        isAudioSessionConfigured = false
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        let effectiveQuiet = quietMode ?? PeelHaptics.isQuietMode
        guard !effectiveQuiet else { return }
        if let track = trackToResume {
            startAmbient(track)
        } else {
            configureAudioSessionIfNeeded()
        }
    }

    func playSFX(_ sfx: EditorSFX, quietMode: Bool? = nil) {
        let effectiveQuiet = quietMode ?? PeelHaptics.isQuietMode
        guard !effectiveQuiet, sfxEnabled else { return }

        if playBundledWAV(named: sfx.resourceName, volume: sfx.defaultVolume) {
            return
        }

        // Graceful synthesized fallback if WAV asset is unavailable (e.g. headless preview/tests).
        playFallbackSynthesizedSFX(sfx)
    }

    func playBundledSFX(named resourceName: String, volume: Float = 0.7, quietMode: Bool? = nil) {
        let effectiveQuiet = quietMode ?? PeelHaptics.isQuietMode
        guard !effectiveQuiet, sfxEnabled else { return }
        _ = playBundledWAV(named: resourceName, volume: volume)
    }

    private func playBundledWAV(named resourceName: String, volume: Float) -> Bool {
        guard configureAudioSessionIfNeeded() else { return false }
        guard let data = soundData(for: resourceName) else { return false }

        // Prune finished players while keeping overlapping tactile sounds smooth (e.g. rapid gacha ticks).
        activeSFXPlayers.removeAll { !$0.isPlaying }
        if activeSFXPlayers.count >= 8, let oldest = activeSFXPlayers.first {
            oldest.stop()
            activeSFXPlayers.removeFirst()
        }

        do {
            let player = try AVAudioPlayer(data: data, fileTypeHint: AVFileType.wav.rawValue)
            player.volume = Self.effectiveSFXVolume(volume)
            player.prepareToPlay()
            if player.play() {
                activeSFXPlayers.append(player)
                return true
            }
            return false
        } catch {
            return false
        }
    }

    private func soundData(for resourceName: String) -> Data? {
        if let cached = cachedSoundData[resourceName] {
            return cached
        }
        if resourceName.hasPrefix("sfx_procedural_"),
           let procedural = makeProceduralWAVData(for: resourceName) {
            cachedSoundData[resourceName] = procedural
            return procedural
        }
        let cleanName = resourceName.hasSuffix(".wav")
            ? String(resourceName.dropLast(4))
            : resourceName
        let url = Bundle.main.url(forResource: cleanName, withExtension: "wav", subdirectory: "Sounds")
            ?? Bundle.main.url(forResource: cleanName, withExtension: "wav", subdirectory: "Resources/Sounds")
            ?? Bundle.main.url(forResource: cleanName, withExtension: "wav")
        guard let url, let data = try? Data(contentsOf: url) else {
            return nil
        }
        cachedSoundData[resourceName] = data
        return data
    }

    @discardableResult
    private func configureAudioSessionIfNeeded() -> Bool {
        do {
            // .ambient respects the hardware silent switch and mixes gently with user music.
            let session = AVAudioSession.sharedInstance()
            if !isAudioSessionConfigured || session.category != .ambient {
                try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
                isAudioSessionConfigured = true
            }
            try session.setActive(true)
            return true
        } catch {
            return false
        }
    }

    private func playFallbackSynthesizedSFX(_ sfx: EditorSFX) {
        configureEngineIfNeeded()
        guard engine.isRunning else { return }

        let buffer: AVAudioPCMBuffer?
        switch sfx {
        case .pagePeel:
            buffer = makeSoftNoiseTap(duration: 0.09, amplitude: 0.08)
        case .stickerPeel:
            buffer = makePCMBuffer(samples: synthesizeStickerPeelSamples())
        case .stickerDrop:
            buffer = makeToneBurst(frequency: 520, duration: 0.07, amplitude: 0.12)
        case .gachaTick:
            buffer = makeToneBurst(frequency: 840, duration: 0.035, amplitude: 0.09)
        case .stamp:
            buffer = makeToneBurst(frequency: 190, duration: 0.11, amplitude: 0.16)
        case .fishMunch:
            buffer = makeSoftNoiseTap(duration: 0.12, amplitude: 0.11)
        case .snackCrunch:
            buffer = makePCMBuffer(samples: synthesizeSnackCrunchSamples())
        case .penguinChirp:
            buffer = makePCMBuffer(samples: synthesizePenguinChirpSamples())
        case .chime, .fishChime:
            buffer = makeChimeBuffer()
        }
        guard let buffer else { return }
        if !sfxNode.isPlaying {
            sfxNode.play()
        }
        sfxNode.scheduleBuffer(buffer, completionHandler: nil)
    }

    private func makeProceduralWAVData(for resourceName: String) -> Data? {
        let samples: [Float]
        switch resourceName {
        case "sfx_procedural_sticker_peel":
            samples = synthesizeStickerPeelSamples()
        case "sfx_procedural_snack_crunch":
            samples = synthesizeSnackCrunchSamples()
        case "sfx_procedural_penguin_chirp":
            samples = synthesizePenguinChirpSamples()
        default:
            return nil
        }
        return encodeMono16BitWAV(samples: samples, sampleRate: Int(sampleRate))
    }

    private func makePCMBuffer(samples: [Float]) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(samples.count)
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: audioFormat, frameCapacity: frames),
              let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        for i in 0..<samples.count {
            channel[i] = samples[i]
        }
        return buffer
    }

    /// Gentle crisp three-nibble crunch when a snack lands in Pip's mouth.
    private func synthesizeSnackCrunchSamples() -> [Float] {
        let duration = 0.27
        let count = Int(sampleRate * duration)
        var out = [Float](repeating: 0, count: count)
        let nibbleStarts: [Double] = [0.004, 0.094, 0.182]
        let nibbleLen = 0.068
        var rng: UInt64 = 0x5049_5043_524E
        var fastLP: Float = 0
        var slowLP: Float = 0

        for i in 0..<count {
            let t = Double(i) / sampleRate
            rng &+= 0x9E37_79B9_7F4A_7C15
            var z = rng
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z = z ^ (z >> 31)
            let white = Float(Double(z & 0xFFFF) / 32767.5 - 1.0)

            fastLP = fastLP * 0.46 + white * 0.54
            slowLP = slowLP * 0.86 + white * 0.14
            let crispBand = fastLP - slowLP

            var sample: Float = 0
            for (idx, start) in nibbleStarts.enumerated() {
                let local = t - start
                guard local >= 0, local < nibbleLen else { continue }
                let u = local / nibbleLen
                let env = Float(sin(.pi * u) * pow(1.0 - u, 0.75))
                let pitch = (295.0 - 115.0 * u) * (1.0 + Double(idx) * 0.07)
                let woodyPop = Float(sin(2.0 * .pi * pitch * local)) * 0.15
                let gain: Float = idx == 1 ? 0.85 : 1.0
                sample += (crispBand * 0.34 + woodyPop) * env * gain
            }
            out[i] = max(-0.85, min(0.85, sample))
        }
        return out
    }

    /// Soft cozy baby-penguin coo / purr-trill on petting or happy tap.
    private func synthesizePenguinChirpSamples() -> [Float] {
        let duration = 0.21
        let count = Int(sampleRate * duration)
        var out = [Float](repeating: 0, count: count)
        var phase: Double = 0

        for i in 0..<count {
            let t = Double(i) / sampleRate
            let u = t / duration
            // Gentle rising-then-settling pitch contour: 510 Hz -> 735 Hz -> 645 Hz
            let arch = sin(.pi * min(1.0, u * 1.15))
            let freq = 510.0 + 225.0 * arch - 40.0 * u
            phase += 2.0 * .pi * freq / sampleRate

            let purrMod = 0.78 + 0.22 * sin(2.0 * .pi * 27.0 * t)
            let env = pow(sin(.pi * u), 1.25)
            let tone = sin(phase) * 0.20 + sin(phase * 2.0) * 0.042
            out[i] = Float(tone * purrMod * env)
        }
        return out
    }

    /// Subtle wax-paper adhesive release whisper when lifting / peeling a sticker.
    private func synthesizeStickerPeelSamples() -> [Float] {
        let duration = 0.135
        let count = Int(sampleRate * duration)
        var out = [Float](repeating: 0, count: count)
        var rng: UInt64 = 0x5045_454C_5354
        var lpFast: Float = 0
        var lpSlow: Float = 0
        var phase: Double = 0

        for i in 0..<count {
            let t = Double(i) / sampleRate
            let u = t / duration
            rng &+= 0x9E37_79B9_7F4A_7C15
            var z = rng
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z = z ^ (z >> 31)
            let white = Float(Double(z & 0xFFFF) / 32767.5 - 1.0)

            let cutoff = Float(0.32 + 0.34 * u)
            lpFast = lpFast * (1.0 - cutoff) + white * cutoff
            lpSlow = lpSlow * 0.88 + white * 0.12
            let paperWhisper = (lpFast - lpSlow) * 0.24

            let sweepFreq = 340.0 + 240.0 * u
            phase += 2.0 * .pi * sweepFreq / sampleRate
            let flexTone = Float(sin(phase)) * 0.045

            let env = Float(sin(.pi * u) * pow(1.0 - u * 0.45, 0.8))
            out[i] = (paperWhisper + flexTone) * env
        }
        return out
    }

    private func encodeMono16BitWAV(samples: [Float], sampleRate: Int) -> Data {
        let dataBytes = UInt32(samples.count * 2)
        let riffChunkSize = UInt32(36) + dataBytes
        let byteRate = UInt32(sampleRate * 2)
        var data = Data(capacity: 44 + Int(dataBytes))

        func appendASCII(_ s: String) { data.append(contentsOf: s.utf8) }
        func appendU32(_ v: UInt32) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        func appendU16(_ v: UInt16) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }

        appendASCII("RIFF")
        appendU32(riffChunkSize)
        appendASCII("WAVE")
        appendASCII("fmt ")
        appendU32(16)
        appendU16(1) // PCM
        appendU16(1) // Mono
        appendU32(UInt32(sampleRate))
        appendU32(byteRate)
        appendU16(2) // Block align
        appendU16(16) // Bits per sample
        appendASCII("data")
        appendU32(dataBytes)

        for sample in samples {
            let clamped = max(-1.0, min(1.0, sample))
            let pcm = Int16(clamped * 32767.0).littleEndian
            withUnsafeBytes(of: pcm) { data.append(contentsOf: $0) }
        }
        return data
    }

    private func startAmbient(_ track: AmbientTrack) {
        configureEngineIfNeeded()
        guard engine.isRunning else { return }
        ambientNode.stop()
        if let buffer = makeAmbientBuffer(for: track) {
            ambientNode.volume = 0.34
            ambientNode.play()
            ambientNode.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
            activeAmbient = track
        }
    }

    private func configureEngineIfNeeded() {
        guard configureAudioSessionIfNeeded() else { return }
        if !isEngineConfigured {
            engine.attach(ambientNode)
            engine.attach(sfxNode)
            sfxNode.volume = Self.sfxMasterGain
            engine.connect(ambientNode, to: engine.mainMixerNode, format: ambientFormat)
            engine.connect(sfxNode, to: engine.mainMixerNode, format: audioFormat)
            isEngineConfigured = true
        }
        if !engine.isRunning {
            try? engine.start()
        }
    }

    // MARK: - Multi-Layered Procedural Acoustic Soundscapes (Seamless Stereo Loops)

    private struct AcousticRNG {
        var state: UInt64
        init(seed: UInt64) { self.state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed }
        mutating func nextUnitSigned() -> Float {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z = z ^ (z >> 31)
            return Float(Double(z & 0xFFFF) / 32767.5 - 1.0)
        }
        mutating func nextUnitPositive() -> Double {
            Double((nextUnitSigned() + 1.0) * 0.5)
        }
    }

    private struct SVFBandpass {
        var low: Float = 0
        var band: Float = 0
        mutating func process(_ input: Float, cutoffHz: Double, q: Float, sr: Double) -> (low: Float, band: Float, high: Float) {
            let clampedHz = min(max(cutoffHz, 30.0), sr * 0.42)
            let f = Float(2.0 * sin(.pi * clampedHz / sr))
            let damp = min(max(1.0 / max(q, 0.5), 0.04), 1.8)
            low += f * band
            let high = input - low - damp * band
            band += f * high
            if !low.isFinite { low = 0 }
            if !band.isFinite { band = 0 }
            return (low, band, high)
        }
    }

    private func makeAmbientBuffer(for track: AmbientTrack) -> AVAudioPCMBuffer? {
        if let cached = cachedAmbientBuffers[track] {
            return cached
        }

        let loopSeconds = 12.0
        let crossfadeSeconds = 1.2
        let warmupSeconds = 0.4
        let loopFrames = Int(sampleRate * loopSeconds)
        let crossfadeFrames = Int(sampleRate * crossfadeSeconds)
        let warmupFrames = Int(sampleRate * warmupSeconds)
        let totalGenFrames = warmupFrames + loopFrames + crossfadeFrames

        var rawL = [Float](repeating: 0, count: loopFrames + crossfadeFrames)
        var rawR = [Float](repeating: 0, count: loopFrames + crossfadeFrames)

        switch track {
        case .fireplace:
            synthesizeFireplace(totalFrames: totalGenFrames, warmupFrames: warmupFrames, outL: &rawL, outR: &rawR)
        case .pencil:
            synthesizePencilOnPaper(totalFrames: totalGenFrames, warmupFrames: warmupFrames, outL: &rawL, outR: &rawR)
        case .glacierWind:
            synthesizeGlacierBreeze(totalFrames: totalGenFrames, warmupFrames: warmupFrames, outL: &rawL, outR: &rawR)
        case .cafe:
            synthesizeCozyCafe(totalFrames: totalGenFrames, warmupFrames: warmupFrames, outL: &rawL, outR: &rawR)
        case .snowfall:
            synthesizeSoftSnowfall(totalFrames: totalGenFrames, warmupFrames: warmupFrames, outL: &rawL, outR: &rawR)
        }

        let frameCount = AVAudioFrameCount(loopFrames)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: ambientFormat, frameCapacity: frameCount),
              let chL = buffer.floatChannelData?[0],
              let chR = buffer.floatChannelData?[1] else {
            return nil
        }
        buffer.frameLength = frameCount

        // Raised-cosine overlap-add fold of the final `crossfadeFrames` into `0..<crossfadeFrames`
        // so sample `loopFrames - 1` wraps into sample `0` with zero seam and zero volume dip!
        for i in 0..<loopFrames {
            var sL = rawL[i]
            var sR = rawR[i]
            if i < crossfadeFrames {
                let w = Float(0.5 - 0.5 * cos(.pi * Double(i) / Double(crossfadeFrames)))
                let tailIdx = loopFrames + i
                sL = rawL[i] * w + rawL[tailIdx] * (1.0 - w)
                sR = rawR[i] * w + rawR[tailIdx] * (1.0 - w)
            }
            chL[i] = max(-0.85, min(0.85, sL))
            chR[i] = max(-0.85, min(0.85, sR))
        }

        cachedAmbientBuffers[track] = buffer
        return buffer
    }

    /// 1. Fireplace: warm low-hearth rumble + soft flame draft + stochastic wood-crackle & ember pops.
    private func synthesizeFireplace(totalFrames: Int, warmupFrames: Int, outL: inout [Float], outR: inout [Float]) {
        var rng = AcousticRNG(seed: 0x4649_5245_4852)
        var hearthFilterL = SVFBandpass()
        var hearthFilterR = SVFBandpass()
        var draftFilter = SVFBandpass()
        var crackleFilter = SVFBandpass()
        var snapEnv: Float = 0
        var snapFreq: Double = 1400
        var snapPan: Float = 0.5
        var popEnv: Float = 0
        var popPhase: Double = 0
        var popFreq: Double = 320

        for i in 0..<totalFrames {
            let t = Double(i) / sampleRate
            let nL = rng.nextUnitSigned()
            let nR = rng.nextUnitSigned()

            // Layer 1: Warm low-hearth convective rumble (85–145 Hz)
            let flameSwell = 0.72 + 0.28 * Float(sin(2.0 * .pi * 0.31 * t) * 0.6 + sin(2.0 * .pi * 0.77 * t + 1.1) * 0.4)
            let hL = hearthFilterL.process(nL, cutoffHz: 112.0 + 26.0 * sin(2.0 * .pi * 0.23 * t), q: 1.4, sr: sampleRate).low
            let hR = hearthFilterR.process(nR, cutoffHz: 118.0 + 24.0 * cos(2.0 * .pi * 0.19 * t), q: 1.4, sr: sampleRate).low

            // Layer 2: Soft flickering flame draft (290–480 Hz)
            let draft = draftFilter.process((nL + nR) * 0.5, cutoffHz: 370.0 + 90.0 * sin(2.0 * .pi * 0.53 * t), q: 1.9, sr: sampleRate).band

            // Layer 3: Stochastic dry-wood crackles & warm ember pops
            let triggerRoll = rng.nextUnitPositive()
            if triggerRoll < 0.00052 {
                snapEnv = Float(0.38 + 0.52 * rng.nextUnitPositive())
                snapFreq = 1150.0 + 1850.0 * rng.nextUnitPositive()
                snapPan = Float(0.2 + 0.6 * rng.nextUnitPositive())
            } else if triggerRoll > 0.99982 {
                popEnv = Float(0.26 + 0.24 * rng.nextUnitPositive())
                popFreq = 240.0 + 190.0 * rng.nextUnitPositive()
                popPhase = 0
            }

            var crackleSample: Float = 0
            if snapEnv > 0.001 {
                let burst = crackleFilter.process(rng.nextUnitSigned(), cutoffHz: snapFreq, q: 3.4, sr: sampleRate).band
                crackleSample += burst * snapEnv * 0.75
                snapEnv *= 0.968
            }
            var popSample: Float = 0
            if popEnv > 0.001 {
                popPhase += 2.0 * .pi * popFreq / sampleRate
                popFreq *= 0.996
                popSample = Float(sin(popPhase)) * popEnv * 0.34
                popEnv *= 0.986
            }

            let baseL = hL * 0.28 * flameSwell + draft * 0.11 + crackleSample * (1.0 - snapPan * 0.65) + popSample * 0.8
            let baseR = hR * 0.28 * flameSwell + draft * 0.11 + crackleSample * (0.35 + snapPan * 0.65) + popSample * 0.8

            if i >= warmupFrames {
                outL[i - warmupFrames] = baseL
                outR[i - warmupFrames] = baseR
            }
        }
    }

    /// 2. Pencil on Paper: rhythmic intermittent graphite-grain stroke envelopes + natural writing pauses.
    private func synthesizePencilOnPaper(totalFrames: Int, warmupFrames: Int, outL: inout [Float], outR: inout [Float]) {
        var rng = AcousticRNG(seed: 0x5045_4E43_494C)
        var grainFilterA = SVFBandpass()
        var grainFilterB = SVFBandpass()
        var roomToneFilter = SVFBandpass()

        // Pre-plan organic handwriting strokes & pauses across timeline
        struct StrokeEvent {
            let start: Double
            let duration: Double
            let pressure: Float
            let baseHz: Double
            let pan: Float
        }
        let totalSec = Double(totalFrames) / sampleRate
        var events: [StrokeEvent] = []
        var cursor = 0.18
        var strokeIndex = 0
        while cursor < totalSec - 0.35 {
            let kind = strokeIndex % 7
            let dur: Double
            let pauseAfter: Double
            switch kind {
            case 0, 3:
                dur = 0.26 + 0.18 * rng.nextUnitPositive()
                pauseAfter = 0.10 + 0.09 * rng.nextUnitPositive()
            case 1, 5:
                dur = 0.12 + 0.10 * rng.nextUnitPositive()
                pauseAfter = 0.08 + 0.07 * rng.nextUnitPositive()
            case 2:
                // Longer cursive sweep followed by a word/line pause
                dur = 0.44 + 0.20 * rng.nextUnitPositive()
                pauseAfter = 0.48 + 0.36 * rng.nextUnitPositive()
            case 4:
                // Crisp punctuation tick / cross-bar
                dur = 0.07 + 0.04 * rng.nextUnitPositive()
                pauseAfter = 0.30 + 0.24 * rng.nextUnitPositive()
            default:
                dur = 0.22 + 0.15 * rng.nextUnitPositive()
                pauseAfter = 0.65 + 0.42 * rng.nextUnitPositive()
            }
            let pressure = Float(0.65 + 0.35 * rng.nextUnitPositive())
            let baseHz = 1450.0 + 750.0 * rng.nextUnitPositive()
            let pan = Float(0.32 + 0.36 * (Double(strokeIndex % 5) / 4.0))
            events.append(StrokeEvent(start: cursor, duration: dur, pressure: pressure, baseHz: baseHz, pan: pan))
            cursor += dur + pauseAfter
            strokeIndex += 1
        }

        var activeIdx = 0
        for i in 0..<totalFrames {
            let t = Double(i) / sampleRate
            while activeIdx + 1 < events.count, t > events[activeIdx].start + events[activeIdx].duration {
                activeIdx += 1
            }

            let white = rng.nextUnitSigned()
            let roomAir = roomToneFilter.process(white, cutoffHz: 240.0, q: 0.9, sr: sampleRate).low * 0.025

            var strokeL: Float = 0
            var strokeR: Float = 0
            if activeIdx < events.count {
                let ev = events[activeIdx]
                let local = t - ev.start
                if local >= 0, local <= ev.duration {
                    let u = local / ev.duration
                    // Natural hand velocity arch with micro-grain modulation
                    let arch = sin(.pi * u) * (0.78 + 0.22 * sin(2.0 * .pi * 3.0 * u))
                    let microFiber = 0.80 + 0.20 * sin(2.0 * .pi * 43.0 * local)
                    let env = Float(max(0, arch * microFiber)) * ev.pressure

                    let sweepHz = ev.baseHz + 680.0 * arch
                    let fiberBody = grainFilterA.process(white, cutoffHz: sweepHz, q: 2.3, sr: sampleRate).band
                    let paperTooth = grainFilterB.process(rng.nextUnitSigned(), cutoffHz: sweepHz * 1.85, q: 3.1, sr: sampleRate).band
                    let graphite = (fiberBody * 0.28 + paperTooth * 0.16) * env

                    strokeL = graphite * (1.15 - ev.pan * 0.5)
                    strokeR = graphite * (0.65 + ev.pan * 0.5)
                }
            }

            if i >= warmupFrames {
                outL[i - warmupFrames] = roomAir + strokeL
                outR[i - warmupFrames] = roomAir * 0.95 + strokeR
            }
        }
    }

    /// 3. Glacier Breeze: slow dual-resonator stereo wind swells + deep valley air current.
    private func synthesizeGlacierBreeze(totalFrames: Int, warmupFrames: Int, outL: inout [Float], outR: inout [Float]) {
        var rng = AcousticRNG(seed: 0x474C_4143_574E)
        var windResL = SVFBandpass()
        var windResR = SVFBandpass()
        var whistleResL = SVFBandpass()
        var whistleResR = SVFBandpass()
        var subAir = SVFBandpass()

        for i in 0..<totalFrames {
            let t = Double(i) / sampleRate
            // Periodic frequencies chosen as integer harmonics of 1/12s (0.0833 Hz) for ultra-smooth swells
            let swellA = 0.5 + 0.5 * sin(2.0 * .pi * (1.0 / 12.0) * t)
            let swellB = 0.5 + 0.5 * sin(2.0 * .pi * (2.0 / 12.0) * t + 1.3)
            let swellC = 0.5 + 0.5 * cos(2.0 * .pi * (3.0 / 12.0) * t + 0.6)

            let cutoffL = 230.0 + 290.0 * swellA + 95.0 * swellC
            let cutoffR = 260.0 + 310.0 * swellB + 85.0 * (1.0 - swellC)

            let nL = rng.nextUnitSigned()
            let nR = rng.nextUnitSigned()

            let bodyL = windResL.process(nL, cutoffHz: cutoffL, q: 3.6, sr: sampleRate).band
            let bodyR = windResR.process(nR, cutoffHz: cutoffR, q: 3.6, sr: sampleRate).band

            let airyL = whistleResL.process(nL, cutoffHz: cutoffL * 2.15, q: 5.2, sr: sampleRate).band
            let airyR = whistleResR.process(nR, cutoffHz: cutoffR * 2.05, q: 5.2, sr: sampleRate).band

            let deep = subAir.process((nL + nR) * 0.5, cutoffHz: 125.0 + 40.0 * swellA, q: 1.2, sr: sampleRate).low

            let ampL = Float(0.48 + 0.52 * swellA)
            let ampR = Float(0.48 + 0.52 * swellB)

            let sL = (bodyL * 0.30 + airyL * 0.085) * ampL + deep * 0.14
            let sR = (bodyR * 0.30 + airyR * 0.085) * ampR + deep * 0.14

            if i >= warmupFrames {
                outL[i - warmupFrames] = sL
                outR[i - warmupFrames] = sR
            }
        }
    }

    /// 4. Cozy Cafe: warm acoustic timber-room murmur + soft steam + gentle porcelain clinks & warm harmonic pings.
    private func synthesizeCozyCafe(totalFrames: Int, warmupFrames: Int, outL: inout [Float], outR: inout [Float]) {
        var rng = AcousticRNG(seed: 0x4341_4645_435A)
        var formantLowL = SVFBandpass()
        var formantMidL = SVFBandpass()
        var formantLowR = SVFBandpass()
        var formantMidR = SVFBandpass()
        var roomWarmth = SVFBandpass()

        // Sparse porcelain clinks & mellow Rhodes-like warm harmonic notes
        struct CafePing {
            let start: Double
            let freqA: Double
            let freqB: Double
            let decay: Double
            let gain: Float
            let pan: Float
        }
        let pings: [CafePing] = [
            CafePing(start: 1.35, freqA: 1480, freqB: 2210, decay: 0.11, gain: 0.065, pan: 0.28), // cup on saucer
            CafePing(start: 3.40, freqA: 523.25, freqB: 659.25, decay: 0.85, gain: 0.045, pan: 0.68), // soft warm chime
            CafePing(start: 5.85, freqA: 1620, freqB: 2430, decay: 0.09, gain: 0.055, pan: 0.72), // spoon tap
            CafePing(start: 7.90, freqA: 440.0, freqB: 659.25, decay: 0.95, gain: 0.042, pan: 0.35), // mellow fifth
            CafePing(start: 10.45, freqA: 1360, freqB: 2040, decay: 0.12, gain: 0.060, pan: 0.55)  // porcelain settle
        ]

        for i in 0..<totalFrames {
            let t = Double(i) / sampleRate
            let nL = rng.nextUnitSigned()
            let nR = rng.nextUnitSigned()

            // Syllabic murmur envelopes (3–5 Hz gentle overlapping speech-like rhythm, completely unintelligible & warm)
            let syllabicL = Float(0.58 + 0.42 * (sin(2.0 * .pi * 2.7 * t) * 0.55 + sin(2.0 * .pi * 4.1 * t + 0.8) * 0.45))
            let syllabicR = Float(0.58 + 0.42 * (sin(2.0 * .pi * 2.3 * t + 1.9) * 0.55 + cos(2.0 * .pi * 3.8 * t) * 0.45))

            let f1L = formantLowL.process(nL, cutoffHz: 340.0 + 60.0 * sin(2.0 * .pi * 0.41 * t), q: 2.6, sr: sampleRate).band
            let f2L = formantMidL.process(nL, cutoffHz: 690.0 + 110.0 * cos(2.0 * .pi * 0.67 * t), q: 3.1, sr: sampleRate).band

            let f1R = formantLowR.process(nR, cutoffHz: 365.0 + 55.0 * cos(2.0 * .pi * 0.37 * t), q: 2.6, sr: sampleRate).band
            let f2R = formantMidR.process(nR, cutoffHz: 730.0 + 105.0 * sin(2.0 * .pi * 0.59 * t), q: 3.1, sr: sampleRate).band

            let timberRoom = roomWarmth.process((nL + nR) * 0.5, cutoffHz: 185.0, q: 1.1, sr: sampleRate).low * 0.16

            var pingL: Float = 0
            var pingR: Float = 0
            for p in pings {
                let dt = t - p.start
                if dt >= 0, dt < p.decay * 5.0 {
                    let attack = min(1.0, dt / 0.008)
                    let env = Float(attack * exp(-dt / p.decay)) * p.gain
                    let tone = Float(sin(2.0 * .pi * p.freqA * dt) * 0.68 + sin(2.0 * .pi * p.freqB * dt) * 0.32)
                    pingL += tone * env * (1.1 - p.pan * 0.6)
                    pingR += tone * env * (0.5 + p.pan * 0.6)
                }
            }

            let sL = timberRoom + (f1L * 0.22 + f2L * 0.11) * syllabicL + pingL
            let sR = timberRoom + (f1R * 0.22 + f2R * 0.11) * syllabicR + pingR

            if i >= warmupFrames {
                outL[i - warmupFrames] = sL
                outR[i - warmupFrames] = sR
            }
        }
    }

    /// 5. Soft Snowfall: ultra-soft velvety pink/brownian hush + delicate crystalline high shimmer.
    private func synthesizeSoftSnowfall(totalFrames: Int, warmupFrames: Int, outL: inout [Float], outR: inout [Float]) {
        var rng = AcousticRNG(seed: 0x534E_4F57_5348)
        // Paul Kellet pink-noise state + velvety blanket low-pass
        var b0L: Float = 0, b1L: Float = 0, b2L: Float = 0
        var b0R: Float = 0, b1R: Float = 0, b2R: Float = 0
        var velvetL = SVFBandpass()
        var velvetR = SVFBandpass()

        struct ShimmerGrain {
            let start: Double
            let freq: Double
            let duration: Double
            let pan: Float
        }
        let pentatonicHz: [Double] = [1567.98, 1760.0, 1975.53, 2349.32, 2637.02, 3135.96]
        var grains: [ShimmerGrain] = []
        var gTime = 0.55
        var gIdx = 0
        let totalSec = Double(totalFrames) / sampleRate
        while gTime < totalSec - 0.8 {
            let hz = pentatonicHz[gIdx % pentatonicHz.count]
            let dur = 0.55 + 0.35 * rng.nextUnitPositive()
            let pan = Float(0.2 + 0.6 * rng.nextUnitPositive())
            grains.append(ShimmerGrain(start: gTime, freq: hz, duration: dur, pan: pan))
            gTime += 0.85 + 0.75 * rng.nextUnitPositive()
            gIdx += 1
        }

        for i in 0..<totalFrames {
            let t = Double(i) / sampleRate
            let wL = rng.nextUnitSigned()
            let wR = rng.nextUnitSigned()

            b0L = 0.99765 * b0L + wL * 0.0990460
            b1L = 0.96300 * b1L + wL * 0.2965164
            b2L = 0.57000 * b2L + wL * 1.0526913
            let pinkL = (b0L + b1L + b2L + wL * 0.1848) * 0.16

            b0R = 0.99765 * b0R + wR * 0.0990460
            b1R = 0.96300 * b1R + wR * 0.2965164
            b2R = 0.57000 * b2R + wR * 1.0526913
            let pinkR = (b0R + b1R + b2R + wR * 0.1848) * 0.16

            let hushMod = 0.84 + 0.16 * sin(2.0 * .pi * (1.0 / 12.0) * t)
            let hushL = velvetL.process(pinkL, cutoffHz: 520.0 * hushMod, q: 0.75, sr: sampleRate).low * 0.42
            let hushR = velvetR.process(pinkR, cutoffHz: 540.0 * hushMod, q: 0.75, sr: sampleRate).low * 0.42

            var shimL: Float = 0
            var shimR: Float = 0
            for g in grains {
                let local = t - g.start
                if local >= 0, local < g.duration {
                    let u = local / g.duration
                    let env = Float(sin(.pi * min(1.0, u * 3.2)) * pow(1.0 - u, 1.8)) * 0.026
                    let crystal = Float(sin(2.0 * .pi * g.freq * local) + 0.35 * sin(2.0 * .pi * (g.freq * 2.003) * local))
                    shimL += crystal * env * (1.1 - g.pan * 0.6)
                    shimR += crystal * env * (0.5 + g.pan * 0.6)
                }
            }

            if i >= warmupFrames {
                outL[i - warmupFrames] = hushL + shimL
                outR[i - warmupFrames] = hushR + shimR
            }
        }
    }

    private func makeToneBurst(frequency: Double, duration: Double, amplitude: Float) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: audioFormat, frameCapacity: frames),
              let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        for i in 0..<Int(frames) {
            let t = Double(i) / sampleRate
            let env = Float(1.0 - t / duration)
            channel[i] = sin(Float(2.0 * .pi * frequency * t)) * amplitude * env * env
        }
        return buffer
    }

    private func makeSoftNoiseTap(duration: Double, amplitude: Float) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: audioFormat, frameCapacity: frames),
              let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        var last: Float = 0
        for i in 0..<Int(frames) {
            let env = Float(1.0 - Double(i) / Double(frames))
            last = last * 0.7 + Float.random(in: -1...1) * 0.3
            channel[i] = last * amplitude * env
        }
        return buffer
    }

    private func makeChimeBuffer() -> AVAudioPCMBuffer? {
        let duration = 0.24
        let frames = AVAudioFrameCount(sampleRate * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: audioFormat, frameCapacity: frames),
              let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames
        let split = Int(frames) / 2
        for i in 0..<Int(frames) {
            let t = Double(i) / sampleRate
            let freq = i < split ? 660.0 : 880.0
            let localT = i < split ? t : (t - duration / 2)
            let env = Float(max(0, 1.0 - localT / (duration / 2)))
            channel[i] = sin(Float(2.0 * .pi * freq * t)) * 0.14 * env
        }
        return buffer
    }
}

struct EditorSoundSheet: View {
    @Environment(AppModel.self) private var app
    @Binding var isPresented: Bool
    @State private var player = SoundPlayer.shared

    var body: some View {
        NavigationStack {
            ZStack {
                Palette.canvas
                    .overlay(PaperGrainOverlay(opacity: 0.05))
                    .ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if app.penguin.state.quietMode {
                            HStack(spacing: 10) {
                                Image(systemName: "moon.zzz")
                                    .foregroundStyle(Palette.lavender)
                                Text(app.text("editor.sound.quietNotice"))
                                    .font(PeelTypography.body(size: 14.5))
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Palette.lavenderSoft.opacity(0.45), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(Palette.stitchLine.opacity(0.6), lineWidth: 1)
                            )
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            Text(app.text("editor.sound.ambient"))
                                .font(PeelTypography.cardTitle)
                                .foregroundStyle(Palette.ink)

                            VStack(spacing: 8) {
                                ForEach(AmbientTrack.allCases) { track in
                                    let isActive = player.activeAmbient == track
                                    Button {
                                        PeelHaptics.selection(quietMode: app.penguin.state.quietMode)
                                        player.toggleAmbient(track, quietMode: app.penguin.state.quietMode)
                                    } label: {
                                        HStack(spacing: 12) {
                                            Image(systemName: track.systemImage)
                                                .font(.system(size: 17, weight: .semibold))
                                                .foregroundStyle(isActive ? Palette.waxSage : Palette.inkSecondary)
                                                .frame(width: 28)

                                            Text(app.text(track.nameKey))
                                                .font(PeelTypography.body(size: 16, weight: isActive ? .semibold : .regular))
                                                .foregroundStyle(Palette.ink)

                                            Spacer()

                                            if isActive {
                                                Text(app.text("editor.sound.active"))
                                                    .font(PeelTypography.body(size: 12, weight: .semibold))
                                                    .foregroundStyle(Palette.waxSage)
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 4)
                                                    .background(Palette.sageSoft, in: Capsule())
                                            }
                                        }
                                        .padding(.horizontal, 14)
                                        .frame(minHeight: 48)
                                        .background(
                                            isActive ? Palette.sageSoft.opacity(0.42) : Palette.paperCream,
                                            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                .strokeBorder(
                                                    isActive ? Palette.waxSage.opacity(0.7) : Palette.stitchLine.opacity(0.55),
                                                    lineWidth: isActive ? 1.4 : 1
                                                )
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(app.penguin.state.quietMode)
                                    .opacity(app.penguin.state.quietMode ? 0.55 : 1)
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Toggle(isOn: Binding(
                                get: { player.sfxEnabled },
                                set: { enabled in
                                    player.sfxEnabled = enabled
                                    if enabled {
                                        player.playSFX(.stickerDrop, quietMode: app.penguin.state.quietMode)
                                    }
                                }
                            )) {
                                Text(app.text("editor.sound.sfx"))
                                    .font(PeelTypography.body(size: 16, weight: .medium))
                                    .foregroundStyle(Palette.ink)
                            }
                            .tint(Palette.waxSage)
                            .disabled(app.penguin.state.quietMode)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 50)
                            .background(Palette.paperCream, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(Palette.stitchLine.opacity(0.55), lineWidth: 1)
                            )
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle(app.text("editor.sound.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { isPresented = false }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
