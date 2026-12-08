import Foundation

// Preserves Android's MainPagerAdapter positions exactly.
enum MainPagerAdapter {
    enum Page: Int, CaseIterable, Identifiable {
        case library = 0
        case avatars = 1
        case creators = 2
        var id: Int { rawValue }
    }
}
