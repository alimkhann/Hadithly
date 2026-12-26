import ClerkKit
import Foundation
import Observation
import RevenueCat

@MainActor
@Observable
final class PurchaseManager {
    enum Outcome { case idle, cancelled, pending, failed, syncing, confirmed, restoreEmpty }
    struct RedemptionTicket: Equatable {
        let ownerID: String
        let revision: Int
        let id: UUID
    }
    enum RedemptionResult {
        case verified(productID: String)
        case dismissed, cancelled, failed
    }
    private(set) var outcome: Outcome = .idle
    var analytics: UsageStatistics?
    private(set) var packages: [Package] = []
    private(set) var isConfigured = false
    private(set) var isLoading = false
    private(set) var isPurchasing = false
    private(set) var errorMessage: String?
    var verifyBackendAccess: ((String) async throws -> Bool)?
    private var verificationRevision = 0
    private var gate = PurchaseAccountGate()
    private var confirmedPro = false
    private var redemptionTicket: RedemptionTicket?
    private let operations = PurchaseOperationQueue()
    private let pendingStore: PendingPurchaseStore

    var operationRevision: Int { gate.revision }
    var hasProEntitlement: Bool { confirmedPro && gate.accepts(gate.revision, currentAccountID: Clerk.shared.user?.id) }

    init(apiKey: String, pendingStore: PendingPurchaseStore = PendingPurchaseStore()) {
        self.pendingStore = pendingStore
        guard !pendingStore.unreadable else { errorMessage = "Purchase state could not be read. Contact support; reading remains available."; return }
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.localizedCaseInsensitiveContains("placeholder"),
              !trimmed.localizedCaseInsensitiveContains("your_"), !trimmed.lowercased().hasPrefix("test_") else { return }
        Purchases.logLevel = .warn
        Purchases.configure(withAPIKey: trimmed, appUserID: pendingStore.pending?.ownerID)
        isConfigured = true
    }

    func clearAccount() {
        outcome = .idle
        _ = gate.bind(nil)
        confirmedPro = false
        packages = []
        isPurchasing = false
        isLoading = false
        errorMessage = nil
    }

    func logIn(appUserID: String) async {
        let revision = gate.bind(appUserID)
        outcome = .idle
        confirmedPro = false
        packages = []
        isPurchasing = false
        isLoading = false
        errorMessage = nil
        if !isConfigured {
            gate.identified(revision)
            if verifyBackendAccess != nil { _ = await confirmBackend(revision) }
            return
        }
        guard !pendingStore.blocks(appUserID) else {
            errorMessage = "A store operation is pending for another Hadithly account. Sign in to the account that started it, then restore."
            return
        }
        if await identify(revision) { _ = await confirmBackend(revision) }
    }

    private func identify(_ revision: Int) async -> Bool {
        if gate.accepts(revision, currentAccountID: Clerk.shared.user?.id) { return true }
        guard let owner = gate.accountID, owner == Clerk.shared.user?.id, isConfigured, !pendingStore.blocks(owner)
        else { return false }
        return await operations.run { [self] in
            guard revision == gate.revision, owner == Clerk.shared.user?.id else { return false }
            if gate.ready { return true }
            let error: Error? = await withCheckedContinuation { continuation in
                Purchases.shared.logIn(owner) { _, _, error in continuation.resume(returning: error) }
            }
            guard revision == gate.revision, owner == Clerk.shared.user?.id else { return false }
            if error != nil {
                errorMessage = "Sign in to your original Hadithly account to use this purchase."
                return false
            }
            gate.identified(revision)
            return true
        }
    }

    func logOut() {
        clearAccount()
        let revision = gate.revision
        guard isConfigured, pendingStore.pending == nil, !pendingStore.unreadable else { return }
        Task {
            await operations.run { [self] in
                guard gate.revision == revision, !Purchases.shared.isAnonymous else { return }
                let _: Error? = await withCheckedContinuation { continuation in
                    Purchases.shared.logOut { _, error in continuation.resume(returning: error) }
                }
            }
        }
    }

    func loadOffering() async {
        guard isConfigured else { errorMessage = "Subscriptions are not configured for this build."; return }
        let revision = gate.revision
        guard !isPurchasing, await identify(revision) else {
            guard gate.revision == revision else { return }
            errorMessage = "Sign in to your Hadithly account before purchasing or restoring."; return
        }
        isLoading = true
        if confirmedPro {
            _ = await confirmBackend(revision)
            guard gate.revision == revision else { return }
        }
        errorMessage = nil
        let result: (Offerings?, Error?) = await withCheckedContinuation { continuation in
            Purchases.shared.getOfferings { offerings, error in continuation.resume(returning: (offerings, error)) }
        }
        guard gate.accepts(revision, currentAccountID: Clerk.shared.user?.id) else { return }
        isLoading = false
        packages = (result.0?.current?.availablePackages ?? []).filter { package in
            Self.allowedProduct(package.storeProduct.productIdentifier, annual: package.packageType == .annual)
                && (package.packageType == .monthly || package.packageType == .annual)
        }.sorted { $0.packageType == .annual && $1.packageType != .annual }
        if result.1 != nil { errorMessage = "Plans could not be loaded. Try again." }
        else if packages.isEmpty { errorMessage = "No subscription plans are available right now." }
    }

    static func allowedProduct(_ id: String, annual: Bool) -> Bool {
        id == (annual ? "com.hadithly.app.pro.annual" : "com.hadithly.app.pro.monthly")
    }

    func purchase(_ package: Package) async -> Bool {
        let revision = gate.revision
        guard isConfigured, !isPurchasing, gate.accepts(revision, currentAccountID: Clerk.shared.user?.id),
            packages.contains(where: {
                $0.identifier == package.identifier
                    && $0.storeProduct.productIdentifier == package.storeProduct.productIdentifier
            })
        else { return false }
        let hadPendingOperation = pendingStore.pending != nil
        guard let ownerID = gate.accountID, pendingStore.begin(ownerID: ownerID, productID: package.storeProduct.productIdentifier, kind: .purchase) else {
            errorMessage = "Finish or restore the pending purchase with your original Hadithly account first."; return false
        }
        verificationRevision += 1
        isPurchasing = true
        outcome = .idle
        analytics?.record(package.packageType == .annual ? .purchaseResultAnnualStarted : .purchaseResultMonthlyStarted)
        errorMessage = nil
        defer { if gate.revision == revision { isPurchasing = false } }
        let result: (CustomerInfo?, Error?, Bool, Bool) = await operations.run { [self] in
            guard gate.accepts(revision, currentAccountID: Clerk.shared.user?.id) else { return (nil, nil, false, false) }
            return await withCheckedContinuation { continuation in
                Purchases.shared.purchase(package: package) { _, info, error, cancelled in continuation.resume(returning: (info, error, cancelled, true)) }
            }
        }
        if (!hadPendingOperation && (result.2 || !result.3))
            || (result.3 && !result.2 && result.1 == nil && result.0 != nil)
        {
            pendingStore.clear(ownerID: ownerID)
        }
        if !gate.accepts(revision, currentAccountID: Clerk.shared.user?.id) {
            await identifyAfterResolvedStoreOperation()
            return false
        }
        if result.2 {
            outcome = .cancelled
            analytics?.record(.purchaseResultCancelled)
            return false
        }
        if let error = result.1 {
            outcome = (error as NSError).code == ErrorCode.paymentPendingError.rawValue ? .pending : .failed
            analytics?.record(outcome == .pending ? .purchaseResultPending : .purchaseResultFailed)
            errorMessage = "Purchase could not be completed. Try again."; return false
        }
        outcome = .syncing
        let active = await confirmBackend(revision) == true
        guard gate.accepts(revision, currentAccountID: Clerk.shared.user?.id) else { return false }
        outcome = active ? .confirmed : .syncing
        analytics?.record(active ? .purchaseResultConfirmed : .purchaseResultSyncing); analytics?.flush()
        return active
    }

    func restore() async -> Bool {
        guard redemptionTicket == nil else { return false }
        analytics?.record(.purchaseResultRestoreStarted)
        let revision = gate.revision
        if !isConfigured, gate.accepts(revision, currentAccountID: Clerk.shared.user?.id), verifyBackendAccess != nil {
            return await confirmBackend(revision, restoring: true) == true
        }
        guard isConfigured, !isPurchasing, await identify(revision), !isPurchasing else {
            guard gate.revision == revision else { return false }
            errorMessage = "Sign in to your original Hadithly account before restoring."; return false
        }
        let hadPendingOperation = pendingStore.pending != nil
        guard let ownerID = gate.accountID, pendingStore.begin(ownerID: ownerID, productID: nil, kind: .restore) else { return false }
        verificationRevision += 1
        isPurchasing = true
        errorMessage = nil
        defer { if gate.revision == revision { isPurchasing = false } }
        let result: (CustomerInfo?, Error?, Bool) = await operations.run { [self] in
            guard gate.accepts(revision, currentAccountID: Clerk.shared.user?.id) else { return (nil, nil, false) }
            return await withCheckedContinuation { continuation in
                Purchases.shared.restorePurchases { info, error in continuation.resume(returning: (info, error, true)) }
            }
        }
        if !result.2 && !hadPendingOperation { pendingStore.clear(ownerID: ownerID) }
        if result.2, result.1 == nil, let info = result.0, let pending = pendingStore.pending,
            pending.kind == .restore || pending.kind == .redeem
                || (pending.productID.map { info.activeSubscriptions.contains($0) } ?? false)
        {
            pendingStore.clear(ownerID: ownerID)
        }
        if !gate.accepts(revision, currentAccountID: Clerk.shared.user?.id) { await identifyAfterResolvedStoreOperation(); return false }
        if result.1 != nil { outcome = .failed; analytics?.record(.purchaseResultRestoreFailed); errorMessage = "Restore failed. Use the original Hadithly account and store account, then try again."; return false }
        guard let active = await confirmBackend(revision, restoring: true) else {
            if gate.accepts(revision, currentAccountID: Clerk.shared.user?.id) {
                outcome = .failed
                analytics?.record(.purchaseResultRestoreFailed)
            }
            return false
        }
        guard gate.accepts(revision, currentAccountID: Clerk.shared.user?.id) else { return false }
        outcome = active ? .confirmed : .restoreEmpty
        analytics?.record(active ? .purchaseResultRestoreConfirmed : .purchaseResultRestoreEmpty); analytics?.flush()
        return active
    }

    var canRedeemOfferCode: Bool {
        guard isConfigured, !isPurchasing, !hasProEntitlement, verifyBackendAccess != nil,
            pendingStore.pending == nil
        else { return false }
        return gate.accepts(gate.revision, currentAccountID: Clerk.shared.user?.id)
    }

    /// Lock RevenueCat to the original identified account before Apple takes
    /// control. Unknown outcomes remain recoverable by explicit Restore.
    func beginOfferRedemption() -> RedemptionTicket? {
        guard canRedeemOfferCode, let ownerID = gate.accountID,
            pendingStore.begin(ownerID: ownerID, productID: nil, kind: .redeem)
        else { return nil }
        let ticket = RedemptionTicket(ownerID: ownerID, revision: gate.revision, id: UUID())
        redemptionTicket = ticket
        verificationRevision += 1
        isPurchasing = true
        outcome = .idle
        errorMessage = nil
        return ticket
    }

    func abandonOfferRedemption(_ ticket: RedemptionTicket) {
        guard redemptionTicket == ticket else { return }
        redemptionTicket = nil
        // A disappearing presenter can't prove StoreKit cancelled. Keep
        // the durable owner for an explicit recovery with Restore purchases.
        if gate.revision == ticket.revision { isPurchasing = false }
    }

    func finishOfferRedemption(_ ticket: RedemptionTicket, result: RedemptionResult) async -> Bool {
        guard redemptionTicket == ticket else { return false }
        redemptionTicket = nil
        defer { if gate.revision == ticket.revision { isPurchasing = false } }
        guard pendingStore.pending?.kind == .redeem, pendingStore.pending?.ownerID == ticket.ownerID else {
            return false
        }
        if case .cancelled = result {
            pendingStore.clear(ownerID: ticket.ownerID)
            if gate.accepts(ticket.revision, currentAccountID: Clerk.shared.user?.id) {
                outcome = .cancelled
            } else {
                await identifyAfterResolvedStoreOperation()
            }
            return false
        }
        guard gate.accepts(ticket.revision, currentAccountID: Clerk.shared.user?.id) else { return false }
        switch result {
        case .verified(let productID):
            guard Self.allowedProduct(productID, annual: true) || Self.allowedProduct(productID, annual: false) else {
                outcome = .failed
                errorMessage = "Your subscription could not be checked. Try Restore purchases again shortly."
                return false
            }
            // Apple supplied a verified matching product; RevenueCat owns
            // transaction handling. Refresh receipt for this same bound owner.
            let synced = await operations.run { [self] in
                guard gate.accepts(ticket.revision, currentAccountID: Clerk.shared.user?.id) else { return false }
                do {
                    _ = try await Purchases.shared.syncPurchases()
                    return true
                } catch { return false }
            }
            guard gate.accepts(ticket.revision, currentAccountID: Clerk.shared.user?.id) else { return false }
            if !synced {
                errorMessage = "Your subscription could not be checked. Try Restore purchases again shortly."
                outcome = .failed
                return false
            }
        case .dismissed:
            // Legacy StoreKit completion is not a purchase receipt. Only
            // the existing backend verification may conclude it succeeded.
            break
        case .failed:
            outcome = .failed
            errorMessage = "Your subscription could not be checked. Try Restore purchases again shortly."
            return false
        case .cancelled: return false
        }

        outcome = .syncing
        // Allow the existing RevenueCat webhook a short bounded interval.
        for check in 0..<3 {
            guard gate.accepts(ticket.revision, currentAccountID: Clerk.shared.user?.id), !Task.isCancelled else {
                return false
            }
            if await confirmBackend(ticket.revision) == true {
                guard gate.accepts(ticket.revision, currentAccountID: Clerk.shared.user?.id) else { return false }
                pendingStore.clear(ownerID: ticket.ownerID)
                outcome = .confirmed
                return true
            }
            if check < 2 {
                do { try await Task.sleep(for: .seconds(1)) } catch { return false }
            }
        }
        guard gate.accepts(ticket.revision, currentAccountID: Clerk.shared.user?.id) else { return false }
        outcome = .failed
        errorMessage = "Your subscription could not be checked. Try Restore purchases again shortly."
        return false
    }

    private func identifyAfterResolvedStoreOperation() async {
        if pendingStore.pending == nil, let current = Clerk.shared.user?.id { await logIn(appUserID: current) }
    }

    private func confirmBackend(_ revision: Int, restoring: Bool = false) async -> Bool? {
        guard let owner = gate.accountID, gate.accepts(revision, currentAccountID: Clerk.shared.user?.id) else {
            return nil
        }
        verificationRevision += 1
        let check = verificationRevision
        do {
            let active = try await verifyBackendAccess?(owner) ?? false
            guard verificationRevision == check, gate.accepts(revision, currentAccountID: Clerk.shared.user?.id) else {
                return nil
            }
            confirmedPro = active
            errorMessage =
                active || !restoring
                ? nil
                : "No active Hadithly+ purchase was found for this Hadithly account. Use the account that purchased Hadithly+."
            return active
        } catch {
            guard verificationRevision == check, gate.accepts(revision, currentAccountID: Clerk.shared.user?.id) else {
                return nil
            }
            confirmedPro = false
            errorMessage = "Your subscription could not be checked. Try Restore purchases again shortly."
            return nil
        }
    }
}
