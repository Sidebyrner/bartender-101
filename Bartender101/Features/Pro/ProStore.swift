import Foundation
import StoreKit

/// Study Pro: one non-consumable in-app purchase, through StoreKit 2.
///
/// `isPro` is cached in UserDefaults so the app opens unlocked offline, and
/// re-checked against `Transaction.currentEntitlements` on launch, on every
/// transaction update, and on Restore. Refunds and revocations turn it off.
@MainActor
final class ProStore: ObservableObject {
    static let productID = "com.connorbyrne.housepour.studypro"
    private static let cacheKey = "pro.isUnlocked"

    @Published private(set) var isPro: Bool
    @Published private(set) var product: Product?
    @Published private(set) var isPurchasing = false
    /// Shown under the buy button when something went wrong; nil otherwise.
    @Published var message: String?

    private let defaults: UserDefaults
    private var updates: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.isPro = defaults.bool(forKey: Self.cacheKey)
        updates = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update {
                    await transaction.finish()
                }
                await self?.refreshEntitlement()
            }
        }
        Task { [weak self] in
            await self?.loadProduct()
            await self?.refreshEntitlement()
        }
    }

    deinit { updates?.cancel() }

    /// The price as the App Store shows it in this storefront, e.g. "$9.99".
    var displayPrice: String? { product?.displayPrice }

    func loadProduct() async {
        do {
            product = try await Product.products(for: [Self.productID]).first
        } catch {
            product = nil
        }
    }

    func purchase() async {
        message = nil
        if product == nil { await loadProduct() }
        guard let product else {
            message = "The App Store isn't available right now. Check your connection and try again."
            return
        }
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            switch try await product.purchase() {
            case .success(let result):
                if case .verified(let transaction) = result {
                    await transaction.finish()
                    setPro(true)
                } else {
                    message = "The App Store couldn't verify that purchase. Try Restore Purchases."
                }
            case .pending:
                message = "Waiting for approval. Study Pro unlocks as soon as it's approved."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            message = "The purchase didn't go through. Try again in a moment."
        }
    }

    /// Asks the App Store for this Apple ID's purchases, then re-checks.
    func restore() async {
        message = nil
        do {
            try await AppStore.sync()
        } catch {
            message = "Couldn't reach the App Store to restore. Try again in a moment."
            return
        }
        await refreshEntitlement()
        if !isPro { message = "No Study Pro purchase found for this Apple ID." }
    }

    func refreshEntitlement() async {
        var owned = false
        for await entitlement in Transaction.currentEntitlements {
            if case .verified(let transaction) = entitlement,
               transaction.productID == Self.productID,
               transaction.revocationDate == nil {
                owned = true
            }
        }
        setPro(owned)
    }

    private func setPro(_ value: Bool) {
        isPro = value
        defaults.set(value, forKey: Self.cacheKey)
    }
}
