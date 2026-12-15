import SwiftUI

struct LogIn: View {
    @ObservedObject var appState: AppState
    @State private var email = ""
    @State private var password = ""
    @State private var page: Page?
    private enum Page: String, Identifiable {
        case signup, reset
        var id: String { rawValue }
    }
    var body: some View {
        switch page {
        case .signup: SignUp(appState: appState, onBack: { page = nil; appState.authError = nil })
        case .reset: ForgotPasswordView(initialEmail: email, onBack: { page = nil })
        case nil: loginForm
        }
    }
    private var loginForm: some View {
        AuthPage(title: "Login") {
            if let notice = appState.accountNotice {
                Text(notice).font(.footnote).multilineTextAlignment(.center)
            }
            TextField("Enter your email", text: $email).textContentType(.emailAddress)
                .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                .modifier(AuthFieldStyle())
            SecureField("Password", text: $password).textContentType(.password).modifier(AuthFieldStyle())
            Button("Login") {
                Task { await appState.signIn(email: email.trimmingCharacters(in: .whitespacesAndNewlines), password: password) }
            }.buttonStyle(AuthActionStyle()).padding(.top, 8)
                .disabled(appState.authBusy || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
            Button("Or sign up over here") { appState.authError = nil; page = .signup }
                .font(.system(size: 14)).disabled(appState.authBusy)
            Button("Forgot password") { appState.authError = nil; page = .reset }
                .font(.system(size: 14)).disabled(appState.authBusy)
            if appState.authBusy { ProgressView().tint(.white) }
            AuthErrorLabel(message: appState.authError)
        }
    }
}
