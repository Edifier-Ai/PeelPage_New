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
    private var audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var lastCommittedLength = 0

    var isListening: Bool { state == .listening }

    func toggle(languageCode: String, onDelta: @escaping (String) -> Void) {
        if isListening {
            stop()
        } else {
            Task { await start(languageCode: languageCode, onDelta: onDelta) }
        }
    }

    func start(languageCode: String, onDelta: @escaping (String) -> Void) async {
        guard !isListening else { return }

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
        guard authStatus == .authorized else {
            state = .unavailable("editor.dictation.denied")
            return
        }

        let micGranted = await AVAudioApplication.requestRecordPermission()
        guard micGranted else {
            state = .unavailable("editor.dictation.denied")
            return
        }

        let locale = Locale(identifier: languageCode)
        guard let speechRecognizer = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer(),
              speechRecognizer.isAvailable,
              speechRecognizer.supportsOnDeviceRecognition else {
            state = .unavailable("editor.dictation.onDeviceOnly")
            return
        }

        recognizer = speechRecognizer
        liveTranscript = ""
        lastCommittedLength = 0

        let recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        recognitionRequest.requiresOnDeviceRecognition = true
        recognitionRequest.shouldReportPartialResults = true
        self.request = recognitionRequest

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let inputNode = audioEngine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                recognitionRequest.append(buffer)
            }
            audioEngine.prepare()
            try audioEngine.start()
            state = .listening

            task = speechRecognizer.recognitionTask(with: recognitionRequest) { [weak self] result, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let result {
                        let text = result.bestTranscription.formattedString
                        self.liveTranscript = text
                        if result.isFinal {
                            let startIdx = text.index(text.startIndex, offsetBy: min(self.lastCommittedLength, text.count))
                            let suffix = String(text[startIdx...])
                            if !suffix.isEmpty {
                                onDelta(suffix)
                            }
                            self.stop()
                        }
                    } else if error != nil {
                        self.stop()
                    }
                }
            }
        } catch {
            stop()
            state = .unavailable("editor.dictation.unavailable")
        }
    }

    func stop() {
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        request = nil
        task?.cancel()
        task = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        state = .idle
    }
}
