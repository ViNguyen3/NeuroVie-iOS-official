import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import ImageIO
import UIKit

@MainActor
struct UploadModelActivity: View {
    let uid: String
    let onPublished: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var personality = ""
    @State private var voice: AvatarUploadRepository.Voice = .female
    @State private var customVoice = ""
    @State private var photo: PhotosPickerItem?
    @State private var thumbnail: Data?
    @State private var loadingPhoto = false
    @State private var step = 1
    @State private var picker = false
    @State private var draft: AvatarUploadDraft?
    @State private var busy = false
    @State private var progress = 0
    @State private var total = 0
    @State private var rights = false
    @State private var confirm = false
    @State private var error: String?
    @State private var published = false
    @State private var discardConfirm = false

    private var validDetails: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 100 &&
        !personality.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && personality.count <= 12000 &&
        customVoice.count <= 128
    }

    @ViewBuilder
    private var detailsSections: some View {
        Section("Character details · 1 of 2") {
            TextField("Avatar name", text: $name)
            Text("Personality").font(.caption)
            TextEditor(text: $personality).frame(minHeight: 100)
            Picker("Standard voice", selection: $voice) {
                ForEach(AvatarUploadRepository.Voice.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            TextField("Custom voice ID (optional)", text: $customVoice)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            Text("Premium voice is disabled for new uploads.").font(.caption).foregroundStyle(.secondary)
        }
        Section("Profile image (optional)") {
            if let thumbnail, let image = UIImage(data: thumbnail) {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 160)
            }
            PhotosPicker(selection: $photo, matching: .images) {
                Label("Choose profile image", systemImage: "photo")
            }
            if loadingPhoto { ProgressView("Preparing image…") }
            if thumbnail != nil {
                Button("Remove image", role: .destructive) { photo = nil; thumbnail = nil; loadingPhoto = false }
            }
        }
        Button("Continue") { step = 2 }.disabled(!validDetails || loadingPhoto)
    }

    @ViewBuilder
    private var folderSections: some View {
        Section("Live2D folder · 2 of 2") {
            Button { picker = true } label: { Label("Select model folder", systemImage: "folder") }
                .disabled(busy)
            Text("Select the extracted folder containing one .model3.json file at its root, with all referenced assets.")
                .font(.caption).foregroundStyle(.secondary)
            if let draft {
                Label("Model manifest and referenced files validated", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text(draft.originalName)
                Text("\(draft.files.count) files · \(ByteCountFormatter.string(fromByteCount: draft.byteCount, countStyle: .file))")
                    .font(.caption)
            }
        }
        Section("Publication") {
            Text("Development build: uploading publishes to the connected Firebase Discover catalog, including Android. Use only a test model you have permission to distribute. This is not a private upload.")
                .font(.footnote)
            Toggle("I have permission to distribute this model and image", isOn: $rights)
            if busy {
                if total > 0 {
                    ProgressView(value: Double(progress), total: Double(total))
                    Text("\(progress) of \(total) files uploaded").font(.caption)
                } else { ProgressView("Preparing…") }
            }
            Button("Upload avatar") { confirm = true }
                .disabled(draft == nil || !rights || !validDetails || busy || published || !AvatarUploadRepository.enabled)
        }
        Button("Back") { step = 1 }.disabled(busy || published)
    }

    private var uploadForm: some View {
        Form {
            if step == 1 {
                detailsSections
            } else {
                folderSections
            }
        }
        .disabled(busy || published)
        .navigationTitle("Upload Avatar")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close") { discardConfirm = true }.disabled(busy || published)
            }
        }
        .interactiveDismissDisabled(true)
        .fileImporter(isPresented: $picker, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url): prepare(url)
            case .failure(let issue): error = issue.localizedDescription
            }
        }
    }

    private var formWithPhotoTask: some View {
        uploadForm
            .task(id: photo) { await preparePhoto() }
    }

    private func preparePhoto() async {
        guard let item = photo else { return }
        loadingPhoto = true
        defer { if photo == item { loadingPhoto = false } }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  data.count <= 25 * 1024 * 1024 else {
                throw AvatarUploadDraft.Failure("Choose a valid image smaller than 25 MB.")
            }
            let options: [String: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways as String: true,
                kCGImageSourceCreateThumbnailWithTransform as String: true,
                kCGImageSourceThumbnailMaxPixelSize as String: 1024
            ]
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
                  let jpeg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.85) else {
                throw AvatarUploadDraft.Failure("Choose a valid image smaller than 25 MB.")
            }
            guard !Task.isCancelled, photo == item else { return }
            thumbnail = jpeg
        } catch {
            guard !Task.isCancelled, photo == item else { return }
            thumbnail = nil
            self.error = error.localizedDescription
        }
    }

    var body: some View {
        formWithPhotoTask
        .alert("Upload to Discover?", isPresented: $confirm) {
            Button("Cancel", role: .cancel) {}
            Button("Upload") { publish() }
        } message: { Text("This makes the character available in the connected shared catalog. Continue only with an authorized test model.") }
        .alert("Upload", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) { error = nil }
        } message: { Text(error ?? "") }
        .alert("Avatar uploaded", isPresented: $published) {
            Button("Done") { draft?.discard(); draft = nil; onPublished(); dismiss() }
        } message: { Text("Return to Discover to download the new avatar and add it to Contact.") }
        .confirmationDialog("Discard this upload draft?", isPresented: $discardConfirm, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { draft?.discard(); draft = nil; dismiss() }
            Button("Keep editing", role: .cancel) {}
        }
        .onDisappear { if !busy { draft?.discard(); draft = nil } }
    }

    private func prepare(_ url: URL) {
        guard !busy else { return }
        busy = true; progress = 0; total = 0; error = nil
        draft?.discard(); draft = nil
        Task {
            defer { busy = false }
            do {
                let prepared = try await Task.detached(priority: .userInitiated) {
                    try AvatarUploadDraft.prepare(from: url)
                }.value
                do { try ModelStorageManager.validateModel(in: prepared.folder, files: prepared.files) }
                catch { prepared.discard(); throw error }
                draft = prepared
            } catch { self.error = error.localizedDescription }
        }
    }

    private func publish() {
        guard !busy, rights, validDetails, let draft else { return }
        busy = true; progress = 0; total = 0; error = nil
        Task {
            defer { busy = false }
            do {
                _ = try await AvatarUploadRepository.upload(draft: draft, uid: uid, name: name,
                    personality: personality, voice: voice, customVoice: customVoice, thumbnail: thumbnail) { done, count in
                    progress = done; total = count
                }
                published = true
            } catch { self.error = error.localizedDescription + "\nRefresh Discover if the connection failed while saving metadata. Retry the same draft rather than selecting a new folder." }
        }
    }
}
