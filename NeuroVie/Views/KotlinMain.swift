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
    var settingsAppState: AppState? = nil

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
                    if let uid = senderUID, !isPreview {
                        NoteListFragment(uid: uid).id(uid)
                    } else {
                        Phase1Placeholder(title: "Notes", detail: "Sign in to access your notes.")
                    }
                case .calendar:
                    if let uid = senderUID, !isPreview {
                        ReminderCalendarView(uid: uid).id(uid)
                    } else {
                        Phase1Placeholder(title: "Calendar", detail: "Sign in to access your reminders.")
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            if voice.running || voice.status != "Ready" {
                VStack(spacing: 3) {
                    Text(voice.status).font(.caption).foregroundStyle(.secondary)
                    if !voice.partial.isEmpty { Text(voice.partial).font(.caption).lineLimit(2) }
                    if !voice.finalTranscript.isEmpty {
                        Text(voice.finalTranscript).font(.subheadline).lineLimit(3)
                    }

                }.frame(maxWidth: .infinity).padding(6)
            }
            if conversation.loopEnabled || conversation.busy || !conversation.replyText.isEmpty || !conversation.status.isEmpty {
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
                    if conversation.loopEnabled || conversation.busy {
                        Button("Stop conversation") { conversation.stopLoop() }.font(.caption)
                    }
                }.padding(6).frame(maxWidth: .infinity)
            }
            NavigatorBarView(
                onMenu: { destination = .menu },
                onNotes: { topContent = .notes },
                onVoice: {
                    guard !isPreview, senderUID != nil else { return }
                    topContent = .character
                    if conversation.loopEnabled || conversation.busy || voice.running {
                        conversation.stopLoop()
                        if voice.running { voice.stop() }
                        return
                    }
                    conversation.startLoop(voice: voice, arguments: arguments, senderUID: senderUID)
                },
                onCalendar: { topContent = .calendar },
                onChat: {
                    conversation.prepare()
                    if voice.running { voice.stop() }
                    destination = .chat
                }
            )
        }
        .sheet(item: $destination) { item in
            NavigationStack {
                switch item {
                case .menu:
                    VStack(spacing: 16) {
                        Text("Menu").font(.headline)
                        if let settingsAppState, let uid = senderUID, !isPreview {
                            NavigationLink("Settings") {
                                SettingsFragment(appState: settingsAppState, uid: uid)
                            }
                        }
                        if let onOpenBrowser {
                            Button("Open library") { destination = nil; onOpenBrowser() }
                        }
                        if let onSignOut {
                            Button("Sign out", role: .destructive) { destination = nil; onSignOut() }
                        }
                        #if DEBUG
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
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { destination = nil }.disabled(settingsAppState?.authBusy == true) } }
                case .chat:
                    AvatarChatActivity(arguments: arguments, senderUID: senderUID, close: { destination = nil })
                }
            }.interactiveDismissDisabled(settingsAppState?.authBusy == true)
        }
        .onDisappear { conversation.reset(); if voice.running { voice.stop() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { conversation.reset(); if voice.running { voice.stop() } }
        }
        .onChange(of: destination) { _, value in
            if value != nil { conversation.prepare(); if voice.running { voice.stop() } }
        }
        .onChange(of: topContent) { _, value in
            if value != .character { conversation.prepare(); if voice.running { voice.stop() } }
        }
        .onChange(of: senderUID) { _, _ in
            conversation.reset(); if voice.running { voice.stop() }
        }
        .onChange(of: arguments?.uid) { _, _ in
            conversation.reset(); if voice.running { voice.stop() }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { notification in
            if let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
               raw == AVAudioSession.InterruptionType.began.rawValue {
                if voice.running { voice.stop(message: "Audio interrupted") }
                else if conversation.loopEnabled || conversation.busy { conversation.stopLoop(message: "Audio interrupted") }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { notification in
            if let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
               raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                if voice.running { voice.stop(message: "Audio route disconnected") }
                else if conversation.loopEnabled || conversation.busy { conversation.stopLoop(message: "Audio route disconnected") }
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
