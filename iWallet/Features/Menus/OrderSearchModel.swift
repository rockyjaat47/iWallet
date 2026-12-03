@preconcurrency import AVFoundation
import Foundation
import Observation
@preconcurrency import Speech

@MainActor
@Observable
final class OrderSearchModel {
    enum Issue: Equatable {
        case permission
        case unavailable
        case audio

        var message: LocalizedStringResource {
            switch self {
            case .permission: "Allow microphone and speech recognition access in Settings to dictate an order search."
            case .unavailable: "Speech recognition is unavailable right now. You can enter a search using the keyboard."
            case .audio: "iWallet couldn’t start or continue recording. Try again or enter your search using the keyboard."
            }
        }
    }

    var query = ""
    private(set) var isActive = false
    var issue: Issue?
    @ObservationIgnored private var sessionID: UUID?
    @ObservationIgnored private var pendingTranscription: String?
    @ObservationIgnored private var receivedTranscription = false
    @ObservationIgnored private var startupTask: Task<Void, Never>?
    @ObservationIgnored private var updateTask: Task<Void, Never>?

    func start() {
        guard !isActive else { return }
        issue = nil
        isActive = true
        receivedTranscription = false
        let id = UUID()
        sessionID = id
        startupTask = Task { [weak self] in
            guard let self else { return }
            await self.startSession(id: id)
        }
    }

    private func startSession(id: UUID) async {
        defer {
            if sessionID == id { startupTask = nil }
        }
        guard sessionID == id, !Task.isCancelled else { return }
        let authorization: SFSpeechRecognizerAuthorizationStatus = await withCheckedContinuation { response in
            SFSpeechRecognizer.requestAuthorization { response.resume(returning: $0) }
        }
        guard sessionID == id else { return }
        guard authorization == .authorized else {
            stop()
            issue = .permission
            return
        }

        let hasMicrophonePermission: Bool = await withCheckedContinuation { response in
            AVAudioApplication.requestRecordPermission { response.resume(returning: $0) }
        }
        guard sessionID == id else { return }
        guard hasMicrophonePermission else {
            stop()
            issue = .permission
            return
        }

        do {
            try await OrderDictation.shared.start(id: id, locale: .current) { [weak self] update in
                Task { @MainActor in self?.receive(update, for: id) }
            }
            if sessionID != id {
                await OrderDictation.shared.stop(id: id)
            }
        } catch OrderDictation.StartError.unavailable {
            guard sessionID == id else { return }
            stop()
            issue = .unavailable
        } catch {
            guard sessionID == id else { return }
            stop()
            issue = .audio
        }
    }

    func stop() {
        guard let id = sessionID else { return }
        sessionID = nil
        isActive = false
        startupTask?.cancel()
        startupTask = nil
        updateTask?.cancel()
        updateTask = nil
        publishTranscription()
        Task { await OrderDictation.shared.stop(id: id) }
    }

    private func receive(_ update: OrderDictation.Update, for id: UUID) {
        guard sessionID == id else { return }
        if let text = update.transcription {
            pendingTranscription = text
            receivedTranscription = true
        }
        if update.finished {
            let failedWithoutText = update.failed && !receivedTranscription
            stop()
            if failedWithoutText { issue = .audio }
        } else if pendingTranscription != nil && updateTask == nil {
            updateTask = Task { [weak self] in
                do {
                    try await Task.sleep(for: .milliseconds(160))
                } catch {
                    return
                }
                guard let self, self.sessionID == id else { return }
                self.updateTask = nil
                self.publishTranscription()
            }
        }
    }

    private func publishTranscription() {
        guard let transcription = pendingTranscription else { return }
        pendingTranscription = nil
        if query != transcription { query = transcription }
    }
}

/// Serializes audio ownership even when separate iPad windows request dictation.
private actor OrderDictation {
    struct Update: Sendable {
        let transcription: String?
        let finished: Bool
        let failed: Bool
    }

    enum StartError: Error {
        case unavailable, invalidInput
    }

    static let shared = OrderDictation()
    private var sessionID: UUID?
    private var receiver: (@Sendable (Update) -> Void)?
    private var audioEngine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var hasTap = false
    private var sessionIsActive = false

    func start(id: UUID, locale: Locale, receive: @escaping @Sendable (Update) -> Void) throws {
        try Task.checkCancellation()
        if sessionID != nil {
            let previousReceiver = receiver
            tearDown()
            previousReceiver?(Update(transcription: nil, finished: true, failed: false))
        }
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            throw StartError.unavailable
        }
        let callbackQueue = OperationQueue()
        callbackQueue.maxConcurrentOperationCount = 1
        callbackQueue.qualityOfService = .userInitiated
        recognizer.queue = callbackQueue

        let engine = AVAudioEngine()
        let audioSession = AVAudioSession.sharedInstance()
        sessionID = id
        receiver = receive
        self.recognizer = recognizer
        audioEngine = engine

        do {
            try audioSession.setCategory(.record, mode: .measurement)
            try audioSession.setActive(true)
            sessionIsActive = true
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                throw StartError.invalidInput
            }

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
            self.request = request
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { @Sendable buffer, _ in
                request.append(buffer)
            }
            hasTap = true
            engine.prepare()
            try Task.checkCancellation()
            try engine.start()
            try Task.checkCancellation()
            recognition = recognizer.recognitionTask(with: request) { @Sendable result, error in
                let text = result?.bestTranscription.formattedString
                let failed = error != nil
                receive(Update(transcription: text, finished: result?.isFinal == true || failed, failed: failed))
            }
        } catch {
            tearDown()
            throw error
        }
    }

    func stop(id: UUID) {
        guard sessionID == id else { return }
        tearDown()
    }

    private func tearDown() {
        sessionID = nil
        receiver = nil
        if let audioEngine {
            if audioEngine.isRunning { audioEngine.stop() }
            if hasTap { audioEngine.inputNode.removeTap(onBus: 0) }
        }
        hasTap = false
        request?.endAudio()
        recognition?.cancel()
        request = nil
        recognition = nil
        recognizer = nil
        audioEngine = nil
        if sessionIsActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            sessionIsActive = false
        }
    }
}
