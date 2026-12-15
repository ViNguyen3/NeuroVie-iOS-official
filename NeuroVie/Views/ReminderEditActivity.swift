import SwiftUI

struct ReminderEditActivity: View {
    let repository: ReminderRepository
    let original: Reminder?
    let onSave: (Reminder) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var date: Date
    @State private var saving = false
    @State private var error: String?
    @State private var confirmDiscard = false
    @State private var draftID: String
    private let initialDate: Date
    private let initialTitle: String
    @State private var initialTimestamp: Int64?

    init(repository: ReminderRepository, original: Reminder?, selectedDate: Date, onSave: @escaping (Reminder) -> Void) {
        self.repository = repository; self.original = original; self.onSave = onSave
        let start = original?.editorDate ?? original?.dayDate ?? Reminder.calendar.date(bySettingHour: 9, minute: 0, second: 0, of: selectedDate) ?? selectedDate
        initialDate = start; initialTitle = original?.title ?? ""
        _initialTimestamp = State(initialValue: original == nil ? Int64(Date().timeIntervalSince1970 * 1000) : original?.timestamp)
        _draftID = State(initialValue: original?.id ?? UUID().uuidString)
        _title = State(initialValue: initialTitle); _date = State(initialValue: start)
    }
    private var changed: Bool { title != initialTitle || date != initialDate }

    var body: some View {
        Form {
            Section("Reminder") {
                TextField("Title", text: $title).disabled(saving)
                DatePicker("Date", selection: $date, displayedComponents: .date).disabled(saving)
                DatePicker("Time", selection: $date, displayedComponents: .hourAndMinute).disabled(saving)
            }
            if let original, original.editorDate == nil {
                Text("The stored time (\(original.displayDate) at \(original.displayTime)) is not available in the current time zone. Choose a valid time before saving.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                Text("This saves a calendar entry to your NeuroVie account. It does not schedule an alarm or notification yet.")
                    .font(.footnote).foregroundStyle(.secondary)
                if let error { Text(error).font(.footnote).foregroundStyle(.red) }
                Button(action: save) {
                    if saving { ProgressView() } else { Text("Save Reminder") }
                }.disabled(saving || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (original != nil && original?.editorDate == nil && date == initialDate))
            }
        }
        .environment(\.calendar, Reminder.calendar)
        .navigationTitle(original == nil ? "New Reminder" : "Edit Reminder")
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
        let draft = Reminder(id: draftID, userId: repository.uid, title: title, date: date, timestamp: initialTimestamp)
        Task { @MainActor in
            defer { saving = false }
            do {
                let saved = try await repository.saveReminder(draft, original: original)
                onSave(saved); dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}
