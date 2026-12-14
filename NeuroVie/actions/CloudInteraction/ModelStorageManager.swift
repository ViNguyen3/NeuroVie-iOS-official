import Foundation
import FirebaseAuth
import FirebaseFirestore
import FirebaseStorage

// Android: actions/CloudInteraction/ModelStorageManager.kt
// Read-only download path; uploads and deletion will be migrated with the library.
@MainActor
enum ModelStorageManager {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
        init(_ message: String) { self.message = message }
    }

    static func validateRelativePath(_ path: String) throws {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !path.isEmpty, !path.contains("\\"), !path.contains("\0"),
              parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw Failure("Unsafe model file path: \(path)")
        }
    }

    private static func validateName(_ name: String) throws {
        try validateRelativePath(name)
        guard !name.contains("/") else { throw Failure("Invalid model name.") }
    }

    static func fetchProfile(model: String) async throws -> AvatarProfile {
        try validateName(model)
        let result = try await Firestore.firestore().collection("avatars")
            .whereField("model", isEqualTo: model).limit(to: 2).getDocuments()
        guard let doc = result.documents.first else { throw Failure("No avatar found with model = \(model).") }
        guard result.documents.count == 1 else { throw Failure("Multiple avatar documents have this model name; use a unique model.") }
        return AvatarProfile(data: doc.data(), documentID: doc.documentID)
    }

    static func validateModel(in folder: URL, files: [String]) throws {
        let fm = FileManager.default
        func requireFile(_ path: String) throws {
            try validateRelativePath(path)
            let url = folder.appendingPathComponent(path)
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard values.isRegularFile == true, (values.fileSize ?? 0) > 0 else {
                throw Failure("Missing or empty model resource: \(path)")
            }
        }
        for file in files { try requireFile(file) }
        let jsons = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasSuffix(".model3.json") }
        guard jsons.count == 1, let json = jsons.first else {
            throw Failure("Expected exactly one .model3.json at the model folder root.")
        }
        try requireFile(json.lastPathComponent)
        guard let root = try JSONSerialization.jsonObject(with: Data(contentsOf: json)) as? [String: Any],
              let refs = root["FileReferences"] as? [String: Any],
              let moc = refs["Moc"] as? String,
              let textures = refs["Textures"] as? [String], !textures.isEmpty else {
            throw Failure("Invalid model3.json: missing Moc or Textures.")
        }
        try requireFile(moc)
        for texture in textures { try requireFile(texture) }
        for key in ["Physics", "Pose", "UserData", "DisplayInfo"] {
            if let path = refs[key] as? String, !path.isEmpty { try requireFile(path) }
        }
        if let expressions = refs["Expressions"] as? [[String: Any]] {
            for item in expressions {
                guard let path = item["File"] as? String else { throw Failure("Invalid expression reference.") }
                try requireFile(path)
            }
        }
        if let groups = refs["Motions"] as? [String: [[String: Any]]] {
            for items in groups.values {
                for item in items {
                    guard let path = item["File"] as? String else { throw Failure("Invalid motion reference.") }
                    try requireFile(path)
                    if let sound = item["Sound"] as? String, !sound.isEmpty { try requireFile(sound) }
                }
            }
        }
    }

    private static var activeDownloads = Set<String>()

    // Reuse the exact account-scoped cache location from the Phase 3 downloader.
    private static func cachedFolder(model: String, uid: String) throws -> URL {
        try validateName(model); try validateName(uid)
        return try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                           appropriateFor: nil, create: true)
            .appendingPathComponent("avatars", isDirectory: true)
            .appendingPathComponent(uid, isDirectory: true)
            .appendingPathComponent(model, isDirectory: true)
    }

    // Check availability without downloading anything or trusting remote localPath.
    static func libraryProfile(_ avatar: AvatarProfile, uid: String) -> AvatarProfile? {
        guard Auth.auth().currentUser?.uid == uid,
              avatar.rendererType.lowercased() == "live2d",
              let model = avatar.model, (try? validateName(model)) != nil else { return nil }
        var profile = avatar
        profile.localPath = nil
        if avatar.assetModel {
            guard let root = Bundle.main.resourceURL else { return nil }
            let folder = root.appendingPathComponent("Res/Resources/\(model)", isDirectory: true)
            let json = folder.appendingPathComponent("\(model).model3.json")
            guard FileManager.default.fileExists(atPath: json.path),
                  (try? validateModel(in: folder, files: [])) != nil else { return nil }
        } else {
            guard !avatar.files.isEmpty,
                  let folder = try? cachedFolder(model: model, uid: uid),
                  !activeDownloads.contains(folder.path),
                  (try? validateModel(in: folder, files: avatar.files)) != nil else { return nil }
            profile.localPath = folder.path
        }
        return profile
    }

    static func removeCachedModel(_ avatar: AvatarProfile, uid: String) throws {
        guard Auth.auth().currentUser?.uid == uid, !avatar.assetModel,
              avatar.rendererType.lowercased() == "live2d", let model = avatar.model else {
            throw Failure("Only downloaded Live2D avatars can be removed from this account.")
        }
        let folder = try cachedFolder(model: model, uid: uid)
        guard !activeDownloads.contains(folder.path) else { throw Failure("Wait until this download finishes.") }
        let fm = FileManager.default
        if fm.fileExists(atPath: folder.path) { try fm.removeItem(at: folder) }
    }

    static func downloadModelFiles(avatar: AvatarProfile,
                                   progress: (Int, Int) -> Void = { _, _ in }) async throws -> URL {
        guard let uid = Auth.auth().currentUser?.uid else { throw Failure("Sign in before downloading.") }
        guard let model = avatar.model, !avatar.assetModel, avatar.rendererType.lowercased() == "live2d" else {
            throw Failure("Select a downloadable Live2D avatar.")
        }
        try validateName(model); try validateName(uid)
        let files = Array(Set(avatar.files)).sorted()
        guard !files.isEmpty else { throw Failure("No files listed in this avatar's Firestore document.") }
        for file in files { try validateRelativePath(file) }
        let fm = FileManager.default
        let base = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("avatars", isDirectory: true)
            .appendingPathComponent(uid, isDirectory: true)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        var excluded = base
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try excluded.setResourceValues(values)
        let final = base.appendingPathComponent(model, isDirectory: true)
        let key = final.path
        guard activeDownloads.insert(key).inserted else { throw Failure("This model is already downloading.") }
        defer { activeDownloads.remove(key) }
        if (try? validateModel(in: final, files: files)) != nil {
            progress(files.count, files.count)
            return final
        }
        let stage = base.appendingPathComponent(".download-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: stage) }
        progress(0, files.count)
        for (index, file) in files.enumerated() {
            try Task.checkCancellation()
            guard Auth.auth().currentUser?.uid == uid else { throw Failure("Account changed during download.") }
            let target = stage.appendingPathComponent(file)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            let ref = Storage.storage().reference().child("avatars/\(model)/\(file)")
            _ = try await ref.writeAsync(toFile: target)
            try Task.checkCancellation()
            progress(index + 1, files.count)
        }
        guard Auth.auth().currentUser?.uid == uid else { throw Failure("Account changed during download.") }
        try validateModel(in: stage, files: files)
        if fm.fileExists(atPath: final.path) { _ = try fm.replaceItemAt(final, withItemAt: stage) }
        else { try fm.moveItem(at: stage, to: final) }
        return final
    }
}
