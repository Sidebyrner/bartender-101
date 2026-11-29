import XCTest
@testable import Bartender101

@MainActor
final class SpecPackTests: XCTestCase {
    private func tempStore() -> CustomDrinkStore {
        CustomDrinkStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("custom-\(UUID().uuidString).json"))
    }

    private let daiquiri = Drink.stub(id: "daiquiri", family: .sour, method: .shake, tags: [.classic])
    private let negroni = Drink.stub(id: "negroni", family: .oldFashioned, method: .stir, tags: [.classic])

    private func houseDrink(_ name: String, stage: TestStage = .onMenu, override: String? = nil, pack: String? = nil) -> CustomDrink {
        CustomDrink(name: name, family: .sour, ingredients: [Ingredient(name: "Rum", amountOz: 2, unit: .oz, dashCount: nil, approxCount: nil, spoonCount: nil)],
                    stage: stage, overridesDrinkID: override, packName: pack)
    }

    // MARK: Our spec

    func testOurSpecOnTheMenuReplacesTheDeckDrinkUnderItsIDAndName() {
        let library = DrinkLibrary(deck: [daiquiri, negroni])
        var ours = DrinkTemplates.ourSpec(of: daiquiri)
        ours.ingredients = [Ingredient(name: "Aged rum", amountOz: 2.25, unit: .oz, dashCount: nil, approxCount: nil, spoonCount: nil)]
        library.setCustomDrinks([ours])

        XCTAssertEqual(library.drinks.count, 2, "replaced in place, not added")
        let served = library.drink(id: "daiquiri")
        XCTAssertEqual(served?.name, daiquiri.name)
        XCTAssertEqual(served?.ingredients.first?.name, "Aged rum")
        XCTAssertTrue(served?.tags.contains(.house) ?? false)
        XCTAssertTrue(library.houseSpecIDs.contains("daiquiri"))
        XCTAssertEqual(library.deckSpec(id: "daiquiri")?.ingredients.first?.name, "Test Spirit", "the app's spec stays available")
    }

    func testOurSpecOffTheMenuLeavesTheDeckSpec() {
        let library = DrinkLibrary(deck: [daiquiri])
        var ours = DrinkTemplates.ourSpec(of: daiquiri)
        ours.stage = .shelved
        ours.ingredients = []
        library.setCustomDrinks([ours])
        XCTAssertEqual(library.drink(id: "daiquiri")?.ingredients.first?.name, "Test Spirit")
        XCTAssertTrue(library.houseSpecIDs.isEmpty)
    }

    func testOurSpecSkipsTheNameCheckButKeepsTheBrandRule() {
        var ours = DrinkTemplates.ourSpec(of: daiquiri)
        XCTAssertTrue(ours.menuProblems(nameTaken: true).isEmpty)
        ours.name = "Painkiller"
        ours.ingredients = [Ingredient(name: "Dark rum", amountOz: 2, unit: .oz, dashCount: nil, approxCount: nil, spoonCount: nil)]
        XCTAssertTrue(ours.menuProblems(nameTaken: false).contains { $0.contains("Pusser's") })
    }

    // MARK: Packs

    func testAPackRoundTripsAndIncludesOnlyMenuDrinks() throws {
        let menu = [houseDrink("Rosie's Sour"), houseDrink("Testing One", stage: .testing), DrinkTemplates.ourSpec(of: daiquiri)]
        let pack = SpecPack.fromMenu(menu, name: "Rosie's")
        XCTAssertEqual(pack.drinks.map(\.name).sorted(), [daiquiri.name, "Rosie's Sour"].sorted())
        let decoded = try SpecPackCodec.decode(try SpecPackCodec.encode(pack))
        XCTAssertEqual(decoded.name, "Rosie's")
        XCTAssertEqual(decoded.drinks, pack.drinks)
        XCTAssertEqual(SpecPackCodec.fileName(for: pack), "Rosie's.barkeepspec")
    }

    func testDecodingRejectsOtherFilesNewerVersionsAndEmptyPacks() throws {
        XCTAssertThrowsError(try SpecPackCodec.decode(Data("{\"hello\":1}".utf8))) { XCTAssertEqual($0 as? SpecPackError, .notASpecPack) }
        var newer = SpecPack(name: "x", drinks: SpecPack.fromMenu([houseDrink("A")], name: "x").drinks)
        newer.version = 99
        XCTAssertThrowsError(try SpecPackCodec.decode(try SpecPackCodec.encode(newer))) { XCTAssertEqual($0 as? SpecPackError, .newerVersion(99)) }
        XCTAssertThrowsError(try SpecPackCodec.decode(try SpecPackCodec.encode(SpecPack(name: "x", drinks: [])))) { XCTAssertEqual($0 as? SpecPackError, .empty) }
    }

    func testImportPutsDrinksOnTheMenuAndReimportUpdatesInsteadOfDuplicating() {
        let store = tempStore()
        let pack = SpecPack.fromMenu([houseDrink("Rosie's Sour"), DrinkTemplates.ourSpec(of: daiquiri)], name: "Rosie's")
        let first = store.importPack(pack, isDeckDrink: { $0 == "daiquiri" }, isNameTaken: { _ in false })
        XCTAssertEqual(first, SpecPackImportResult(added: 2, updated: 0, renamed: []))
        XCTAssertTrue(store.drinks.allSatisfy { $0.stage == .onMenu && $0.packName == "Rosie's" && !$0.countsTowardFreeLimit })
        XCTAssertEqual(store.drinks.filter { $0.overridesDrinkID == "daiquiri" }.count, 1)

        let again = store.importPack(pack, isDeckDrink: { $0 == "daiquiri" }, isNameTaken: { _ in false })
        XCTAssertEqual(again.updated, 2)
        XCTAssertEqual(store.drinks.count, 2)
    }

    func testImportRenamesAClashAndKeepsAnUnknownOverrideAsAHouseDrink() {
        let store = tempStore()
        var pack = SpecPack.fromMenu([houseDrink("Gimlet")], name: "Rosie's")
        pack.drinks.append(SpecPackDrink(name: "Future Classic", family: .sour, glass: .coupe, ice: .none, method: .shake,
                                         ingredients: [], garnish: "", notes: "", overridesDrinkID: "not-in-this-deck"))
        let result = store.importPack(pack, isDeckDrink: { _ in false }, isNameTaken: { $0 == "Gimlet" })
        XCTAssertEqual(result.renamed, ["Gimlet (Rosie's)"])
        XCTAssertTrue(store.drinks.contains { $0.name == "Future Classic" && $0.overridesDrinkID == nil })
    }

    // MARK: Free tier

    func testFreeDrillsAreTheStartersAndProIsEverything() {
        let drinks = [daiquiri, negroni, Drink.stub(id: "zombie"), Drink.stub(id: "custom-abc", tags: [.house])]
        XCTAssertEqual(StudyAccess.drillDrinks(from: drinks, isPro: false).map(\.id), ["daiquiri", "negroni"])
        XCTAssertEqual(StudyAccess.drillDrinks(from: drinks, isPro: true).count, 4)
        XCTAssertEqual(StudyAccess.lockedDrillCount(in: drinks, isPro: false), 2)
        XCTAssertEqual(StudyAccess.starterDrinkIDs.count, 25)
        XCTAssertEqual(Set(StudyAccess.starterDrinkIDs).count, 25)
    }

    func testStartersAreAllInTheShippedDeck() throws {
        let ids = Set(try DrinkLibrary.loadDrinks().map(\.id))
        XCTAssertEqual(StudyAccess.starterDrinkIDs.filter { !ids.contains($0) }, [])
    }

    func testTheFreeHouseDrinkLimitIgnoresImportedDrinks() {
        let made = (0..<5).map { houseDrink("Mine \($0)") }
        let imported = (0..<10).map { houseDrink("Theirs \($0)", pack: "Rosie's") }
        XCTAssertTrue(StudyAccess.canCreateHouseDrink(existing: Array(made.prefix(4)) + imported, isPro: false))
        XCTAssertFalse(StudyAccess.canCreateHouseDrink(existing: made, isPro: false))
        XCTAssertTrue(StudyAccess.canCreateHouseDrink(existing: made, isPro: true))
    }

    // MARK: Backup

    func testABackupRoundTripsAndRestoresEveryStore() throws {
        let drinks = tempStore()
        let reviews = ReviewStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("r-\(UUID()).json"))
        let log = ShiftLogStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("l-\(UUID()).json"))
        reviews.grade(drinkID: "daiquiri", grade: .gotIt)
        _ = log.record(drink: daiquiri, servings: 1, batchMode: false, unit: .oz)
        let backup = AppBackup(customDrinks: [houseDrink("Mine")], reviewStates: reviews.states, shiftLog: log.entries)
        let decoded = try AppBackupCodec.decode(try AppBackupCodec.encode(backup))

        let freshDrinks = tempStore()
        let freshReviews = ReviewStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("r2-\(UUID()).json"))
        let freshLog = ShiftLogStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("l2-\(UUID()).json"))
        AppBackupRestore.restore(decoded, customDrinks: freshDrinks, reviewStore: freshReviews, shiftLog: freshLog)
        XCTAssertEqual(freshDrinks.drinks.map(\.name), ["Mine"])
        XCTAssertNotNil(freshReviews.states["daiquiri"])
        XCTAssertEqual(freshLog.entries.count, 1)
        _ = drinks
        XCTAssertThrowsError(try AppBackupCodec.decode(try SpecPackCodec.encode(SpecPack.fromMenu([houseDrink("A")], name: "x"))))
    }

    // MARK: Brands

    func testBrandedNamesNeedTheirBrand() {
        let rum = [Ingredient(name: "Dark rum", amountOz: 2, unit: .oz, dashCount: nil, approxCount: nil, spoonCount: nil)]
        let pussers = [Ingredient(name: "Pusser's rum", amountOz: 2, unit: .oz, dashCount: nil, approxCount: nil, spoonCount: nil)]
        XCTAssertNotNil(BrandedNames.problem(name: "Painkiller", ingredients: rum))
        XCTAssertNil(BrandedNames.problem(name: "painkiller", ingredients: pussers))
        XCTAssertNotNil(BrandedNames.problem(name: "Dark ’n’ Stormy", ingredients: rum))
        XCTAssertNil(BrandedNames.problem(name: "Rum Punch", ingredients: rum))
    }

    func testTheShippedPainkillerPoursPussers() throws {
        let painkiller = try DrinkLibrary.loadDrinks().first { $0.id == "painkiller" }
        XCTAssertNil(BrandedNames.problem(name: painkiller?.name ?? "", ingredients: painkiller?.ingredients ?? []))
    }
}
