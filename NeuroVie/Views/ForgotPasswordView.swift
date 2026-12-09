import SwiftUI
import FirebaseAuth

struct ForgotPasswordView: View {
    let onBack: () -> Void
    @State private var email: String
    @State private var busy = false
    @State private var sent = false
    @State private var errorMessage: String?
    init(initialEmail: String = "", onBack: @escaping () -> Void) {
        self.onBack = onBack; _email = State(initialValue: initialEmail)
    }
    var body: some View {
        AuthPage(title: "Reset Password") {
            TextField("Enter your email", text: $email).textContentType(.emailAddress)
                .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                .modifier(AuthFieldStyle())
            Button("SEND RESET LINK") {
                Task { await send() }
            }.buttonStyle(AuthActionStyle()).padding(.top, 8)
                .disabled(busy || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Back to login", action: onBack).font(.system(size: 14)).disabled(busy)
            if busy { ProgressView().tint(.white) }
            AuthErrorLabel(message: errorMessage)
        }
        .alert("Reset Password", isPresented: $sent) {
            Button("OK", action: onBack)
        } message: { Text("If the account exists, a reset password link will be sent to your email.") }
    }
    @MainActor private func send() async {
        guard !busy else { return }
        busy = true; errorMessage = nil
        defer { busy = false }
        do {
            try await Auth.auth().sendPasswordReset(withEmail: email.trimmingCharacters(in: .whitespacesAndNewlines))
            sent = true
        } catch { errorMessage = error.localizedDescription }
    }
}
