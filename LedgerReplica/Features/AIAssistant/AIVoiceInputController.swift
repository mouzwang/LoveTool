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
    private var committedTranscript = ""
    private var lastIncomingSegment = ""

    func start() {
        guard !isRecording else { return }
        transcript = ""
        committedTranscript = ""
        lastIncomingSegment = ""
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

        // Commit any remaining active phrase
        if !lastIncomingSegment.isEmpty {
            committedTranscript = Self.appendPhrase(committedTranscript, lastIncomingSegment)
            lastIncomingSegment = ""
            transcript = committedTranscript
            onTranscriptChange?(transcript)
        }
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
                guard self.isRecording else { return }
                guard let result else { return }
                let segment = result.bestTranscription.formattedString
                self.processSegment(segment, isFinal: result.isFinal)
            }
        }

        isRecording = true
    }

    func processSegment(_ segment: String, isFinal: Bool) {
        let trimmed = segment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if !committedTranscript.isEmpty && trimmed.hasPrefix(committedTranscript) {
            committedTranscript = ""
            lastIncomingSegment = trimmed
        } else if Self.isContinuation(last: lastIncomingSegment, current: trimmed) {
            lastIncomingSegment = trimmed
        } else {
            // Silence pause detected; commit previous segment and start new one
            committedTranscript = Self.appendPhrase(committedTranscript, lastIncomingSegment)
            lastIncomingSegment = trimmed
        }

        if isFinal {
            committedTranscript = Self.appendPhrase(committedTranscript, lastIncomingSegment)
            lastIncomingSegment = ""
            transcript = committedTranscript
        } else {
            transcript = Self.appendPhrase(committedTranscript, lastIncomingSegment)
        }

        onTranscriptChange?(transcript)
    }

    static func isContinuation(last: String, current: String) -> Bool {
        let l = last.trimmingCharacters(in: .whitespacesAndNewlines)
        let c = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if l.isEmpty || c.isEmpty { return true }
        if c.hasPrefix(l) || l.hasPrefix(c) { return true }

        let commonPrefixCount = zip(l, c).prefix(while: { $0 == $1 }).count
        if commonPrefixCount >= 2 && Double(commonPrefixCount) >= Double(l.count) * 0.5 {
            return true
        }
        return false
    }

    static func appendPhrase(_ base: String, _ addition: String) -> String {
        let trimmedBase = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAddition = addition.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedBase.isEmpty { return trimmedAddition }
        if trimmedAddition.isEmpty { return trimmedBase }

        if let last = trimmedBase.last, let first = trimmedAddition.first,
           last.isASCII && (last.isLetter || last.isNumber) &&
           first.isASCII && (first.isLetter || first.isNumber) {
            return "\(trimmedBase) \(trimmedAddition)"
        }
        return "\(trimmedBase)\(trimmedAddition)"
    }
}
