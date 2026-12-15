import SwiftUI
import Combine
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore

@MainActor
final class AppState: ObservableObject {
    enum Session: Equatable {
        case starting, configurationMissing, signedOut, registrationPending(String), signedIn(String)
    }
    @Published private(set) var session: Session = .starting
    @Published private(set) var authBusy = false
    @Published private(set) var userModel: UserModel?
    @Published private(set) var avatarProfile: AvatarProfile?
    @Published private(set) var profileStatus = ""
    @Published private(set) var avatarStatus = ""
    @Published var authError: String?
    @Published private(set) var accountNotice: String?
    @Published var showBrowser = false
    @Published private(set) var libraryRevision = UUID()
    @Published private(set) var marketplaceDownload: MarketplaceDownload?
    private var authHandle: AuthStateDidChangeListenerHandle?
    private var started = false
    private var loadedUID: String?
    private var loadTask: Task<Void, Never>?
    private var avatarSelectionRevision = UUID()

    func start() {
        guard !started else { return }
        started = true
        // This is the only Firebase initialization site in the Phase 1 app.
        guard let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
              let options = FirebaseOptions(contentsOfFile: path) else {
            session = .configurationMissing; return
        }
        FirebaseApp.configure(options: options)
        authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, _ in
            Task { @MainActor in self?.reconcileSession() }
        }
    }

    private func pendingKey(_ uid: String) -> String { "registration_pending.\(uid)" }

    private func reconcileSession() {
        guard !authBusy else { return }
        guard let user = Auth.auth().currentUser else {
            loadTask?.cancel(); loadedUID = nil; userModel = nil; avatarProfile = nil
            profileStatus = ""; avatarStatus = ""; showBrowser = false
            session = .signedOut; return
        }
        let uid = user.uid
        if UserDefaults.standard.string(forKey: pendingKey(uid)) != nil {
            session = .registrationPending(uid); return
        }
        if loadedUID != uid {
            loadTask?.cancel(); loadedUID = uid; userModel = nil
            avatarProfile = loadAvatarProfile(userId: uid)
            profileStatus = "Loading profile…"; avatarStatus = "Loading avatar metadata…"
            loadTask = Task { await self.loadProfiles(uid: uid) }
        }
        session = .signedIn(uid)
    }

    func signIn(email: String, password: String) async {
        guard session == .signedOut, !authBusy else { return }
        authBusy = true; authError = nil
        defer { authBusy = false; reconcileSession() }
        accountNotice = nil
        do {
            _ = try await Auth.auth().signIn(withEmail: email, password: password)
            showBrowser = true // Android LogIn -> MainHostActivity
        } catch { authError = error.localizedDescription }
    }

    func signUp(name: String, email: String, password: String) async {
        guard session == .signedOut, !authBusy else { return }
        authBusy = true; authError = nil
        defer { authBusy = false; reconcileSession() }
        accountNotice = nil
        do {
            // Fail before creating an Auth account if the legacy database is not configured.
            try FirebaseHelper.validateRegistrationConfiguration()
            let result = try await Auth.auth().createUser(withEmail: email, password: password)
            let uid = result.user.uid
            // Auth creates and signs in immediately. Hold navigation until both writes succeed.
            UserDefaults.standard.set(name, forKey: pendingKey(uid))
            try await FirebaseHelper.finishRegistration(uid: uid, name: name, email: result.user.email ?? email)
            UserDefaults.standard.removeObject(forKey: pendingKey(uid))
            showBrowser = true
        } catch { authError = error.localizedDescription }
    }

    func retryRegistration() async {
        guard !authBusy, let user = Auth.auth().currentUser,
              let name = UserDefaults.standard.string(forKey: pendingKey(user.uid)), let email = user.email else { return }
        authBusy = true; authError = nil
        let uid = user.uid
        defer { authBusy = false; reconcileSession() }
        do {
            try await FirebaseHelper.finishRegistration(uid: uid, name: name, email: email)
            UserDefaults.standard.removeObject(forKey: pendingKey(uid))
            showBrowser = true
        } catch { authError = error.localizedDescription }
    }

    func signOut() {
        guard !authBusy else { return }
        authError = nil
        do { try Auth.auth().signOut(); reconcileSession() }
        catch { authError = error.localizedDescription }
    }

    // Match Android's deletion-request workflow. Backend completion is separate.
    func requestAccountDeletion(uid: String) async throws {
        guard !authBusy, session == .signedIn(uid), Auth.auth().currentUser?.uid == uid else {
            throw FirebaseHelper.ServiceError.notAuthenticated
        }
        guard marketplaceDownload == nil else {
            throw ModelStorageManager.Failure("Finish the current avatar download first.")
        }
        authBusy = true; authError = nil
        defer { authBusy = false; reconcileSession() }
        try await Firestore.firestore().collection("users").document(uid).updateData([
            "status": "pending_delete",
            "delete_requested_at": FieldValue.serverTimestamp()
        ])
        guard Auth.auth().currentUser?.uid == uid else { return }
        accountNotice = "Your account deletion request has been submitted. Deletion is not yet confirmed."
        do { try Auth.auth().signOut() }
        catch {
            authError = "Deletion request submitted, but sign-out failed. Please sign out again."
        }
    }

    // Marketplace downloads use the existing account-scoped cache and downloader.
    struct MarketplaceDownload {
        let uid: String
        let avatarID: String
        var completed: Int
        var total: Int
    }

    func downloadMarketplaceAvatar(_ avatar: AvatarProfile, uid: String) async throws {
        guard session == .signedIn(uid), Auth.auth().currentUser?.uid == uid,
              let id = avatar.id, !id.isEmpty, !avatar.assetModel,
              avatar.rendererType.lowercased() == "live2d", avatar.isFree else {
            throw ModelStorageManager.Failure("This avatar is not available for download.")
        }
        guard marketplaceDownload == nil else {
            throw ModelStorageManager.Failure("Please wait for the current download to finish.")
        }
        marketplaceDownload = MarketplaceDownload(uid: uid, avatarID: id, completed: 0,
                                                  total: Set(avatar.files).count)
        defer { marketplaceDownload = nil }
        _ = try await ModelStorageManager.downloadModelFiles(avatar: avatar) { completed, total in
            guard self.session == .signedIn(uid), Auth.auth().currentUser?.uid == uid else { return }
            self.marketplaceDownload = MarketplaceDownload(uid: uid, avatarID: id, completed: completed, total: total)
        }
        guard session == .signedIn(uid), Auth.auth().currentUser?.uid == uid else {
            throw ModelStorageManager.Failure("Account changed during download.")
        }
        guard ModelStorageManager.libraryProfile(avatar, uid: uid) != nil else {
            throw ModelStorageManager.Failure("Downloaded model is not available. Please retry.")
        }
        libraryRevision = UUID()
    }

    // Single saved default. This changes the selected character but does not open it.
    func setMarketplaceDefault(_ avatar: AvatarProfile, uid: String) throws {
        guard session == .signedIn(uid), Auth.auth().currentUser?.uid == uid,
              let profile = ModelStorageManager.libraryProfile(avatar, uid: uid) else {
            throw ModelStorageManager.Failure("Download this avatar before setting it as default.")
        }
        saveDefaultAvatarProfile(profile, userId: uid)
        avatarSelectionRevision = UUID()
        avatarProfile = profile
        avatarStatus = "Default avatar selected."
        libraryRevision = UUID()
    }

    // Opening a contact does not change the device's saved default avatar.
    func openLibraryAvatar(_ avatar: AvatarProfile, uid: String) throws {
        guard session == .signedIn(uid), Auth.auth().currentUser?.uid == uid,
              let profile = ModelStorageManager.libraryProfile(avatar, uid: uid) else {
            throw ModelStorageManager.Failure("This avatar is not available on this device.")
        }
        avatarSelectionRevision = UUID()
        avatarProfile = profile
        avatarStatus = "Selected avatar metadata loaded."
        showBrowser = false
        print("[NeuroVieLibrary] Opened selected contact")
    }

    @discardableResult
    func removeLibraryAvatar(_ avatar: AvatarProfile, uid: String) throws -> Bool {
        guard session == .signedIn(uid), Auth.auth().currentUser?.uid == uid, let model = avatar.model else {
            throw ModelStorageManager.Failure("Sign in to remove a downloaded avatar.")
        }
        try ModelStorageManager.removeCachedModel(avatar, uid: uid)
        let wasFavorite = loadAvatarProfile(userId: uid).model == model
        if wasFavorite {
            UserDefaults.standard.removeObject(forKey: "avatar_prefs.\(uid)")
        }
        if avatarProfile?.model == model {
            avatarSelectionRevision = UUID()
            avatarProfile = .defaultAvatar
            avatarStatus = "Removed selected avatar; Labu selected."
        }
        libraryRevision = UUID()
        return wasFavorite
    }

    private func loadProfiles(uid: String) async {
        do {
            let profile = try await FirebaseHelper.fetchUserModel(uid: uid)
            guard !Task.isCancelled, loadedUID == uid else { return }
            userModel = profile
            profileStatus = profile == nil ? "No users/uid document found." : "User profile loaded."
        } catch {
            guard !Task.isCancelled, loadedUID == uid else { return }
            profileStatus = "Profile read failed: \(error.localizedDescription)"
        }
        guard !Task.isCancelled, loadedUID == uid, let local = avatarProfile,
              let id = local.id, !id.isEmpty else { return }
        let revision = avatarSelectionRevision
        do {
            let remote = try await FirebaseHelper.fetchAvatar(id: id)
            guard !Task.isCancelled, loadedUID == uid, avatarSelectionRevision == revision else { return }
            if var profile = remote {
                // Keep only the current device's local file path.
                profile.localPath = local.localPath
                profile.name = profile.name ?? local.name
                profile.voiceId = profile.voiceId ?? local.voiceId
                profile.model = profile.model ?? local.model
                profile.personalityPrompt = profile.personalityPrompt ?? local.personalityPrompt
                avatarProfile = profile
                avatarStatus = "Avatar metadata loaded."
            } else { avatarStatus = "Avatar document not found; using local selection." }
        } catch {
            guard !Task.isCancelled, loadedUID == uid, avatarSelectionRevision == revision else { return }
            avatarStatus = "Avatar read failed: \(error.localizedDescription)"
        }
    }
}
