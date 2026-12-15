import SwiftUI

// Android MainHostActivity: Contact -> avatar marketplace -> creator marketplace.
@MainActor
struct MainHostView: View {
    @ObservedObject var appState: AppState
    let uid: String
    @State private var selectedPage: MainPagerAdapter.Page = .library
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $selectedPage) {
                LibraryFragment(appState: appState, uid: uid)
                    .tag(MainPagerAdapter.Page.library)
                MainPageFragment(appState: appState, uid: uid, isActive: selectedPage == .avatars)
                    .tag(MainPagerAdapter.Page.avatars)
                CreatorMarketFragment(appState: appState, uid: uid, isActive: selectedPage == .creators)
                    .tag(MainPagerAdapter.Page.creators)
            }.tabViewStyle(.page(indexDisplayMode: .never))
            HStack {
                Button("Open selected character") { appState.showBrowser = false }
                Spacer()
                Button { showSettings = true } label: {
                    Label("Settings", systemImage: "gearshape")
                }.disabled(appState.authBusy)
                Button("Sign out", role: .destructive) { appState.signOut() }
                    .disabled(appState.authBusy)
            }.font(.footnote).padding()
            if let error = appState.authError { Text(error).font(.caption).padding(4) }
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                SettingsFragment(appState: appState, uid: uid)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { showSettings = false }.disabled(appState.authBusy)
                        }
                    }
            }.interactiveDismissDisabled(appState.authBusy)
        }
    }
}
