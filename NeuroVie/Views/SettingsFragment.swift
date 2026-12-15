import SwiftUI
import FirebaseAuth

// Android SettingActivity.kt / SettingsFragment: account and application settings.
@MainActor
struct SettingsFragment: View {
    @ObservedObject var appState: AppState
    let uid: String
    @State private var profile: UserModel?
    @State private var profileError: String?
    @State private var actionError: String?
    @State private var confirmDeletion = false
    @State private var loadingProfile = false

    private var currentProfile: UserModel? {
        profile ?? (appState.userModel?.id == uid ? appState.userModel : nil)
    }
    private var username: String {
        guard let name = currentProfile?.username, !name.isEmpty else { return "User" }
        return name
    }
    private var busy: Bool { appState.authBusy }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "person.crop.circle.fill")
                        .font(.system(size: 42)).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(username).font(.headline)
                        if let email = currentProfile?.email, !email.isEmpty {
                            Text(email).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if loadingProfile { ProgressView().controlSize(.small) }
                }
                if let profileError {
                    Text(profileError).font(.footnote).foregroundStyle(.secondary)
                    Button("Retry profile") { Task { await loadProfile() } }
                        .disabled(loadingProfile || busy)
                }
            }
            Section("Avatar Functionality Settings") {
                Label("Avatar Permission", systemImage: "person.badge.shield.checkmark")
                    .foregroundStyle(.secondary)
                Text("Avatar permission settings are not available on iOS yet.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Account Settings") {
                Button(role: .destructive) { confirmDeletion = true } label: {
                    Label("Delete Account", systemImage: "trash")
                }
                .disabled(busy || appState.marketplaceDownload != nil)
                if appState.marketplaceDownload != nil {
                    Text("Finish the current avatar download before requesting account deletion.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Button(role: .destructive) { appState.signOut() } label: {
                    Label("Sign out", systemImage: "rectangle.portrait.and.arrow.right")
                }.disabled(busy)
                if busy {
                    HStack { ProgressView(); Text("Submitting deletion request…") }
                        .font(.footnote)
                }
                if let error = actionError ?? appState.authError {
                    Text(error).font(.footnote).foregroundStyle(.red)
                }
            }
            Section("More") {
                if let url = URL(string: "https://www.termsfeed.com/live/4fd4db7a-eb65-41b6-8330-035dff443408") {
                    Link(destination: url) {
                        Label("Privacy Policy", systemImage: "doc.text")
                    }.disabled(busy)
                }
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(busy)
        .interactiveDismissDisabled(busy)
        .task(id: uid) { await loadProfile() }
        .alert("Delete Account?", isPresented: $confirmDeletion) {
            Button("Cancel", role: .cancel) { }
            Button("Delete Account", role: .destructive) {
                Task {
                    actionError = nil
                    do { try await appState.requestAccountDeletion(uid: uid) }
                    catch { actionError = error.localizedDescription }
                }
            }
        } message: {
            Text("This submits a request to permanently delete your account and signs you out. Once deletion is completed, it cannot be undone.")
        }
    }

    private func loadProfile() async {
        guard !loadingProfile, appState.session == .signedIn(uid), Auth.auth().currentUser?.uid == uid else { return }
        loadingProfile = true
        profileError = nil
        defer { loadingProfile = false }
        do {
            let fetched = try await FirebaseHelper.fetchUserModel(uid: uid)
            guard !Task.isCancelled, appState.session == .signedIn(uid), Auth.auth().currentUser?.uid == uid else { return }
            profile = fetched
        } catch {
            guard !Task.isCancelled, appState.session == .signedIn(uid), Auth.auth().currentUser?.uid == uid else { return }
            profileError = "Could not load account profile. Please retry."
        }
    }
}
