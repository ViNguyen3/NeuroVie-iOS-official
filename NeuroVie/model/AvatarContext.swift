import Foundation
// Kotlin ArrayDeque -> Swift Array; trimming policy belongs to MemoryRecorder (later).
struct AvatarContext: Codable {
    let avatarId: String
    var summary = ""
    var lastTurns: [ChatTurn] = []
    var updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    var version: Int64 = 0
}
struct ChatTurn: Codable {
    var role: String
    let text: String
    let ts: Int64
    init(role: String, text: String, ts: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) {
        self.role = role; self.text = text; self.ts = ts
    }
}
