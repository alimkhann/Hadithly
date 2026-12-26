import ClerkKit
import Foundation
import RevenueCat

@main struct Review {
    @MainActor static func main() async {
        let domain = "q2-transport-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let manager = PurchaseManager(
            apiKey: "appl_test_review", pendingStore: PendingPurchaseStore(defaults: defaults))
        manager.verifyBackendAccess = { _ in true }
        Clerk.shared.user = ClerkUser(id: "a")
        await manager.logIn(appUserID: "a")
        precondition(manager.hasProEntitlement)
        manager.verifyBackendAccess = { _ in false }
        let offering = Task { await manager.loadOffering() }
        while Purchases.shared.offeringCallback == nil { await Task.yield() }
        precondition(manager.isLoading)
        guard !manager.hasProEntitlement else {
            print("FAIL: a stale login hides plans after downgrade")
            exit(1)
        }
        print("PASS: plan loading drops a stale login grant after downgrade")
        Clerk.shared.user = ClerkUser(id: "b")
        await manager.logIn(appUserID: "b")
        Purchases.shared.offeringCallback?(Offerings([]), nil)
        await offering.value
        precondition(!manager.isLoading, "Old offering must not strand new account loading")
        print("PASS: old-account offering rejected and new account loading is cleared")
        Purchases.shared.offeringCallback = nil
        let currentOffering = Task { await manager.loadOffering() }
        while Purchases.shared.offeringCallback == nil { await Task.yield() }
        let package = Package("$rc_monthly", .monthly, "com.hadithly.app.pro.monthly")
        Purchases.shared.offeringCallback?(Offerings([package]), nil)
        await currentOffering.value
        let purchase = Task { await manager.purchase(package) }
        while Purchases.shared.purchaseCallback == nil { await Task.yield() }
        Clerk.shared.user = ClerkUser(id: "c")
        let loginC = Task { await manager.logIn(appUserID: "c") }
        for _ in 0..<10 { await Task.yield() }
        precondition(Purchases.shared.currentID == "b", "SDK identity must stay b until store completion")
        precondition(!manager.isPurchasing)
        Purchases.shared.purchaseCallback?("first-transaction", CustomerInfo(), nil, false)
        let unlocked = await purchase.value
        await loginC.value
        precondition(Purchases.shared.currentID == "c")
        precondition(!unlocked, "Late purchase callback must not unlock a different account")
        print("PASS: SDK login c waits until b store operation completes")
        print("PASS: real PurchaseManager rejects late b callback and never returns unlocked for c")
        manager.verifyBackendAccess = { _ in false }
        let restored = await manager.restore()
        precondition(!restored && !manager.isPurchasing && !manager.hasProEntitlement)
        print("PASS: successful SDK restore with denied backend terminates spinner and does not unlock")
        manager.verifyBackendAccess = { _ in throw URLError(.notConnectedToInternet) }
        let unavailable = await manager.restore()
        guard !unavailable, manager.outcome == .failed, !manager.isPurchasing else {
            print("FAIL: unavailable entitlement check misreported as empty restore")
            exit(1)
        }
        manager.verifyBackendAccess = { _ in true }
        let retried = await manager.restore()
        precondition(retried && manager.outcome == .confirmed && manager.errorMessage == nil)
        print("PASS: backend outage remains retryable and a second restore confirms access")
        var delayed: CheckedContinuation<Bool, Never>?
        manager.verifyBackendAccess = { _ in await withCheckedContinuation { delayed = $0 } }
        let lateLogin = Task { await manager.logIn(appUserID: "c") }
        while delayed == nil { await Task.yield() }
        manager.verifyBackendAccess = { _ in true }
        let confirmed = await manager.restore()
        delayed?.resume(returning: false)
        await lateLogin.value
        guard confirmed, manager.hasProEntitlement else {
            print("FAIL: late login erased a more recent successful restore")
            exit(1)
        }
        print("PASS: a late login cannot overwrite a newer restore")
        let stored = PendingPurchaseStore(defaults: defaults)
        precondition(stored.begin(ownerID: "original", productID: "com.hadithly.app.pro.monthly", kind: .purchase))
        Purchases.shared.currentID = "anonymous"
        Clerk.shared.user = ClerkUser(id: "other")
        let restarted = PurchaseManager(
            apiKey: "appl_test_review", pendingStore: PendingPurchaseStore(defaults: defaults))
        await restarted.logIn(appUserID: "other")
        precondition(Purchases.shared.currentID == "original")
        precondition(!restarted.hasProEntitlement)
        precondition(restarted.errorMessage?.contains("pending for another") == true)
        Clerk.shared.user = ClerkUser(id: "original")
        restarted.verifyBackendAccess = { _ in false }
        await restarted.logIn(appUserID: "original")
        Purchases.shared.offeringCallback = nil
        let reload = Task { await restarted.loadOffering() }
        while Purchases.shared.offeringCallback == nil { await Task.yield() }
        Purchases.shared.offeringCallback?(Offerings([package]), nil)
        await reload.value
        Purchases.shared.purchaseCallback = nil
        let retry = Task { await restarted.purchase(package) }
        while Purchases.shared.purchaseCallback == nil { await Task.yield() }
        Purchases.shared.purchaseCallback?(nil, CustomerInfo(), nil, true)
        let cancelled = await retry.value
        guard !cancelled, restarted.outcome == .cancelled, stored.blocks("other") else {
            print("FAIL: cancelled retry released a previous pending purchase")
            exit(1)
        }
        print("PASS: cancelling a retry retains the original purchase owner")
        stored.clear(ownerID: "original")
        Clerk.shared.user = ClerkUser(id: "other")
        Purchases.shared.loginError = URLError(.notConnectedToInternet)
        await manager.logIn(appUserID: "other")
        precondition(!manager.hasProEntitlement)
        Purchases.shared.loginError = nil
        let recovered = await manager.restore()
        precondition(recovered && manager.hasProEntitlement && Purchases.shared.currentID == "other")
        print("PASS: restore can retry a failed SDK login without relaunch")
        let accountOnly = PurchaseManager(apiKey: "", pendingStore: stored)
        accountOnly.verifyBackendAccess = { _ in true }
        await accountOnly.logIn(appUserID: "other")
        precondition(!accountOnly.isConfigured && accountOnly.hasProEntitlement)
        let crossPlatformRestored = await accountOnly.restore()
        precondition(crossPlatformRestored)
        print("PASS: backend-confirmed own-account Pro works without a local store SDK configuration")
        print(
            "PASS: actual manager startup pins an unresolved first purchase to its original account and blocks a different relaunch account"
        )

        let redemption = PurchaseManager(
            apiKey: "appl_test_review", pendingStore: PendingPurchaseStore(defaults: defaults))
        Clerk.shared.user = ClerkUser(id: "redeemer")
        redemption.verifyBackendAccess = { _ in false }
        await redemption.logIn(appUserID: "redeemer")
        guard let ticket = redemption.beginOfferRedemption() else {
            preconditionFailure("Signed-in free account must be able to redeem")
        }
        let syncCount = Purchases.shared.syncPurchaseCalls.count
        redemption.verifyBackendAccess = { owner in owner == "redeemer" }
        let redeemed = await redemption.finishOfferRedemption(
            ticket, result: .verified(productID: "com.hadithly.app.pro.annual"))
        precondition(redeemed && redemption.hasProEntitlement && !redemption.isPurchasing)
        precondition(Purchases.shared.syncPurchaseCalls.count == syncCount + 1)
        precondition(Purchases.shared.syncPurchaseCalls.last == "redeemer")
        precondition(stored.pending == nil)
        print("PASS: verified Apple offer code syncs the original SDK account and requires backend confirmation")

        Clerk.shared.user = ClerkUser(id: "retry-redeemer")
        redemption.verifyBackendAccess = { _ in false }
        await redemption.logIn(appUserID: "retry-redeemer")
        guard let retryTicket = redemption.beginOfferRedemption() else {
            preconditionFailure("Free account must be able to redeem after switching")
        }
        Purchases.shared.syncPurchaseError = URLError(.notConnectedToInternet)
        let unverifiedOffer = await redemption.finishOfferRedemption(
            retryTicket, result: .verified(productID: "com.hadithly.app.pro.monthly"))
        precondition(!unverifiedOffer && !redemption.hasProEntitlement && !redemption.isPurchasing)
        precondition(stored.pending?.ownerID == "retry-redeemer" && stored.blocks("other"))
        Purchases.shared.syncPurchaseError = nil
        redemption.verifyBackendAccess = { owner in owner == "retry-redeemer" }
        let restoredOffer = await redemption.restore()
        precondition(restoredOffer && redemption.hasProEntitlement && stored.pending == nil)
        print("PASS: failed receipt sync leaves redemption recoverable only by its original owner")

    }
}
