import SwiftUI

struct SignUp: View {
    @ObservedObject var appState: AppState
    let onBack: () -> Void
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    var body: some View {
        AuthPage(title: "Sign Up") {
            TextField("Enter your user name", text: $name).textContentType(.username).modifier(AuthFieldStyle())
            TextField("Enter your email", text: $email).textContentType(.emailAddress)
                .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                .modifier(AuthFieldStyle())
            SecureField("Password", text: $password).textContentType(.newPassword).modifier(AuthFieldStyle())
            Button("SignUp") {
                Task { await appState.signUp(name: name.trimmingCharacters(in: .whitespacesAndNewlines), email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password) }
            }.buttonStyle(AuthActionStyle()).padding(.top, 8)
                .disabled(appState.authBusy || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
            Button("Or login over here", action: onBack).font(.system(size: 14)).disabled(appState.authBusy)
            if appState.authBusy { ProgressView().tint(.white) }
            AuthErrorLabel(message: appState.authError)
        }
        .interactiveDismissDisabled(appState.authBusy)
    }
}
