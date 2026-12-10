import Foundation
import FirebaseAuth
@preconcurrency import FirebaseFirestore

// Same cloud schema as Android RemoteStore, MemoryRecorder, UserProfileStore.
@MainActor
final class MemorySessionCache {
    static let shared = MemorySessionCache()
    struct Context {
        let history: [AssistantReplyRequest.Turn]
        let profileSummary: String
    }
    private struct Key: Hashable { let uid: String; let avatar: String }
    private var activeUID: String?
    private var cached: [Key: [AssistantReplyRequest.Turn]] = [:]
    private var summaries: [String: String] = [:]
    private var writes: [Key: Task<Void, Never>] = [:]
    private var summaryJobs: [String: Task<Void, Never>] = [:]
    private var epoch = UUID()
    private var authHandle: AuthStateDidChangeListenerHandle?
    private init() {
        authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            let uid = user?.uid
            Task { @MainActor [weak self] in
                guard Auth.auth().currentUser?.uid == uid else { return }
                self?.switchAccount(uid)
            }
        }
    }
    private func switchAccount(_ uid: String?) {
        guard activeUID != uid else { return }
        epoch = UUID(); activeUID = uid
        for task in writes.values { task.cancel() }
        for task in summaryJobs.values { task.cancel() }
        writes.removeAll(); summaryJobs.removeAll(); cached.removeAll(); summaries.removeAll()
    }
    private func check(_ uid: String, _ avatar: String) throws {
        try Task.checkCancellation()
        guard Auth.auth().currentUser?.uid == uid, !uid.isEmpty, !avatar.isEmpty,
              !uid.contains("/"), !avatar.contains("/") else { throw CancellationError() }
    }
    private func reference(_ key: Key) -> DocumentReference {
        Firestore.firestore().collection("avatarContexts").document("\(key.uid)_\(key.avatar)")
    }
    private func profile(_ uid: String) -> DocumentReference {
        Firestore.firestore().collection("userProfiles").document(uid)
    }
    func load(uid: String, avatar: String, fallback: [AssistantReplyRequest.Turn]) async throws -> Context {
        try check(uid, avatar); switchAccount(uid)
        let key = Key(uid: uid, avatar: avatar), currentEpoch = epoch
        // The preceding completed exchange is normally persisted during voice playback.
        if let pending = writes[key] { await pending.value }
        try check(uid, avatar); guard epoch == currentEpoch else { throw CancellationError() }
        var history = cached[key] ?? Array(fallback.suffix(12))
        do {
            let snap = try await reference(key).getDocument(source: .server)
            try check(uid, avatar); guard epoch == currentEpoch else { throw CancellationError() }
            if snap.exists {
                let turns = MemoryWire.turns(snap.data() ?? [:])
                history = turns.suffix(12).map { .init(role: $0["role"] as? String ?? "user", content: $0["text"] as? String ?? "") }
            } else {
                // Preserve Phase 4 text history as request-only fallback; never import it into cloud blindly.
                history = cached[key] ?? Array(fallback.suffix(12))
            }
            cached[key] = history
            #if DEBUG
            print("[NeuroVieMemory] Avatar context loaded; turns=\(history.count), exists=\(snap.exists)")
            #endif
        } catch {
            try check(uid, avatar); guard epoch == currentEpoch else { throw CancellationError() }
            #if DEBUG
            print("[NeuroVieMemory] Context read failed; using session history")
            #endif
        }
        var summary = summaries[uid] ?? "No user profile available."
        do {
            let snap = try await profile(uid).getDocument(source: .server)
            try check(uid, avatar); guard epoch == currentEpoch else { throw CancellationError() }
            let value = (snap.data()?["profileSummary"] as? String ?? "").replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            summary = value.isEmpty ? "No user profile available." : value
            summaries[uid] = summary
            #if DEBUG
            print("[NeuroVieMemory] Profile loaded; exists=\(snap.exists), summaryLength=\(value.count)")
            #endif
        } catch {
            try check(uid, avatar); guard epoch == currentEpoch else { throw CancellationError() }
            #if DEBUG
            print("[NeuroVieMemory] Profile read failed; using session fallback")
            #endif
        }
        return Context(history: history, profileSummary: summary)
    }
    func recordExchange(uid: String, avatar: String, user: String, assistant: String) {
        guard (try? check(uid, avatar)) != nil, !user.isEmpty, !assistant.isEmpty else { return }
        switchAccount(uid)
        let key = Key(uid: uid, avatar: avatar), currentEpoch = epoch
        let time = Int64(Date().timeIntervalSince1970 * 1000)
        let pair: [AssistantReplyRequest.Turn] = [.init(role: "user", content: user), .init(role: "assistant", content: assistant)]
        cached[key] = Array(((cached[key] ?? []) + pair).suffix(12))
        let previous = writes[key]
        let ref = reference(key)
        writes[key] = Task { [weak self] in
            if let previous { await previous.value }
            guard let self, self.epoch == currentEpoch else { return }
            do {
                try self.check(uid, avatar)
                let snapshot = try await MemoryWire.append(ref: ref, uid: uid, user: user, assistant: assistant, time: time)
                try self.check(uid, avatar); guard self.epoch == currentEpoch else { return }
                #if DEBUG
                print("[NeuroVieMemory] Exchange saved; turns=\(min(snapshot.count, 12))")
                #endif
                if snapshot.count > 12 {
                    self.scheduleSummary(uid: uid, avatar: avatar, lines: snapshot.lines, epoch: currentEpoch)
                }
            } catch {
                #if DEBUG
                print("[NeuroVieMemory] Exchange save failed or cancelled; cloud persistence not confirmed")
                #endif
            }
            // Retain only the most recent task per key; completed tasks are cheap and bound by avatar count.
        }
    }
    private func scheduleSummary(uid: String, avatar: String, lines: [String], epoch currentEpoch: UUID) {
        guard summaryJobs[uid] == nil, !lines.isEmpty else { return }
        summaryJobs[uid] = Task { [weak self] in
            guard let self else { return }
            defer { if self.epoch == currentEpoch { self.summaryJobs[uid] = nil } }
            do {
                try self.check(uid, avatar)
                let updated = try await SummaryUpdater.update(uid: uid, lines: lines, ref: self.profile(uid))
                try self.check(uid, avatar); guard self.epoch == currentEpoch else { return }
                if let updated { self.summaries[uid] = updated }
                #if DEBUG
                print("[NeuroVieMemory] Profile update \(updated == nil ? "skipped (conflict or invalid result)" : "saved")")
                #endif
            } catch {
                #if DEBUG
                print("[NeuroVieMemory] Profile update failed or cancelled")
                #endif
            }
        }
    }
}

// Transaction closures run on Firestore's queue, never access main-actor state.
enum MemoryWire {
    nonisolated static func turns(_ data: [String: Any]) -> [[String: Any]] {
        (data["lastTurns"] as? [[String: Any]] ?? []).compactMap { item in
            guard let raw = item["role"] as? String, let text = item["text"] as? String,
                  !text.isEmpty else { return nil }
            let role = raw.lowercased() == "ai" ? "assistant" : raw.lowercased()
            guard role == "user" || role == "assistant" else { return nil }
            return ["role": role, "text": text, "ts": (item["ts"] as? NSNumber)?.int64Value ?? 0]
        }
    }
    nonisolated static func append(ref: DocumentReference, uid: String, user: String, assistant: String, time: Int64) async throws -> (count: Int, lines: [String]) {
        let result = try await Firestore.firestore().runTransaction { transaction, errorPointer in
            do {
                guard Auth.auth().currentUser?.uid == uid else { throw CancellationError() }
                let old = try transaction.getDocument(ref).data() ?? [:]
                var all = Array(turns(old).suffix(12))
                all.append(["role": "user", "text": user, "ts": time])
                all.append(["role": "assistant", "text": assistant, "ts": time])
                let version = (old["version"] as? NSNumber)?.int64Value ?? 0
                let updated = max(time, (old["updatedAt"] as? NSNumber)?.int64Value ?? 0)
                transaction.setData(["summary": old["summary"] as? String ?? "",
                    "lastTurns": Array(all.suffix(12)), "updatedAt": updated, "version": version + 1], forDocument: ref, merge: true)
                return all
            } catch { errorPointer?.pointee = error as NSError; return nil }
        }
        guard let all = result as? [[String: Any]] else { throw NSError(domain: "NeuroVieMemory", code: 1) }
        return (all.count, all.filter { ($0["role"] as? String) == "user" }.compactMap { $0["text"] as? String })
    }
}
