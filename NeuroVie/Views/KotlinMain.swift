import SwiftUI
import AVFoundation
import Combine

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
    @StateObject private var voice = RealtimeTranscriptionManager()
    @StateObject private var conversation = ConversationModeController()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            if isPreview {
                Text("DEBUG UI PREVIEW — no authentication or avatar")
                    .font(.caption2).padding(6)
            }
            Group {
                switch topContent {
                case .character:
                    TopFragmentKotlin(arguments: arguments,
                        speechMouthLevel: conversation.speechMouthLevel,
                        speechActive: conversation.speechActive,
                        speechReaction: conversation.speechReaction)
                case .notes:
                    Phase1Placeholder(title: "NoteListFragment", detail: "Notes migration pending.")
                case .calendar:
                    Phase1Placeholder(title: "Calendar", detail: "Calendar migration pending.")
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            if voice.running || voice.status != "Ready" {
                VStack(spacing: 3) {
                    Text(voice.status).font(.caption).foregroundStyle(.secondary)
                    if !voice.partial.isEmpty { Text(voice.partial).font(.caption).lineLimit(2) }
                    if !voice.finalTranscript.isEmpty {
                        Text(voice.finalTranscript).font(.subheadline).lineLimit(3)
                    }
                    if voice.running { Button("Stop listening") { voice.stop() }.font(.caption) }
                }.frame(maxWidth: .infinity).padding(6)
            }
            if conversation.busy || !conversation.replyText.isEmpty || !conversation.status.isEmpty {
                VStack(spacing: 4) {
                    if conversation.busy { ProgressView().controlSize(.small) }
                    Text(conversation.status).font(.caption).foregroundStyle(.secondary)
                    if !conversation.replyText.isEmpty {
                        Text(conversation.avatarName).font(.caption).fontWeight(.semibold)
                        ScrollView {
                            Text(conversation.replyText).font(.subheadline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }.frame(maxHeight: 110)
                    }
                    if conversation.busy {
                        Button("Stop reply / voice") { conversation.cancel() }.font(.caption)
                    }
                }.padding(6).frame(maxWidth: .infinity)
            }
            NavigatorBarView(
                onMenu: { destination = .menu },
                onNotes: { topContent = .notes },
                onVoice: {
                    guard !isPreview, senderUID != nil else { return }
                    topContent = .character
                    if conversation.busy { conversation.cancel(); return }
                    if voice.running { voice.stop(); return }
                    conversation.prepare()
                    voice.start { [conversation, arguments, senderUID] transcript in
                        conversation.submit(transcript, arguments: arguments, senderUID: senderUID)
                    }
                },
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
        .onDisappear { if voice.running { voice.stop() }; conversation.reset() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { if voice.running { voice.stop() }; conversation.reset() }
        }
        .onChange(of: destination) { _, value in
            if value != nil { if voice.running { voice.stop() }; conversation.prepare() }
        }
        .onChange(of: topContent) { _, value in
            if value != .character { if voice.running { voice.stop() }; conversation.prepare() }
        }
        .onChange(of: senderUID) { _, _ in
            if voice.running { voice.stop() }; conversation.reset()
        }
        .onChange(of: arguments?.uid) { _, _ in
            if voice.running { voice.stop() }; conversation.reset()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { notification in
            if let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
               raw == AVAudioSession.InterruptionType.began.rawValue {
                if voice.running { voice.stop(message: "Audio interrupted") }
                if conversation.busy { conversation.cancel() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { notification in
            if let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
               raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                if voice.running { voice.stop(message: "Audio route disconnected") }
                if conversation.busy { conversation.cancel() }
            }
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
