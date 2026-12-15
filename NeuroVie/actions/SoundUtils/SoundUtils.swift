import Foundation
import AVFoundation
import FirebaseAuth

// Phase 4C: buffered MP3 playback via the existing authenticated voice gateway.
// Streaming playback and lip-sync are later migration batches.
@MainActor
final class SoundUtils {
    private var player: AVAudioPlayer?
    private var generation = UUID()
    private var audioActive = false

    private struct VoiceRequest: Encodable {
        let requestId: String
        let avatarId: String
        let text: String
        var mode = "live_talk"
        let voicePreference: String
    }
    private struct GatewayError: Decodable { let error: String }
    private struct Failure: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    // The server measures JavaScript string length (UTF-16 units).
    static func speechText(_ text: String) -> String {
        var result = ""
        var count = 0
        for ch in text.trimmingCharacters(in: .whitespacesAndNewlines) {
            let n = String(ch).utf16.count
            if count + n > 220 { break }
            result.append(ch); count += n
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func speak(text: String, avatarID: String, uid: String, mode: String = "live_talk",
               onPlaying: (String) -> Void, onMouthLevel: (Float) -> Void) async throws {
        stop()
        let id = UUID(); generation = id
        defer { if generation == id { stop() } }
        let speech = Self.speechText(text)
        guard !speech.isEmpty else { throw Failure("No text to speak.") }
        guard let user = Auth.auth().currentUser, user.uid == uid else { throw Failure("Account changed.") }
        let token = try await user.getIDToken()
        try check(id, uid: uid)
        var preference = "auto"
        var audio = Data()
        var provider = "unknown"
        for attempt in 0..<2 {
            try check(id, uid: uid)
            let body = VoiceRequest(requestId: UUID().uuidString, avatarId: avatarID, text: speech, mode: mode, voicePreference: preference)
            var request = URLRequest(url: URL(string: "https://us-central1-messageapp-2c1d1.cloudfunctions.net/synthesizeVoice")!)
            request.httpMethod = "POST"
            request.timeoutInterval = 120
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("audio/mpeg", forHTTPHeaderField: "Accept")
            request.httpBody = try JSONEncoder().encode(body)
            #if DEBUG
            print("[NeuroVieTTS] Request: preference=\(preference), utf16Length=\(speech.utf16.count)")
            #endif
            let (data, response) = try await URLSession.shared.data(for: request)
            try check(id, uid: uid)
            guard let http = response as? HTTPURLResponse else { throw Failure("Invalid voice response.") }
            let code = http.statusCode
            #if DEBUG
            print("[NeuroVieTTS] HTTP \(code)")
            #endif
            if (200..<300).contains(code) {
                guard http.mimeType?.lowercased() == "audio/mpeg", !data.isEmpty else { throw Failure("Voice gateway did not return MP3 audio.") }
                audio = data
                provider = http.value(forHTTPHeaderField: "X-NeuroVie-Voice-Provider") ?? "unknown"
                break
            }
            let reason = (try? JSONDecoder().decode(GatewayError.self, from: data))?.error ?? "unknown"
            let exhausted = (code == 402 && reason == "premium_pass_required") || (code == 429 && reason == "character_pass_limit_reached")
            if attempt == 0 && exhausted {
                preference = "standard"
                #if DEBUG
                print("[NeuroVieTTS] Premium allowance exhausted; retrying standard voice")
                #endif
                continue
            }
            throw Failure("Voice gateway HTTP \(code): \(reason)")
        }
        guard !audio.isEmpty else { throw Failure("No audio returned.") }
        try check(id, uid: uid)
        #if DEBUG
        print("[NeuroVieTTS] MP3 received: \(audio.count) bytes; provider=\(provider)")
        #endif
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
        audioActive = true
        let p = try AVAudioPlayer(data: audio, fileTypeHint: AVFileType.mp3.rawValue)
        player = p
        p.isMeteringEnabled = true
        guard p.duration.isFinite, p.duration > 0, p.prepareToPlay(), p.play() else { throw Failure("Unable to play voice audio.") }
        onPlaying(provider)
        #if DEBUG
        print("[NeuroVieTTS] Playback started: \(p.duration)s")
        #endif
        // Keep the reply controller busy until playback completes. The microphone is off.
        var mouth: Float = 0
        var peak: Float = 0
        var samples = 0
        while p.isPlaying {
            try check(id, uid: uid)
            p.updateMeters()
            let db = p.averagePower(forChannel: 0)
            // Amplitude envelope, not phoneme recognition. Gate silence; boost speech.
            let target: Float = db.isFinite && db > -50
                ? min(1, Float(pow(10.0, Double(db) / 20.0)) * 3.5) : 0
            mouth += (target - mouth) * (target > mouth ? 0.8 : 0.5)
            onMouthLevel(mouth)
            peak = max(peak, mouth); samples += 1
            #if DEBUG
            if samples == 1 || samples % 20 == 0 {
                print("[NeuroVieLipSync] playback dB=\(db), mouthPeak=\(peak)")
                peak = 0
            }
            #endif
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        onMouthLevel(0)
        try check(id, uid: uid)
        #if DEBUG
        print("[NeuroVieTTS] Playback ended")
        #endif
    }

    func stop() {
        generation = UUID()
        player?.stop(); player = nil
        if audioActive { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        audioActive = false
    }
    private func check(_ id: UUID, uid: String) throws {
        try Task.checkCancellation()
        guard generation == id, Auth.auth().currentUser?.uid == uid else { throw CancellationError() }
    }
}
