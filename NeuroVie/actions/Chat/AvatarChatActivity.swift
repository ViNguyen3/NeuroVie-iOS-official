import SwiftUI
import PhotosUI
import UIKit

// SwiftUI equivalent of Android AvatarChatActivity. No microphone or voice playback in text chat.
@MainActor
struct AvatarChatActivity: View {
    let arguments: AvatarLaunchArguments?
    let senderUID: String?
    let close: () -> Void
    @StateObject private var model = ChatViewModel()
    @FocusState private var editing: Bool
    @State private var photo: PhotosPickerItem?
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
            composer

        }
        .navigationTitle("Chat").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { editing = false; model.close(); close() } } }
        .onChange(of: photo) { _, item in
            if let item { model.preparePhoto(item); photo = nil }
        }
        .onAppear { model.open(arguments: arguments, senderUID: senderUID) }
        .onDisappear { model.close() }
        .onChange(of: senderUID) { _, _ in model.open(arguments: arguments, senderUID: senderUID) }
        .onChange(of: arguments?.uid) { _, _ in model.open(arguments: arguments, senderUID: senderUID) }
    }
    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.preparingPhoto {
                ProgressView("Preparing photo…")
                Button("Cancel") { model.removePhoto() }.font(.caption)
            }
            if let attachment = model.attachment, let image = UIImage(data: attachment) {
                HStack(alignment: .top) {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: 100, maxHeight: 100)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    Text("Photo attachment only. The assistant cannot view images yet.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button { model.removePhoto() } label: { Image(systemName: "xmark.circle.fill") }
                        .accessibilityLabel("Remove photo").disabled(model.sending)
                }
                Button { editing = false; model.sendPhoto(arguments: arguments, senderUID: senderUID) } label: {
                    Label("Send photo", systemImage: "paperplane.fill").frame(maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).disabled(!model.ready || model.sending)
            } else {
                HStack(alignment: .bottom, spacing: 12) {
                    if ChatMediaRepository.uploadsEnabled {
                        PhotosPicker(selection: $photo, matching: .images) {
                            Image(systemName: "photo.on.rectangle").font(.title2).padding(4)
                        }.accessibilityLabel("Attach photo")
                            .disabled(!model.ready || model.sending || model.preparingPhoto)
                    }
                    TextField("Message \(avatarName)", text: $model.draft, axis: .vertical)
                        .lineLimit(1...5).textFieldStyle(.roundedBorder).focused($editing)
                        .disabled(!model.ready || model.sending || model.preparingPhoto)
                    Button { model.send(arguments: arguments, senderUID: senderUID) } label: {
                        Image(systemName: "paperplane.fill").font(.title2).padding(6)
                    }.accessibilityLabel("Send message")
                        .disabled(!model.ready || model.sending || model.preparingPhoto || model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }.padding(12)
    }
    private func bubble(_ message: ChatMessage) -> some View {
        let sent = message.role == "user"
        return HStack(alignment: .bottom) {
            if sent { Spacer(minLength: 44) }
            VStack(alignment: sent ? .trailing : .leading, spacing: 4) {
                if message.isText {
                    Text(message.content).textSelection(.enabled).padding(10)
                        .background(sent ? Color.accentColor.opacity(0.17) : Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                } else {
                    if let user = senderUID, let avatar = arguments?.uid, !message.imageStoragePath.isEmpty {
                        ChatPhotoBubble(uid: user, avatarID: avatar, path: message.imageStoragePath)
                    } else {
                        Label("Photo unavailable", systemImage: "photo").font(.caption)
                    }
                    if !message.content.isEmpty && message.content != "[Photo]" {
                        Text(message.content).textSelection(.enabled)
                    }
                }
                if message.timestamp > 0 {
                    Text(Date(timeIntervalSince1970: Double(message.timestamp) / 1000), style: .time)
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            if !sent { Spacer(minLength: 44) }
        }.frame(maxWidth: .infinity)
    }
}

// Load from the existing Storage object, not an arbitrary URL from message metadata.
@MainActor
private struct ChatPhotoBubble: View {
    let uid: String
    let avatarID: String
    let path: String
    @State private var image: UIImage?
    @State private var failed = false
    @State private var retry = 0
    @State private var expanded = false

    var body: some View {
        Group {
            if let image {
                Button { expanded = true } label: {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(maxWidth: 220, maxHeight: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain).accessibilityLabel("View attached photo")
            } else if failed {
                Button { retry += 1 } label: { Label("Photo unavailable · Retry", systemImage: "arrow.clockwise") }
                    .font(.caption)
            } else {
                ProgressView().frame(width: 130, height: 100)
            }
        }
        .task(id: "\(uid)|\(avatarID)|\(path)|\(retry)") {
            image = nil; failed = false
            do {
                let loaded = try await ChatMediaRepository(uid: uid, avatarID: avatarID).load(path: path)
                guard !Task.isCancelled else { return }
                image = loaded
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
            }
        }
        .sheet(isPresented: $expanded) {
            NavigationStack {
                Group {
                    if let image { Image(uiImage: image).resizable().scaledToFit().padding() }
                }.navigationTitle("Photo").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { expanded = false } } }
            }
        }
    }
}
