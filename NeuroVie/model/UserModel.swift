import Foundation
struct UserModel: Codable {
    var id = ""
    var email = ""
    var username = ""
    var profilePic = ""
    var followerList: [String] = []
    var followingList: [String] = []
    var followingCreatorList: [String] = []

    init(id: String = "", email: String = "", username: String = "") {
        self.id = id; self.email = email; self.username = username
    }
    init(data: [String: Any], documentID: String) {
        id = documentID
        email = data["email"] as? String ?? ""
        username = data["username"] as? String ?? ""
        profilePic = data["profilePic"] as? String ?? ""
        followerList = data["followerList"] as? [String] ?? []
        followingList = data["followingList"] as? [String] ?? []
        followingCreatorList = data["followingCreatorList"] as? [String] ?? []
    }
    var firestoreData: [String: Any] {
        ["id": id, "email": email, "username": username, "profilePic": profilePic,
         "followerList": followerList, "followingList": followingList, "followingCreatorList": followingCreatorList]
    }
}
