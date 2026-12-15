import SwiftUI

struct NoteListFragment: View {
    let uid: String
    @State private var notes: [Note] = []
    @State private var loading = false
    @State private var deleting = false
    @State private var loaded = false
    @State private var error: String?
    @State private var editor: EditorSelection?
    @State private var pendingDelete: Note?
    @State private var confirmDelete = false

    private struct EditorSelection: Identifiable {
        let id = UUID()
        let note: Note?
    }
    private var repository: NoteRepository { NoteRepository(uid: uid) }
    private var busy: Bool { loading || deleting }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Notes").font(.title2.bold())
                Spacer()
                Button { Task { await reload() } } label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel("Refresh notes").disabled(busy)
                Button { editor = EditorSelection(note: nil) } label: { Image(systemName: "plus.circle.fill").font(.title2) }
                    .accessibilityLabel("Add note").disabled(busy || !loaded)
            }.padding()
            if let error {
                Text(error).font(.footnote).foregroundStyle(.red).padding(.horizontal).padding(.bottom, 8)
            }
            if busy { ProgressView().padding(8) }
            if notes.isEmpty && !busy && loaded {
                VStack(spacing: 8) {
                    Image(systemName: "note.text").font(.largeTitle).foregroundStyle(.secondary)
                    Text("No notes yet").font(.headline)
                    Text("Tap + to create a note.").font(.subheadline).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(notes) { note in
                    Button { editor = EditorSelection(note: note) } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(note.displayTitle).font(.headline).foregroundStyle(.primary)
                            Text(note.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(.plain).disabled(busy)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            pendingDelete = note; confirmDelete = true
                        } label: { Label("Delete", systemImage: "trash") }.disabled(busy)
                    }
                }.listStyle(.plain).refreshable { await reload() }
            }
        }
        .task(id: uid) { await reload() }
        .sheet(item: $editor) { selection in
            NavigationStack {
                NoteEditActivity(repository: repository, original: selection.note) { saved in
                    notes.removeAll { $0.id == saved.id }
                    notes.append(saved)
                    notes.sort { $0.timestamp > $1.timestamp }
                    error = nil
                }
            }
        }
        .alert("Delete note?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                if let note = pendingDelete { Task { await remove(note) } }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("This removes the note from your account, including on Android.")
        }
    }

    @MainActor private func reload() async {
        guard !busy else { return }
        loading = true; error = nil
        defer { loading = false }
        do { notes = try await repository.loadNotes(); loaded = true }
        catch is CancellationError {} catch { self.error = error.localizedDescription }
    }

    @MainActor private func remove(_ note: Note) async {
        guard !busy else { return }
        deleting = true; error = nil
        defer { deleting = false }
        do {
            try await repository.deleteNote(note)
            notes.removeAll { $0.id == note.id }
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
}
