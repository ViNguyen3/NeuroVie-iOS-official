import SwiftUI

@main
@MainActor
struct NeuroVieApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            LaunchView(appState: appState)
                .task { appState.start() }
        }
    }
}
