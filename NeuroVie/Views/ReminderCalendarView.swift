import SwiftUI

// Equivalent to Android Calendar.kt. Avoid naming this type Calendar because
// Foundation.Calendar is used throughout the existing iOS application.
struct ReminderCalendarView: View {
    let uid: String
    @State private var selectedDate = Date()
    @State private var reminders: [Reminder] = []
    @State private var loadedMonth: Reminder.Month?
    @State private var requestID = UUID()
    @State private var loading = false
    @State private var deleting = false
    @State private var error: String?
    @State private var skipped = 0
    @State private var editor: EditorSelection?
    @State private var pendingDelete: Reminder?
    @State private var confirmDelete = false

    private struct EditorSelection: Identifiable {
        let id = UUID()
        let reminder: Reminder?
        let date: Date
    }
    private var repository: ReminderRepository { ReminderRepository(uid: uid) }
    private var month: Reminder.Month { Reminder.Month(selectedDate) }
    private var selectedDay: Int { Reminder.calendar.component(.day, from: selectedDate) }
    private var ready: Bool { loadedMonth == month && !loading && !deleting }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Calendar").font(.title2.bold())
                Spacer()
                Button { Task { await reload(month) } } label: { Image(systemName: "arrow.clockwise") }
                    .accessibilityLabel("Refresh reminders").disabled(loading || deleting)
                Button { editor = EditorSelection(reminder: nil, date: selectedDate) } label: {
                    Image(systemName: "plus.circle.fill").font(.title2)
                }.accessibilityLabel("Add reminder").disabled(!ready)
            }.padding()
            List {
                Section {
                    DatePicker("Select date", selection: $selectedDate, displayedComponents: .date)
                        .datePickerStyle(.graphical).labelsHidden().disabled(deleting)
                    Button("Today") { selectedDate = Date() }.disabled(deleting)
                }
                Section {
                    if loading || deleting { ProgressView() }
                    if let error { Text(error).font(.footnote).foregroundStyle(.red) }
                    if loadedMonth == month {
                        if skipped > 0 { Text("\(skipped) reminder(s) could not be displayed because their dates or fields are invalid.").font(.footnote).foregroundStyle(.secondary) }
                        if reminders.isEmpty && !loading {
                            Text("No reminders this month. Tap + to add one.").foregroundStyle(.secondary)
                        }
                        ForEach(reminders) { reminder in
                            Button {
                                editor = EditorSelection(reminder: reminder, date: selectedDate)
                            } label: {
                                HStack(alignment: .top) {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(reminder.displayTitle).font(.headline).foregroundStyle(.primary)
                                        Text("\(reminder.displayDate) · \(reminder.displayTime)").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if reminder.day == selectedDay {
                                        Image(systemName: "calendar.circle.fill").foregroundStyle(Color.accentColor)
                                            .accessibilityLabel("Selected day")
                                    }
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }.buttonStyle(.plain).disabled(!ready)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) { pendingDelete = reminder; confirmDelete = true } label: {
                                    Label("Delete", systemImage: "trash")
                                }.disabled(!ready)
                            }
                        }
                    }
                } header: {
                    Text("Reminders · \(selectedDate.formatted(.dateTime.month(.wide).year()))")
                } footer: {
                    Text("Showing the selected month's reminders. Alarms and notifications are not scheduled in this version.")
                }
            }.listStyle(.insetGrouped).refreshable { await reload(month) }
        }
        .environment(\.calendar, Reminder.calendar)
        .task(id: month) { await reload(month) }
        .sheet(item: $editor) { selection in
            NavigationStack {
                ReminderEditActivity(repository: repository, original: selection.reminder, selectedDate: selection.date) { saved in
                    reminders.removeAll { $0.id == saved.id }
                    if saved.year == month.year && saved.month == month.month {
                        reminders.append(saved); reminders.sort(by: Reminder.ordered)
                    }
                    if let date = saved.dayDate { selectedDate = date }
                    error = nil
                }
            }
        }
        .alert("Delete reminder?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                if let reminder = pendingDelete { Task { await remove(reminder) } }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("This removes the calendar entry from your NeuroVie account, including on Android.")
        }
    }

    @MainActor private func reload(_ target: Reminder.Month) async {
        guard target == month, !deleting, !Task.isCancelled else { return }
        let token = UUID(); requestID = token
        loading = true; error = nil
        if loadedMonth != target { reminders = []; loadedMonth = nil; skipped = 0 }
        defer { if requestID == token { loading = false } }
        do {
            let result = try await repository.loadRemindersForMonth(target)
            guard requestID == token, month == target, !Task.isCancelled else { return }
            reminders = result.items; skipped = result.skipped; loadedMonth = target
        } catch is CancellationError {} catch {
            if requestID == token, month == target, !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    @MainActor private func remove(_ reminder: Reminder) async {
        guard ready else { return }
        deleting = true; error = nil
        defer { deleting = false }
        do {
            try await repository.deleteReminder(reminder)
            reminders.removeAll { $0.id == reminder.id }
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
}
