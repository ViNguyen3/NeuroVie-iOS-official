import SwiftUI

struct LaunchView: View {
    @ObservedObject var appState: AppState
    #if DEBUG
    @State private var preview = false
    #endif

    var body: some View {
        Group {
            #if DEBUG
            if preview {
                KotlinMain(arguments: nil, senderUID: nil, isPreview: true,
                           closePreview: { preview = false })
            } else {
                sessionContent
            }
            #else
            sessionContent
            #endif
        }
    }

    @ViewBuilder private var sessionContent: some View {
        switch appState.session {
        case .starting:
            ZStack {
                Color(red: 18/255, green: 18/255, blue: 18/255).ignoresSafeArea()
                VStack(spacing: 12) {
                    // person_icon drawable was not included in the source batch.
                    Image(systemName: "person.crop.circle")
                        .resizable().scaledToFit().frame(width: 120, height: 120)
                    Text("Warming up your waifu...").font(.system(size: 16))
                    ProgressView().tint(.white)
                }.foregroundStyle(.white)
            }
        case .configurationMissing:
            pendingScreen("Firebase configuration missing", detail: "Add the iOS GoogleService-Info.plist to the application target.")
        case .signedOut:
            pendingScreen("LogIn", detail: "Authentication screen will be ported in the next batch. No account has been created.")
        case .signedIn(let uid):
            // Do not fabricate an avatar ID or reuse the user's UID as the avatar ID.
            KotlinMain(arguments: nil, senderUID: uid)
        }
    }

    private func pendingScreen(_ title: String, detail: String) -> some View {
        VStack(spacing: 16) {
            Text(title).font(.title2.bold())
            Text(detail).multilineTextAlignment(.center)
            #if DEBUG
            Button("Open UI preview (debug only)") { preview = true }
                .buttonStyle(.bordered)
            #endif
        }.padding(24)
    }
}
