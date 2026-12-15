import SwiftUI
import Combine
import AVFoundation
import FirebaseAuth

// Foreground quick assistant. Reuses the normal Live2D bridge in its background-free mode.
// Keep a portrait fallback if the saved favorite cannot be rendered locally.
@MainActor
struct QuickAssistantView: View {
    let uid: String
    let close: () -> Void
    @State private var profile: AvatarProfile?
    @State private var renderProfile: AvatarProfile?
    @State private var loading = true
    @State private var input = ""
    @State private var lastQuestion = ""
    @StateObject private var voice = RealtimeTranscriptionManager()
    @StateObject private var conversation = ConversationModeController()
    @Environment(\.scenePhase) private var scenePhase

    private var canSend: Bool {
        !loading && profile?.id != nil && !conversation.busy && !voice.running && scenePhase == .active
    }
    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Button(action: { stop(); close() }) { Label("Close", systemImage: "xmark") }
                Spacer()
                Text("Quick Assistant").font(.headline)
                Spacer()
            }
            ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 16) {
                    if loading { ProgressView("Loading favorite…") }
                    else {
                        if let rendered = renderProfile, let model = rendered.model {
                            Live2DPreviewView(modelName: model, localModelPath: rendered.localPath,
                                reaction: conversation.speechReaction,
                                speechMouthLevel: conversation.speechMouthLevel,
                                speechActive: conversation.speechActive,
                                transparentBackground: true)
                                .id(model + "|" + (rendered.localPath ?? ""))
                                .frame(maxWidth: .infinity)
                                .frame(height: 340)
                                .clipped()
                        } else {
                            AsyncImage(url: URL(string: profile?.profileImageUrl ?? "")) { phase in
                                if let image = phase.image { image.resizable().scaledToFit() }
                                else { Image(systemName: "person.crop.circle").resizable().scaledToFit().foregroundStyle(.secondary).padding(30) }
                            }
                            .frame(height: 210).frame(maxWidth: .infinity).clipped()
                            Text("Animated character unavailable locally.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Text(profile?.name ?? "Character").font(.title2.bold())
                    }
                    if !lastQuestion.isEmpty {
                        Text(lastQuestion).font(.subheadline).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    if !conversation.replyText.isEmpty {
                        Text(conversation.replyText).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }
                    if let card = conversation.toolCard {
                        AssistantToolCardView(card: card).id("assistant-tool-card")
                    }
                    if conversation.busy { ProgressView() }
                    if !conversation.status.isEmpty { Text(conversation.status).font(.caption).foregroundStyle(.secondary) }
                    if voice.running || voice.status != "Ready" { Text(voice.status).font(.caption).foregroundStyle(.secondary) }
                    if voice.running && !voice.partial.isEmpty { Text(voice.partial).font(.subheadline) }
                }.frame(maxWidth: .infinity)
            }.scrollDismissesKeyboard(.interactively)
            .onChange(of: conversation.toolCard != nil) { _, hasCard in
                if hasCard {
                    withAnimation { proxy.scrollTo("assistant-tool-card", anchor: .top) }
                }
            }
            }
            if voice.running || conversation.busy {
                Button("Stop") { stop() }.buttonStyle(.bordered)
            }
            HStack(spacing: 10) {
                TextField("Ask your assistant…", text: $input, axis: .vertical)
                    .lineLimit(1...3).textFieldStyle(.roundedBorder)
                Button { send(input); input = "" } label: { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                    .accessibilityLabel("Send message")
                    .disabled(!canSend || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button { listen() } label: { Image(systemName: "mic.circle.fill").font(.title2) }
                    .accessibilityLabel("Start microphone").disabled(!canSend)
            }
        }.padding()
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .task(id: uid) { await loadFavorite() }
        .onDisappear { stop() }
        .onChange(of: scenePhase) { _, phase in if phase == .background { stop(); close() } }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { note in
            if let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
               raw == AVAudioSession.InterruptionType.began.rawValue { stop() }
        }
    }
    private func loadFavorite() async {
        loading = true
        renderProfile = nil
        defer { loading = false }
        let local = loadAvatarProfile(userId: uid)
        var candidate: AvatarProfile? = local
        guard Auth.auth().currentUser?.uid == uid else { return }
        profile = local
        if let id = local.id, let remote = try? await FirebaseHelper.fetchAvatar(id: id) {
            guard !Task.isCancelled, Auth.auth().currentUser?.uid == uid else { return }
            var updated = local
            updated.name = remote.name ?? local.name
            updated.voiceId = remote.voiceId ?? local.voiceId
            updated.personalityPrompt = remote.personalityPrompt ?? local.personalityPrompt
            updated.profileImageUrl = remote.profileImageUrl ?? local.profileImageUrl
            profile = updated
            // Do not render a different model from a stale saved favorite.
            candidate = remote.model == local.model ? remote : nil
        }
        guard !Task.isCancelled, Auth.auth().currentUser?.uid == uid,
              let candidate, let model = candidate.model else { return }
        // Keep the already deferred incompatible avatar on the portrait path.
        guard model.caseInsensitiveCompare("Alexia") != .orderedSame,
              (candidate.name ?? "").caseInsensitiveCompare("Alexia") != .orderedSame else { return }
        // Reuse the Contact library's existing cache and bundle validation.
        // No new download on a shortcut invocation.
        renderProfile = ModelStorageManager.libraryProfile(candidate, uid: uid)
    }
    private func send(_ text: String) {
        guard canSend, let profile, Auth.auth().currentUser?.uid == uid else { return }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        lastQuestion = clean
        conversation.submitSingle(clean, arguments: profile.launchArguments, senderUID: uid)
    }
    private func listen() {
        guard canSend, Auth.auth().currentUser?.uid == uid else { return }
        voice.start(onFinal: { transcript in send(transcript) })
    }
    private func stop() {
        if voice.running { voice.stop() }
        conversation.cancel()
    }
}
