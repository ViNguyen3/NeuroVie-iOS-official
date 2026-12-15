import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Combine
import UIKit
import FirebaseAuth

// Phase 4B: authenticated live-talk replies. No persistent memory or device actions yet.
struct AssistantReplyRequest: Encodable {
    struct Turn: Codable { let role: String; let content: String }
    struct Runtime: Encodable {
        let currentDate: String
        let currentTime: String
        let timezone: String
        static func now(_ date: Date = Date(), zone: TimeZone = .current) -> Self {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = Calendar(identifier: .gregorian)
            formatter.timeZone = zone
            formatter.dateFormat = "yyyy-MM-dd"
            let day = formatter.string(from: date)
            formatter.dateFormat = "HH:mm:ss"
            return Self(currentDate: day, currentTime: formatter.string(from: date), timezone: zone.identifier)
        }
    }
    var mode = "live_talk"
    let avatarId: String
    let voiceId: String
    let userText: String
    let personality: String
    let userProfileSummary: String
    let history: [Turn]
    let runtime: Runtime
}

struct AssistantReplyResult: Decodable {
    struct Intent: Decodable { let type: String? }
    let content: String?
    let replyText: String?
    let motion: String?
    let intent: Intent?
    let toolUsed: String?
    let ui: AssistantOptionalToolCard?
    var text: String {
        let value = (content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? (replyText ?? "").trimmingCharacters(in: .whitespacesAndNewlines) : value
    }
}

@MainActor
final class ConversationModeController: ObservableObject {
    @Published private(set) var busy = false
    @Published private(set) var loopEnabled = false
    private var loopID = UUID()
    private weak var loopVoice: RealtimeTranscriptionManager?
    @Published private(set) var replyText = ""
    @Published private(set) var toolCard: AssistantToolCard?
    @Published private(set) var status = ""
    @Published private(set) var motionTag = ""
    @Published private(set) var intentType = ""
    @Published private(set) var avatarName = ""
    @Published private(set) var speechMouthLevel: Float = 0
    @Published private(set) var speechActive = false
    @Published private(set) var speechReaction: Live2DReaction?
    private let sound = SoundUtils()

    private func clearSpeechAnimation() {
        speechMouthLevel = 0
        speechActive = false
        speechReaction = nil
    }
    private static func reactionGroup(_ tag: String) -> Live2DReaction.Group {
        switch tag.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() {
        case "HAPPY": return .happy
        case "SAD": return .sad
        case "ANGRY": return .angry
        case "IDLE": return .idle
        default: return .tapBody
        }
    }
    private var history: [AssistantReplyRequest.Turn] = []
    private var contextUID: String?
    private var contextAvatar: String?
    private var generation = UUID()
    private var task: Task<Void, Never>?

    // One explicit user start; all later turns are serial and belong to this loop ID.
    func startLoop(voice: RealtimeTranscriptionManager, arguments: AvatarLaunchArguments?, senderUID: String?) {
        guard !loopEnabled, !busy, !voice.running else { return }
        guard let uid = senderUID, Auth.auth().currentUser?.uid == uid,
              let args = arguments, let avatarID = args.uid, !avatarID.isEmpty else {
            status = "Sign in and select a character before starting a conversation."
            return
        }
        prepare()
        loopVoice = voice
        loopID = UUID(); loopEnabled = true
        #if DEBUG
        print("[NeuroVieLoop] Started")
        #endif
        arm(loopID, arguments: args, uid: uid)
    }

    private func arm(_ id: UUID, arguments: AvatarLaunchArguments, uid: String) {
        guard loopEnabled, loopID == id else { return }
        guard UIApplication.shared.applicationState == .active,
              Auth.auth().currentUser?.uid == uid,
              let voice = loopVoice, !voice.running, !busy else {
            finishLoop("Conversation stopped. Tap microphone to restart.")
            return
        }
        status = "Conversation active. Speak when listening."
        #if DEBUG
        print("[NeuroVieLoop] Opening microphone session")
        #endif
        voice.start(onFinal: { [weak self] transcript in
            guard let self, self.loopEnabled, self.loopID == id else { return }
            self.submit(transcript, arguments: arguments, senderUID: uid)
        }, onStopped: { [weak self] message in
            guard let self, self.loopEnabled, self.loopID == id else { return }
            self.finishLoop(message)
        })
    }

    func stopLoop(message: String = "Conversation stopped.") {
        finishLoop(message)
    }

    private func finishLoop(_ message: String) {
        cancel()
        status = message
        #if DEBUG
        print("[NeuroVieLoop] Ended")
        #endif
    }

    func prepare() {
        cancel()
        replyText = ""; motionTag = ""; intentType = ""; avatarName = ""; toolCard = nil
    }

    // Quick assistant sends a single voice_turn, with the same memory and voice gateway.
    func submitSingle(_ text: String, arguments: AvatarLaunchArguments?, senderUID: String?) {
        guard !busy, !loopEnabled else { return }
        prepare()
        submit(text, arguments: arguments, senderUID: senderUID, mode: "voice_turn")
    }

    private func submit(_ transcript: String, arguments: AvatarLaunchArguments?, senderUID: String?, mode: String = "live_talk") {
        guard (loopEnabled || mode == "voice_turn"), !busy else { return }
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { finishLoop("No speech received. Tap microphone to restart."); return }
        guard let args = arguments, let avatarID = args.uid, !avatarID.isEmpty,
              let uid = senderUID, Auth.auth().currentUser?.uid == uid else {
            finishLoop("Sign in and select a character before starting a conversation."); return
        }
        if contextUID != uid || contextAvatar != avatarID {
            history.removeAll(); contextUID = uid; contextAvatar = avatarID
        }
        // Memory is hydrated inside the cancellable task before the request.
        let id = UUID(); generation = id
        let activeLoop = loopID
        avatarName = args.name ?? "Character"
        busy = true; status = "Thinking…"; replyText = ""; motionTag = ""; intentType = ""; toolCard = nil
        task = Task { [weak self] in
            guard let self else { return }
            var resumeListening = false
            defer {
                if self.generation == id {
                    self.clearSpeechAnimation()
                    self.busy = false; self.task = nil
                    if self.loopEnabled && self.loopID == activeLoop {
                        if resumeListening {
                            self.arm(activeLoop, arguments: args, uid: uid)
                        } else {
                            self.finishLoop(self.status)
                        }
                    }
                }
            }
            do {
                guard let user = Auth.auth().currentUser, user.uid == uid else { throw Failure("Account changed.") }
                let memory = try await MemorySessionCache.shared.load(uid: uid, avatar: avatarID, fallback: self.history)
                try self.check(id, uid: uid)
                let requestBody = AssistantReplyRequest(mode: mode, avatarId: avatarID, voiceId: args.voiceId ?? "",
                    userText: text, personality: args.personality ?? "", userProfileSummary: memory.profileSummary,
                    history: memory.history, runtime: .now())
                self.history = memory.history
                let token = try await user.getIDToken()
                try self.check(id, uid: uid)
                var request = URLRequest(url: URL(string: "https://us-central1-messageapp-2c1d1.cloudfunctions.net/assistantReply")!)
                request.httpMethod = "POST"; request.timeoutInterval = 60
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
                request.httpBody = try JSONEncoder().encode(requestBody)
                #if DEBUG
                print("[NeuroVieReply] Request: \(mode), history=\(requestBody.history.count)")
                #endif
                let (data, response) = try await URLSession.shared.data(for: request)
                try self.check(id, uid: uid)
                guard let http = response as? HTTPURLResponse else { throw Failure("Invalid assistant response.") }
                #if DEBUG
                print("[NeuroVieReply] HTTP \(http.statusCode)")
                #endif
                guard (200..<300).contains(http.statusCode) else { throw Failure("Assistant request failed (HTTP \(http.statusCode)).") }
                let result = try JSONDecoder().decode(AssistantReplyResult.self, from: data)
                guard !result.text.isEmpty else { throw Failure("Assistant returned an empty reply.") }
                self.motionTag = result.motion ?? "TAP_BODY"
                self.intentType = result.intent?.type ?? "unknown"
                // The backend may claim an action succeeded. Do not present that as executed.
                if !self.intentType.isEmpty && self.intentType != "unknown" {
                    self.replyText = ""; self.status = "Device action not available in this migration batch: \(self.intentType). Nothing executed on iOS."
                } else {
                    self.replyText = result.text; self.status = "Reply received."
                    if mode == "voice_turn" { self.toolCard = result.ui?.value }
                    self.history.append(.init(role: "user", content: text))
                    self.history.append(.init(role: "assistant", content: result.text))
                    self.history = Array(self.history.suffix(12))
                    MemorySessionCache.shared.recordExchange(uid: uid, avatar: avatarID, user: text, assistant: result.text)
                }
                #if DEBUG
                print("[NeuroVieReply] Reply received: \(result.text.count) characters; motion=\(self.motionTag); intent=\(self.intentType); tool=\(result.toolUsed ?? "none")")
                #endif
                if !self.replyText.isEmpty {
                    self.status = "Generating voice…"
                    do {
                        try await self.sound.speak(text: result.text, avatarID: avatarID, uid: uid, mode: mode, onPlaying: { provider in
                            guard self.generation == id else { return }
                            self.status = "Speaking (\(provider))…"
                            self.speechActive = true
                            self.speechReaction = Live2DReaction(group: Self.reactionGroup(self.motionTag), mode: .automatic)
                            #if DEBUG
                            print("[NeuroVieLipSync] Started; reaction=\(self.motionTag)")
                            #endif
                        }, onMouthLevel: { level in
                            guard self.generation == id else { return }
                            self.speechMouthLevel = level
                        })
                        try self.check(id, uid: uid)
                        self.clearSpeechAnimation()
                        self.status = mode == "voice_turn" ? "Ready for your next question." : "Resuming listening…"
                        #if DEBUG
                        print("[NeuroVieLoop] Playback completed; preparing next turn")
                        #endif
                        // SoundUtils has already released playback audio. Allow speaker tail to settle.
                        if mode == "live_talk" {
                            try await Task.sleep(for: .milliseconds(350))
                            try self.check(id, uid: uid)
                            resumeListening = true
                        }
                    } catch {
                        guard self.generation == id else { return }
                        try self.check(id, uid: uid)
                        self.status = "Voice unavailable: \(error.localizedDescription)"
                        #if DEBUG
                        print("[NeuroVieTTS] Failed: \(error.localizedDescription)")
                        #endif
                    }
                }
            } catch {
                guard self.generation == id else { return }
                self.status = error.localizedDescription
                #if DEBUG
                print("[NeuroVieReply] Failed: \((error as NSError).domain) / \((error as NSError).code)")
                #endif
            }
        }
    }
    func cancel() {
        // Invalidate both generations BEFORE stopping audio: stop callbacks cannot rearm.
        let voice = loopVoice
        loopVoice = nil; loopEnabled = false; loopID = UUID()
        generation = UUID(); task?.cancel(); task = nil
        if let voice, voice.running { voice.stop() }
        sound.stop(); clearSpeechAnimation(); busy = false; status = ""
    }
    func reset() {
        prepare(); history.removeAll(); contextUID = nil; contextAvatar = nil
    }
    private func check(_ id: UUID, uid: String) throws {
        try Task.checkCancellation()
        guard generation == id, Auth.auth().currentUser?.uid == uid else { throw CancellationError() }
    }
    private struct Failure: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }
}
