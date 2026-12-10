import SwiftUI

// SwiftUI equivalent of Android AvatarChatActivity. No microphone or voice playback in text chat.
struct AvatarChatActivity: View {
    let arguments: AvatarLaunchArguments?
    let senderUID: String?
    let close: () -> Void
    @StateObject private var model = ChatViewModel()
    @FocusState private var editing: Bool
    private var avatarName: String { arguments?.name ?? "Character" }
    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 2) {
                Text(avatarName).font(.headline)
                Text(model.sending ? model.stage : "Just bing chilling with you")
                    .font(.caption).foregroundStyle(.secondary)
            }.padding(8).frame(maxWidth: .infinity)
            Divider()
            if model.loading {
                ProgressView("Loading chat…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 12) {
                            if model.messages.isEmpty && model.ready {
                                Text("Start a conversation with \(avatarName).").font(.subheadline)
                                    .foregroundStyle(.secondary).padding()
                            }
                            if model.messages.count >= 100 {
                                Text("Showing recent messages").font(.caption).foregroundStyle(.secondary)
                            }
                            ForEach(model.messages) { message in bubble(message) }
                            if model.sending {
                                HStack { ProgressView().controlSize(.small); Text(model.stage).font(.caption); Spacer() }
                            }
                            Color.clear.frame(height: 1).id("chat-bottom")
                        }.padding(12)
                    }
                    .defaultScrollAnchor(.bottom)
                    .onChange(of: model.messages.count) { _, _ in proxy.scrollTo("chat-bottom", anchor: .bottom) }
                    .onChange(of: model.sending) { _, _ in proxy.scrollTo("chat-bottom", anchor: .bottom) }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            if !model.error.isEmpty {
                Text(model.error).font(.caption).foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
            Divider()
            HStack(alignment: .bottom, spacing: 12) {
                TextField("Message \(avatarName)", text: $model.draft, axis: .vertical)
                    .lineLimit(1...5).textFieldStyle(.roundedBorder).focused($editing)
                    .disabled(!model.ready || model.sending)
                Button {
                    model.send(arguments: arguments, senderUID: senderUID)
                } label: {
                    Image(systemName: "paperplane.fill").font(.title2).padding(6)
                }.accessibilityLabel("Send message")
                    .disabled(!model.ready || model.sending || model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding(12)
        }
        .navigationTitle("Chat").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { editing = false; model.close(); close() } } }
        .onAppear { model.open(arguments: arguments, senderUID: senderUID) }
        .onDisappear { model.close() }
        .onChange(of: senderUID) { _, _ in model.open(arguments: arguments, senderUID: senderUID) }
        .onChange(of: arguments?.uid) { _, _ in model.open(arguments: arguments, senderUID: senderUID) }
    }
    private func bubble(_ message: ChatMessage) -> some View {
        let sent = message.role == "user"
        return HStack(alignment: .bottom) {
            if sent { Spacer(minLength: 44) }
            VStack(alignment: sent ? .trailing : .leading, spacing: 4) {
                Text(message.content.isEmpty && !message.isText ? "[Attachment — preview unavailable]" : message.content)
                    .textSelection(.enabled)
                    .padding(10)
                    .background(sent ? Color.accentColor.opacity(0.17) : Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                if message.timestamp > 0 {
                    Text(Date(timeIntervalSince1970: Double(message.timestamp) / 1000), style: .time)
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            if !sent { Spacer(minLength: 44) }
        }.frame(maxWidth: .infinity)
    }
}
