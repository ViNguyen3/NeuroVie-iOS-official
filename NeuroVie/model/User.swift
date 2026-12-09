import Foundation
// Legacy Realtime Database user/{uid}; distinct from FirebaseAuth.User.
struct User: Codable {
    var name: String? = nil
    var email: String? = nil
    var uid: String? = nil
    var databaseData: [String: Any] {
        var data: [String: Any] = [:]
        data["name"] = name; data["email"] = email; data["uid"] = uid
        return data
    }
}
