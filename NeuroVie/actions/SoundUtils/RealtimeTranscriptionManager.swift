import Foundation
@preconcurrency import AVFoundation
import Combine
import FirebaseAuth

// Phase 4A: explicit microphone session. No permanent provider API keys on device.
@MainActor
final class RealtimeTranscriptionManager: ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var status = "Ready"
    @Published private(set) var partial = ""
    @Published private(set) var finalTranscript = ""

    private var generation = UUID()
    private var startup: Task<Void, Never>?
    private var sender: Task<Void, Never>?
    private var receiver: Task<Void, Never>?
    private var deadline: Task<Void, Never>?
    private var socket: URLSessionWebSocketTask?
    private var engine: AVAudioEngine?
    private var audioActive = false
    private var tapInstalled = false
    private var audioContinuation: AsyncThrowingStream<Data, Error>.Continuation?
    private var partialByItem: [String: String] = [:]
    private var completedItems: Set<String> = []
    private var onFinalTurn: ((String) -> Void)?
    private var onStopped: ((String) -> Void)?

    func toggle() { if running { stop() } else { start() } }

    func start(onFinal: ((String) -> Void)? = nil, onStopped: ((String) -> Void)? = nil) {
        guard !running else { return }
        onFinalTurn = onFinal
        self.onStopped = onStopped
        #if DEBUG
        print("[NeuroVieVoice] Starting microphone session")
        #endif
        let id = UUID(); generation = id
        running = true; status = "Requesting microphone permission…"
        partial = ""; finalTranscript = ""; partialByItem = [:]; completedItems = []
        startup = Task { [weak self] in
            guard let self else { return }
            do {
                guard await AVAudioApplication.requestRecordPermission() else {
                    throw Failure("Microphone permission denied. Enable it in iPhone Settings.")
                }
                try self.check(id)
                self.status = "Connecting to transcription…"
                self.deadline = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(45)) } catch { return }
                    guard let self, self.generation == id else { return }
                    self.stop(message: "Transcription connection timed out.")
                }
                guard let user = Auth.auth().currentUser else { throw Failure("Sign in before using voice.") }
                let uid = user.uid
                let token = try await user.getIDToken()
                try self.check(id)
                var request = URLRequest(url: URL(string: "https://us-central1-messageapp-2c1d1.cloudfunctions.net/openaiRealtimeSession")!)
                request.httpMethod = "GET"
                request.timeoutInterval = 25
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                let (data, response) = try await URLSession.shared.data(for: request)
                try self.check(id)
                guard Auth.auth().currentUser?.uid == uid else { throw Failure("Account changed.") }
                guard let http = response as? HTTPURLResponse else { throw Failure("Invalid session response.") }
                guard (200..<300).contains(http.statusCode) else { throw Failure("Session endpoint HTTP \(http.statusCode).") }
                let secret = try JSONDecoder().decode(ClientSecret.self, from: data).client_secret
                guard !secret.isEmpty else { throw Failure("Missing transcription session token.") }
                #if DEBUG
                print("[NeuroVieVoice] Session token received")
                #endif
                var wsRequest = URLRequest(url: URL(string: "wss://api.openai.com/v1/realtime?intent=transcription")!)
                wsRequest.setValue("Bearer \(secret)", forHTTPHeaderField: "Authorization")
                let ws = URLSession.shared.webSocketTask(with: wsRequest)
                self.socket = ws
                ws.resume()
                // Match active Android sendSessionUpdate, including auto language detection.
                try await ws.send(.string(try Self.jsonString(Self.sessionUpdate)))
                try self.check(id)
                self.status = "Configuring transcription…"
                // Bounded handshake: stop if the session never acknowledges the configuration.
                self.deadline?.cancel()
                self.deadline = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(20)) } catch { return }
                    guard let self, self.generation == id else { return }
                    self.stop(message: "Transcription session did not become ready.")
                }
                self.receiver = Task { [weak self] in
                    guard let self else { return }
                    do {
                        while !Task.isCancelled && self.generation == id {
                            let message = try await ws.receive()
                            try self.check(id)
                            let data: Data
                            switch message {
                            case .string(let text): data = Data(text.utf8)
                            case .data(let bytes): data = bytes
                            @unknown default: continue
                            }
                            let event = try JSONDecoder().decode(RealtimeEvent.self, from: data)
                            try self.handle(event, id: id, ws: ws)
                        }
                    } catch { self.fail(error, id: id) }
                }
            } catch { self.fail(error, id: id) }
        }
    }

    private func handle(_ event: RealtimeEvent, id: UUID, ws: URLSessionWebSocketTask) throws {
        #if DEBUG
        print("[NeuroVieVoice] Event: \(event.type)")
        #endif
        let item = event.item_id ?? "current"
        switch event.type {
        case "session.updated", "transcription_session.updated":
            guard engine == nil else { return }
            deadline?.cancel()
            try beginAudio(id: id, ws: ws)
            status = "Listening…"
            // Temporary development limit: no unattended streaming microphone sessions.
            deadline = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(90)) } catch { return }
                guard let self, self.generation == id else { return }
                self.stop(message: "No completed turn within 90 seconds. Tap microphone to restart.")
            }
        case "input_audio_buffer.speech_started": status = "Speech detected…"
        case "input_audio_buffer.speech_stopped": status = "Transcribing…"
        case "conversation.item.input_audio_transcription.delta", "transcript.text.delta":
            guard !completedItems.contains(item) else { return }
            partialByItem[item, default: ""] += event.delta ?? ""
            partial = partialByItem[item] ?? ""
        case "conversation.item.input_audio_transcription.completed", "transcript.text.done":
            guard event.item_id == nil || completedItems.insert(item).inserted else { return }
            let text = (event.transcript ?? event.text ?? partialByItem[item] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            partialByItem.removeValue(forKey: item); partial = ""
            if !text.isEmpty {
                finalTranscript = text
                #if DEBUG
                print("[NeuroVieVoice] Final transcript received: \(text.count) characters")
                #endif
            }
            if !text.isEmpty, let callback = onFinalTurn {
                // Stop capture before asking the backend. Manual stop never submits a turn.
                // Normal handoff is not a terminal stop of the conversation loop.
                onStopped = nil
                stop(message: "Transcript received.")
                callback(text)
                return
            }
            status = "Listening…"
        case "conversation.item.input_audio_transcription.failed", "error":
            throw Failure(event.error?.message ?? "Transcription provider returned an error.")
        default: break
        }
    }

    private func beginAudio(id: UUID, ws: URLSessionWebSocketTask) throws {
        let session = AVAudioSession.sharedInstance()
        // Diagnostic baseline: disable chat-specific audio mode for capture testing.
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try session.setActive(true); audioActive = true
        let engine = AVAudioEngine(); self.engine = engine
        let input = engine.inputNode
        let source = input.outputFormat(forBus: 0)
        #if DEBUG
        print("[NeuroVieVoice] Audio mode: \(session.mode.rawValue)")
        print("[NeuroVieVoice] Input route: \(session.currentRoute.inputs.map { $0.portType.rawValue })")
        print("[NeuroVieVoice] Input format: \(source.sampleRate) Hz, \(source.channelCount) channels, \(source.commonFormat.rawValue)")
        #endif
        guard source.sampleRate > 0, source.channelCount > 0 else { throw Failure("No microphone input route.") }
        guard let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24_000, channels: 1, interleaved: true),
              let converter = AVAudioConverter(from: source, to: target) else { throw Failure("Unable to convert microphone audio to 24 kHz mono PCM.") }
        let (stream, continuation) = AsyncThrowingStream<Data, Error>.makeStream(bufferingPolicy: .bufferingOldest(48))
        audioContinuation = continuation
        // No SwiftUI mutations or network sends on the audio callback thread.
        input.installTap(onBus: 0, bufferSize: 1024, format: source,
                         block: Self.makeTap(converter: converter, sourceRate: source.sampleRate, target: target, continuation: continuation))
        tapInstalled = true
        engine.prepare(); try engine.start()
        #if DEBUG
        print("[NeuroVieVoice] Audio engine running: \(engine.isRunning)")
        #endif
        sender = Task { [weak self] in
            do {
                #if DEBUG
                var sent = 0
                var windowBytes = 0
                var peak = 0
                #endif
                for try await bytes in stream {
                    guard let self else { return }
                    try self.check(id)
                    try await ws.send(.string(try Self.jsonString(["type": "input_audio_buffer.append", "audio": bytes.base64EncodedString()])))
                    #if DEBUG
                    sent += 1
                    windowBytes += bytes.count
                    // Read PCM16 little-endian amplitudes without alignment assumptions.
                    let chunkPeak = bytes.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Int in
                        var maximum = 0
                        for i in stride(from: 0, to: raw.count - raw.count % 2, by: 2) {
                            let bits = UInt16(raw[i]) | (UInt16(raw[i + 1]) << 8)
                            maximum = max(maximum, abs(Int(Int16(bitPattern: bits))))
                        }
                        return maximum
                    }
                    peak = max(peak, chunkPeak)
                    if sent == 1 || windowBytes >= 48_000 {
                        print("[NeuroVieVoice] Sent PCM: packets=\(sent), windowBytes=\(windowBytes), peak=\(peak)/32768")
                        windowBytes = 0; peak = 0
                    }
                    #endif
                }
            } catch { self?.fail(error, id: id) }
        }
    }

    // Construct the callback outside the main actor; the converter is used only by this tap.
    nonisolated private static func makeTap(converter: AVAudioConverter, sourceRate: Double, target: AVAudioFormat,
        continuation: AsyncThrowingStream<Data, Error>.Continuation) -> AVAudioNodeTapBlock {
        #if DEBUG
        var callbacks = 0
        var rawWindowPeak: Float = 0
        #endif
        return { buffer, _ in
            #if DEBUG
            callbacks += 1
            if callbacks == 1 {
                print("[NeuroVieVoice] First microphone tap: \(buffer.frameLength) frames")
            }
            // Inspect the input before AVAudioConverter touches it.
            if let samples = buffer.floatChannelData?[0] {
                let sampleStride = buffer.stride
                for frame in 0..<Int(buffer.frameLength) {
                    let magnitude = abs(samples[frame * sampleStride])
                    if magnitude.isFinite { rawWindowPeak = max(rawWindowPeak, magnitude) }
                }
                if callbacks == 1 || callbacks % 10 == 0 {
                    print("[NeuroVieVoice] RAW microphone peak=\(rawWindowPeak) (Float32, before conversion)")
                    rawWindowPeak = 0
                }
            } else if callbacks == 1 {
                print("[NeuroVieVoice] RAW microphone Float32 data unavailable: format=\(buffer.format.commonFormat.rawValue)")
            }
            #endif
            let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * 24_000 / sourceRate)) + 64
            guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
            var supplied = false
            var error: NSError?
            let result = converter.convert(to: output, error: &error) { _, state in
                if supplied { state.pointee = .noDataNow; return nil }
                supplied = true; state.pointee = .haveData; return buffer
            }
            if result == .error {
                continuation.finish(throwing: error ?? NSError(domain: "NeuroVieAudio", code: 1)); return
            }
            guard output.frameLength > 0, let samples = output.int16ChannelData?[0] else {
                #if DEBUG
                if callbacks == 1 || callbacks % 100 == 0 {
                    print("[NeuroVieVoice] Converter produced no PCM: status=\(result.rawValue), frames=\(output.frameLength)")
                }
                #endif
                return
            }
            let data = Data(bytes: samples, count: Int(output.frameLength) * MemoryLayout<Int16>.size)
            if case .dropped = continuation.yield(data) {
                continuation.finish(throwing: NSError(domain: "NeuroVieAudioBackpressure", code: 2))
            }
        }
    }

    func stop(message: String = "Stopped") {
        let stopped = onStopped
        onStopped = nil
        onFinalTurn = nil
        generation = UUID(); running = false; status = message
        deadline?.cancel(); startup?.cancel(); sender?.cancel(); receiver?.cancel()
        deadline = nil; startup = nil; sender = nil; receiver = nil
        engine?.stop()
        if tapInstalled { engine?.inputNode.removeTap(onBus: 0) }
        tapInstalled = false; engine = nil
        audioContinuation?.finish(); audioContinuation = nil
        socket?.cancel(with: .normalClosure, reason: nil); socket = nil
        if audioActive { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        audioActive = false; partial = ""; partialByItem = [:]
        // Report terminal capture failure/timeout only after releasing audio resources.
        stopped?(message)
    }

    private func check(_ id: UUID) throws {
        try Task.checkCancellation()
        guard generation == id, running else { throw CancellationError() }
    }
    private func fail(_ error: Error, id: UUID) {
        guard generation == id else { return }
        stop(message: error.localizedDescription)
        print("[NeuroVieVoice] session stopped with error: \((error as NSError).domain) / \((error as NSError).code)")
    }
    private struct ClientSecret: Decodable { let client_secret: String }
    private struct Failure: LocalizedError { let message: String; init(_ message: String) { self.message = message }; var errorDescription: String? { message } }
    private struct RealtimeEvent: Decodable {
        struct ProviderError: Decodable { let message: String? }
        let type: String
        let item_id: String?
        let delta: String?
        let transcript: String?
        let text: String?
        let error: ProviderError?
    }
    private static func jsonString(_ object: [String: Any]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }
    private static var sessionUpdate: [String: Any] {
        ["type": "session.update", "session": ["type": "transcription", "audio": ["input": [
            "format": ["type": "audio/pcm", "rate": 24000],
            "noise_reduction": ["type": "near_field"],
            "transcription": ["model": "gpt-4o-transcribe", "prompt": ""],
            "turn_detection": ["type": "server_vad", "threshold": 0.5, "prefix_padding_ms": 300, "silence_duration_ms": 500]
        ]], "include": ["item.input_audio_transcription.logprobs"]]]
    }
}
