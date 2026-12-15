import SwiftUI
import FirebaseAuth
import FirebaseFirestore

// Android AvatarOverviewFragment: public description, media and original artist credit.
@MainActor
struct AvatarOverviewFragment: View {
    @ObservedObject var appState: AppState
    let uid: String
    let avatar: AvatarProfile
    let title: String
    let initialStatus: String
    let canDownload: Bool
    var showCreatorLink: Bool = true
    @State private var showCreator = false
    @Environment(\.dismiss) private var dismiss
    @State private var description = ""
    @State private var creatorName: String?
    @State private var sourceURL: URL?
    @State private var sourceLabel = "Original model"
    @State private var loading = true
    @State private var metadataError = false
    @State private var actionError: String?
    @State private var confirmDownload = false

    private let pageColor = Color(red: 1, green: 247.0/255, blue: 251.0/255)
    private let cardColor = Color(red: 1, green: 253.0/255, blue: 254.0/255)
    private let ink = Color(red: 47.0/255, green: 42.0/255, blue: 74.0/255)
    private let accent = Color(red: 44.0/255, green: 62.0/255, blue: 80.0/255)

    private var inLibrary: Bool {
        guard canDownload || initialStatus == "Downloaded" || initialStatus == "Built in" else { return false }
        return ModelStorageManager.libraryProfile(avatar, uid: uid) != nil
    }
    private var progress: AppState.MarketplaceDownload? {
        guard let download = appState.marketplaceDownload,
              download.uid == uid, download.avatarID == avatar.id else { return nil }
        return download
    }
    private var mediaURLs: [URL] {
        var urls: [URL] = []
        for raw in [avatar.profileImageUrl, avatar.previewImageUrl] {
            if let url = Self.httpsURL(raw), !urls.contains(url) { urls.append(url) }
        }
        return urls
    }
    private static func cleaned(_ value: String?) -> String {
        (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private static func httpsURL(_ value: String?) -> URL? {
        guard let url = URL(string: cleaned(value)), url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left").frame(width: 44, height: 44)
                }.accessibilityLabel("Back to Discover")
                Spacer()
                Text("Avatar overview").font(.headline)
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }.padding(.horizontal, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    mediaHero
                    VStack(alignment: .leading, spacing: 14) {
                        Text(title).font(.largeTitle.bold())
                            .fixedSize(horizontal: false, vertical: true)
                        if loading {
                            ProgressView("Loading description…")
                        } else if metadataError {
                            Text("Could not load the profile description.").font(.subheadline)
                            Button("Retry") { Task { await loadDescription() } }
                        } else {
                            Text(description.isEmpty ? "No description available for this avatar" : description)
                                .font(.subheadline).fixedSize(horizontal: false, vertical: true)
                        }
                        let artist = Self.cleaned(creatorName ?? avatar.creatorName)
                        if !artist.isEmpty {
                            (Text("Original model by ") + Text(artist).bold())
                                .font(.subheadline)
                        }
                        if showCreatorLink, let creatorID = avatar.creatorId, !creatorID.isEmpty {
                            Button { showCreator = true } label: {
                                Label("View creator profile", systemImage: "person.crop.circle")
                                    .font(.subheadline.weight(.semibold))
                            }.tint(accent)
                        }
                        if let url = sourceURL {
                            Link(destination: url) {
                                Label(sourceLabel, systemImage: "arrow.up.right")
                                    .font(.subheadline.weight(.semibold))
                            }.tint(accent)
                        }
                        if !avatar.tags.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(Array(avatar.tags.enumerated()), id: \.offset) { pair in
                                        Text(pair.element).font(.caption)
                                            .padding(.horizontal, 12).padding(.vertical, 6)
                                            .background(ink.opacity(0.08), in: Capsule())
                                    }
                                }
                            }
                        }
                        if avatar.id == AvatarProfile.defaultAvatar.id {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Character Pass").font(.headline)
                                Text("Character Pass purchases are not available on iOS yet.")
                                    .font(.caption)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12).background(ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                        }
                        downloadControl
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(cardColor, in: RoundedRectangle(cornerRadius: 18))
                }.padding(16)
            }
        }
        .foregroundStyle(ink)
        .background(pageColor)
        .environment(\.colorScheme, .light)
        .task { await loadDescription() }
        .sheet(isPresented: $showCreator) {
            if let creatorID = avatar.creatorId, !creatorID.isEmpty {
                CreatorDetailActivity(appState: appState, uid: uid, creatorID: creatorID)
            }
        }
        .alert("Add to Library?", isPresented: $confirmDownload) {
            Button("Download") { startDownload() }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Download \(title) to your device and add them to your Library?")
        }
        .alert("Marketplace", isPresented: Binding(
            get: { actionError != nil }, set: { if !$0 { actionError = nil } }
        )) {
            Button("OK", role: .cancel) { actionError = nil }
        } message: { Text(actionError ?? "") }
    }

    private var mediaHero: some View {
        Group {
            if mediaURLs.count > 1 {
                TabView {
                    ForEach(mediaURLs, id: \.self) { url in mediaImage(url) }
                }.tabViewStyle(.page(indexDisplayMode: .always))
            } else {
                mediaImage(mediaURLs.first)
            }
        }
        .frame(height: 320)
        .frame(maxWidth: .infinity)
        .background(cardColor, in: RoundedRectangle(cornerRadius: 18))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private func mediaImage(_ url: URL?) -> some View {
        GeometryReader { geometry in
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFit()
                case .empty: if url != nil { ProgressView() } else { placeholder }
                case .failure: placeholder
                @unknown default: placeholder
                }
            }.frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
        }
    }

    private var placeholder: some View {
        Image(systemName: "person.crop.square.fill").resizable().scaledToFit()
            .foregroundStyle(ink.opacity(0.25)).padding(60)
    }

    @ViewBuilder private var downloadControl: some View {
        if let progress {
            VStack(spacing: 8) {
                ProgressView(value: Double(progress.completed), total: Double(max(progress.total, 1)))
                    .tint(accent)
                Text("Downloading \(progress.completed)/\(progress.total)").font(.caption)
            }
        } else if inLibrary {
            Label("In Library", systemImage: "checkmark.circle")
                .font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                .background(ink.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        } else if canDownload && avatar.isFree {
            Button { confirmDownload = true } label: {
                Text("Add to Library").font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(.white)
                    .background(accent, in: RoundedRectangle(cornerRadius: 12))
            }.buttonStyle(.plain).disabled(appState.marketplaceDownload != nil)
                .opacity(appState.marketplaceDownload == nil ? 1 : 0.55)
        } else {
            Text(initialStatus).font(.subheadline)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(ink.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private func loadDescription() async {
        loading = true; metadataError = false
        defer { loading = false }
        guard let id = avatar.id, Auth.auth().currentUser?.uid == uid else { return }
        do {
            let document = try await Firestore.firestore().collection("avatars").document(id).getDocument()
            guard !Task.isCancelled, Auth.auth().currentUser?.uid == uid else { return }
            guard let data = document.data() else { metadataError = true; return }
            description = Self.cleaned(data["description"] as? String)
            creatorName = Self.cleaned(data["creatorName"] as? String)
            sourceURL = Self.httpsURL(data["sourceUrl"] as? String)
            let label = Self.cleaned(data["sourceLabel"] as? String)
            sourceLabel = label.isEmpty ? "Original model" : label
        } catch {
            guard !Task.isCancelled, Auth.auth().currentUser?.uid == uid else { return }
            metadataError = true
        }
    }

    private func startDownload() {
        guard canDownload, avatar.isFree, !inLibrary, appState.marketplaceDownload == nil else { return }
        Task {
            do {
                try await appState.downloadMarketplaceAvatar(avatar, uid: uid)
                // Match Android: return to the catalog after adding to the library.
                dismiss()
            } catch {
                guard Auth.auth().currentUser?.uid == uid else { return }
                actionError = error.localizedDescription
            }
        }
    }
}
