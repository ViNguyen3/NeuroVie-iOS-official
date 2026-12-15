import Foundation

// Android Reminder.kt stores local wall-clock components, not an absolute due date.
struct Reminder: Identifiable, Equatable, Sendable {
    let id: String
    let userId: String
    var title: String
    var year: Int
    var month: Int
    var day: Int
    var hour: Int
    var minute: Int
    let timestamp: Int64?

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    struct Month: Hashable, Sendable {
        let year: Int
        let month: Int
        init(_ date: Date) {
            let c = Reminder.calendar.dateComponents([.year, .month], from: date)
            year = c.year ?? 1970; month = c.month ?? 1
        }
    }

    init(id: String = UUID().uuidString, userId: String, title: String, date: Date,
         timestamp: Int64? = Int64(Date().timeIntervalSince1970 * 1000)) {
        self.id = id; self.userId = userId; self.title = title; self.timestamp = timestamp
        let c = Self.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        year = c.year ?? 1970; month = c.month ?? 1; day = c.day ?? 1
        hour = c.hour ?? 0; minute = c.minute ?? 0
    }

    init?(documentID: String, data: [String: Any], uid: String) {
        guard !documentID.isEmpty, data["userId"] as? String == uid,
              let year = data["year"] as? Int, let month = data["month"] as? Int,
              let day = data["day"] as? Int, let hour = data["hour"] as? Int,
              let minute = data["minute"] as? Int else { return nil }
        self.id = documentID; userId = uid
        title = data["title"] as? String ?? "Assistant's reminder"
        self.year = year; self.month = month; self.day = day
        self.hour = hour; self.minute = minute
        timestamp = data["timestamp"] as? Int64
        guard isValid else { return nil }
    }

    var isValid: Bool {
        guard (1...9999).contains(year), (1...12).contains(month), (1...31).contains(day),
              (0...23).contains(hour), (0...59).contains(minute) else { return false }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) else { return false }
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return c.year == year && c.month == month && c.day == day
    }
    var editorDate: Date? {
        let calendar = Self.calendar
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) else { return nil }
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        guard c.year == year, c.month == month, c.day == day, c.hour == hour, c.minute == minute else { return nil }
        return date
    }
    var dayDate: Date? {
        Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
    }
    var displayTitle: String { title.isEmpty ? "Assistant's reminder" : title }
    var displayTime: String { String(format: "%02d:%02d", hour, minute) }
    var displayDate: String { "\(month)/\(day)/\(year)" }
    var editableFields: [String: Any] {
        ["title": title, "year": year, "month": month, "day": day, "hour": hour, "minute": minute]
    }
    var firestoreData: [String: Any] {
        var result = editableFields
        result["id"] = id; result["userId"] = userId
        if let timestamp { result["timestamp"] = timestamp }
        return result
    }
    static func ordered(_ a: Reminder, _ b: Reminder) -> Bool {
        let x = [a.year, a.month, a.day, a.hour, a.minute]
        let y = [b.year, b.month, b.day, b.hour, b.minute]
        return x == y ? a.id < b.id : x.lexicographicallyPrecedes(y)
    }
}
