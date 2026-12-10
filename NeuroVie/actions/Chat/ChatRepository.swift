import Foundation
import FirebaseAuth
import FirebaseFirestore

struct ChatMessage: Identifiable {
    let id: String
    let role: String
    let content: String
    let timestamp: Int64
    let messageType: String
    let imageUrl: String
    let imageStoragePath: String

    init(id: String = UUID().uuidString, role: String, content: String,
         timestamp: Int64 = ChatMessage.now(), messageType: String = "text",
         imageUrl: String = "", imageStoragePath: String = "") {
        self.id = id; self.role = role; self.content = content; self.timestamp = timestamp
        self.messageType = messageType; self.imageUrl = imageUrl; self.imageStoragePath = imageStoragePath
    }
    static func now() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
    init?(document: QueryDocumentSnapshot) {
        let d = document.data()
        guard d["isTyping"] as? Bool != true,
              let role = d["role"] as? String else { return nil }
        self.init(id: document.documentID, role: role, content: d["content"] as? String ?? "",
                  timestamp: (d["timestamp"] as? NSNumber)?.int64Value ?? 0,
                  messageType: d["messageType"] as? String ?? "",
                  imageUrl: d["imageUrl"] as? String ?? "", imageStoragePath: d["imageStoragePath"] as? String ?? "")
    }
    var firestoreData: [String: Any] {
        ["role": role, "content": content, "timestamp": timestamp, "messageType": messageType,
         "imageUrl": imageUrl, "imageStoragePath": imageStoragePath, "isTyping": false]
    }
    var isText: Bool { (messageType.isEmpty || messageType == "text") && imageUrl.isEmpty && imageStoragePath.isEmpty }
}

struct ChatFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

@MainActor
struct ChatRepository {
    let uid: String
    let avatarID: String
    private var db: Firestore { Firestore.firestore() }
    private var thread: DocumentReference { db.collection("avatarChats").document("\(uid)_\(avatarID)") }
    func checkAccount() throws {
        try Task.checkCancellation()
        guard Auth.auth().currentUser?.uid == uid, !uid.isEmpty,
              !avatarID.isEmpty, !uid.contains("/"), !avatarID.contains("/") else {
            throw ChatFailure("Sign in and select a valid character.")
        }
    }
    // Load existing threads without modifying them. The first send creates the thread.
    func load() async throws -> [ChatMessage] {
        try checkAccount()
        let snapshot = try await thread.collection("messages")
            .order(by: "timestamp", descending: true).limit(to: 100).getDocuments(source: .server)
        try checkAccount()
        return Array(snapshot.documents.compactMap { ChatMessage(document: $0) }.reversed())
    }
    func save(_ message: ChatMessage) async throws {
        try checkAccount()
        let ref = thread
        let snapshot = try await ref.getDocument(source: .server)
        try checkAccount()
        var data: [String: Any] = ["updatedAt": ChatMessage.now()]
        if !snapshot.exists { data["createdAt"] = ChatMessage.now() }
        let batch = db.batch()
        batch.setData(data, forDocument: ref, merge: true)
        batch.setData(message.firestoreData, forDocument: ref.collection("messages").document(message.id))
        try await batch.commit()
        try checkAccount()
    }
}
