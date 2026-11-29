import StoreKit
import StoreKitTest
import XCTest
@testable import Bartender101

/// Study Pro's purchase and restore, against `StudyPro.storekit` — the same
/// product ID App Store Connect will use.
@MainActor
final class ProStoreTests: XCTestCase {
    private var session: SKTestSession!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        session = try SKTestSession(configurationFileNamed: "StudyPro")
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        defaults = UserDefaults(suiteName: "pro-tests-\(UUID().uuidString)")
        // StoreKit testing isn't available to every test runner (a command-line
        // xcodebuild run on some setups reports `notEntitled`). Skip rather than
        // fail there; these run in Xcode and wherever StoreKit testing works.
        let available = (try? await Product.products(for: [ProStore.productID]))?.isEmpty == false
        try XCTSkipUnless(available, "StoreKit testing isn't available to this test runner")
    }

    func testTheProductLoadsWithItsPrice() async {
        let store = ProStore(defaults: defaults)
        await store.loadProduct()
        XCTAssertEqual(store.product?.id, ProStore.productID)
        XCTAssertNotNil(store.displayPrice)
        XCTAssertFalse(store.isPro)
    }

    func testBuyingUnlocksAndIsRememberedOffline() async {
        let store = ProStore(defaults: defaults)
        await store.purchase()
        XCTAssertTrue(store.isPro)
        XCTAssertTrue(ProStore(defaults: defaults).isPro, "cached for the next launch")
    }

    func testRestoreFindsAnEarlierPurchaseAndARefundTakesItAway() async throws {
        try await session.buyProduct(identifier: ProStore.productID)
        let store = ProStore(defaults: defaults)
        await store.restore()
        XCTAssertTrue(store.isPro)

        let transaction = try XCTUnwrap(session.allTransactions().first)
        try session.refundTransaction(identifier: UInt(transaction.identifier))
        await store.refreshEntitlement()
        XCTAssertFalse(store.isPro)
    }
}
