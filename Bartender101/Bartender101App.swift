import SwiftUI

@main
struct Bartender101App: App {
    @StateObject private var library = DrinkLibrary()
    @StateObject private var reviewStore = ReviewStore()
    @StateObject private var shiftLog = ShiftLogStore()
    @StateObject private var customDrinks = CustomDrinkStore()
    @StateObject private var ingredientCatalog = IngredientCatalog()
    @StateObject private var photoStore = PhotoStore()
    @StateObject private var pro = ProStore()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(library)
                .environmentObject(reviewStore)
                .environmentObject(shiftLog)
                .environmentObject(customDrinks)
                .environmentObject(ingredientCatalog)
                .environmentObject(photoStore)
                .environmentObject(pro)
                // House drinks On the Menu join the deck everywhere, and the
                // ingredient picker learns usual pours from the whole deck.
                .onAppear {
                    library.setCustomDrinks(customDrinks.drinks)
                    ingredientCatalog.learn(fromDeck: library.drinks)
                    ingredientCatalog.learn(fromHouseDrinks: customDrinks.drinks)
                }
                .onReceive(customDrinks.$drinks) { drinks in
                    library.setCustomDrinks(drinks)
                    ingredientCatalog.learn(fromHouseDrinks: drinks)
                }
        }
    }
}

/// Top-level tab layout. Search comes first because looking a drink up
/// mid-shift is the most time-sensitive thing the app does. The three drills
/// (Review, Speed Drill, Reverse) aren't tabs of their own — they're entry
/// points from Study — so the tab bar stays to the places you'd return to
/// repeatedly: search, study, building house drinks, your stats, and settings.
struct RootTabView: View {
    @AppStorage(SettingsKeys.hasSeenIntro) private var hasSeenIntro = false
    /// A spec pack or backup opened from outside the app, waiting to be shown.
    @State private var incoming: IncomingSheet?
    @State private var incomingError: String?

    private enum IncomingSheet: Identifiable {
        case pack(SpecPack)
        case backup(AppBackup)
        var id: String {
            switch self {
            case .pack(let p): return "pack-\(p.name)-\(p.createdAt.timeIntervalSince1970)"
            case .backup(let b): return "backup-\(b.createdAt.timeIntervalSince1970)"
            }
        }
    }

    var body: some View {
        TabView {
            NavigationStack { SearchView() }
                .tabItem { Label("Search", systemImage: "magnifyingglass") }

            NavigationStack { StudyHomeView() }
                .tabItem { Label("Study", systemImage: "rectangle.stack.fill") }

            NavigationStack { BuildView() }
                .tabItem { Label("Build", systemImage: "flask.fill") }

            NavigationStack { StatsView() }
                .tabItem { Label("Stats", systemImage: "chart.bar.fill") }

            NavigationStack { SettingsView() }
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
        }
        // First launch (or "Show intro again" in Settings).
        .fullScreenCover(isPresented: Binding(get: { !hasSeenIntro }, set: { if !$0 { hasSeenIntro = true } })) {
            IntroView { hasSeenIntro = true }
        }
        // A spec pack or backup opened from Messages, Mail, Files or AirDrop.
        .onOpenURL { url in
            switch IncomingFile.read(url) {
            case .specPack(let pack): incoming = .pack(pack)
            case .backup(let backup): incoming = .backup(backup)
            case .failed(let message): incomingError = message
            }
        }
        .sheet(item: $incoming) { sheet in
            switch sheet {
            case .pack(let pack): SpecPackImportView(pack: pack)
            case .backup(let backup): BackupRestoreView(backup: backup)
            }
        }
        .alert("Couldn't open that file", isPresented: Binding(get: { incomingError != nil }, set: { if !$0 { incomingError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(incomingError ?? "")
        }
    }
}
