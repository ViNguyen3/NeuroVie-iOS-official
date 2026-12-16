#if canImport(StoreKit)
import Foundation
import StoreKit

/// Dormant StoreKit 2 foundation. No instance is created by the application.
/// The future adapter must authenticate requests and independently verify the
/// signed Apple transaction on the server, then reconcile the shared entitlement.
@available(iOS 15.0, *)
@MainActor
protocol CharacterPassVerifying {
    func reconcile(_ submission: CharacterPassSubmission) async throws -> CharacterPassAcknowledgement
}

@available(iOS 15.0, *)
@MainActor
final class CharacterPassBilling {
    enum PurchaseOutcome {
        case reconciled, pending, cancelled
    }

    private let currentAccount: @MainActor () -> CharacterPassAccount?
    private let verifier: any CharacterPassVerifying

    init(currentAccount: @escaping @MainActor () -> CharacterPassAccount?,
         verifier: any CharacterPassVerifying) {
        self.currentAccount = currentAccount
        self.verifier = verifier
    }

    private func requireAccount() throws -> CharacterPassAccount {
        guard CharacterPassConfiguration.enabled else { throw CharacterPassError.disabled }
        guard let account = currentAccount(), !account.uid.isEmpty else {
            throw CharacterPassError.accountChanged
        }
        return account
    }

    private func requireSameAccount(_ account: CharacterPassAccount) throws {
        guard try requireAccount() == account else { throw CharacterPassError.accountChanged }
    }

    func loadProduct() async throws -> Product {
        let account = try requireAccount()
        let products = try await Product.products(for: [CharacterPassConfiguration.productID])
        try requireSameAccount(account)
        guard let product = products.first(where: {
            $0.id == CharacterPassConfiguration.productID && $0.type == .autoRenewable
        }) else { throw CharacterPassError.productUnavailable }
        return product
    }

    /// Call only in response to an explicit user purchase action.
    func purchase() async throws -> PurchaseOutcome {
        let account = try requireAccount()
        let product = try await loadProduct()
        try requireSameAccount(account)
        let result = try await product.purchase(options: [.appAccountToken(account.appAccountToken)])
        switch result {
        case .success(let verification):
            try await reconcile(verification, account: account)
            return .reconciled
        case .pending: return .pending
        case .userCancelled: return .cancelled
        @unknown default: throw CharacterPassError.unexpectedPurchaseResult
        }
    }

    /// Explicit Restore Purchases action only. AppStore.sync may prompt for login.
    /// A zero count does not mean the shared backend entitlement should be revoked.
    func restorePurchases() async throws -> Int {
        let account = try requireAccount()
        try await AppStore.sync()
        try requireSameAccount(account)
        var count = 0
        for await result in Transaction.currentEntitlements {
            try requireSameAccount(account)
            guard case .verified(let tx) = result,
                  tx.productID == CharacterPassConfiguration.productID else { continue }
            try await reconcile(result, account: account)
            count += 1
        }
        return count
    }

    /// Future app-owned task: run once at launch/session establishment and cancel
    /// on logout. Errors must be surfaced to the app; never log signed transactions.
    /// Unfinished transactions are also recovered after process termination.
    func observeTransactions(onError: @MainActor (Error) -> Void) async {
        guard let account = try? requireAccount() else { return }
        for await result in Transaction.unfinished {
            if Task.isCancelled || currentAccount() != account { return }
            await processUpdate(result, account: account, onError: onError)
        }
        for await result in Transaction.updates {
            if Task.isCancelled || currentAccount() != account { return }
            await processUpdate(result, account: account, onError: onError)
        }
    }

    private func processUpdate(_ result: VerificationResult<Transaction>,
                               account: CharacterPassAccount,
                               onError: @MainActor (Error) -> Void) async {
        switch result {
        case .verified(let tx):
            guard tx.productID == CharacterPassConfiguration.productID else { return }
            do { try await reconcile(result, account: account) }
            catch { onError(error) }
        case .unverified: onError(CharacterPassError.unverifiedTransaction)
        }
    }

    private func reconcile(_ result: VerificationResult<Transaction>,
                           account: CharacterPassAccount) async throws {
        try requireSameAccount(account)
        guard case .verified(let tx) = result else { throw CharacterPassError.unverifiedTransaction }
        guard tx.productID == CharacterPassConfiguration.productID else {
            throw CharacterPassError.unexpectedProduct
        }
        // Deliberately do not attach an unmatched or unbound receipt to an account.
        // A legacy/account-transfer flow would need separate backend design.
        guard tx.appAccountToken == account.appAccountToken else {
            throw CharacterPassError.accountMismatch
        }
        let submission = CharacterPassSubmission(
            account: account, avatarID: CharacterPassConfiguration.avatarID,
            productID: tx.productID, transactionID: String(tx.id),
            originalTransactionID: String(tx.originalID), signedTransaction: result.jwsRepresentation)
        let acknowledgement = try await verifier.reconcile(submission)
        try requireSameAccount(account)
        guard acknowledgement.matches(submission) else {
            throw CharacterPassError.reconciliationIncomplete
        }
        // Only finish after the backend confirms reconciliation. Never grant or
        // reset premium voice allowance from StoreKit state on the client.
        await tx.finish()
    }
}
#endif
