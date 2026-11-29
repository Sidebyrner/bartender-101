import Foundation

/// Drink names that are trademarks of a spirits brand, and the brand the spec
/// has to pour. The owners enforce these (Pusser's has sued a bar over a
/// Painkiller made with other rum). `scripts/validate-drinks.js` applies the
/// same list to the deck; `CustomDrink.menuProblems` applies it to house
/// drinks before they go on the menu.
enum BrandedNames {
    static let brandByName: [String: String] = [
        "painkiller": "Pusser's",
        "dark 'n' stormy": "Gosling's",
        "dark and stormy": "Gosling's",
        "dark n stormy": "Gosling's",
    ]

    /// The brand `name` requires, if it's a branded drink name.
    static func requiredBrand(for name: String) -> String? {
        let key = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "’", with: "'")
        return brandByName[key]
    }

    /// A problem to show when a drink uses a branded name without the brand.
    static func problem(name: String, ingredients: [Ingredient]) -> String? {
        guard let brand = requiredBrand(for: name) else { return nil }
        let pours = ingredients.contains { $0.name.range(of: brand, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        return pours ? nil : "\(name.trimmingCharacters(in: .whitespaces)) is a \(brand) trademark: pour \(brand) or rename it"
    }
}
