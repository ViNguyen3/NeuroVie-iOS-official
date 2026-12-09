import SwiftUI

// Keep one renderer alive during debug switches; the existing bridge handles model changes.
struct TopFragmentKotlin: View {
    let arguments: AvatarLaunchArguments?
    var speechMouthLevel: Float = 0
    var speechActive: Bool = false
    var speechReaction: Live2DReaction? = nil
    @State private var rendered: RenderedModel?
    @State private var busy = false
    @State private var status = ""
    @State private var requestedModel = ""
    @State private var showTest = false
    @State private var testTask: Task<Void, Never>?
    @State private var generation = UUID()
    @State private var reaction: Live2DReaction?
    @State private var reactionMode: Live2DReaction.Mode = .automatic

    private struct RenderedModel {
        let name: String
        let localPath: String?
    }

    private var selectionKey: String {
        "\(arguments?.uid ?? "")|\(arguments?.model ?? "")|\(arguments?.assetModel ?? false)"
    }

    private func bundled(_ name: String) -> RenderedModel? {
        guard !name.isEmpty, !name.contains("/"), name != ".", name != "..",
              let root = Bundle.main.resourceURL else { return nil }
        let json = root.appendingPathComponent("Res/Resources/\(name)/\(name).model3.json")
        return FileManager.default.fileExists(atPath: json.path) ? RenderedModel(name: name, localPath: nil) : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            if let rendered {
                Live2DPreviewView(modelName: rendered.name, localModelPath: rendered.localPath, reaction: reaction,
                    speechMouthLevel: rendered.name == arguments?.model ? speechMouthLevel : 0,
                    speechActive: rendered.name == arguments?.model && speechActive)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 8) {
                    Text(arguments?.name ?? "Character").font(.headline)
                    Text(status.isEmpty ? "Loading model…" : status).multilineTextAlignment(.center)
                }.padding().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if busy { ProgressView().padding(4) }
            if rendered != nil && !status.isEmpty {
                Text(status).font(.caption).padding(4)
            }
            #if DEBUG
            Button("Test Firebase avatar") { showTest.toggle() }.font(.caption).padding(5).disabled(busy)
            if showTest {
                VStack(spacing: 6) {
                    TextField("Exact Firestore model field", text: $requestedModel)
                        .textFieldStyle(.roundedBorder).autocorrectionDisabled().textInputAutocapitalization(.never)
                    HStack {
                        Button("Download & render") { startDebugDownload() }
                            .disabled(busy || requestedModel.isEmpty)
                        Button("Labu") { rendered = bundled("beta"); status = "" }
                            .disabled(busy)
                        Button("Haru") { rendered = bundled("Haru"); status = "" }
                            .disabled(busy)
                    }.font(.caption)
                    if rendered != nil {
                        Picker("Reaction mode", selection: $reactionMode) {
                            Text("50/50").tag(Live2DReaction.Mode.automatic)
                            Text("Motion").tag(Live2DReaction.Mode.motion)
                            Text("Expression").tag(Live2DReaction.Mode.expression)
                        }.pickerStyle(.segmented)
                        HStack {
                            ForEach(Live2DReaction.Group.allCases, id: \.self) { group in
                                Button(group.rawValue) {
                                    reaction = Live2DReaction(group: group, mode: reactionMode)
                                }.disabled(busy)
                            }
                        }.font(.caption)
                    }
                }.padding(8)
            }
            #endif
        }
        .onChange(of: speechReaction?.id) { _, _ in
            if let speechReaction, rendered?.name == arguments?.model { reaction = speechReaction }
        }
        .task(id: selectionKey) { await loadSelection() }
        .onDisappear { testTask?.cancel(); generation = UUID(); busy = false }
    }

    @MainActor private func loadSelection() async {
        testTask?.cancel()
        let token = UUID(); generation = token
        busy = false; status = ""
        guard let args = arguments, let name = args.model else { rendered = nil; status = "No selected model."; return }
        if args.assetModel {
            rendered = bundled(name)
            if rendered == nil { status = "Bundled model not found: \(name)" }
            return
        }
        if rendered?.name != name { rendered = nil }
        busy = true
        defer { if generation == token { busy = false } }
        do {
            let profile: AvatarProfile
            if let id = args.uid, let remote = try await FirebaseHelper.fetchAvatar(id: id) { profile = remote }
            else { profile = try await ModelStorageManager.fetchProfile(model: name) }
            guard profile.model == name else { throw ModelStorageManager.Failure("Avatar metadata does not match the selected model.") }
            let folder = try await ModelStorageManager.downloadModelFiles(avatar: profile) { n, total in
                if generation == token { status = "Downloading \(n)/\(total)" }
            }
            try Task.checkCancellation()
            guard generation == token else { return }
            rendered = RenderedModel(name: name, localPath: folder.path); status = ""
        } catch {
            guard generation == token, !Task.isCancelled else { return }
            status = error.localizedDescription
        }
    }

    #if DEBUG
    @MainActor private func startDebugDownload() {
        let name = requestedModel
        let token = UUID(); generation = token
        busy = true; status = "Looking up \(name)…"
        testTask = Task { @MainActor in
            defer { if generation == token { busy = false } }
            do {
                let profile = try await ModelStorageManager.fetchProfile(model: name)
                let folder = try await ModelStorageManager.downloadModelFiles(avatar: profile) { n, total in
                    if generation == token { status = "Downloading \(n)/\(total)" }
                }
                try Task.checkCancellation()
                guard generation == token else { return }
                rendered = RenderedModel(name: name, localPath: folder.path)
                status = "Test model: \(name)"; showTest = false
            } catch {
                guard generation == token, !Task.isCancelled else { return }
                status = error.localizedDescription
            }
        }
    }
    #endif
}
