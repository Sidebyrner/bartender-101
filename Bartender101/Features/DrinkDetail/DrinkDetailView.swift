import SwiftUI
import UIKit

/// The per-drink recipe page, reached from Search and Stats. It reads top to
/// bottom in the order you make the drink — glass and ice, then each pour in
/// cheapest-first order (`PourOrder`), then the method, the top, and the
/// garnish — so a glance down mid-shift lands on the next thing to do.
///
/// Scaling (Shot/1×/2×/Batch, servings, oz/ml) and "Made it" live in a bar
/// pinned to the bottom of the screen within thumb reach. "Made it" logs the
/// drink to tonight's shift at whatever scale is on screen (`ShiftLogStore`).
/// The toolbar's Flashcard button opens the same drink as a flippable study
/// card. The screen stays awake while this page is open.
struct DrinkDetailView: View {
    let drink: Drink
    @EnvironmentObject private var library: DrinkLibrary
    @EnvironmentObject private var pro: ProStore
    @EnvironmentObject private var shiftLog: ShiftLogStore
    @EnvironmentObject private var customDrinks: CustomDrinkStore
    @EnvironmentObject private var photoStore: PhotoStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(SettingsKeys.measurementUnit) private var unitRaw = MeasurementUnit.oz.rawValue
    @AppStorage(SettingsKeys.bartendingMode) private var barMode = true
    @State private var servings: Double = 1
    @State private var batchMode = false
    @State private var showFlashcard = false
    /// The spec open in the builder — a riff on this drink, or this house
    /// drink (or a copy of it) being edited.
    @State private var builderDrink: BuilderTarget?
    @State private var showDeleteConfirm = false
    @State private var showRevertConfirm = false
    @State private var paywall: PaywallReason?
    /// The entry just logged, while Undo is still offered.
    @State private var lastLogged: MadeDrink?
    @State private var undoTimeout: Task<Void, Never>?

    private struct BuilderTarget: Identifiable {
        let drink: CustomDrink
        let isNew: Bool
        var id: String { drink.id }
    }

    /// The house drink behind this page, if it is one. Read live from the
    /// store so edits and stage moves show up without leaving the page.
    private var house: CustomDrink? { customDrinks.drink(id: drink.id) }

    /// The bar's own spec of this deck drink, if one has been made.
    private var ourSpec: CustomDrink? {
        guard house == nil else { return nil }
        return customDrinks.drinks.filter { $0.overridesDrinkID == drink.id }.max { $0.updatedAt < $1.updatedAt }
    }

    /// What the page renders: the latest house spec (as the deck drink, when
    /// it's our spec of one), or the deck drink as currently served.
    private var spec: Drink {
        if let house {
            if let target = house.overridesDrinkID, let original = library.deckSpec(id: target) {
                return house.asOverride(of: original)
            }
            return house.asDrink()
        }
        return library.drink(id: drink.id) ?? drink
    }

    private var canCreate: Bool { StudyAccess.canCreateHouseDrink(existing: customDrinks.drinks, isPro: pro.isPro) }

    /// Opens the builder on a new drink, or the paywall at the free limit.
    private func startNew(_ make: @autoclosure () -> CustomDrink) {
        if canCreate { builderDrink = BuilderTarget(drink: make(), isNew: true) } else { paywall = .houseDrinks }
    }

    private var unit: MeasurementUnit { MeasurementUnit(rawValue: unitRaw) ?? .oz }
    private var metrics: BarMetrics { BarMetrics(isOn: barMode, typeSize: typeSize) }

    private var staged: [(stage: PourStage, ingredient: RecipeScaler.ScaledIngredient)] {
        PourOrder.ordered(RecipeScaler.scaledIngredients(for: spec, servings: servings), method: spec.method)
    }

    private var rinses: [RecipeScaler.ScaledIngredient] { staged.filter { $0.stage == .glass }.map(\.ingredient) }
    private var pours: [RecipeScaler.ScaledIngredient] { staged.filter { $0.stage != .glass && $0.stage != .finish }.map(\.ingredient) }
    private var finishes: [RecipeScaler.ScaledIngredient] { staged.filter { $0.stage == .finish }.map(\.ingredient) }

    private var batchWaterOz: Double {
        Dilution.batchWaterOz(scaledIngredients: staged.map(\.ingredient), method: spec.method)
    }

    private var hasGarnish: Bool {
        let garnish = spec.garnish.trimmingCharacters(in: .whitespaces).lowercased()
        return !garnish.isEmpty && garnish != "none"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: barMode ? 28 : 20) {
                header
                if let house {
                    HouseDrinkPanel(drink: house, metrics: metrics)
                }
                if house == nil, library.houseSpecIDs.contains(drink.id), let original = library.deckSpec(id: drink.id) {
                    OurSpecNote(original: original)
                }
                glassAndIce

                section("Pour") {
                    VStack(spacing: 0) {
                        ForEach(Array(pours.enumerated()), id: \.element.id) { index, ingredient in
                            if index > 0 { Divider() }
                            PourRow(step: index + 1, amount: amountLabel(ingredient), name: ingredient.name, metrics: metrics)
                        }
                    }
                }

                section("Method") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(BuildSteps.methodLines(for: spec), id: \.self) { line in
                            StepLine(text: line, systemImage: "arrow.right", metrics: metrics)
                        }
                        if batchMode && batchWaterOz > 0 {
                            StepLine(
                                text: "Batched: add \(Measure.label(oz: batchWaterOz, unit: unit)) water for dilution",
                                systemImage: "drop.fill",
                                metrics: metrics
                            )
                            .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                }

                if !finishes.isEmpty {
                    section("Top") {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(finishes) { ingredient in
                                StepLine(text: finishLine(ingredient), systemImage: "arrow.up.to.line", metrics: metrics)
                            }
                        }
                    }
                }

                if hasGarnish {
                    section("Garnish") {
                        StepLine(text: spec.garnish, systemImage: "leaf.fill", metrics: metrics)
                    }
                }

                if !spec.notes.isEmpty {
                    section("Notes") {
                        Text(spec.notes)
                            .font(barMode ? .title3 : .body)
                            .foregroundStyle(.secondary)
                    }
                }

                // Only once there's something to show — photos are optional.
                if !photoStore.photos(for: spec.id).isEmpty {
                    section("Your Photos") {
                        PhotoStrip(scope: .drink(spec.id), height: barMode ? 150 : 120)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding()
            .readableWidth()
        }
        .safeAreaInset(edge: .bottom) {
            ScalePanel(
                servings: $servings,
                batchMode: $batchMode,
                unitRaw: $unitRaw,
                batchEligible: Dilution.percent(for: spec.method) > 0,
                metrics: metrics,
                madeTonight: madeTonight,
                justLogged: lastLogged != nil,
                onMadeIt: logMadeDrink,
                onUndo: undoLastLog
            )
            .sensoryFeedback(.success, trigger: shiftLog.entries.count) { old, new in new > old }
        }
        // Bartending Mode sets a text-size floor for the whole page — the
        // pinned bar included, which is why this sits outside the safe-area
        // inset rather than on the scroll view.
        .dynamicTypeSize(metrics.dynamicTypeRange)
        .animation(Theme.spring, value: servings)
        .animation(Theme.spring, value: batchMode)
        .navigationTitle(spec.name)
        .navigationBarTitleDisplayMode(.inline)
        // The bottom bar needs the room; Back returns to the tabs.
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showFlashcard = true
                } label: {
                    Label("Flashcard", systemImage: "rectangle.on.rectangle.angled")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if let house {
                    Menu {
                        Button {
                            builderDrink = BuilderTarget(drink: house, isNew: false)
                        } label: {
                            Label("Edit", systemImage: "pencil")
                        }
                        if !house.isOverride {
                            Button {
                                if canCreate, let copy = customDrinks.duplicate(id: house.id) {
                                    builderDrink = BuilderTarget(drink: copy, isNew: false)
                                } else if !canCreate {
                                    paywall = .houseDrinks
                                }
                            } label: {
                                Label("Duplicate as New Version", systemImage: "plus.square.on.square")
                            }
                        }
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    } label: {
                        Label("House drink", systemImage: "ellipsis.circle")
                    }
                } else {
                    Menu {
                        if let ourSpec {
                            Button {
                                builderDrink = BuilderTarget(drink: ourSpec, isNew: false)
                            } label: {
                                Label("Edit Our Spec", systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                showRevertConfirm = true
                            } label: {
                                Label("Back to the App's Spec", systemImage: "arrow.uturn.backward")
                            }
                        } else if library.isDeckDrink(id: drink.id) {
                            Button {
                                startNew(DrinkTemplates.ourSpec(of: drink))
                            } label: {
                                Label("Make This Our Spec", systemImage: "checkmark.seal")
                            }
                        }
                        Button {
                            startNew(DrinkTemplates.riff(on: drink))
                        } label: {
                            Label("Riff on This", systemImage: "arrow.triangle.branch")
                        }
                    } label: {
                        Label("Spec options", systemImage: "ellipsis.circle")
                    }
                }
            }
        }
        .sheet(item: $builderDrink) { target in
            NavigationStack {
                DrinkBuilderView(drink: target.drink, isNew: target.isNew) {}
            }
        }
        .sheet(item: $paywall) { reason in ProPaywallView(reason: reason) }
        .confirmationDialog("Go back to the app's spec?", isPresented: $showRevertConfirm, titleVisibility: .visible) {
            Button("Remove Our Spec", role: .destructive) {
                if let ourSpec { customDrinks.delete(id: ourSpec.id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your bar's version of the \(drink.name) is deleted, and the app's spec comes back everywhere, drills included.")
        }
        .confirmationDialog("Delete \(spec.name)?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("Delete House Drink", role: .destructive) {
                customDrinks.delete(id: drink.id)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Its tasting log goes with it. Drinks already in the shift log stay there.")
        }
        .drinkPhotoButton(for: spec)
        .animation(Theme.spring, value: photoStore.photos(for: spec.id).isEmpty)
        .navigationDestination(isPresented: $showFlashcard) {
            FlashcardView(drink: spec)
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            undoTimeout?.cancel()
        }
    }

    private var madeTonight: Int {
        shiftLog.tonight()?.entries.filter { $0.drinkID == spec.id }.count ?? 0
    }

    private func logMadeDrink() {
        lastLogged = shiftLog.record(drink: spec, servings: servings, batchMode: batchMode, unit: unit)
        undoTimeout?.cancel()
        undoTimeout = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            lastLogged = nil
        }
    }

    private func undoLastLog() {
        guard let lastLogged else { return }
        shiftLog.remove(id: lastLogged.id)
        undoTimeout?.cancel()
        self.lastLogged = nil
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(spec.name)
                .font(metrics.titleFont)
            HStack(spacing: 6) {
                if spec.tags.contains(.house) {
                    Label("House", systemImage: "flask.fill")
                        .font((barMode ? Font.body : .caption).weight(.bold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.accentColor))
                        .foregroundStyle(.white)
                }
                Text("\(spec.family.displayName) · \(spec.method.displayName)")
                    .font(barMode ? .title3 : .subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var glassAndIce: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Side by side while two tiles still fit; stacked at accessibility
            // sizes, where "Crushed" alone is wider than half the screen.
            let tiles = metrics.stacksPourRow
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(spacing: 12))
            tiles {
                SpecTile(label: "Glass", value: spec.glass.displayName, systemImage: "wineglass", metrics: metrics)
                SpecTile(label: "Ice", value: spec.ice.displayName, systemImage: iceSymbol, metrics: metrics)
            }
            ForEach(rinses) { rinse in
                StepLine(text: "Rinse the glass with \(rinse.name.lowercased()), discard", systemImage: "drop", metrics: metrics)
            }
        }
    }

    private var iceSymbol: String {
        switch spec.ice {
        case .cubed, .largeCube: return "cube.fill"
        case .crushed: return "snowflake"
        case .none: return "xmark.circle"
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: barMode ? 12 : 8) {
            Text(title.uppercased())
                .font(metrics.sectionLabelFont)
                .tracking(1.5)
                .foregroundStyle(Color.accentColor)
            content()
        }
    }

    private func amountLabel(_ ingredient: RecipeScaler.ScaledIngredient) -> String {
        if let amountOz = ingredient.amountOz, ingredient.unit == .oz {
            return Measure.label(oz: amountOz, unit: unit)
        }
        return ingredient.countLabel ?? ""
    }

    private func finishLine(_ ingredient: RecipeScaler.ScaledIngredient) -> String {
        switch ingredient.unit {
        case .topWith: return "Top with \(ingredient.name.lowercased())"
        case .splash: return "Splash of \(ingredient.name.lowercased())"
        default:
            if let amountOz = ingredient.amountOz {
                return "Top with \(Measure.label(oz: amountOz, unit: unit)) \(ingredient.name.lowercased())"
            }
            return "Top with \(ingredient.name.lowercased())"
        }
    }
}

/// One numbered pour: step number, the amount in big type, then what to pour.
private struct PourRow: View {
    let step: Int
    let amount: String
    let name: String
    let metrics: BarMetrics

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(step)")
                .font(metrics.stepBadgeFont)
                .foregroundStyle(.white)
                .frame(width: metrics.stepBadgeSize, height: metrics.stepBadgeSize)
                .background(Circle().fill(Theme.accentGradient()))
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + metrics.scaled(6) }

            // Amount beside the ingredient while a column that wide still
            // leaves room to read it; stacked at accessibility sizes, where a
            // fixed column would only shrink the amount back down again. One
            // set of children either way, so the amount keeps its identity —
            // and its numeric transition — across the switch.
            let layout = metrics.stacksPourRow
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))

            layout {
                Text(amount)
                    .font(metrics.amountFont)
                    .contentTransition(.numericText())
                    .lineLimit(metrics.stacksPourRow ? nil : 1)
                    .minimumScaleFactor(metrics.stacksPourRow ? 1 : 0.5)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: metrics.stacksPourRow ? nil : metrics.amountColumnWidth, alignment: .leading)

                Text(name)
                    .font(metrics.ingredientFont)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, metrics.rowPadding)
        .accessibilityElement(children: .combine)
    }
}

private struct StepLine: View {
    let text: String
    let systemImage: String
    let metrics: BarMetrics

    var body: some View {
        Label {
            Text(text)
                .font(metrics.stepFont)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: systemImage)
                .font(metrics.stepFont)
                .foregroundStyle(Color.accentColor)
        }
    }
}

private struct SpecTile: View {
    let label: String
    let value: String
    let systemImage: String
    let metrics: BarMetrics

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(label.uppercased(), systemImage: systemImage)
                .font(metrics.sectionLabelFont)
                .foregroundStyle(Color.accentColor)
            Text(value)
                .font(metrics.tileValueFont)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Damped: padding that grew at the full text rate would push a pair of
        // tiles past the screen before the text itself did.
        .padding(metrics.scaledControl(metrics.isOn ? 16 : 12))
        .cardSurface(cornerRadius: 14)
        .accessibilityElement(children: .combine)
    }
}

/// Shown on a deck drink served as the bar's own spec: says so, and keeps the
/// app's original one a tap away for comparison.
private struct OurSpecNote: View {
    let original: Drink
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Your bar's spec", systemImage: "checkmark.seal.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.accentColor)
            DisclosureGroup("The app's spec", isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(original.ingredients) { ingredient in
                        Text(ingredient.name + (ingredient.amountOz.map { " · " + Measure.label(oz: $0, unit: .oz) } ?? ""))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if !original.garnish.isEmpty {
                        Text("Garnish: " + original.garnish).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
            }
            .font(.subheadline)
        }
        .padding(14)
        .cardSurface(cornerRadius: 16, elevated: false)
    }
}
