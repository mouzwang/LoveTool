import AVFoundation
import Observation
import Speech

@Observable
@MainActor
final class AIVoiceInputController {
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))

    private(set) var isRecording = false
    private(set) var transcript = ""
    private(set) var errorMessage: String?
    var onTranscriptChange: ((String) -> Void)?
    private var settledTranscript = ""

    func start() {
        guard !isRecording else { return }
        transcript = ""
        settledTranscript = ""
        errorMessage = nil
        requestPermissions { [weak self] granted in
            Task { @MainActor in
                guard let self else { return }
                if granted {
                    self.beginRecording()
                } else {
                    self.errorMessage = "需要麦克风和语音识别权限才能使用语音输入"
                }
            }
        }
    }

    func stop() {
        guard isRecording else { return }
        isRecording = false
        recognitionRequest?.endAudio()
        recognitionTask?.finish()
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        recognitionRequest = nil
        recognitionTask = nil
    }

    private func requestPermissions(completion: @escaping @Sendable (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else {
                completion(false)
                return
            }
            AVAudioApplication.requestRecordPermission { granted in
                completion(granted)
            }
        }
    }

    private func beginRecording() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            errorMessage = "无法启动麦克风：\(error.localizedDescription)"
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        if let recognizer, recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        request.shouldReportPartialResults = true
        recognitionRequest = request

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            errorMessage = "无法启动录音：\(error.localizedDescription)"
            stop()
            return
        }

        recognitionTask = recognizer?.recognitionTask(with: request) { [weak self] result, _ in
            guard let self else { return }
            Task { @MainActor in
                guard let result else { return }
                let segment = result.bestTranscription.formattedString
                if result.isFinal {
                    // A pause finalized the current segment; keep it and
                    // restart accumulation so the next segment appends.
                    self.settledTranscript = Self.merged(self.settledTranscript, segment)
                    self.transcript = self.settledTranscript
                } else {
                    self.transcript = Self.merged(self.settledTranscript, segment)
                }
                self.onTranscriptChange?(self.transcript)
            }
        }

        isRecording = true
    }

    // On-device recognition resets bestTranscription after each finalized
    // segment, while server mode keeps it cumulative; merge handles both.
    private static func merged(_ settled: String, _ incoming: String) -> String {
        if incoming.isEmpty { return settled }
        if incoming.hasPrefix(settled) { return incoming }
        if settled.hasPrefix(incoming) { return settled }
        return settled + incoming
    }
}
