import Foundation
import UniformTypeIdentifiers

extension UTType {
    /// A bar's spec list, shared as a file (`.barkeepspec`, JSON inside).
    /// Declared in Info.plist so Messages, Mail and Files offer to open it here.
    static let specPack = UTType(exportedAs: "com.connorbyrne.housepour.specpack", conformingTo: .json)
}

/// One drink in a spec pack: the spec, plus the deck drink it's the bar's
/// version of, when it is one.
struct SpecPackDrink: Codable, Hashable {
    var name: String
    var family: DrinkFamily
    var glass: GlassType
    var ice: IceType
    var method: DrinkMethod
    var ingredients: [Ingredient]
    var garnish: String
    var notes: String
    /// Set when this is "our spec" of a deck drink (the deck drink's id).
    var overridesDrinkID: String?
}

/// A bar's spec list as a shareable file: a manager exports it, a new hire
/// opens it and drills it. No server, no account; the file is the handoff.
struct SpecPack: Codable {
    static let formatID = "barkeeps-bible.spec-pack"
    static let currentVersion = 1

    var format: String
    var version: Int
    /// Shown on import and kept on each imported drink ("Rosie's — fall menu").
    var name: String
    var createdAt: Date
    var drinks: [SpecPackDrink]

    init(name: String, drinks: [SpecPackDrink], createdAt: Date = Date()) {
        self.format = Self.formatID
        self.version = Self.currentVersion
        self.name = name
        self.createdAt = createdAt
        self.drinks = drinks
    }

    /// Everything on the menu: house drinks and our specs of deck drinks.
    static func fromMenu(_ customDrinks: [CustomDrink], name: String) -> SpecPack {
        let onMenu = customDrinks
            .filter { $0.stage == .onMenu }
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
        return SpecPack(name: name, drinks: onMenu.map { custom in
            SpecPackDrink(
                name: custom.displayName, family: custom.family, glass: custom.glass, ice: custom.ice,
                method: custom.method, ingredients: custom.ingredients, garnish: custom.garnish,
                notes: custom.notes, overridesDrinkID: custom.overridesDrinkID
            )
        })
    }
}

enum SpecPackError: LocalizedError, Equatable {
    case notASpecPack
    case newerVersion(Int)
    case empty

    var errorDescription: String? {
        switch self {
        case .notASpecPack: return "That file isn't a spec pack."
        case .newerVersion: return "This spec pack was made with a newer version of the app. Update the app, then open it again."
        case .empty: return "This spec pack has no drinks in it."
        }
    }
}

enum SpecPackCodec {
    static func encode(_ pack: SpecPack) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(pack)
    }

    static func decode(_ data: Data) throws -> SpecPack {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let pack = try? decoder.decode(SpecPack.self, from: data), pack.format == SpecPack.formatID else {
            throw SpecPackError.notASpecPack
        }
        if pack.version > SpecPack.currentVersion { throw SpecPackError.newerVersion(pack.version) }
        if pack.drinks.isEmpty { throw SpecPackError.empty }
        return pack
    }

    /// A file name for sharing: "Rosie's fall menu.barkeepspec".
    static func fileName(for pack: SpecPack) -> String {
        let cleaned = pack.name.components(separatedBy: CharacterSet(charactersIn: "/\\?%*|\"<>:")).joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (cleaned.isEmpty ? "Spec pack" : cleaned) + ".barkeepspec"
    }

    /// Writes the pack to a temporary file for the share sheet.
    static func writeTemporaryFile(_ pack: SpecPack) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName(for: pack))
        try encode(pack).write(to: url, options: .atomic)
        return url
    }
}

/// What importing a pack did, for the confirmation shown afterwards.
struct SpecPackImportResult: Equatable {
    var added = 0
    var updated = 0
    /// Names changed because the deck or another house drink already used them.
    var renamed: [String] = []

    var total: Int { added + updated }
}

extension CustomDrinkStore {
    /// Imports a pack's drinks onto the menu. Re-importing the same pack (by
    /// name) updates its drinks rather than duplicating them. Our specs of
    /// deck drinks the app doesn't know (a newer deck) come in as house
    /// drinks; a house drink whose name is taken gets the pack's name added.
    @discardableResult
    func importPack(_ pack: SpecPack, isDeckDrink: (String) -> Bool, isNameTaken: (String) -> Bool, now: Date = Date()) -> SpecPackImportResult {
        var result = SpecPackImportResult()
        for item in pack.drinks {
            let override = item.overridesDrinkID.flatMap { isDeckDrink($0) ? $0 : nil }
            let existing = drinks.first { existing in
                guard existing.packName == pack.name else { return false }
                if let override { return existing.overridesDrinkID == override }
                return existing.overridesDrinkID == nil
                    && existing.displayName.caseInsensitiveCompare(item.name) == .orderedSame
            }
            var name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if override == nil, existing == nil, isNameTaken(name) {
                name = "\(name) (\(pack.name))"
                result.renamed.append(name)
            }
            var drink = existing ?? CustomDrink(createdAt: now)
            if existing == nil || override == nil { drink.name = existing?.name ?? name }
            drink.family = item.family
            drink.glass = item.glass
            drink.ice = item.ice
            drink.method = item.method
            drink.ingredients = item.ingredients
            drink.garnish = item.garnish
            drink.notes = item.notes
            drink.overridesDrinkID = override
            drink.packName = pack.name
            drink.stage = .onMenu
            if !drink.labels.contains(pack.name) { drink.labels.append(pack.name) }
            save(drink, now: now)
            if existing == nil { result.added += 1 } else { result.updated += 1 }
        }
        return result
    }
}
