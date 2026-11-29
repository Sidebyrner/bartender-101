import SwiftUI

/// Confirms restoring a backup, which replaces what's on this phone.
struct BackupRestoreView: View {
    let backup: AppBackup
    @EnvironmentObject private var customDrinks: CustomDrinkStore
    @EnvironmentObject private var reviewStore: ReviewStore
    @EnvironmentObject private var shiftLog: ShiftLogStore
    @Environment(\.dismiss) private var dismiss
    @State private var restored = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Made", value: backup.createdAt.formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("House drinks", value: "\(backup.customDrinks.count)")
                    LabeledContent("Cards studied", value: "\(backup.reviewStates.count)")
                    LabeledContent("Logged drinks", value: "\(backup.shiftLog.count)")
                } footer: {
                    Text("Restoring replaces the house drinks, study progress and shift log on this phone with the backup's. Photos aren't part of backups.")
                }

                Section {
                    if restored {
                        Label("Restored", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button("Replace My Data With This Backup", role: .destructive) {
                            AppBackupRestore.restore(backup, customDrinks: customDrinks, reviewStore: reviewStore, shiftLog: shiftLog)
                            withAnimation(Theme.spring) { restored = true }
                        }
                    }
                }
            }
            .navigationTitle("Restore backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(restored ? "Done" : "Cancel") { dismiss() }
                }
            }
            .sensoryFeedback(.success, trigger: restored)
        }
    }
}

/// Settings rows for spec packs and backups: share your menu (Study Pro),
/// open a pack someone sent you (free), and back up or restore everything.
struct SharingSettingsSections: View {
    @EnvironmentObject private var customDrinks: CustomDrinkStore
    @EnvironmentObject private var reviewStore: ReviewStore
    @EnvironmentObject private var shiftLog: ShiftLogStore
    @EnvironmentObject private var pro: ProStore
    @AppStorage(SettingsKeys.specPackName) private var packName = ""
    @State private var paywall: PaywallReason?
    @State private var importing = false
    @State private var opened: IncomingSheetItem?
    @State private var error: String?

    private struct IncomingSheetItem: Identifiable {
        let file: IncomingFile
        let id = UUID()
    }

    private var menuCount: Int { customDrinks.drinks.filter { $0.stage == .onMenu }.count }

    private var pack: SpecPack {
        SpecPack.fromMenu(customDrinks.drinks, name: packName.trimmingCharacters(in: .whitespaces).isEmpty ? "Our specs" : packName)
    }

    var body: some View {
        Section {
            TextField("Bar or menu name", text: $packName)
                .textInputAutocapitalization(.words)
            if pro.isPro {
                if menuCount > 0, let url = try? SpecPackCodec.writeTemporaryFile(pack) {
                    ShareLink(item: url) {
                        Label("Share \(menuCount) Drink\(menuCount == 1 ? "" : "s") as a Spec Pack", systemImage: "square.and.arrow.up")
                    }
                } else {
                    Label("Put drinks on the menu in Build to share them", systemImage: "square.and.arrow.up")
                        .foregroundStyle(.secondary)
                }
            } else {
                Button {
                    paywall = .exportPack
                } label: {
                    Label("Share My Menu as a Spec Pack", systemImage: "lock.fill")
                }
            }
            Button {
                importing = true
            } label: {
                Label("Open a Spec Pack", systemImage: "tray.and.arrow.down")
            }
        } header: {
            Text("Spec packs")
        } footer: {
            Text("A spec pack is your menu as one file: house drinks and your spec of any classic. Send it to new hires; they open it free and drill your bar's specs.")
        }

        Section {
            if let url = try? AppBackupCodec.writeTemporaryFile(
                AppBackup(customDrinks: customDrinks.drinks, reviewStates: reviewStore.states, shiftLog: shiftLog.entries)
            ) {
                ShareLink(item: url) {
                    Label("Back Up My Data", systemImage: "externaldrive.badge.plus")
                }
            }
            Button {
                importing = true
            } label: {
                Label("Restore From a Backup", systemImage: "arrow.counterclockwise")
            }
        } header: {
            Text("Backup")
        } footer: {
            Text("Saves your house drinks, study progress and shift log to one file: keep it in Files or iCloud Drive and restore it on a new phone. Photos aren't included.")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.specPack, .appBackup, .json]) { result in
            switch result {
            case .success(let url):
                let file = IncomingFile.read(url)
                if case .failed(let message) = file { error = message } else { opened = IncomingSheetItem(file: file) }
            case .failure:
                error = "Couldn't open that file."
            }
        }
        .sheet(item: $opened) { item in
            switch item.file {
            case .specPack(let pack): SpecPackImportView(pack: pack)
            case .backup(let backup): BackupRestoreView(backup: backup)
            case .failed: EmptyView()
            }
        }
        .sheet(item: $paywall) { reason in ProPaywallView(reason: reason) }
        .alert("Couldn't open that file", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }
}

/// The Study Pro row in Settings.
struct ProSettingsSection: View {
    @EnvironmentObject private var pro: ProStore
    @State private var paywall: PaywallReason?

    var body: some View {
        Section {
            if pro.isPro {
                Label("Study Pro unlocked", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
            } else {
                Button {
                    paywall = .settings
                } label: {
                    LabeledContent {
                        Text(pro.displayPrice ?? "")
                    } label: {
                        Label("Unlock Study Pro", systemImage: "star.fill")
                    }
                }
            }
            Button("Restore Purchases") {
                Task { await pro.restore() }
            }
            if let message = pro.message {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("Study Pro")
        } footer: {
            Text("One purchase, no subscription: drills on every drink, unlimited house drinks, and sharing your menu as a spec pack.")
        }
        .sheet(item: $paywall) { reason in ProPaywallView(reason: reason) }
    }
}
