import SwiftUI
import FirebaseCore
import FirebaseAuth

// App-lifetime authentication state. Memory initialization is pending its source batch.
@MainActor
final class AppState: ObservableObject {
    enum Session: Equatable {
        case starting, configurationMissing, signedOut, signedIn(String)
    }

    @Published private(set) var session: Session = .starting
    private var authHandle: AuthStateDidChangeListenerHandle?
    private var started = false

    func start() {
        guard !started else { return }
        started = true

        if FirebaseApp.app() == nil {
            guard let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
                  let options = FirebaseOptions(contentsOfFile: path) else {
                session = .configurationMissing
                return
            }
            FirebaseApp.configure(options: options)
        }

        // Keep this single listener for the lifetime of the app's root state.
        authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            let uid = user?.uid
            Task { @MainActor in
                guard let self else { return }
                self.session = uid.map { .signedIn($0) } ?? .signedOut
            }
        }
    }
}
