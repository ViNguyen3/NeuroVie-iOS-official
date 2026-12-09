import Foundation
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore
import FirebaseDatabase

@MainActor
enum FirebaseHelper {
    enum ServiceError: LocalizedError {
        case notAuthenticated, databaseURLMissing, invalidResponse, http(Int), missingSecret
        var errorDescription: String? {
            switch self {
            case .notAuthenticated: return "Please sign in first."
            case .databaseURLMissing: return "Realtime Database URL missing from Firebase configuration."
            case .invalidResponse: return "Invalid response from the server."
            case .http(let status): return "Server request failed (HTTP \(status))."
            case .missingSecret: return "Realtime session response did not contain client_secret."
            }
        }
    }

    static func getFirebaseIdToken(allowAnonymous: Bool = false) async throws -> String {
        if let user = Auth.auth().currentUser { return try await user.getIDToken() }
        // Android helper signs in anonymously when needed. Make this explicit on iOS
        // to prevent bypassing the email login screen or creating accidental accounts.
        guard allowAnonymous else { throw ServiceError.notAuthenticated }
        let result = try await Auth.auth().signInAnonymously()
        return try await result.user.getIDToken()
    }

    static func getOpenAiRealtimeClientSecret() async throws -> String {
        let token = try await getFirebaseIdToken()
        let url = URL(string: "https://us-central1-messageapp-2c1d1.cloudfunctions.net/openaiRealtimeSession")!
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ServiceError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw ServiceError.http(http.statusCode) }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let secret = json["client_secret"] as? String, !secret.isEmpty else { throw ServiceError.missingSecret }
        return secret
    }

    static func fetchUserModel(uid: String) async throws -> UserModel? {
        let snapshot = try await Firestore.firestore().collection("users").document(uid).getDocument()
        guard let data = snapshot.data() else { return nil }
        return UserModel(data: data, documentID: snapshot.documentID)
    }

    static func fetchAvatar(id: String) async throws -> AvatarProfile? {
        let snapshot = try await Firestore.firestore().collection("avatars").document(id).getDocument()
        guard let data = snapshot.data() else { return nil }
        return AvatarProfile(data: data, documentID: snapshot.documentID)
    }

    static func validateRegistrationConfiguration() throws {
        guard let url = FirebaseApp.app()?.options.databaseURL, !url.isEmpty else {
            throw ServiceError.databaseURLMissing
        }
    }

    static func finishRegistration(uid: String, name: String, email: String) async throws {
        guard Auth.auth().currentUser?.uid == uid else { throw ServiceError.notAuthenticated }
        guard let url = FirebaseApp.app()?.options.databaseURL, !url.isEmpty else {
            throw ServiceError.databaseURLMissing
        }
        // Android writes BOTH stores. Do not overwrite an existing Firestore profile
        // on retry (followers, username, etc. may have changed).
        let doc = Firestore.firestore().collection("users").document(uid)
        let snapshot = try await doc.getDocument(source: .server)
        if !snapshot.exists {
            let username = String(email.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
            try await doc.setData(UserModel(id: uid, email: email, username: username).firestoreData)
        }
        let ref = Database.database(url: url).reference().child("user").child(uid)
        // Update only the original fields, preserving any unrelated legacy fields.
        try await ref.updateChildValues(User(name: name, email: email, uid: uid).databaseData)
    }
}
