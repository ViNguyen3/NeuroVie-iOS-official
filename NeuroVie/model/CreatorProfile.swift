import Foundation

struct CreatorProfile: Identifiable {
    let id: String
    let displayName: String
    let userName: String
    let profileImageUrl: String?
    let bio: String
    let acceptingRequest: Bool
    let featured: Bool
    let avatarCount: Int64
    var followerCount: Int64

    init(id: String, data: [String: Any]) {
        self.id = id
        displayName = data["displayName"] as? String ?? "Unknown Creator"
        userName = data["userName"] as? String ?? "creator"
        profileImageUrl = data["profileImageUrl"] as? String
        bio = data["bio"] as? String ?? "No bio yet"
        acceptingRequest = data["acceptingRequest"] as? Bool ?? false
        featured = data["featured"] as? Bool ?? false
        avatarCount = (data["avatarCount"] as? NSNumber)?.int64Value ?? 0
        followerCount = (data["followerCount"] as? NSNumber)?.int64Value ?? 0
    }
}

struct CreatorMarketItem: Identifiable {
    var creator: CreatorProfile
    let avatarPreviews: [AvatarProfile]
    var isFollowing: Bool
    var id: String { creator.id }
}
