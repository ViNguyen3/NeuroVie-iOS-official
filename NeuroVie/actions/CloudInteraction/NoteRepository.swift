import Foundation
import FirebaseAuth
import FirebaseFirestore

struct NoteFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@MainActor
struct NoteRepository {
    let uid: String
    private var collection: CollectionReference { Firestore.firestore().collection("notes") }

    private func checkAccount() throws {
        try Task.checkCancellation()
        guard !uid.isEmpty, Auth.auth().currentUser?.uid == uid else {
            throw NoteFailure(message: "Please sign in to access your notes.")
        }
    }

    func loadNotes() async throws -> [Note] {
        try checkAccount()
        let result = try await collection.whereField("userId", isEqualTo: uid)
            .order(by: "timestamp", descending: true).getDocuments(source: .server)
        try checkAccount()
        return result.documents.compactMap { Note(documentID: $0.documentID, data: $0.data(), uid: uid) }
    }

    // Keep the document ID stable during a retry, and guard existing notes against
    // concurrent edits (including the Android assistant's autosave note).
    func saveNote(_ draft: Note, original: Note?) async throws -> Note {
        try checkAccount()
        guard draft.userId == uid, original == nil || original?.id == draft.id else {
            throw NoteFailure(message: "Invalid note.")
        }
        var note = draft
        note.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        note.timestamp = Note.now()
        note.userEmail = Auth.auth().currentUser?.email ?? ""
        if let original {
            try await Self.write(uid: uid, id: note.id, original: original, replacement: note)
        } else {
            // New UUID generated once by the editor; no read of a nonexistent
            // document is required; owner-based rules may deny such reads.
            guard !note.id.isEmpty, !note.id.contains("/") else { throw NoteFailure(message: "Invalid note ID.") }
            try await collection.document(note.id).setData(note.firestoreData)
        }
        try checkAccount()
        return note
    }

    func deleteNote(_ note: Note) async throws {
        try checkAccount()
        guard note.userId == uid else { throw NoteFailure(message: "Invalid note.") }
        try await Self.write(uid: uid, id: note.id, original: note, replacement: nil)
        try checkAccount()
    }

    private nonisolated static func write(uid: String, id: String, original: Note, replacement: Note?) async throws {
        guard !id.isEmpty, !id.contains("/") else { throw NoteFailure(message: "Invalid note ID.") }
        let db = Firestore.firestore()
        let ref = db.collection("notes").document(id)
        _ = try await db.runTransaction { transaction, errorPointer in
            do {
                guard Auth.auth().currentUser?.uid == uid else { throw CancellationError() }
                let snapshot = try transaction.getDocument(ref)
                guard let data = snapshot.data(),
                      let current = Note(documentID: id, data: data, uid: uid),
                      current.timestamp == original.timestamp,
                      current.title == original.title, current.content == original.content else {
                    throw NoteFailure(message: "This note changed or was removed on another device. Close the editor and refresh before trying again.")
                }
                if let replacement {
                    transaction.setData(replacement.firestoreData, forDocument: ref, merge: true)
                } else {
                    transaction.deleteDocument(ref)
                }
                return NSNumber(value: true)
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
    }
}
