import Foundation
import FirebaseFirestore

struct AvatarProfile {
    var id: String? = nil
    var personalityPrompt: String? = nil
    var name: String? = nil
    var voiceId: String? = nil
    var model: String? = nil
    var profileImageUrl: String? = nil
    var storagePath: String? = nil
    var localPath: String? = nil
    var files: [String] = []
    var createdAt: Timestamp? = nil
    var assetModel = true
    var creatorId: String? = nil
    var creatorName: String? = nil
    var marketVisible = false
    var marketStatus: String? = "active"
    var tags: [String] = []
    var isFree = true
    var previewImageUrl: String? = nil
    var uploadedByUid: String? = nil
    var uploadedByUsername: String? = nil
    var uploadedAt: Timestamp? = nil
    var rendererType = "live2d"
    // Existing production fields mentioned during the voice audit; not in this Kotlin data class.
    var standVoiceType: String? = nil
    var premiumVoiceEnabled: Bool = false

    init() {}

    init(data: [String: Any], documentID: String? = nil) {
        id = documentID ?? data["id"] as? String
        personalityPrompt = data["personalityPrompt"] as? String
        name = data["name"] as? String
        voiceId = data["voiceId"] as? String
        model = data["model"] as? String
        profileImageUrl = data["profileImageUrl"] as? String
        storagePath = data["storagePath"] as? String
        // Never use a remote Android filesystem path on iOS.
        localPath = nil
        files = data["files"] as? [String] ?? []
        createdAt = data["createdAt"] as? Timestamp
        assetModel = data["assetModel"] as? Bool ?? true
        creatorId = data["creatorId"] as? String
        creatorName = data["creatorName"] as? String
        marketVisible = data["marketVisible"] as? Bool ?? false
        marketStatus = data["marketStatus"] as? String ?? "active"
        tags = data["tags"] as? [String] ?? []
        isFree = data["isFree"] as? Bool ?? true
        previewImageUrl = data["previewImageUrl"] as? String
        uploadedByUid = data["uploadedByUid"] as? String
        uploadedByUsername = data["uploadedByUsername"] as? String
        uploadedAt = data["uploadedAt"] as? Timestamp
        rendererType = data["rendererType"] as? String ?? "live2d"
        standVoiceType = data["standVoiceType"] as? String
        premiumVoiceEnabled = data["premiumVoiceEnabled"] as? Bool ?? false
    }

    static var defaultAvatar: AvatarProfile {
        var p = AvatarProfile()
        p.id = "0XZtWKfMhNFc65gvhKBE"
        p.name = "Labu"
        p.voiceId = "S7gtxgb309QHbcvMGDVo"
        p.model = "beta"
        p.personalityPrompt = "Your name is Labu. Be nice answer softly, always try to encourage others."
        return p
    }

    var launchArguments: AvatarLaunchArguments {
        AvatarLaunchArguments(name: name, uid: id, voiceId: voiceId,
            personality: personalityPrompt, model: model, assetModel: assetModel, localPath: localPath)
    }
}

// Android SharedPreferences -> iOS UserDefaults, isolated by account.
// No passwords or auth tokens are stored here.
func saveDefaultAvatarProfile(_ profile: AvatarProfile, userId: String) {
    var data: [String: Any] = ["assetModel": profile.assetModel, "rendererType": profile.rendererType]
    data["id"] = profile.id; data["name"] = profile.name
    data["voiceId"] = profile.voiceId; data["model"] = profile.model
    data["personalityPrompt"] = profile.personalityPrompt
    data["profileImageUrl"] = profile.profileImageUrl; data["localPath"] = profile.localPath
    UserDefaults.standard.set(data, forKey: "avatar_prefs.\(userId)")
}

func loadAvatarProfile(userId: String) -> AvatarProfile {
    guard let data = UserDefaults.standard.dictionary(forKey: "avatar_prefs.\(userId)") else {
        return .defaultAvatar
    }
    var p = AvatarProfile(data: data)
    p.localPath = data["localPath"] as? String
    return p
}

func getHasSeenIntro(userId: String) -> Bool {
    UserDefaults.standard.bool(forKey: "user_prefs.hasSeenIntro.\(userId)")
}
func setHasSeenIntro(userId: String) {
    UserDefaults.standard.set(true, forKey: "user_prefs.hasSeenIntro.\(userId)")
}
