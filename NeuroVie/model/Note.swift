import Foundation

// Matches Android Note.kt. Firestore stores milliseconds, not a Timestamp object.
struct Note: Identifiable, Sendable {
    let id: String
    var title: String
    var content: String
    var timestamp: Int64
    let userId: String
    var userEmail: String

    static func now() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
    var date: Date { Date(timeIntervalSince1970: Double(timestamp) / 1000) }
    var displayTitle: String { title.isEmpty ? "Untitled Note" : title }

    init(id: String = UUID().uuidString, title: String = "", content: String = "",
         timestamp: Int64 = Note.now(), userId: String, userEmail: String = "") {
        self.id = id; self.title = title; self.content = content
        self.timestamp = timestamp; self.userId = userId; self.userEmail = userEmail
    }

    init?(documentID: String, data: [String: Any], uid: String) {
        guard data["userId"] as? String == uid,
              let timestamp = (data["timestamp"] as? NSNumber)?.int64Value else { return nil }
        self.init(id: documentID, title: data["title"] as? String ?? "",
                  content: data["content"] as? String ?? "", timestamp: timestamp,
                  userId: uid, userEmail: data["userEmail"] as? String ?? "")
    }

    var firestoreData: [String: Any] {
        ["id": id, "title": title, "content": content, "timestamp": timestamp,
         "userId": userId, "userEmail": userEmail]
    }
}
