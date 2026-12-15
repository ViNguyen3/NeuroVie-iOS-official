import SwiftUI

struct LaunchView: View {
    @ObservedObject var appState: AppState
    @StateObject private var quickRoute = QuickAssistantRoute.shared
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
            LogIn(appState: appState).onAppear { quickRoute.close() }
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
            if quickRoute.isOpen {
                QuickAssistantView(uid: uid, close: { quickRoute.close() }).id(uid)
            } else if appState.showBrowser {
                MainHostView(appState: appState, uid: uid).id(uid)
            } else {
                KotlinMain(arguments: appState.avatarProfile?.launchArguments, senderUID: uid,
                    onSignOut: { appState.signOut() }, onOpenBrowser: { appState.showBrowser = true },
                    settingsAppState: appState)
            }
        }
    }
}
