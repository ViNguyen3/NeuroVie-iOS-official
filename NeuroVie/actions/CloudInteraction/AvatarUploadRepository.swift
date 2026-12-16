import Foundation
import FirebaseAuth
import FirebaseFirestore
import FirebaseStorage

// Match Android's avatars/{model}/{relativePath} + avatars document format.
@MainActor
enum AvatarUploadRepository {
    static var enabled: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    enum Voice: String, CaseIterable, Identifiable, Sendable {
        case female, male
        var id: String { rawValue }
        var title: String { rawValue.capitalized + " voice" }
        var defaultID: String {
            self == .female ? "7kbU7QtKIQ04xMCsucKc" : "s5z9BCovTXsLgyrbHaf3"
        }
    }

    static func upload(draft: AvatarUploadDraft, uid: String, name: String,
                       personality: String, voice: Voice, customVoice: String,
                       thumbnail: Data?, progress: (Int, Int) -> Void) async throws -> String {
        typealias Failure = AvatarUploadDraft.Failure
        func checkAccount() throws {
            guard enabled, Auth.auth().currentUser?.uid == uid else {
                throw Failure("Uploads are available only in a development build with the original signed-in account.")
            }
        }
        try checkAccount()
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let personality = personality.trimmingCharacters(in: .whitespacesAndNewlines)
        let custom = customVoice.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 100, !personality.isEmpty, personality.count <= 12000,
              custom.count <= 128 else { throw Failure("Check the avatar name, personality and voice ID.") }
        try ModelStorageManager.validateModel(in: draft.folder, files: draft.files)
        let db = Firestore.firestore()
        let document = db.collection("avatars").document(draft.model)
        let existing = try await document.getDocument(source: .server)
        guard !existing.exists else { throw Failure("This upload was already published. Refresh Discover before retrying.") }
        let collision = try await db.collection("avatars").whereField("model", isEqualTo: draft.model).limit(to: 1).getDocuments(source: .server)
        guard collision.documents.isEmpty else { throw Failure("Model name already exists. Select the folder again.") }
        let user = try await db.collection("users").document(uid).getDocument(source: .server)
        guard user.exists else { throw Failure("Your user profile could not be found.") }
        let username = user.data()?["username"] as? String ?? ""
        try checkAccount()
        let storage = Storage.storage().reference()
        let total = draft.files.count + (thumbnail == nil ? 0 : 1)
        var completed = 0
        progress(completed, total)
        // Failed uploads may leave isolated objects. Do not delete objects after an uncertain
        // Firestore commit; a retry uses the same draft namespace and checks for publication first.
        for file in draft.files {
            try Task.checkCancellation()
            try checkAccount()
            let reference = storage.child("avatars/\(draft.model)/\(file)")
            _ = try await reference.putFileAsync(from: draft.folder.appendingPathComponent(file))
            completed += 1; progress(completed, total)
        }
        var imageURL: String?
        if let thumbnail {
            try checkAccount()
            let metadata = StorageMetadata(); metadata.contentType = "image/jpeg"
            let reference = storage.child("avatarProfile/\(draft.model).jpg")
            _ = try await reference.putDataAsync(thumbnail, metadata: metadata)
            imageURL = try await reference.downloadURL().absoluteString
            completed += 1; progress(completed, total)
        }
        try Task.checkCancellation(); try checkAccount()
        var fields: [String: Any] = [
            "name": name, "personalityPrompt": personality,
            "voiceId": custom.isEmpty ? voice.defaultID : custom,
            "model": draft.model, "storagePath": "avatars/\(draft.model)/",
            "files": draft.files, "assetModel": false, "rendererType": "live2d",
            "createdAt": FieldValue.serverTimestamp(), "uploadedAt": FieldValue.serverTimestamp(),
            "uploadedByUid": uid, "uploadedByUsername": username,
            "marketVisible": false, "marketStatus": "active", "isFree": true,
            "tags": [String](), "standardVoiceType": voice.rawValue,
            "standVoiceType": voice.rawValue, "premiumVoiceEnabled": false
        ]
        if let imageURL { fields["profileImageUrl"] = imageURL }
        // Commit only after the complete model is uploaded. No creator assignment or paid entitlement.
        try await document.setData(fields)
        return document.documentID
    }
}
