import SwiftUI
import FirebaseAuth

@MainActor
struct CreatorDetailActivity: View {
    @ObservedObject var appState: AppState
    let uid: String
    let creatorID: String
    @Environment(\.dismiss) private var dismiss
    @State private var creator: CreatorProfile?
    @State private var avatars: [AvatarProfile] = []
    @State private var loading = false
    @State private var openingAvatar = false
    @State private var error = ""
    @State private var selection: CreatorAvatarSelection?
    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                    .accessibilityLabel("Back")
                Spacer(); Text("Creator profile").font(.headline); Spacer()
                Color.clear.frame(width: 44, height: 44)
            }.padding(.horizontal, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if loading { ProgressView("Loading creator…").frame(maxWidth: .infinity) }
                    if !error.isEmpty {
                        Text(error).font(.caption).foregroundStyle(.red)
                        Button("Retry") { Task { await reload() } }.disabled(loading || openingAvatar)
                    }
                    if let creator {
                        VStack(spacing: 10) {
                            CreatorMarketImage(url: creator.profileImageUrl).frame(width: 86, height: 86).clipShape(Circle())
                            Text(creator.displayName).font(.title.bold()).multilineTextAlignment(.center)
                            Text("@\(creator.userName)").font(.subheadline)
                            Text(creator.bio).font(.subheadline).multilineTextAlignment(.center)
                            Text("\(creator.avatarCount) avatars • \(creator.followerCount) followers").font(.caption)
                        }.frame(maxWidth: .infinity).padding(18)
                            .background(CreatorMarketStyle.card, in: RoundedRectangle(cornerRadius: 18))
                        Text("Avatars").font(.title2.bold())
                        if openingAvatar { ProgressView("Opening avatar…") }
                        if avatars.isEmpty { Text("No avatars available.").font(.subheadline) }
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(avatars.indices, id: \.self) { index in
                                let avatar = avatars[index]
                                Button { openAvatar(avatar) } label: {
                                    VStack(spacing: 8) {
                                        CreatorMarketImage(url: avatar.previewImageUrl ?? avatar.profileImageUrl)
                                            .frame(height: 140).clipShape(RoundedRectangle(cornerRadius: 10))
                                        Text(avatar.name ?? "Avatar").font(.subheadline.bold()).lineLimit(1)
                                        Text(avatar.tags.isEmpty ? (avatar.isFree ? "Free" : "Premium") : avatar.tags.joined(separator: " • "))
                                            .font(.caption).lineLimit(2, reservesSpace: true)
                                    }.frame(minWidth: 0, maxWidth: .infinity).padding(10)
                                        .background(CreatorMarketStyle.card, in: RoundedRectangle(cornerRadius: 14))
                                        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(CreatorMarketStyle.border, lineWidth: 1) }
                                }.buttonStyle(.plain).disabled(openingAvatar || loading)
                            }
                        }
                    }
                }.padding(16)
            }.refreshable { await reload() }
        }.foregroundStyle(CreatorMarketStyle.ink).background(CreatorMarketStyle.page)
            .environment(\.colorScheme, .light)
            .task { await reload() }
            .sheet(item: $selection) { entry in
                AvatarOverviewFragment(appState: appState, uid: uid, avatar: entry.avatar,
                    title: entry.avatar.name ?? entry.avatar.model ?? "Avatar", initialStatus: entry.status,
                    canDownload: entry.canDownload, showCreatorLink: false)
            }
    }
    private func reload() async {
        guard !loading, !openingAvatar else { return }
        loading = true; error = ""
        defer { loading = false }
        do {
            let (profile, models) = try await CreatorMarketRepository(uid: uid).fetchDetail(creatorID)
            guard !Task.isCancelled, Auth.auth().currentUser?.uid == uid else { return }
            creator = profile; avatars = models
        } catch {
            guard !Task.isCancelled, Auth.auth().currentUser?.uid == uid else { return }
            creator = nil; avatars = []
            self.error = "Could not load creator. \(error.localizedDescription)"
        }
    }
    private func openAvatar(_ avatar: AvatarProfile) {
        guard !openingAvatar, !loading, let id = avatar.id else { return }
        openingAvatar = true; error = ""
        Task {
            defer { openingAvatar = false }
            do {
                let entry = try await CreatorMarketRepository(uid: uid).overviewSelection(avatarID: id, creatorID: creatorID)
                guard Auth.auth().currentUser?.uid == uid else { return }
                selection = entry
            } catch {
                guard Auth.auth().currentUser?.uid == uid else { return }
                self.error = "Could not open avatar. \(error.localizedDescription)"
            }
        }
    }
}
