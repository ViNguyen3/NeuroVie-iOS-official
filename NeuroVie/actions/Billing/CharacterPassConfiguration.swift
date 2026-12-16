import Foundation

/// Source-only rollout. Keep false until the Apple product, backend verifier,
/// account binding, lifecycle notifications and sandbox tests are complete.
enum CharacterPassConfiguration {
    static let enabled = false
    static let productID = "character_pass" // Proposed App Store product ID.
    static let avatarID = "0XZtWKfMhNFc65gvhKBE" // Existing Labu ID.
}

/// A future backend must issue and persist this UUID for the signed-in account.
/// Never use a random per-purchase UUID or a different user's account binding.
struct CharacterPassAccount: Equatable, Sendable {
    let uid: String
    let appAccountToken: UUID
}

/// Proposed internal adapter contract, not a deployed HTTP API.
struct CharacterPassSubmission: Sendable {
    let account: CharacterPassAccount
    let avatarID: String
    let productID: String
    let transactionID: String
    let originalTransactionID: String
    let signedTransaction: String
}

/// A successful response means the server has reconciled this transaction,
/// including expiration/revocation when applicable, not necessarily granted access.
struct CharacterPassAcknowledgement: Sendable {
    let uid: String
    let transactionID: String
    let reconciled: Bool

    func matches(_ submission: CharacterPassSubmission) -> Bool {
        reconciled && uid == submission.account.uid && transactionID == submission.transactionID
    }
}

enum CharacterPassError: LocalizedError {
    case disabled, accountChanged, productUnavailable, unexpectedProduct
    case unverifiedTransaction, accountMismatch, reconciliationIncomplete
    case unexpectedPurchaseResult

    var errorDescription: String? {
        switch self {
        case .disabled: return "Character Pass purchases are not available yet."
        case .accountChanged: return "The NeuroVie account changed. Please try again."
        case .productUnavailable: return "Character Pass is not available from the App Store."
        case .unexpectedProduct: return "The purchase does not match Character Pass."
        case .unverifiedTransaction: return "The App Store could not verify this transaction."
        case .accountMismatch: return "This transaction is not linked to the current NeuroVie account."
        case .reconciliationIncomplete: return "The purchase has not yet been reconciled by NeuroVie."
        case .unexpectedPurchaseResult: return "The App Store returned an unsupported purchase result."
        }
    }
}
