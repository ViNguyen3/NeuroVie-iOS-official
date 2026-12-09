import Foundation
// Preserve heterogeneous Kotlin Map<String, Any> fields; wire conversion in memory phase.
struct UserProfile {
    let userId: String
    let profileSummary: String
    let version: Int64
    let updatedAt: Int64
    var identity: [String: Any] = [:]
    var interests: [String] = []
    var goals: [String: Any] = [:]
    var habits: [String: Any] = [:]
    var relationships: [String: Any] = [:]
    var assistantPrefs: [String: Any] = [:]
}
