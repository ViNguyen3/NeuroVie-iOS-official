import Foundation
import FirebaseAuth
import FirebaseFirestore

struct ReminderFailure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@MainActor
struct ReminderRepository {
    let uid: String
    private var collection: CollectionReference { Firestore.firestore().collection("reminders") }

    private func checkAccount() throws {
        try Task.checkCancellation()
        guard !uid.isEmpty, Auth.auth().currentUser?.uid == uid else {
            throw ReminderFailure(message: "Please sign in to access your reminders.")
        }
    }

    func loadRemindersForMonth(_ month: Reminder.Month) async throws -> (items: [Reminder], skipped: Int) {
        try checkAccount()
        let result = try await collection.whereField("userId", isEqualTo: uid)
            .whereField("year", isEqualTo: month.year)
            .whereField("month", isEqualTo: month.month).getDocuments(source: .server)
        try checkAccount()
        let items = result.documents.compactMap { Reminder(documentID: $0.documentID, data: $0.data(), uid: uid) }
        return (items.sorted(by: Reminder.ordered), result.documents.count - items.count)
    }

    func saveReminder(_ draft: Reminder, original: Reminder?) async throws -> Reminder {
        try checkAccount()
        guard draft.userId == uid, draft.isValid, !draft.id.isEmpty, !draft.id.contains("/"),
              original == nil || (original?.id == draft.id && original?.userId == uid) else {
            throw ReminderFailure(message: "Invalid reminder.")
        }
        var reminder = draft
        reminder.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reminder.title.isEmpty else { throw ReminderFailure(message: "Enter a reminder title.") }
        if let original {
            try await Self.write(uid: uid, original: original, replacement: reminder)
        } else {
            try await collection.document(reminder.id).setData(reminder.firestoreData)
        }
        try checkAccount()
        return reminder
    }

    func deleteReminder(_ reminder: Reminder) async throws {
        try checkAccount()
        guard reminder.userId == uid else { throw ReminderFailure(message: "Invalid reminder.") }
        try await Self.write(uid: uid, original: reminder, replacement: nil)
        try checkAccount()
    }

    // Android matches by date/time; iOS uses the actual document ID so reminders
    // sharing a time cannot accidentally overwrite or delete each other.
    private nonisolated static func write(uid: String, original: Reminder, replacement: Reminder?) async throws {
        guard !original.id.isEmpty, !original.id.contains("/") else { throw ReminderFailure(message: "Invalid reminder ID.") }
        let db = Firestore.firestore()
        let ref = db.collection("reminders").document(original.id)
        _ = try await db.runTransaction { transaction, errorPointer in
            do {
                guard Auth.auth().currentUser?.uid == uid else { throw CancellationError() }
                let snapshot = try transaction.getDocument(ref)
                guard let data = snapshot.data(),
                      let current = Reminder(documentID: original.id, data: data, uid: uid),
                      current == original else {
                    throw ReminderFailure(message: "This reminder changed or was removed on another device. Refresh and try again.")
                }
                if let replacement {
                    // Match Android's update: preserve timestamp, owner and other fields.
                    transaction.updateData(replacement.editableFields, forDocument: ref)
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
