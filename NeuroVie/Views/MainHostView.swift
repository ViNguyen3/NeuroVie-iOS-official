import SwiftUI

// MainHostActivity + activity_main_host.xml: horizontal pager, starts at page 0.
struct MainHostView: View {
    @State private var selectedPage: MainPagerAdapter.Page = .library

    var body: some View {
        TabView(selection: $selectedPage) {
            Phase1Placeholder(title: "LibraryFragment", detail: "Library source pending.")
                .tag(MainPagerAdapter.Page.library)
            Phase1Placeholder(title: "MainPageFragment", detail: "Two-column avatar grid and Firestore fetch pending.")
                .tag(MainPagerAdapter.Page.avatars)
            Phase1Placeholder(title: "CreatorMarketFragment", detail: "Creator marketplace source pending.")
                .tag(MainPagerAdapter.Page.creators)
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
    }
}
