import SwiftUI

/// What opening a spec pack shows: whose specs these are, what's in them, and
/// one button to put them on your menu. Importing is free, so a new hire can
/// receive their bar's specs without buying anything.
struct SpecPackImportView: View {
    let pack: SpecPack
    @EnvironmentObject private var customDrinks: CustomDrinkStore
    @EnvironmentObject private var library: DrinkLibrary
    @EnvironmentObject private var pro: ProStore
    @Environment(\.dismiss) private var dismiss
    @State private var result: SpecPackImportResult?

    private var ourSpecs: [SpecPackDrink] { pack.drinks.filter { $0.overridesDrinkID.map(library.isDeckDrink) ?? false } }
    private var houseDrinks: [SpecPackDrink] { pack.drinks.filter { !($0.overridesDrinkID.map(library.isDeckDrink) ?? false) } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(pack.name)
                            .font(.system(.title2, design: .rounded, weight: .bold))
                        Text("\(pack.drinks.count) drink\(pack.drinks.count == 1 ? "" : "s") · shared \(pack.createdAt.formatted(date: .abbreviated, time: .omitted))")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }

                if !houseDrinks.isEmpty {
                    Section("House drinks") {
                        ForEach(houseDrinks, id: \.self) { drink in
                            row(drink.name, detail: drink.ingredients.map(\.name).joined(separator: ", "))
                        }
                    }
                }
                if !ourSpecs.isEmpty {
                    Section {
                        ForEach(ourSpecs, id: \.self) { drink in
                            row(drink.name, detail: drink.ingredients.map(\.name).joined(separator: ", "))
                        }
                    } header: {
                        Text("Your bar's spec of a classic")
                    } footer: {
                        Text("These replace the app's version everywhere, including drills, until you remove them.")
                    }
                }

                if let result {
                    Section {
                        Label(resultText(result), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        if !result.renamed.isEmpty {
                            Text("Renamed so they don't clash with drinks you already have: \(result.renamed.joined(separator: ", ")).")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        if !pro.isPro {
                            Text("Study Pro adds these to your drills. Free drills cover the \(StudyAccess.starterDrinkIDs.count) starter classics, including your bar's spec of any of them.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Spec pack")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(result == nil ? "Cancel" : "Done") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if result == nil {
                        Button("Add to My Menu") {
                            withAnimation(Theme.spring) {
                                result = customDrinks.importPack(
                                    pack,
                                    isDeckDrink: library.isDeckDrink,
                                    isNameTaken: { library.isNameTaken($0) }
                                )
                            }
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
            .sensoryFeedback(.success, trigger: result)
        }
    }

    private func row(_ name: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.headline)
            Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
        }
    }

    private func resultText(_ result: SpecPackImportResult) -> String {
        switch (result.added, result.updated) {
        case (let a, 0): return "Added \(a) drink\(a == 1 ? "" : "s") to your menu"
        case (0, let u): return "Updated \(u) drink\(u == 1 ? "" : "s") on your menu"
        case (let a, let u): return "Added \(a), updated \(u) on your menu"
        }
    }
}

/// Reads a spec pack or backup file handed to the app (share sheet, Files,
/// AirDrop), including security-scoped URLs from the file picker.
enum IncomingFile {
    case specPack(SpecPack)
    case backup(AppBackup)
    case failed(String)

    static func read(_ url: URL) -> IncomingFile {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return .failed("Couldn't open that file.") }
        if let pack = try? SpecPackCodec.decode(data) { return .specPack(pack) }
        if let backup = try? AppBackupCodec.decode(data) { return .backup(backup) }
        do {
            _ = try SpecPackCodec.decode(data)
        } catch {
            return .failed((error as? LocalizedError)?.errorDescription ?? "That file isn't a spec pack or a backup.")
        }
        return .failed("That file isn't a spec pack or a backup.")
    }
}
