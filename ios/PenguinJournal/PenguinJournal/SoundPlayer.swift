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
    case stickerDrop
    case gachaTick
    case stamp
    case fishMunch
    case chime
    case fishChime

    var resourceName: String {
        switch self {
        case .pagePeel: "sfx_page_peel"
        case .stickerDrop: "sfx_sticker_drop"
        case .gachaTick: "sfx_gacha_tick"
        case .stamp: "sfx_stamp"
        case .fishMunch: "sfx_fish_munch"
        case .chime, .fishChime: "sfx_chime"
        }
    }

    var defaultVolume: Float {
        switch self {
        case .pagePeel: 0.62
        case .stickerDrop: 0.68
        case .gachaTick: 0.58
        case .stamp: 0.78
        case .fishMunch: 0.72
        case .chime, .fishChime: 0.70
        }
    }
}

@MainActor
@Observable
final class SoundPlayer {
    static let shared = SoundPlayer()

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
    @ObservationIgnored private var activeSFXPlayers: [AVAudioPlayer] = []
    @ObservationIgnored private let sampleRate: Double = 22050
    @ObservationIgnored private let audioFormat = AVAudioFormat(standardFormatWithSampleRate: 22050, channels: 1)!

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
            player.volume = min(max(volume, 0.05), 1.0)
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
            if !isAudioSessionConfigured {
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
        case .stickerDrop:
            buffer = makeToneBurst(frequency: 520, duration: 0.07, amplitude: 0.12)
        case .gachaTick:
            buffer = makeToneBurst(frequency: 840, duration: 0.035, amplitude: 0.09)
        case .stamp:
            buffer = makeToneBurst(frequency: 190, duration: 0.11, amplitude: 0.16)
        case .fishMunch:
            buffer = makeSoftNoiseTap(duration: 0.12, amplitude: 0.11)
        case .chime, .fishChime:
            buffer = makeChimeBuffer()
        }
        guard let buffer else { return }
        if !sfxNode.isPlaying {
            sfxNode.play()
        }
        sfxNode.scheduleBuffer(buffer, completionHandler: nil)
    }

    private func startAmbient(_ track: AmbientTrack) {
        configureEngineIfNeeded()
        guard engine.isRunning else { return }
        ambientNode.stop()
        if let buffer = makeAmbientBuffer(for: track) {
            ambientNode.volume = 0.22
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
            engine.connect(ambientNode, to: engine.mainMixerNode, format: audioFormat)
            engine.connect(sfxNode, to: engine.mainMixerNode, format: audioFormat)
            isEngineConfigured = true
        }
        if !engine.isRunning {
            try? engine.start()
        }
    }

    private func makeAmbientBuffer(for track: AmbientTrack) -> AVAudioPCMBuffer? {
        let frames = AVAudioFrameCount(sampleRate * 3.0)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: audioFormat, frameCapacity: frames),
              let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames

        var lastOut: Float = 0
        let smoothing: Float
        switch track {
        case .fireplace: smoothing = 0.88
        case .snowfall: smoothing = 0.94
        case .pencil: smoothing = 0.72
        case .glacierWind: smoothing = 0.96
        case .cafe: smoothing = 0.84
        }

        for i in 0..<Int(frames) {
            let white = Float.random(in: -1...1)
            lastOut = lastOut * smoothing + white * (1 - smoothing)
            var sample = lastOut * 0.45
            if track == .fireplace && Int.random(in: 0..<1800) == 0 {
                sample += Float.random(in: -0.22...0.22)
            }
            // Crossfade edges for seamless looping.
            let fadeFrames = 1024
            if i < fadeFrames {
                sample *= Float(i) / Float(fadeFrames)
            } else if i > Int(frames) - fadeFrames {
                sample *= Float(Int(frames) - i) / Float(fadeFrames)
            }
            channel[i] = sample
        }
        return buffer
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
