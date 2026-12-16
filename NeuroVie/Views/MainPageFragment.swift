import SwiftUI
import FirebaseAuth
import FirebaseFirestore

// Android MainPageFragment + UserAdapter: Discover downloads and default selection.
private struct MarketplaceEntry: Identifiable {
    let id: String
    let avatar: AvatarProfile
    let availability: Availability
    enum Availability: Equatable {
        case bundled, downloaded, notDownloaded, missingBundle, unsupported, unavailable
    }
    var title: String {
        let name = avatar.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? (avatar.model ?? "Character") : name
    }
    var available: Bool { availability == .bundled || availability == .downloaded }
    var status: String {
        switch availability {
        case .bundled: return "Built in"
        case .downloaded: return "Downloaded"
        case .notDownloaded: return "Not downloaded"
        case .missingBundle: return "Not bundled on iOS"
        case .unsupported: return "Not supported on iOS yet"
        case .unavailable: return "Unavailable"
        }
    }
}

@MainActor
struct MainPageFragment: View {
    @ObservedObject var appState: AppState
    let uid: String
    let isActive: Bool
    @State private var entries: [MarketplaceEntry] = []
    @State private var favoriteModel: String?
    @State private var search = ""
    @State private var loading = false
    @State private var error = ""
    @State private var generation = UUID()
    @State private var actionError: String?
    @State private var notice = ""
    @State private var overviewEntry: MarketplaceEntry?
    @State private var showUpload = false

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
    private let pageColor = Color(red: 1, green: 247.0/255, blue: 251.0/255)
    private let cardColor = Color(red: 1, green: 253.0/255, blue: 254.0/255)
    private let ink = Color(red: 47.0/255, green: 42.0/255, blue: 74.0/255)
    private let availableColor = Color(red: 44.0/255, green: 62.0/255, blue: 80.0/255)
    private let border = Color(red: 228.0/255, green: 216.0/255, blue: 245.0/255)

    private var filtered: [MarketplaceEntry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
            || ($0.avatar.model?.localizedCaseInsensitiveContains(query) ?? false) }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                if AvatarUploadRepository.enabled {
                    Button { showUpload = true } label: {
                        Image(systemName: "plus.circle").frame(width: 44, height: 44)
                    }.accessibilityLabel("Upload avatar")
                } else {
                    Color.clear.frame(width: 44, height: 44)
                }
                Spacer()
                Text("Discover").font(.title2.bold())
                Spacer()
                Button { Task { await reload() } } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                }.disabled(loading).accessibilityLabel("Refresh marketplace")
            }
            HStack {
                Image(systemName: "magnifyingglass")
                TextField("Search avatars", text: $search).autocorrectionDisabled()
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel("Clear search")
                }
            }.padding(12).background(cardColor, in: RoundedRectangle(cornerRadius: 18))
            if !error.isEmpty {
                Text(error).font(.caption).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading)
            }
            if !notice.isEmpty {
                Text(notice).font(.caption).frame(maxWidth: .infinity, alignment: .leading)
            }
            if loading && entries.isEmpty {
                ProgressView("Loading avatars…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(filtered) { entry in avatarCard(entry) }
                    }
                    if filtered.isEmpty {
                        Text(search.isEmpty ? (error.isEmpty ? "No avatars found." : "Pull down to retry.") : "No matching avatars.")
                            .font(.subheadline).padding(.vertical, 24).frame(maxWidth: .infinity)
                    }
                }.refreshable { await reload() }
            }
        }
        .padding(.horizontal, 16).padding(.top, 12)
        .foregroundStyle(ink)
        .background(pageColor)
        .environment(\.colorScheme, .light)
        .task(id: isActive) {
            if isActive { await reload() }
        }
        .onChange(of: appState.libraryRevision) { _, _ in
            refreshLocalStatus()
        }
        .sheet(isPresented: $showUpload) {
            NavigationStack {
                UploadModelActivity(uid: uid) {
                    Task { await reload() }
                }
            }
        }
        .sheet(item: $overviewEntry) { entry in
            AvatarOverviewFragment(appState: appState, uid: uid, avatar: entry.avatar,
                                   title: entry.title,
                                   initialStatus: entry.availability == .notDownloaded && !entry.avatar.isFree ? "Premium" : entry.status,
                                   canDownload: entry.availability == .notDownloaded && entry.avatar.isFree)
        }
        .alert("Marketplace", isPresented: Binding(
            get: { actionError != nil }, set: { if !$0 { actionError = nil } }
        )) {
            Button("OK", role: .cancel) { actionError = nil }
        } message: {
            Text(actionError ?? "")
        }
    }

    private func avatarCard(_ entry: MarketplaceEntry) -> some View {
        VStack(spacing: 7) {
            Button { overviewEntry = entry } label: {
                VStack(spacing: 7) {
                    // The grid controls the width; the image must not influence column sizing.
                    GeometryReader { geometry in
                        AsyncImage(url: URL(string: entry.avatar.profileImageUrl ?? "")) { phase in
                            switch phase {
                            case .success(let image): image.resizable().scaledToFill()
                            case .empty: placeholder
                            case .failure: placeholder
                            @unknown default: placeholder
                            }
                        }
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .background(cardColor)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .frame(height: 140)
                    .accessibilityHidden(true)
                    Text(entry.title).font(.subheadline.bold()).lineLimit(1)
                        .truncationMode(.tail)
                        .frame(minWidth: 0, maxWidth: .infinity)
                }
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel("View \(entry.title) overview")
            if let progress = appState.marketplaceDownload,
               progress.uid == uid, progress.avatarID == entry.id {
                VStack(spacing: 3) {
                    ProgressView(value: Double(progress.completed), total: Double(max(progress.total, 1)))
                        .tint(ink)
                    Text("Downloading \(progress.completed)/\(progress.total)").font(.caption2).lineLimit(1)
                }.frame(height: 34)
            } else if entry.availability == .notDownloaded && entry.avatar.isFree {
                Button { startDownload(entry) } label: {
                    Label("Download", systemImage: "arrow.down.circle")
                        .font(.caption.bold()).lineLimit(1)
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 34)
                        .background(ink.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }.buttonStyle(.plain).disabled(appState.marketplaceDownload != nil)
                    .accessibilityLabel("Download \(entry.title)")
            } else {
                Label(entry.availability == .notDownloaded && !entry.avatar.isFree ? "Premium" : entry.status,
                      systemImage: entry.available ? "checkmark.circle" : "info.circle")
                    .font(.caption).lineLimit(2, reservesSpace: true).multilineTextAlignment(.center)
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 34)
            }
            let isFavorite = entry.available && entry.avatar.model == favoriteModel
            if entry.available {
                Button { selectFavorite(entry) } label: {
                    Label(isFavorite ? "Default" : "Set default", systemImage: isFavorite ? "star.fill" : "star")
                        .font(.caption.bold()).lineLimit(1)
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 30)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                }.buttonStyle(.plain).disabled(isFavorite)
                    .accessibilityLabel(isFavorite ? "\(entry.title) is default" : "Set \(entry.title) as default")
            } else {
                Color.clear.frame(height: 30).accessibilityHidden(true)
            }
        }
        .padding(10).frame(minWidth: 0, maxWidth: .infinity)
        .foregroundStyle(entry.available ? Color.white : ink)
        .background(entry.available ? availableColor : cardColor, in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(border, lineWidth: 1) }
        .accessibilityElement(children: .contain)
    }

    private var placeholder: some View {
        Image(systemName: "person.crop.square.fill").resizable().scaledToFit()
            .foregroundStyle(ink.opacity(0.35)).padding(24)
    }

    private func reload() async {
        let token = UUID(); generation = token
        loading = true; error = ""
        defer { if generation == token { loading = false } }
        guard Auth.auth().currentUser?.uid == uid else { entries = []; return }
        refreshLocalStatus()
        do {
            // Android Discover loads all avatars; creator-market filtering is a different page.
            let snapshot = try await Firestore.firestore().collection("avatars").getDocuments()
            guard !Task.isCancelled, generation == token, Auth.auth().currentUser?.uid == uid else { return }
            let profiles = snapshot.documents.map { AvatarProfile(data: $0.data(), documentID: $0.documentID) }
            updateEntries(profiles)
            print("[NeuroVieMarketplace] Loaded \(entries.count) avatar listings")
        } catch {
            guard !Task.isCancelled, generation == token, Auth.auth().currentUser?.uid == uid else { return }
            self.error = "Could not refresh avatars. \(error.localizedDescription)"
        }
    }

    private func refreshLocalStatus() {
        guard Auth.auth().currentUser?.uid == uid else { return }
        updateEntries(entries.map(\.avatar))
    }

    private func updateEntries(_ profiles: [AvatarProfile]) {
        let groups = Dictionary(grouping: profiles.compactMap(\.model), by: { $0 })
        favoriteModel = loadAvatarProfile(userId: uid).model
        entries = profiles.compactMap { avatar in
            guard let id = avatar.id else { return nil }
            let availability: MarketplaceEntry.Availability
            if avatar.rendererType.lowercased() != "live2d" {
                availability = .unsupported
            } else if let model = avatar.model, !model.isEmpty, groups[model]?.count == 1 {
                if ModelStorageManager.libraryProfile(avatar, uid: uid) != nil {
                    availability = avatar.assetModel ? .bundled : .downloaded
                } else {
                    availability = avatar.assetModel ? .missingBundle : (avatar.files.isEmpty ? .unavailable : .notDownloaded)
                }
            } else {
                availability = .unavailable
            }
            return MarketplaceEntry(id: id, avatar: avatar, availability: availability)
        }.sorted { lhs, rhs in
            let order = lhs.title.localizedStandardCompare(rhs.title)
            return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
        }
    }

    private func startDownload(_ entry: MarketplaceEntry) {
        guard appState.marketplaceDownload == nil else { return }
        notice = ""
        Task {
            do {
                try await appState.downloadMarketplaceAvatar(entry.avatar, uid: uid)
                refreshLocalStatus()
                notice = "\(entry.title) added to Contact."
            } catch {
                guard Auth.auth().currentUser?.uid == uid else { return }
                actionError = error.localizedDescription
                refreshLocalStatus()
            }
        }
    }

    private func selectFavorite(_ entry: MarketplaceEntry) {
        do {
            try appState.setMarketplaceDefault(entry.avatar, uid: uid)
            refreshLocalStatus()
            notice = "\(entry.title) is now your default avatar."
        } catch { actionError = error.localizedDescription }
    }
}
