import Foundation
import Combine
import FirebaseAuth

@MainActor
final class ChatViewModel: ObservableObject {
    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var loading = false
    @Published private(set) var ready = false
    @Published private(set) var sending = false
    @Published private(set) var error = ""
    @Published private(set) var stage = ""
    @Published var draft = ""
    private var task: Task<Void, Never>?
    private var generation = UUID()
    private var authHandle: AuthStateDidChangeListenerHandle?
    private var uid: String?
    private var avatarID: String?

    func open(arguments: AvatarLaunchArguments?, senderUID: String?) {
        close()
        messages = []; draft = ""; error = ""
        guard let args = arguments, let avatar = args.uid, !avatar.isEmpty,
              let user = senderUID, Auth.auth().currentUser?.uid == user else {
            error = "Sign in and select a character before opening chat."; return
        }
        uid = user; avatarID = avatar
        let id = generation
        authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, account in
            let currentUID = account?.uid
            Task { @MainActor [weak self] in
                guard let self, self.generation == id, self.uid == user, currentUID != user else { return }
                self.close(); self.messages = []; self.draft = ""; self.error = "Account changed. Reopen chat."
            }
        }
        let repo = ChatRepository(uid: user, avatarID: avatar)
        loading = true
        task = Task { [weak self] in
            guard let self else { return }
            defer { if self.generation == id { self.loading = false; self.task = nil } }
            do {
                let loaded = try await repo.load()
                try self.check(id, repo: repo)
                self.messages = loaded; self.ready = true
                #if DEBUG
                print("[NeuroVieChat] Loaded \(loaded.count) messages")
                #endif
            } catch {
                guard self.generation == id else { return }
                self.error = "Could not load chat: \(error.localizedDescription)"
            }
        }
    }
    func send(arguments: AvatarLaunchArguments?, senderUID: String?) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ready, !loading, !sending, !text.isEmpty, let args = arguments,
              let user = senderUID, let avatar = args.uid, uid == user, avatarID == avatar,
              Auth.auth().currentUser?.uid == user else { return }
        guard text.utf16.count <= 8000 else { error = "Message is too long (8,000 UTF-16 units maximum)."; return }
        let repo = ChatRepository(uid: user, avatarID: avatar)
        let history = Array(messages.filter { $0.isText && ["user", "assistant"].contains($0.role) && !$0.content.isEmpty }.suffix(12))
            .map { AssistantReplyRequest.Turn(role: $0.role, content: $0.content) }
        let message = ChatMessage(role: "user", content: text)
        let id = generation
        sending = true; error = ""; stage = "Saving message…"; draft = ""
        task = Task { [weak self] in
            guard let self else { return }
            defer { if self.generation == id { self.sending = false; self.stage = ""; self.task = nil } }
            var userSaved = false
            var replySaved = false
            do {
                try await repo.save(message)
                try self.check(id, repo: repo)
                userSaved = true; self.messages.append(message); self.stage = "typing.."
                #if DEBUG
                print("[NeuroVieChat] User message saved")
                #endif
                let result = try await ChatAIManager.reply(text: text, arguments: args, uid: user, history: history)
                try self.check(id, repo: repo)
                let intent = result.intent?.type ?? "unknown"
                guard intent.isEmpty || intent == "unknown" else {
                    self.error = "Device action unavailable in this migration: \(intent). Nothing executed on iOS."
                    return
                }
                let cleaned = ChatAIManager.clean(result.text)
                guard !cleaned.isEmpty else { throw ChatFailure("Assistant returned an empty reply.") }
                // Millisecond timestamps match Android; keep the reply after its user turn.
                let reply = ChatMessage(role: "assistant", content: cleaned, timestamp: max(ChatMessage.now(), message.timestamp + 1))
                self.stage = "Saving reply…"
                try await repo.save(reply)
                try self.check(id, repo: repo)
                replySaved = true; self.messages.append(reply)
                MemorySessionCache.shared.recordExchange(uid: user, avatar: avatar, user: text, assistant: result.text)
                #if DEBUG
                print("[NeuroVieChat] Assistant message saved; length=\(cleaned.count)")
                #endif
            } catch {
                guard self.generation == id else { return }
                if !userSaved {
                    self.error = "Message save not confirmed. Reopen chat to check before sending again. \(error.localizedDescription)"
                    self.ready = false
                    if self.draft.isEmpty { self.draft = text }
                } else if !replySaved {
                    self.error = "Your message was saved, but the reply was not confirmed. Reopen chat to check. \(error.localizedDescription)"
                    self.ready = false
                }
            }
        }
    }
    func close() {
        generation = UUID(); task?.cancel(); task = nil
        if let authHandle { Auth.auth().removeStateDidChangeListener(authHandle) }
        authHandle = nil; uid = nil; avatarID = nil
        ready = false; loading = false; sending = false; stage = ""
    }
    private func check(_ id: UUID, repo: ChatRepository) throws {
        try repo.checkAccount()
        guard generation == id else { throw CancellationError() }
    }
}
