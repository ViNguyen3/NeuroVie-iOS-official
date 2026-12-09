import SwiftUI

struct LaunchView: View {
    @ObservedObject var appState: AppState
    var body: some View {
        switch appState.session {
        case .starting:
            ZStack {
                Color(red: 18/255, green: 18/255, blue: 18/255).ignoresSafeArea()
                VStack(spacing: 12) {
                    Image(systemName: "person.crop.circle").resizable().scaledToFit().frame(width: 120, height: 120)
                    Text("Warming up your waifu...").font(.system(size: 16))
                    ProgressView().tint(.white)
                }.foregroundStyle(.white)
            }
        case .configurationMissing:
            Phase1Placeholder(title: "Firebase configuration missing", detail: "Add GoogleService-Info.plist to the application target.")
        case .signedOut:
            LogIn(appState: appState)
        case .registrationPending:
            AuthPage(title: "Finish account setup") {
                Text("Your authentication account was created. Both database profiles must finish saving before continuing.")
                    .multilineTextAlignment(.center)
                AuthErrorLabel(message: appState.authError)
                Button("Retry account setup") { Task { await appState.retryRegistration() } }
                    .buttonStyle(AuthActionStyle()).disabled(appState.authBusy)
                Button("Sign out") { appState.signOut() }.disabled(appState.authBusy)
                if appState.authBusy { ProgressView().tint(.white) }
            }
        case .signedIn(let uid):
            if appState.showBrowser {
                VStack(spacing: 0) {
                    // Temporary bridge until the real Library / avatar grid is migrated.
                    Button("Open selected character") { appState.showBrowser = false }.padding()
                    MainHostView()
                    #if DEBUG
                    Text("UID: \(uid)").font(.caption2).textSelection(.enabled).padding(4)
                    Text(appState.profileStatus).font(.caption).padding(4)
                    if let user = appState.userModel { Text("Username: \(user.username)").font(.caption) }
                    Text(appState.avatarStatus).font(.caption).padding(4)
                    #endif
                    Button("Sign out") { appState.signOut() }.padding()
                    if let message = appState.authError { Text(message).font(.footnote).padding() }
                }
            } else {
                KotlinMain(arguments: appState.avatarProfile?.launchArguments, senderUID: uid,
                    onSignOut: { appState.signOut() }, onOpenBrowser: { appState.showBrowser = true })
            }
        }
    }
}
