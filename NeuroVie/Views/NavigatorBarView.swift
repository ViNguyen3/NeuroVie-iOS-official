import SwiftUI

// Port of navigator_bar.xml. SF Symbols temporarily stand in for the missing drawables.
struct NavigatorBarView: View {
    let onMenu: () -> Void
    let onNotes: () -> Void
    let onVoice: () -> Void
    let onCalendar: () -> Void
    let onChat: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            sideButton("Menu", icon: "line.3.horizontal", action: onMenu)
            sideButton("Notes", icon: "note.text", action: onNotes)
            Button(action: onVoice) {
                Image(systemName: "mic.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(.white)
                    .frame(width: 70, height: 70)
                    .background(.black, in: Circle())
            }.accessibilityLabel("Voice")
            sideButton("Calendar", icon: "calendar", action: onCalendar)
            // Android's alarmButton currently opens AvatarChatActivity.
            sideButton("Chat", icon: "bubble.left.and.bubble.right", action: onChat)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.black)
        .padding(.horizontal, 8)
        .frame(height: 80)
        .background(Color.white.ignoresSafeArea(edges: .bottom))
    }

    private func sideButton(_ label: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 24))
                .frame(maxWidth: .infinity, minHeight: 48)
        }.accessibilityLabel(label)
    }
}
