import SwiftUI
import FirebaseAuth

// Shared palette and image sizing, consistent with Discover.
enum CreatorMarketStyle {
    static let page = Color(red: 1, green: 247.0/255, blue: 251.0/255)
    static let card = Color(red: 1, green: 253.0/255, blue: 254.0/255)
    static let ink = Color(red: 47.0/255, green: 42.0/255, blue: 74.0/255)
    static let accent = Color(red: 44.0/255, green: 62.0/255, blue: 80.0/255)
    static let border = Color(red: 228.0/255, green: 216.0/255, blue: 245.0/255)
}

struct CreatorMarketImage: View {
    let url: String?
    var body: some View {
        GeometryReader { geometry in
            AsyncImage(url: URL(string: url ?? "")) { phase in
                if case .success(let image) = phase {
                    image.resizable().scaledToFill()
                } else {
                    Image(systemName: "person.crop.square.fill").resizable().scaledToFit()
                        .foregroundStyle(CreatorMarketStyle.ink.opacity(0.25)).padding(12)
                }
            }.frame(width: geometry.size.width, height: geometry.size.height)
                .background(CreatorMarketStyle.page).clipped()
        }
    }
}

@MainActor
struct CreatorMarketFragment: View {
    @ObservedObject var appState: AppState
    let uid: String
    let isActive: Bool
    private enum MarketTab: String, CaseIterable { case featured = "Featured", following = "Following", open = "Open" }
    @State private var tab: MarketTab = .featured
    @State private var items: [CreatorMarketItem] = []
    @State private var search = ""
    @State private var loading = false
    @State private var generation = UUID()
    @State private var followingUpdate: String?
    @State private var error = ""
    @State private var selected: CreatorProfile?
    private var filtered: [CreatorMarketItem] {
        let subset: [CreatorMarketItem]
        switch tab {
        case .featured:
            let featured = items.filter { $0.creator.featured }
            subset = featured.isEmpty ? items : featured
        case .following: subset = items.filter { $0.isFollowing }
        case .open: subset = items.filter { $0.creator.acceptingRequest }
        }
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return subset.filter { item in
            q.isEmpty || item.creator.displayName.localizedCaseInsensitiveContains(q)
            || item.creator.userName.localizedCaseInsensitiveContains(q)
            || item.avatarPreviews.contains { avatar in
                (avatar.name?.localizedCaseInsensitiveContains(q) ?? false)
                || avatar.tags.contains { $0.localizedCaseInsensitiveContains(q) }
            }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Creator Market").font(.title2.bold())
                    Text("Find artists and avatars for NeuroVie").font(.caption)
                }
                Spacer()
                Button { Task { await reload() } } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                }.disabled(loading || followingUpdate != nil).accessibilityLabel("Refresh creators")
            }
            HStack {
                Image(systemName: "magnifyingglass")
                TextField("Search artists or avatar styles", text: $search).autocorrectionDisabled()
                if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }.accessibilityLabel("Clear search") }
            }.padding(12).background(CreatorMarketStyle.card, in: RoundedRectangle(cornerRadius: 18))
            HStack(spacing: 8) {
                ForEach(MarketTab.allCases, id: \.self) { value in
                    Button { tab = value } label: {
                        Text(value.rawValue).font(.subheadline.bold()).lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .foregroundStyle(tab == value ? Color.white : CreatorMarketStyle.ink)
                            .background(tab == value ? CreatorMarketStyle.accent : CreatorMarketStyle.card, in: Capsule())
                    }.buttonStyle(.plain).accessibilityAddTraits(tab == value ? .isSelected : [])
                }
            }
            if !error.isEmpty { Text(error).font(.caption).foregroundStyle(.red) }
            if loading && items.isEmpty {
                ProgressView("Loading creators…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 14) {
                        ForEach(filtered) { item in creatorCard(item) }
                        if filtered.isEmpty {
                            Text(error.isEmpty ? "No creators found." : "Pull down to retry.")
                                .font(.subheadline).padding(24).frame(maxWidth: .infinity)
                        }
                    }
                }.refreshable { await reload() }
            }
        }.padding(.horizontal, 16).padding(.top, 12)
            .foregroundStyle(CreatorMarketStyle.ink).background(CreatorMarketStyle.page)
            .environment(\.colorScheme, .light)
            .task(id: isActive) { if isActive { await reload() } }
            .sheet(item: $selected) { creator in
                CreatorDetailActivity(appState: appState, uid: uid, creatorID: creator.id)
            }
    }
    private func creatorCard(_ item: CreatorMarketItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if !item.avatarPreviews.isEmpty {
                Button { selected = item.creator } label: {
                    HStack(spacing: 8) {
                        ForEach(item.avatarPreviews.indices, id: \.self) { index in
                            let avatar = item.avatarPreviews[index]
                            CreatorMarketImage(url: avatar.previewImageUrl ?? avatar.profileImageUrl)
                                .frame(height: 130).frame(maxWidth: .infinity)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }.buttonStyle(.plain).accessibilityLabel("View \(item.creator.displayName) avatars")
            }
            HStack(spacing: 10) {
                Button { selected = item.creator } label: {
                    HStack(spacing: 10) {
                        CreatorMarketImage(url: item.creator.profileImageUrl).frame(width: 54, height: 54).clipShape(Circle())
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.creator.displayName).font(.headline).lineLimit(1)
                            Text(item.creator.acceptingRequest ? "Open for requests" : "Not accepting requests")
                                .font(.caption).foregroundStyle(item.creator.acceptingRequest ? Color.green : CreatorMarketStyle.ink)
                            Text("\(item.creator.avatarCount) avatars available").font(.caption)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
                Button { toggleFollow(item) } label: {
                    Group {
                        if followingUpdate == item.id { ProgressView().tint(.white) }
                        else { Text(item.isFollowing ? "Following" : "Follow").font(.caption.bold()) }
                    }.frame(width: 86, height: 38)
                        .foregroundStyle(.white)
                        .background(item.isFollowing ? CreatorMarketStyle.ink.opacity(0.7) : CreatorMarketStyle.accent, in: Capsule())
                }.buttonStyle(.plain).disabled(loading || followingUpdate != nil)
                    .accessibilityLabel("\(item.isFollowing ? "Unfollow" : "Follow") \(item.creator.displayName)")
            }
        }.padding(12).background(CreatorMarketStyle.card, in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(CreatorMarketStyle.border, lineWidth: 1) }
    }
    private func reload() async {
        guard followingUpdate == nil else { return }
        let token = UUID(); generation = token
        loading = true; error = ""
        defer { if generation == token { loading = false } }
        do {
            let result = try await CreatorMarketRepository(uid: uid).fetchMarket()
            guard !Task.isCancelled, generation == token, Auth.auth().currentUser?.uid == uid else { return }
            items = result
        } catch {
            guard !Task.isCancelled, generation == token, Auth.auth().currentUser?.uid == uid else { return }
            self.error = "Could not load creators. \(error.localizedDescription)"
        }
    }
    private func toggleFollow(_ item: CreatorMarketItem) {
        guard !loading, followingUpdate == nil, Auth.auth().currentUser?.uid == uid else { return }
        followingUpdate = item.id; error = ""
        Task {
            defer { followingUpdate = nil }
            do {
                let count = try await CreatorMarketRepository(uid: uid).setFollowing(item.id, shouldFollow: !item.isFollowing)
                guard Auth.auth().currentUser?.uid == uid else { return }
                if let index = items.firstIndex(where: { $0.id == item.id }) {
                    items[index].isFollowing = !item.isFollowing
                    items[index].creator.followerCount = count
                }
            } catch {
                guard Auth.auth().currentUser?.uid == uid else { return }
                self.error = "Could not update follow. \(error.localizedDescription)"
            }
        }
    }
}
