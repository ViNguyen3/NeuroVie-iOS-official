import Foundation

// Local staging, independent of Firebase. Only the selected model folder is read.
struct AvatarUploadDraft: Sendable {
    let folder: URL
    let originalName: String
    let model: String
    let files: [String]
    let byteCount: Int64

    struct Failure: LocalizedError, Sendable {
        let message: String
        nonisolated var errorDescription: String? { message }
        nonisolated init(_ message: String) { self.message = message }
    }

    nonisolated static func prepare(from source: URL) throws -> AvatarUploadDraft {
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        let stage = fm.temporaryDirectory.appendingPathComponent("neurovie-upload-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false)
        var success = false
        defer { if !success { try? fm.removeItem(at: stage) } }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
        let rootValues = try source.resourceValues(forKeys: keys)
        guard rootValues.isDirectory == true, rootValues.isSymbolicLink != true else {
            throw Failure("Choose a Live2D model folder, not a ZIP or file.")
        }
        let roots = try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
        let manifests = roots.filter { $0.lastPathComponent.hasSuffix(".model3.json") }
        guard manifests.count == 1, let manifest = manifests.first else {
            throw Failure("Choose the folder containing exactly one .model3.json at its root.")
        }
        let original = String(manifest.lastPathComponent.dropLast(".model3.json".count))
        guard !original.isEmpty else { throw Failure("Missing model name.") }
        // Unique storage namespace avoids replacing another artist's files. Only the root manifest
        // filename changes; every FileReferences path remains relative and unchanged.
        let model = "ios_" + UUID().uuidString.lowercased()
        // Copy only assets explicitly referenced by the manifest, not screenshots,
        // unrelated JSON or other files that happen to share the selected folder.
        let manifestValues = try manifest.resourceValues(forKeys: keys)
        guard manifestValues.isRegularFile == true, manifestValues.isSymbolicLink != true,
              let manifestSize = manifestValues.fileSize, manifestSize > 0, manifestSize <= 8 * 1024 * 1024 else {
            throw Failure("Invalid or oversized model manifest.")
        }
        let data = try Data(contentsOf: manifest)
        let references = try referencedPaths(in: data)
        var files = [model + ".model3.json"]
        var total = Int64(manifestSize)
        var seen = Set([files[0].lowercased()])
        try fm.copyItem(at: manifest, to: stage.appendingPathComponent(files[0]))
        for relative in references.sorted() {
            let parts = relative.split(separator: "/", omittingEmptySubsequences: false)
            guard relative.utf8.count <= 700, !relative.contains("\\"), !relative.contains("\0"),
                  parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
                  seen.insert(relative.precomposedStringWithCanonicalMapping.lowercased()).inserted else {
                throw Failure("Invalid or duplicate model resource: \(relative)")
            }
            var file = source
            for (index, part) in parts.enumerated() {
                file = file.appendingPathComponent(String(part))
                let values = try file.resourceValues(forKeys: keys)
                guard values.isSymbolicLink != true,
                      index == parts.count - 1 ? values.isRegularFile == true : values.isDirectory == true else {
                    throw Failure("Invalid model resource: \(relative)")
                }
            }
            let values = try file.resourceValues(forKeys: keys)
            let bytes = Int64(values.fileSize ?? 0)
            guard bytes > 0, bytes <= 100 * 1024 * 1024 else { throw Failure("Empty or oversized resource: \(relative)") }
            total += bytes
            guard files.count < 500, total <= 250 * 1024 * 1024 else { throw Failure("Model exceeds 500 files or 250 MB.") }
            let destination = stage.appendingPathComponent(relative)
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: file, to: destination)
            files.append(relative)
        }
        success = true
        return AvatarUploadDraft(folder: stage, originalName: original, model: model, files: files.sorted(), byteCount: total)
    }

    nonisolated static func referencedPaths(in data: Data) throws -> Set<String> {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let refs = root["FileReferences"] as? [String: Any],
              let moc = refs["Moc"] as? String, !moc.isEmpty,
              moc.lowercased().hasSuffix(".moc3"),
              let textures = refs["Textures"] as? [String], !textures.isEmpty,
              textures.allSatisfy({ !$0.isEmpty }) else {
            throw Failure("Invalid model3.json: Moc and Textures are required.")
        }
        var paths = Set([moc] + textures)
        for key in ["Physics", "Pose", "UserData", "DisplayInfo"] {
            if let value = refs[key] {
                guard let path = value as? String else { throw Failure("Invalid \(key) reference.") }
                if !path.isEmpty { paths.insert(path) }
            }
        }
        if let value = refs["Expressions"] {
            guard let expressions = value as? [[String: Any]] else { throw Failure("Invalid Expressions list.") }
            for item in expressions {
                guard let path = item["File"] as? String, !path.isEmpty else { throw Failure("Invalid expression reference.") }
                paths.insert(path)
            }
        }
        if let value = refs["Motions"] {
            guard let groups = value as? [String: [[String: Any]]] else { throw Failure("Invalid Motions list.") }
            for items in groups.values {
                for item in items {
                    guard let path = item["File"] as? String, !path.isEmpty else { throw Failure("Invalid motion reference.") }
                    paths.insert(path)
                    if let value = item["Sound"] {
                        guard let path = value as? String else { throw Failure("Invalid motion sound reference.") }
                        if !path.isEmpty { paths.insert(path) }
                    }
                }
            }
        }
        let allowed: Set<String> = ["json", "moc3", "png", "jpg", "jpeg", "webp", "wav", "mp3", "ogg", "m4a"]
        guard paths.allSatisfy({ allowed.contains(($0 as NSString).pathExtension.lowercased()) }) else {
            throw Failure("The model references an unsupported file type.")
        }
        return paths
    }

    nonisolated func discard() { try? FileManager.default.removeItem(at: folder) }
}
