import SwiftUI

struct AuthPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        ZStack {
            NeuroVieColors.authBackground.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    Text(title).font(.system(size: 24, weight: .bold)).padding(.bottom, 16)
                    content
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 32)
                .padding(.top, 82)
                .padding(.bottom, 32)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }
}

struct AuthFieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(.horizontal, 16).frame(minHeight: 48)
            .foregroundStyle(.black).background(.white, in: RoundedRectangle(cornerRadius: 8))
            .environment(\.colorScheme, .light)
    }
}

struct AuthActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 15, weight: .medium))
            .foregroundStyle(NeuroVieColors.authAction)
            .padding(.horizontal, 32).padding(.vertical, 12)
            .background(.white, in: RoundedRectangle(cornerRadius: 6))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct AuthErrorLabel: View {
    let message: String?
    var body: some View {
        if let message { Text(message).font(.footnote).multilineTextAlignment(.center).foregroundStyle(.white) }
    }
}
