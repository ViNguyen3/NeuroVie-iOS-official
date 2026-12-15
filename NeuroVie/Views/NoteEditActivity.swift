import SwiftUI

// Native editor for the Android NoteEditActivity flow.
struct NoteEditActivity: View {
    let repository: NoteRepository
    let original: Note?
    let onSave: (Note) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Note
    @State private var saving = false
    @State private var error: String?
    @State private var confirmDiscard = false

    init(repository: NoteRepository, original: Note?, onSave: @escaping (Note) -> Void) {
        self.repository = repository; self.original = original; self.onSave = onSave
        _draft = State(initialValue: original ?? Note(userId: repository.uid))
    }

    private var changed: Bool {
        draft.title != (original?.title ?? "") || draft.content != (original?.content ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Title", text: $draft.title)
                .font(.title2.weight(.semibold)).textFieldStyle(.roundedBorder).disabled(saving)
            ZStack(alignment: .topLeading) {
                TextEditor(text: $draft.content).padding(4).disabled(saving)
                if draft.content.isEmpty {
                    Text("Write your note here...").foregroundStyle(.secondary)
                        .padding(.top, 12).padding(.leading, 10).allowsHitTesting(false)
                }
            }.overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.secondary.opacity(0.25)) }
            if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            Button(action: save) {
                HStack {
                    Spacer()
                    if saving { ProgressView() } else { Text("Save") }
                    Spacer()
                }
            }.buttonStyle(.borderedProminent)
                .disabled(saving || (draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && draft.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
        }
        .padding()
        .navigationTitle(original == nil ? "New Note" : "Edit Note")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { if changed { confirmDiscard = true } else { dismiss() } }.disabled(saving)
            }
        }
        .interactiveDismissDisabled(changed || saving)
        .alert("Discard changes?", isPresented: $confirmDiscard) {
            Button("Discard", role: .destructive) { dismiss() }
            Button("Keep Editing", role: .cancel) {}
        }
    }

    private func save() {
        guard !saving else { return }
        saving = true; error = nil
        let value = draft
        Task { @MainActor in
            defer { saving = false }
            do {
                let saved = try await repository.saveNote(value, original: original)
                onSave(saved)
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}
