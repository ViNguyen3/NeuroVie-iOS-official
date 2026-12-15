import Foundation
import FirebaseAuth
import FirebaseFirestore

@MainActor
struct CreatorMarketRepository {
    private let uid: String
    init(uid: String) { self.uid = uid }
    private var db: Firestore { Firestore.firestore() }
    private func checkAccount() throws {
        guard Auth.auth().currentUser?.uid == uid, !Task.isCancelled else { throw CancellationError() }
    }
    private func avatarQuery(_ creatorID: String) -> Query {
        db.collection("avatars").whereField("creatorId", isEqualTo: creatorID)
            .whereField("marketVisible", isEqualTo: true).whereField("marketStatus", isEqualTo: "active")
    }
    func fetchMarket() async throws -> [CreatorMarketItem] {
        try checkAccount()
        let creators = try await db.collection("creators").whereField("marketVisible", isEqualTo: true)
            .whereField("marketStatus", isEqualTo: "active").getDocuments()
        try checkAccount()
        let user = try await db.collection("users").document(uid).getDocument()
        try checkAccount()
        let following = Set(user.data()?["followingCreatorList"] as? [String] ?? [])
        var result: [CreatorMarketItem] = []
        for document in creators.documents {
            try checkAccount()
            let creator = CreatorProfile(id: document.documentID, data: document.data())
            let previews = try await avatarQuery(creator.id).limit(to: 3).getDocuments()
            try checkAccount()
            result.append(CreatorMarketItem(creator: creator, avatarPreviews: previews.documents.map {
                AvatarProfile(data: $0.data(), documentID: $0.documentID)
            }, isFollowing: following.contains(creator.id)))
        }
        return result.sorted { a, b in
            let order = a.creator.displayName.localizedStandardCompare(b.creator.displayName)
            return order == .orderedSame ? a.id < b.id : order == .orderedAscending
        }
    }
    func fetchDetail(_ creatorID: String) async throws -> (CreatorProfile, [AvatarProfile]) {
        try checkAccount()
        let doc = try await db.collection("creators").document(creatorID).getDocument()
        try checkAccount()
        guard let data = doc.data(), data["marketVisible"] as? Bool == true,
              data["marketStatus"] as? String == "active" else {
            throw ModelStorageManager.Failure("This creator is not available in the marketplace.")
        }
        let avatars = try await avatarQuery(creatorID).getDocuments()
        try checkAccount()
        return (CreatorProfile(id: doc.documentID, data: data), avatars.documents.map {
            AvatarProfile(data: $0.data(), documentID: $0.documentID)
        }.sorted { ($0.name ?? "Avatar").localizedStandardCompare($1.name ?? "Avatar") == .orderedAscending })
    }
    // Same shared follow transaction as Android: only change the count when membership changes.
    func setFollowing(_ creatorID: String, shouldFollow: Bool) async throws -> Int64 {
        try checkAccount()
        let count = try await Self.updateFollowing(uid: uid, creatorID: creatorID, shouldFollow: shouldFollow)
        try checkAccount()
        return count
    }
    private nonisolated static func updateFollowing(uid: String, creatorID: String, shouldFollow: Bool) async throws -> Int64 {
        let db = Firestore.firestore()
        let user = db.collection("users").document(uid)
        let creator = db.collection("creators").document(creatorID)
        let result = try await db.runTransaction { transaction, errorPointer in
            do {
                guard Auth.auth().currentUser?.uid == uid else { throw CancellationError() }
                let userDoc = try transaction.getDocument(user)
                let creatorDoc = try transaction.getDocument(creator)
                guard let userData = userDoc.data(), let creatorData = creatorDoc.data(),
                      creatorData["marketVisible"] as? Bool == true,
                      creatorData["marketStatus"] as? String == "active" else {
                    throw NSError(domain: "CreatorMarket", code: 1, userInfo: [NSLocalizedDescriptionKey: "Creator or user is unavailable."])
                }
                let following = (userData["followingCreatorList"] as? [String] ?? []).contains(creatorID)
                let currentCount = (creatorData["followerCount"] as? NSNumber)?.int64Value ?? 0
                if following == shouldFollow { return NSNumber(value: currentCount) }
                let delta: Int64 = shouldFollow ? 1 : -1
                transaction.updateData(["followingCreatorList": shouldFollow ? FieldValue.arrayUnion([creatorID]) : FieldValue.arrayRemove([creatorID])], forDocument: user)
                transaction.updateData(["followerCount": FieldValue.increment(delta)], forDocument: creator)
                return NSNumber(value: currentCount + delta)
            } catch { errorPointer?.pointee = error as NSError; return nil }
        }
        guard let count = result as? NSNumber else { throw NSError(domain: "CreatorMarket", code: 2, userInfo: [NSLocalizedDescriptionKey: "Could not update follow status."]) }
        return count.int64Value
    }

    // Recheck the selected listing and use the same global model-name uniqueness check as Discover.
    func overviewSelection(avatarID: String, creatorID: String) async throws -> CreatorAvatarSelection {
        try checkAccount()
        let doc = try await db.collection("avatars").document(avatarID).getDocument()
        try checkAccount()
        guard let data = doc.data(), data["creatorId"] as? String == creatorID,
              data["marketVisible"] as? Bool == true, data["marketStatus"] as? String == "active" else {
            throw ModelStorageManager.Failure("This avatar is no longer available in Creator Market.")
        }
        let avatar = AvatarProfile(data: data, documentID: doc.documentID)
        var status = "Unavailable"
        var canDownload = false
        if avatar.rendererType.lowercased() != "live2d" {
            status = "Not supported on iOS yet"
        } else if let model = avatar.model, !model.isEmpty {
            let matches = try await db.collection("avatars").whereField("model", isEqualTo: model).limit(to: 2).getDocuments()
            try checkAccount()
            if matches.documents.count == 1, matches.documents.first?.documentID == avatarID {
                if ModelStorageManager.libraryProfile(avatar, uid: uid) != nil {
                    status = avatar.assetModel ? "Built in" : "Downloaded"
                } else if avatar.assetModel {
                    status = "Not bundled on iOS"
                } else if !avatar.files.isEmpty {
                    status = avatar.isFree ? "Not downloaded" : "Premium"
                    canDownload = avatar.isFree
                }
            }
        }
        return CreatorAvatarSelection(id: avatarID, avatar: avatar, status: status, canDownload: canDownload)
    }
}

struct CreatorAvatarSelection: Identifiable {
    let id: String
    let avatar: AvatarProfile
    let status: String
    let canDownload: Bool
}
