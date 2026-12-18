import Foundation
import StoreKit
import Observation

/// StoreKit 2 for the free trial and the one-time unlock (`Analysis/Access.swift`,
/// `docs/PRICING.md`). Everything comes from the App Store's signed, locally
/// cached transactions: no server and no account, and nothing is sent anywhere
/// beyond what the App Store itself handles for a purchase.
@MainActor @Observable
final class Purchases {
    private(set) var state: Access.State = .notStarted
    /// False until the first check finishes, so the unlock screen doesn't flash at launch.
    private(set) var loaded = false
    private(set) var trialProduct: Product?
    private(set) var unlockProduct: Product?
    /// Set while a purchase or restore sheet is up.
    private(set) var busy = false
    /// A short, plain message after a failed purchase or restore.
    var message: String?

    /// The unlock's local price, or the US price before products have loaded.
    var unlockPrice: String { unlockProduct?.displayPrice ?? "$4.99" }

    private var updates: Task<Void, Never>?
    private static let cacheTrialKey = "access.trialStart"
    private static let cacheUnlockedKey = "access.unlocked"

    init() {
        // Last known answer, so the right screen shows at once while StoreKit loads.
        let d = UserDefaults.standard
        let start = d.object(forKey: Self.cacheTrialKey) as? Date
        state = Access.state(unlocked: d.bool(forKey: Self.cacheUnlockedKey), trialStart: start)
        // A cached "not started" waits for StoreKit, which may say the trial isn't offered.
        loaded = d.bool(forKey: Self.cacheUnlockedKey) || start != nil
        #if DEBUG
        if let forced = Self.debugState { state = forced; loaded = true; return }
        #endif
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let t) = result { await t.finish() }
                await self?.refresh()
            }
        }
    }

    /// Re-reads entitlements. Called at launch and on each return to the app,
    /// never mid-session.
    func refresh() async {
        #if DEBUG
        if Self.debugState != nil { return }
        #endif
        var trialOffered = true
        if trialProduct == nil || unlockProduct == nil {
            if let products = try? await Product.products(for: [Access.trialProductID, Access.unlockProductID]) {
                trialProduct = products.first { $0.id == Access.trialProductID }
                unlockProduct = products.first { $0.id == Access.unlockProductID }
                // The store answered without the trial: don't lock anyone out over it.
                trialOffered = trialProduct != nil
            }
        }
        // Anything bought or redeemed while the app wasn't running (an offer code
        // redeemed in the App Store, Ask to Buy approved later) is finished here;
        // the entitlement itself comes from currentEntitlements below.
        for await result in Transaction.unfinished {
            if case .verified(let t) = result { await t.finish() }
        }
        var unlocked = false
        var trialStart: Date?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, t.revocationDate == nil else { continue }
            switch t.productID {
            case Access.unlockProductID: unlocked = true
            case Access.trialProductID: trialStart = min(trialStart ?? t.originalPurchaseDate, t.originalPurchaseDate)
            default: break
            }
        }
        let d = UserDefaults.standard
        d.set(unlocked, forKey: Self.cacheUnlockedKey)
        if let trialStart { d.set(trialStart, forKey: Self.cacheTrialKey) } else { d.removeObject(forKey: Self.cacheTrialKey) }
        state = Access.state(unlocked: unlocked, trialStart: trialStart, trialOffered: trialOffered)
        loaded = true
    }

    /// After Apple's offer code sheet closes. A redeemed code also arrives on
    /// `Transaction.updates`; this makes sure the screen changes straight away.
    func codeRedeemed(_ result: Result<Void, Error>) async {
        message = nil
        await refresh()
        if case .failure = result {
            message = "The code couldn't be redeemed. Check it and try again."
        }
    }

    func startTrial() async { await buy(trialProduct) }
    func unlock() async { await buy(unlockProduct) }

    /// Restore Purchases: asks the App Store to sync (may ask the user to sign in).
    func restore() async {
        busy = true
        message = nil
        defer { busy = false }
        do {
            try await AppStore.sync()
            await refresh()
            message = state == .unlocked ? nil : "No unlock found on this Apple Account."
        } catch StoreKitError.userCancelled {
            // Closed the sign-in sheet: nothing to say.
        } catch {
            message = "Couldn't reach the App Store. Check your connection and try again."
        }
    }

    private func buy(_ product: Product?) async {
        guard let product else {
            message = "The App Store isn't available right now. Check your connection and try again."
            await refresh()
            return
        }
        busy = true
        message = nil
        defer { busy = false }
        do {
            switch try await product.purchase() {
            case .success(let result):
                if case .verified(let t) = result { await t.finish() }
                await refresh()
            case .pending:
                message = "Waiting for approval. VoiceMapper will open up as soon as it's approved."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            message = "The purchase didn't go through. Please try again."
        }
    }

    #if DEBUG
    /// Debug builds accept `-debugAccess <notStarted|trial|ended|unlocked>` for
    /// simulator screenshots without StoreKit.
    private static var debugState: Access.State? {
        switch UserDefaults.standard.string(forKey: "debugAccess") {
        case "notStarted": .notStarted
        case "trial": .trial(ends: Access.trialEnd(start: .now.addingTimeInterval(-3 * 86_400)))
        case "ended": .trialEnded
        case "unlocked": .unlocked
        case "unavailable": .trialUnavailable
        default: nil
        }
    }
    #endif
}
