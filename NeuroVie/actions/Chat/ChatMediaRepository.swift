import Foundation
import FirebaseAuth
import FirebaseStorage
import ImageIO
import UIKit

@MainActor
struct ChatMediaRepository {
    let uid: String
    let avatarID: String
    static let maxUploadBytes = 4 * 1024 * 1024
    static let maxInputBytes = 25 * 1024 * 1024
    static var uploadsEnabled: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }
    private var prefix: String { "chat_images/\(uid)_\(avatarID)/" }

    // Reuse the same authenticated account and thread checks as text chat.
    private func check() throws {
        try ChatRepository(uid: uid, avatarID: avatarID).checkAccount()
    }

    static func prepareJPEG(_ data: Data) throws -> Data {
        guard !data.isEmpty, data.count <= maxInputBytes else {
            throw ChatFailure("Choose an image under 25 MiB.")
        }
        let options: [String: Any] = [kCGImageSourceCreateThumbnailFromImageAlways as String: true,
            kCGImageSourceCreateThumbnailWithTransform as String: true,
            kCGImageSourceThumbnailMaxPixelSize as String: 1600,
            kCGImageSourceShouldCacheImmediately as String: true]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ChatFailure("Could not read this image.")
        }
        let image = UIImage(cgImage: cg)
        for quality: CGFloat in [0.85, 0.65, 0.45] {
            if let jpeg = image.jpegData(compressionQuality: quality), jpeg.count <= maxUploadBytes {
                return jpeg
            }
        }
        throw ChatFailure("Could not reduce this image to 4 MiB. Choose a smaller photo.")
    }

    func upload(_ jpeg: Data, messageID: UUID) async throws -> ChatMessage {
        try check()
        guard Self.uploadsEnabled, !jpeg.isEmpty, jpeg.count <= Self.maxUploadBytes else {
            throw ChatFailure("Photo sending is unavailable or the photo is too large.")
        }
        let path = prefix + "\(ChatMessage.now())_\(messageID.uuidString).jpg"
        let ref = Storage.storage().reference().child(path)
        let metadata = StorageMetadata()
        metadata.contentType = "image/jpeg"
        _ = try await ref.putDataAsync(jpeg, metadata: metadata)
        try check()
        let url = try await ref.downloadURL()
        try check()
        return ChatMessage(id: messageID.uuidString, role: "user", content: "[Photo]",
                           messageType: "image", imageUrl: url.absoluteString, imageStoragePath: path)
    }

    func load(path: String) async throws -> UIImage {
        try check()
        // Never load an arbitrary external URL or another chat's object.
        guard path.hasPrefix(prefix) else { throw ChatFailure("Photo is unavailable for this chat.") }
        let filename = String(path.dropFirst(prefix.count))
        guard !filename.isEmpty, !filename.contains("/"), !filename.contains("\\"),
              filename != ".", filename != ".." else { throw ChatFailure("Invalid photo reference.") }
        let data = try await Storage.storage().reference().child(path).data(maxSize: 8 * 1024 * 1024)
        try check()
        // Decode a bounded thumbnail, including orientation, rather than the original dimensions.
        let options: [String: Any] = [kCGImageSourceCreateThumbnailFromImageAlways as String: true,
            kCGImageSourceCreateThumbnailWithTransform as String: true,
            kCGImageSourceThumbnailMaxPixelSize as String: 1600]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ChatFailure("Could not display this photo.")
        }
        return UIImage(cgImage: cg)
    }
}
