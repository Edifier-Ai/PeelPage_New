import AVFoundation
import Foundation
import Speech

@MainActor
@Observable
final class DictationService {
    enum State: Equatable {
        case idle
        case listening
        case unavailable(String)
    }

    private(set) var state: State = .idle
    private(set) var liveTranscript: String = ""

    private var recognizer: SFSpeechRecognizer?
    private var audioEngine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var startTask: Task<Void, Never>?
    private var isStarting = false
    private var hasInstalledTap = false
    private var lastCommittedLength = 0
    private var onCommit: ((String) -> Void)?
    private var audioSessionObservers: [NSObjectProtocol] = []

    var isListening: Bool { state == .listening }

    func toggle(languageCode: String, onDelta: @escaping (String) -> Void) {
        if isListening || isStarting {
            stop()
        } else {
            startTask?.cancel()
            startTask = Task { [weak self] in
                await self?.start(languageCode: languageCode, onDelta: onDelta)
            }
        }
    }

    func start(languageCode: String, onDelta: @escaping (String) -> Void) async {
        guard !isListening, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }

        if case .unavailable = state {
            state = .idle
        }

        // Guard against missing Info.plist usage descriptions to prevent OS crash.
        guard Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") != nil,
              Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil else {
            state = .unavailable("editor.dictation.unavailable")
            return
        }

        let authStatus = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                cont.resume(returning: status)
            }
        }
        guard !Task.isCancelled else { return }
        guard authStatus == .authorized else {
            state = .unavailable("editor.dictation.denied")
            return
        }

        let micGranted = await AVAudioApplication.requestRecordPermission()
        guard !Task.isCancelled else { return }
        guard micGranted else {
            state = .unavailable("editor.dictation.denied")
            return
        }

        guard let speechRecognizer = Self.makeSpeechRecognizer(for: languageCode),
              speechRecognizer.isAvailable,
              speechRecognizer.supportsOnDeviceRecognition else {
            state = .unavailable("editor.dictation.onDeviceOnly")
            return
        }

        // Stop any running ambient/SFX playback before switching AVAudioSession to .record.
        SoundPlayer.shared.pauseForDictation()

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            state = .unavailable("editor.dictation.unavailable")
            return
        }

        guard !Task.isCancelled else {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            return
        }

        // Verify a real hardware input route exists before accessing AVAudioEngine.inputNode.
        // On simulators/Macs without a microphone or during route transitions, input channels/sampleRate
        // can be 0 and calling installTap raises an uncatchable Obj-C NSException (SIGABRT).
        guard session.isInputAvailable, session.inputNumberOfChannels > 0 else {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            state = .unavailable("editor.dictation.noMic")
            return
        }

        let engine = AVAudioEngine()
        recognizer = speechRecognizer
        liveTranscript = ""
        lastCommittedLength = 0
        onCommit = onDelta

        let recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        recognitionRequest.requiresOnDeviceRecognition = true
        recognitionRequest.shouldReportPartialResults = true
        self.request = recognitionRequest
        self.audioEngine = engine

        var tapError: NSError?
        let started = PJPrepareAndStartInputTapSafely(engine, 1024, { buffer, _ in
            recognitionRequest.append(buffer)
        }, &tapError)

        guard started else {
            stop()
            let code = tapError?.code
            state = .unavailable(code == -2 ? "editor.dictation.noMic" : "editor.dictation.unavailable")
            return
        }

        hasInstalledTap = true
        installAudioSessionObservers(for: engine)
        state = .listening

        task = speechRecognizer.recognitionTask(with: recognitionRequest) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                if let result {
                    self.liveTranscript = result.bestTranscription.formattedString
                    if result.isFinal {
                        self.flushUncommittedTranscript()
                        self.stop()
                    }
                } else if error != nil {
                    self.flushUncommittedTranscript()
                    self.stop()
                }
            }
        }
    }

    func stop() {
        startTask?.cancel()
        startTask = nil

        let wasActive = isListening || audioEngine != nil || request != nil || task != nil || !audioSessionObservers.isEmpty

        // Commit any uncommitted spoken transcript BEFORE cancelling recognition task so Stop never loses speech!
        flushUncommittedTranscript()
        onCommit = nil
        liveTranscript = ""
        lastCommittedLength = 0

        removeAudioSessionObservers()

        if let engine = audioEngine {
            PJStopAudioEngineSafely(engine, hasInstalledTap)
            hasInstalledTap = false
            audioEngine = nil
        } else {
            hasInstalledTap = false
        }

        request?.endAudio()
        request = nil
        task?.cancel()
        task = nil
        recognizer = nil

        if wasActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        state = .idle
    }

    private func installAudioSessionObservers(for engine: AVAudioEngine) {
        removeAudioSessionObservers()
        let center = NotificationCenter.default

        let interruptionObserver = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let typeRaw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: typeRaw) == .began else {
                return
            }
            Task { @MainActor [weak self] in
                self?.stop()
            }
        }

        let routeObserver = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let reasonRaw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            let reason = reasonRaw.flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
            let inputGone = !AVAudioSession.sharedInstance().isInputAvailable
            if inputGone || reason == .oldDeviceUnavailable {
                Task { @MainActor [weak self] in
                    self?.stop()
                }
            }
        }

        let configObserver = center.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.stop()
            }
        }

        audioSessionObservers = [interruptionObserver, routeObserver, configObserver]
    }

    private func removeAudioSessionObservers() {
        let center = NotificationCenter.default
        for observer in audioSessionObservers {
            center.removeObserver(observer)
        }
        audioSessionObservers.removeAll()
    }

    private static func makeSpeechRecognizer(for languageCode: String) -> SFSpeechRecognizer? {
        let normalized = languageCode.trimmingCharacters(in: .whitespacesAndNewlines)
        if !normalized.isEmpty {
            if normalized.contains("-") || normalized.contains("_"),
               let direct = SFSpeechRecognizer(locale: Locale(identifier: normalized)) {
                return direct
            }
            let currentCode = Locale.current.language.languageCode?.identifier.lowercased()
            if currentCode == normalized.lowercased(),
               let current = SFSpeechRecognizer(locale: Locale.current) {
                return current
            }
            let mappedID: String? = switch normalized.lowercased() {
            case "zh": "zh-CN"
            case "en": "en-US"
            case "ja": "ja-JP"
            case "ko": "ko-KR"
            case "de": "de-DE"
            case "fr": "fr-FR"
            case "es": "es-ES"
            default: nil
            }
            if let mappedID, let mapped = SFSpeechRecognizer(locale: Locale(identifier: mappedID)) {
                return mapped
            }
            if let fallback = SFSpeechRecognizer(locale: Locale(identifier: normalized)) {
                return fallback
            }
        }
        return SFSpeechRecognizer()
    }

    private func flushUncommittedTranscript() {
        let text = liveTranscript
        guard text.count > lastCommittedLength, let commit = onCommit else { return }
        let safeOffset = min(lastCommittedLength, text.count)
        let startIdx = text.index(text.startIndex, offsetBy: safeOffset)
        let suffix = String(text[startIdx...])
        lastCommittedLength = text.count
        if !suffix.isEmpty {
            commit(suffix)
        }
    }
}
