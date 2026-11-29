import Foundation

/// What the free tier includes, and what Study Pro unlocks. Kept as plain
/// rules, apart from StoreKit, so they're testable and the same everywhere.
///
/// Free: search, scaling, Bar Mode, the shift log, importing spec packs,
/// drills on the 25 starter drinks, and up to 5 house drinks made here.
/// Study Pro (one-time): drills on everything (the whole deck, house drinks
/// and imported specs), unlimited house drinks, and exporting spec packs.
enum StudyAccess {
    static let freeHouseDrinkLimit = 5

    /// The classics a new bartender is asked about first: the free drill deck.
    /// A bar's own spec of one of these is drilled in its place.
    static let starterDrinkIDs: [String] = [
        "gin-tonic", "vodka-soda", "cuba-libre", "tom-collins", "paloma",
        "moscow-mule", "margarita", "daiquiri", "whiskey-sour", "gimlet",
        "sidecar", "cosmopolitan", "old-fashioned", "dry-martini", "manhattan",
        "negroni", "aperol-spritz", "french-75", "mai-tai", "pina-colada",
        "mojito", "bloody-mary", "long-island-iced-tea", "espresso-martini", "white-russian",
    ]

    /// The drinks the drills draw from.
    static func drillDrinks(from drinks: [Drink], isPro: Bool) -> [Drink] {
        guard !isPro else { return drinks }
        let starters = Set(starterDrinkIDs)
        return drinks.filter { starters.contains($0.id) }
    }

    /// How many drinks Study Pro adds to the drills.
    static func lockedDrillCount(in drinks: [Drink], isPro: Bool) -> Int {
        isPro ? 0 : drinks.count - drillDrinks(from: drinks, isPro: false).count
    }

    /// Whether another house drink can be made. Imported spec-pack drinks
    /// don't count: a new hire shouldn't pay to receive their bar's menu.
    static func canCreateHouseDrink(existing: [CustomDrink], isPro: Bool) -> Bool {
        isPro || existing.filter(\.countsTowardFreeLimit).count < freeHouseDrinkLimit
    }

    static func canExportSpecPacks(isPro: Bool) -> Bool { isPro }
}
