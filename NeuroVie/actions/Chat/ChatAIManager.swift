import Foundation
import FirebaseAuth

@MainActor
enum ChatAIManager {
    private struct Request: Encodable {
        let mode = "chat"
        let avatarId: String
        let voiceId: String
        let userText: String
        let personality: String
        let userProfileSummary: String
        let history: [AssistantReplyRequest.Turn]
        let runtime: AssistantReplyRequest.Runtime
    }
    static func reply(text: String, arguments: AvatarLaunchArguments, uid: String,
                      history: [AssistantReplyRequest.Turn]) async throws -> AssistantReplyResult {
        guard let user = Auth.auth().currentUser, user.uid == uid,
              let avatarID = arguments.uid, !avatarID.isEmpty else { throw ChatFailure("Account or avatar unavailable.") }
        let memory = try await MemorySessionCache.shared.load(uid: uid, avatar: avatarID, fallback: history)
        try Task.checkCancellation()
        guard Auth.auth().currentUser?.uid == uid else { throw CancellationError() }
        let token = try await user.getIDToken()
        try Task.checkCancellation()
        guard Auth.auth().currentUser?.uid == uid else { throw CancellationError() }
        var request = URLRequest(url: URL(string: "https://us-central1-messageapp-2c1d1.cloudfunctions.net/assistantReply")!)
        request.httpMethod = "POST"; request.timeoutInterval = 60
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Request(avatarId: avatarID, voiceId: arguments.voiceId ?? "",
            userText: text, personality: arguments.personality ?? "", userProfileSummary: memory.profileSummary,
            history: memory.history, runtime: .now()))
        #if DEBUG
        print("[NeuroVieChat] Request: chat, history=\(memory.history.count)")
        #endif
        let (data, response) = try await URLSession.shared.data(for: request)
        try Task.checkCancellation()
        guard Auth.auth().currentUser?.uid == uid else { throw CancellationError() }
        guard let http = response as? HTTPURLResponse else { throw ChatFailure("Invalid assistant response.") }
        #if DEBUG
        print("[NeuroVieChat] HTTP \(http.statusCode)")
        #endif
        guard (200..<300).contains(http.statusCode) else { throw ChatFailure("Assistant request failed (HTTP \(http.statusCode)).") }
        return try JSONDecoder().decode(AssistantReplyResult.self, from: data)
    }
    static func clean(_ text: String) -> String {
        // Match Android's cleanVoiceTags without collapsing paragraph breaks.
        text.replacingOccurrences(of: #"\[[a-zA-Z_]+\]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
