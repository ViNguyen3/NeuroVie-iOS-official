import SwiftUI

// Name deliberately preserved for Android-to-iOS traceability.
struct KotlinMain: View {
    let arguments: AvatarLaunchArguments?
    let senderUID: String?
    var isPreview = false
    var closePreview: (() -> Void)? = nil
    var onSignOut: (() -> Void)? = nil
    var onOpenBrowser: (() -> Void)? = nil

    private enum TopContent { case character, notes, calendar }
    private enum Destination: String, Identifiable {
        case menu, chat
        var id: String { rawValue }
    }

    @State private var topContent: TopContent = .character
    @State private var destination: Destination?
    @State private var showVoicePending = false

    var body: some View {
        VStack(spacing: 0) {
            if isPreview {
                Text("DEBUG UI PREVIEW — no authentication or avatar")
                    .font(.caption2).padding(6)
            }
            Group {
                switch topContent {
                case .character:
                    Phase1Placeholder(title: arguments?.name ?? "TopFragmentKotlin",
                                      detail: "Live2D rendering pending. Avatar metadata is separate from model files.")
                case .notes:
                    Phase1Placeholder(title: "NoteListFragment", detail: "Notes migration pending.")
                case .calendar:
                    Phase1Placeholder(title: "Calendar", detail: "Calendar migration pending.")
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            NavigatorBarView(
                onMenu: { destination = .menu },
                onNotes: { topContent = .notes },
                onVoice: { showVoicePending = true },
                onCalendar: { topContent = .calendar },
                onChat: { destination = .chat }
            )
        }
        .sheet(item: $destination) { item in
            NavigationStack {
                switch item {
                case .menu:
                    VStack(spacing: 16) {
                        Phase1Placeholder(title: "MenuDialogFragment", detail: "Original menu source not yet supplied.")
                        if let onOpenBrowser {
                            Button("Open library") { destination = nil; onOpenBrowser() }
                        }
                        if let onSignOut {
                            Button("Sign out", role: .destructive) { destination = nil; onSignOut() }
                        }
                        #if DEBUG
                        // Temporary test route, not a claim about the Android menu.
                        NavigationLink("Test three-page browser (debug)") { MainHostView() }
                        Button("Return to character (debug)") {
                            topContent = .character
                            destination = nil
                        }
                        if isPreview, let closePreview {
                            Button("Exit debug preview") {
                                destination = nil
                                closePreview()
                            }
                        }
                        #endif
                    }.padding()
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { destination = nil } } }
                case .chat:
                    Phase1Placeholder(title: "AvatarChatActivity", detail: "Text conversation migration pending.")
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { destination = nil } } }
                }
            }
        }
        .alert("Conversation mode not connected", isPresented: $showVoicePending) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("TestBottomFragment and the conversation controller have not been migrated yet.")
        }
    }
}

struct Phase1Placeholder: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.headline)
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }.padding().frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
