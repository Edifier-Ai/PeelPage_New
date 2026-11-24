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

enum EditorSFX: Sendable {
    case pagePeel
    case stickerDrop
    case fishChime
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

    private var engine = AVAudioEngine()
    private var ambientNode = AVAudioPlayerNode()
    private var sfxNode = AVAudioPlayerNode()
    private var isEngineConfigured = false
    private let sampleRate: Double = 22050
    private let audioFormat = AVAudioFormat(standardFormatWithSampleRate: 22050, channels: 1)!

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
        }
    }

    func playSFX(_ sfx: EditorSFX, quietMode: Bool) {
        guard !quietMode, sfxEnabled else { return }
        configureEngineIfNeeded()
        guard engine.isRunning else { return }

        let buffer: AVAudioPCMBuffer?
        switch sfx {
        case .pagePeel:
            buffer = makeSoftNoiseTap(duration: 0.09, amplitude: 0.08)
        case .stickerDrop:
            buffer = makeToneBurst(frequency: 520, duration: 0.07, amplitude: 0.12)
        case .fishChime:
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
        do {
            // .ambient respects the hardware silent switch and mixes gently.
            try AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            return
        }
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
            List {
                if app.penguin.state.quietMode {
                    Section {
                        Text(app.text("editor.sound.quietNotice"))
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }

                Section(app.text("editor.sound.ambient")) {
                    ForEach(AmbientTrack.allCases) { track in
                        Button {
                            player.toggleAmbient(track, quietMode: app.penguin.state.quietMode)
                        } label: {
                            HStack {
                                Label(app.text(track.nameKey), systemImage: track.systemImage)
                                    .foregroundStyle(Palette.ink)
                                Spacer()
                                if player.activeAmbient == track {
                                    Image(systemName: "speaker.wave.2.fill")
                                        .foregroundStyle(Palette.sage)
                                }
                            }
                            .frame(minHeight: 44)
                        }
                        .disabled(app.penguin.state.quietMode)
                    }
                }

                Section {
                    Toggle(app.text("editor.sound.sfx"), isOn: Binding(
                        get: { player.sfxEnabled },
                        set: { player.sfxEnabled = $0 }
                    ))
                    .disabled(app.penguin.state.quietMode)
                }
            }
            .navigationTitle(app.text("editor.sound.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(app.text("common.close")) { isPresented = false }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
