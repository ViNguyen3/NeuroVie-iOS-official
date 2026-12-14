import SwiftUI

// Android MainHostActivity: Contact -> avatar marketplace -> creator marketplace.
@MainActor
struct MainHostView: View {
    @ObservedObject var appState: AppState
    let uid: String
    @State private var selectedPage: MainPagerAdapter.Page = .library

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $selectedPage) {
                LibraryFragment(appState: appState, uid: uid)
                    .tag(MainPagerAdapter.Page.library)
                Phase1Placeholder(title: "MainPageFragment", detail: "Avatar marketplace — Phase 6B.")
                    .tag(MainPagerAdapter.Page.avatars)
                Phase1Placeholder(title: "CreatorMarketFragment", detail: "Creator marketplace — Phase 6C.")
                    .tag(MainPagerAdapter.Page.creators)
            }.tabViewStyle(.page(indexDisplayMode: .never))
            HStack {
                Button("Open selected character") { appState.showBrowser = false }
                Spacer()
                Button("Sign out", role: .destructive) { appState.signOut() }
            }.font(.footnote).padding()
            if let error = appState.authError { Text(error).font(.caption).padding(4) }
        }
    }
}
