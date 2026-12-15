import SwiftUI
import FirebaseAuth
import FirebaseFirestore

// Android LibraryFragment + LibraryAdapter: a device-local contact list.
private struct LibraryEntry: Identifiable {
    let id: String
    let avatar: AvatarProfile
    var title: String { avatar.name?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? avatar.model ?? "Character" }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

@MainActor
struct LibraryFragment: View {
    @ObservedObject var appState: AppState
    let uid: String
    @State private var entries: [LibraryEntry] = []
    @State private var cachedProfiles: [AvatarProfile] = []
    @State private var search = ""
    @State private var loading = true
    @State private var error = ""
    @State private var notice = ""
    @State private var generation = UUID()
    @State private var chat: LibraryEntry?
    @State private var pendingRemoval: LibraryEntry?
    @State private var confirmRemoval = false
    @State private var favoriteModel: String?

    private var filtered: [LibraryEntry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
    }
    private var favorite: LibraryEntry? { filtered.first { $0.avatar.model == favoriteModel } }
    private var groups: [String: [LibraryEntry]] {
        Dictionary(grouping: filtered.filter { $0.id != favorite?.id }) {
            $0.title.first.map { String($0).uppercased() } ?? "#"
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button("Cancel") { appState.showBrowser = false }
                Spacer()
                Text("Contact").font(.title2.bold())
                Spacer()
                Button { Task { await reload() } } label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel("Refresh contacts").disabled(loading)
            }.padding(.horizontal, 20)
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search", text: $search).autocorrectionDisabled()
            }.padding(12).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
                .padding(.horizontal, 20)
            if !error.isEmpty { Text(error).font(.caption).foregroundStyle(.red).padding(.horizontal) }
            if !notice.isEmpty { Text(notice).font(.caption).foregroundStyle(.secondary).padding(.horizontal) }
            if loading && entries.isEmpty {
                ProgressView("Loading contacts…").frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if let favorite {
                            sectionHeader("Favorite")
                            contactRow(favorite)
                        }
                        ForEach(groups.keys.sorted(), id: \.self) { key in
                            sectionHeader(key)
                            ForEach(groups[key] ?? []) { entry in contactRow(entry) }
                        }
                        if filtered.isEmpty {
                            Text(search.isEmpty ? "No downloaded Live2D avatars." : "No matching contacts.")
                                .font(.subheadline).foregroundStyle(.secondary).padding()
                        }
                    }.padding(.horizontal, 20).padding(.bottom, 16)
                }.refreshable { await reload() }
            }
        }
        .padding(.top, 12)
        .task(id: appState.libraryRevision) { await reload() }
        .sheet(item: $chat) { entry in
            NavigationStack {
                AvatarChatActivity(arguments: entry.avatar.launchArguments, senderUID: uid, close: { chat = nil })
            }
        }
        .alert("Remove \(pendingRemoval?.title ?? "avatar")?", isPresented: $confirmRemoval) {
            Button("Cancel", role: .cancel) { pendingRemoval = nil }
            Button("Remove", role: .destructive) {
                if let entry = pendingRemoval { remove(entry) }
                pendingRemoval = nil
            }
        } message: {
            Text("This deletes downloaded model files from this device only. The marketplace avatar, chat and memory will not be deleted.")
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 4)
    }

    private func contactRow(_ entry: LibraryEntry) -> some View {
        HStack(spacing: 12) {
            Button { open(entry) } label: {
                HStack(spacing: 12) {
                    AsyncImage(url: URL(string: entry.avatar.profileImageUrl ?? "")) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Image(systemName: "person.crop.circle.fill").resizable().scaledToFit().foregroundStyle(.secondary)
                    }.frame(width: 48, height: 48).clipShape(Circle())
                    Text(entry.title).font(.headline).foregroundStyle(.primary).lineLimit(2)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button { open(entry) } label: { Image(systemName: "phone") }
                .accessibilityLabel("Call \(entry.title)")
            Button { if Auth.auth().currentUser?.uid == uid { chat = entry } } label: { Image(systemName: "message") }
                .accessibilityLabel("Message \(entry.title)")
            if !entry.avatar.assetModel {
                Menu {
                    Button("Remove from device", role: .destructive) { pendingRemoval = entry; confirmRemoval = true }
                } label: { Image(systemName: "ellipsis").frame(width: 26, height: 32) }
                    .accessibilityLabel("More options for \(entry.title)")
            }
        }.font(.title3).padding(12).frame(minHeight: 72)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
    }

    private func open(_ entry: LibraryEntry) {
        do { try appState.openLibraryAvatar(entry.avatar, uid: uid) }
        catch { self.error = error.localizedDescription }
    }

    private func remove(_ entry: LibraryEntry) {
        do {
            let wasFavorite = try appState.removeLibraryAvatar(entry.avatar, uid: uid)
            entries.removeAll { $0.avatar.model == entry.avatar.model }
            favoriteModel = loadAvatarProfile(userId: uid).model
            notice = wasFavorite ? "Removed \(entry.title). Labu is the default again." : "Removed \(entry.title) from this device."
            error = ""
            print("[NeuroVieLibrary] Removed local model; defaultReset=\(wasFavorite)")
        } catch { self.error = error.localizedDescription }
    }

    private func reload() async {
        let token = UUID(); generation = token
        loading = true; error = ""
        defer { if generation == token { loading = false } }
        guard Auth.auth().currentUser?.uid == uid else { entries = []; return }
        // Recheck the full cached catalog immediately when a local model or default changes.
        if !cachedProfiles.isEmpty { applyProfiles(cachedProfiles) }
        var profiles: [AvatarProfile] = []
        do {
            let snapshot = try await Firestore.firestore().collection("avatars").getDocuments()
            guard !Task.isCancelled, generation == token, Auth.auth().currentUser?.uid == uid else { return }
            profiles = snapshot.documents.map { AvatarProfile(data: $0.data(), documentID: $0.documentID) }
        } catch {
            guard !Task.isCancelled, generation == token, Auth.auth().currentUser?.uid == uid else { return }
            self.error = "Could not refresh avatar metadata. \(error.localizedDescription)"
            // Keep previously fetched entries on transient failures, rechecking local availability.
            profiles = cachedProfiles.isEmpty ? entries.map(\.avatar) : cachedProfiles
        }
        cachedProfiles = profiles
        applyProfiles(profiles)
    }

    private func applyProfiles(_ catalog: [AvatarProfile]) {
        var profiles = catalog
        if !profiles.contains(where: { $0.id == AvatarProfile.defaultAvatar.id }) {
            profiles.append(.defaultAvatar)
        }
        let byModel = Dictionary(grouping: profiles.filter { $0.model != nil }, by: { $0.model ?? "" })
        entries = profiles.compactMap { avatar in
            guard let id = avatar.id, !id.isEmpty, let model = avatar.model,
                  byModel[model]?.count == 1,
                  let local = ModelStorageManager.libraryProfile(avatar, uid: uid) else { return nil }
            return LibraryEntry(id: id, avatar: local)
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        favoriteModel = loadAvatarProfile(userId: uid).model
        print("[NeuroVieLibrary] Loaded \(entries.count) available contacts")
    }
}
