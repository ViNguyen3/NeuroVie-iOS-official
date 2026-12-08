import Foundation

// Mirrors LaunchActivity -> KotlinMain intent extras, not a Firestore schema.
// The real AvatarProfile and local profile loader will be ported next.
struct AvatarLaunchArguments {
    var name: String?
    var uid: String? // Avatar ID, not the signed-in Firebase user's UID.
    var voiceId: String?
    var personality: String?
    var model: String?
    var assetModel: Bool = false
    var localPath: String?
}
