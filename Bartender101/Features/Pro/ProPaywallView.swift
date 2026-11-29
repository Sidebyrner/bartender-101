import SwiftUI

/// Why Study Pro is being offered, so the sheet can lead with what the
/// person just tried to do.
enum PaywallReason: Identifiable {
    case drills
    case houseDrinks
    case exportPack
    case settings

    var id: Self { self }

    var headline: String {
        switch self {
        case .drills: return "Drill every drink, not just the starters"
        case .houseDrinks: return "Build as many house drinks as you need"
        case .exportPack: return "Send your specs to your whole team"
        case .settings: return "Study Pro"
        }
    }
}

/// The one-time Study Pro offer. No subscription, no account: one purchase on
/// this Apple ID, restorable on any device.
struct ProPaywallView: View {
    let reason: PaywallReason
    @EnvironmentObject private var pro: ProStore
    @EnvironmentObject private var library: DrinkLibrary
    @Environment(\.dismiss) private var dismiss

    private var features: [(icon: String, title: String, detail: String)] {
        [
            ("rectangle.stack.fill", "Drill the whole deck",
             "Spaced Review, Speed Drill and Name That Drink on all \(library.drinks.count) drinks, your house drinks and your bar's specs. Free covers \(StudyAccess.starterDrinkIDs.count) starters."),
            ("square.and.arrow.up.fill", "Share your spec book",
             "Export your menu as a spec pack. New hires open it on their phone, free, and start drilling your bar's specs."),
            ("flask.fill", "Unlimited house drinks",
             "Build, test and put on the menu as many drinks as you like. Free covers \(StudyAccess.freeHouseDrinkLimit)."),
        ]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Study Pro")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                        Text(reason.headline)
                            .font(.system(.title, design: .rounded, weight: .bold))
                            .fixedSize(horizontal: false, vertical: true)
                        Text("One purchase. No subscription.")
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(features, id: \.title) { feature in
                            HStack(alignment: .top, spacing: 14) {
                                IconTile(systemImage: feature.icon, tint: .accentColor, size: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(feature.title).font(.headline)
                                    Text(feature.detail)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }

                    if pro.isPro {
                        Label("Study Pro is unlocked. Thanks!", systemImage: "checkmark.seal.fill")
                            .font(.headline)
                            .foregroundStyle(.green)
                    } else {
                        VStack(spacing: 12) {
                            Button {
                                Task { await pro.purchase() }
                            } label: {
                                HStack {
                                    if pro.isPurchasing { ProgressView().tint(.white) }
                                    Text(pro.displayPrice.map { "Unlock for \($0)" } ?? "Unlock Study Pro")
                                        .font(.headline)
                                }
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .foregroundStyle(.white)
                                .background(Capsule().fill(Theme.accentGradient()))
                            }
                            .buttonStyle(.pressable(scale: 0.97))
                            .disabled(pro.isPurchasing)

                            Button("Restore Purchases") {
                                Task { await pro.restore() }
                            }
                            .font(.subheadline)

                            if let message = pro.message {
                                Text(message)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }

                    Text("Search, scaling, Bar Mode, the shift log and importing spec packs stay free.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(24)
                .readableWidth()
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .onChange(of: pro.isPro) { _, unlocked in
                if unlocked { dismiss() }
            }
        }
        .presentationDragIndicator(.visible)
    }
}
