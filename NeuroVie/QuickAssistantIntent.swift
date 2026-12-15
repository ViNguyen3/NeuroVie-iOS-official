import AppIntents
import Combine
import SwiftUI

// App target only. All system shortcut entry points use this one route.
@MainActor
final class QuickAssistantRoute: ObservableObject {
    static let shared = QuickAssistantRoute()
    @Published private(set) var isOpen = false
    private init() {}
    func open() { isOpen = true }
    func close() { isOpen = false }
}

struct OpenNeuroVieAssistantIntent: AppIntent {
    static let title: LocalizedStringResource = "Open NeuroVie Assistant"
    static let description = IntentDescription("Open your favorite character's quick assistant.")
    // Compatible with the existing iOS deployment target; foreground-only app intent.
    static var openAppWhenRun: Bool { true }
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { [.foreground(.immediate)] }
    @MainActor
    func perform() async throws -> some IntentResult {
        QuickAssistantRoute.shared.open()
        return .result()
    }
}

struct NeuroVieAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OpenNeuroVieAssistantIntent(),
                    phrases: ["Open \(.applicationName) assistant", "Talk to \(.applicationName)"],
                    shortTitle: "Quick Assistant", systemImageName: "waveform")
    }
}
