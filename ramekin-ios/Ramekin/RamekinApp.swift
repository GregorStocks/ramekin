import SwiftUI
import UIKit

private extension Notification.Name {
    static let universalLinkReceived = Notification.Name("RamekinUniversalLinkReceived")
}

private final class UniversalLinkStore {
    static let shared = UniversalLinkStore()

    private var pendingURL: URL?

    private init() {}

    func submit(_ url: URL) {
        pendingURL = url
        NotificationCenter.default.post(name: .universalLinkReceived, object: url)
    }

    func consumePendingURL() -> URL? {
        defer { pendingURL = nil }
        return pendingURL
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        continue userActivity: NSUserActivity,
        restorationHandler: @escaping ([UIUserActivityRestoring]?) -> Void
    ) -> Bool {
        guard userActivity.activityType == NSUserActivityTypeBrowsingWeb,
              let url = userActivity.webpageURL else {
            return false
        }
        UniversalLinkStore.shared.submit(url)
        return true
    }
}

@main
struct RamekinApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()

    init() {
        // Keychain state survives reinstalls on the simulator, so UI tests
        // pass this argument to guarantee they start from the login screen.
        if ProcessInfo.processInfo.arguments.contains("--uitest-reset-auth") {
            RamekinAPI.shared.logout()
        }
        #if DEBUG
        // UI tests that aren't about the login form sign in over HTTP and
        // hand the app the session, so they skip typing into the login form.
        let environment = ProcessInfo.processInfo.environment
        if let serverURL = environment["RAMEKIN_UITEST_SERVER_URL"],
           let token = environment["RAMEKIN_UITEST_TOKEN"],
           let username = environment["RAMEKIN_UITEST_USERNAME"] {
            RamekinAPI.shared.adoptSession(serverURL: serverURL, token: token, username: username)
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appState)
        }
    }
}

/// Global app state shared across views
@MainActor
class AppState: ObservableObject {
    @Published private(set) var authState: AuthState = .signedOut
    var isLoggedIn: Bool { authState.isSignedIn }
    @Published var username: String = ""
    @Published var serverURL: String = ""
    @Published var pendingRecipeId: UUID?
    private var lastHandledUniversalLink: URL?
    private var lastHandledUniversalLinkAt = Date.distantPast
    private var universalLinkObserver: NSObjectProtocol?
    private var authExpiredObserver: NSObjectProtocol?

    init() {
        refreshState()
        universalLinkObserver = NotificationCenter.default.addObserver(
            forName: .universalLinkReceived,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let url = notification.object as? URL else { return }
            Task { @MainActor [weak self] in
                self?.handleUniversalLink(url)
            }
        }
        authExpiredObserver = NotificationCenter.default.addObserver(
            forName: .ramekinAuthExpired,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let rejectedToken = AuthExpiry.rejectedToken(from: notification) else { return }
            Task { @MainActor [weak self] in
                self?.handleAuthExpired(rejectedToken: rejectedToken)
            }
        }
        if let url = UniversalLinkStore.shared.consumePendingURL() {
            handleUniversalLink(url)
        }
    }

    deinit {
        if let universalLinkObserver {
            NotificationCenter.default.removeObserver(universalLinkObserver)
        }
        if let authExpiredObserver {
            NotificationCenter.default.removeObserver(authExpiredObserver)
        }
    }

    /// A request sent with `rejectedToken` got a 401. Only the session that
    /// sent it ends: a late 401 from before the user signed in again, or a
    /// repeat from the same burst, changes nothing.
    func handleAuthExpired(rejectedToken: String) {
        // Only a signed-in session can expire. Once expired, later 401s must
        // not clear credentials a new login may be saving right now.
        guard authState.isSignedIn, authState.afterRejection(of: rejectedToken) == .expired else { return }
        RamekinAPI.shared.logout()
        authState = .expired
        refreshState()
    }

    /// Re-read the session from the keychain. Signed out stays `.expired`
    /// when that's how the last session ended, so the login screen can say so.
    func refreshState() {
        if let token = RamekinAPI.shared.authToken, RamekinAPI.shared.serverURL != nil {
            authState = .signedIn(token: token)
        } else if authState != .expired {
            authState = .signedOut
        }
        username = KeychainHelper.shared.getUsername() ?? ""
        serverURL = KeychainHelper.shared.getServerURL() ?? ""
        let accountKey = AccountScope.currentAccountKey()
        TagFilterCache.migrateLegacyState(activeAccountKey: accountKey)
        ShoppingListStore.shared.setActiveAccountKey(accountKey)
        MealPlanStore.shared.setActiveAccountKey(accountKey)
    }

    func logout() {
        RamekinAPI.shared.logout()
        authState = .signedOut
        refreshState()
    }

    func handleUniversalLink(_ url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return
        }
        let parts = components.path.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count == 2, parts[0] == "recipes", let id = UUID(uuidString: String(parts[1])) else {
            return
        }
        let now = Date()
        if lastHandledUniversalLink == url, now.timeIntervalSince(lastHandledUniversalLinkAt) < 1 {
            return
        }
        lastHandledUniversalLink = url
        lastHandledUniversalLinkAt = now
        pendingRecipeId = id
    }
}

enum Tab: String, Hashable {
    case recipes
    case mealPlan
    case shopping
}

/// Where the user is lives in scene storage, so relaunching after iOS
/// terminates the app in the background comes back to the same tab, stack,
/// recipe scale and scroll position, shopping list scroll position, and
/// unsaved recipe form. Scene storage keys must be unique within a scene and a
/// recipe can be open on both stacks, so this view owns every key and hands
/// the tabs bindings.
struct ContentView: View {
    @EnvironmentObject var appState: AppState
    @SceneStorage("selectedTab") private var selectedTab: Tab = .recipes
    @SceneStorage("recipesPath") private var recipesPathData = Data()
    @SceneStorage("mealPlanPath") private var mealPlanPathData = Data()
    @SceneStorage("recipePlaces") private var recipePlacesData = Data()
    @SceneStorage("recipeFormDrafts") private var recipeFormDraftsData = Data()
    @SceneStorage("shoppingScrollItem") private var shoppingScrollItem = ""

    var body: some View {
        Group {
            if appState.isLoggedIn {
                TabView(selection: $selectedTab) {
                    RecipesTab(path: pathBinding(.recipes))
                        .tabItem {
                            Label("Recipes", systemImage: "book")
                        }
                        .tag(Tab.recipes)

                    MealPlanView(path: pathBinding(.mealPlan), isActive: selectedTab == .mealPlan)
                        .tabItem {
                            Label("Meal Plan", systemImage: "calendar")
                        }
                        .tag(Tab.mealPlan)

                    ShoppingListView(scrollItemId: $shoppingScrollItem)
                        .tabItem {
                            Label("Shopping", systemImage: "cart")
                        }
                        .tag(Tab.shopping)
                }
                .environment(\.recipePlaceMemory, recipePlaceMemory)
                .environment(\.recipeFormDraftMemory, recipeFormDraftMemory)
                // A link opened before the tabs exist (cold launch, or while
                // signed out) must still win over the restored tab.
                .onAppear {
                    if appState.pendingRecipeId != nil { selectedTab = .recipes }
                }
                .onChange(of: appState.pendingRecipeId) { id in
                    if id != nil { selectedTab = .recipes }
                }
                .task(id: appState.username) {
                    await pruneMissingRecipes()
                }
            } else {
                LoginView()
            }
        }
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
            guard let url = activity.webpageURL else { return }
            appState.handleUniversalLink(url)
        }
    }

    private enum Stack: CaseIterable {
        case recipes
        case mealPlan
    }

    private func path(_ stack: Stack) -> [NavigationDestination] {
        switch stack {
        case .recipes: return SceneRestoration.decodePath(recipesPathData)
        case .mealPlan: return SceneRestoration.decodePath(mealPlanPathData)
        }
    }

    private func setPath(_ path: [NavigationDestination], for stack: Stack) {
        let data = SceneRestoration.encodePath(path)
        switch stack {
        case .recipes: recipesPathData = data
        case .mealPlan: mealPlanPathData = data
        }
        pruneToOpenRecipes()
    }

    private func pathBinding(_ stack: Stack) -> Binding<[NavigationDestination]> {
        Binding(get: { path(stack) }, set: { setPath($0, for: stack) })
    }

    private var openRecipeIds: Set<UUID> {
        Set(Stack.allCases.flatMap { SceneRestoration.recipeIds(in: path($0)) })
    }

    private var recipePlaceMemory: RecipePlaceMemory {
        RecipePlaceMemory(
            stored: { SceneRestoration.decodePlaces(recipePlacesData)[$0] },
            remember: { id, place in
                var places = SceneRestoration.decodePlaces(recipePlacesData)
                places[id] = place
                recipePlacesData = SceneRestoration.encodePlaces(places)
            }
        )
    }

    private var recipeFormDraftMemory: RecipeFormDraftMemory {
        RecipeFormDraftMemory(
            stored: { mode in
                SceneRestoration.decodeDrafts(recipeFormDraftsData).first { $0.mode == mode }
            },
            remember: { mode, draft in
                let drafts = SceneRestoration.decodeDrafts(recipeFormDraftsData)
                let updated = SceneRestoration.replacingDraft(in: drafts, for: mode, with: draft)
                if updated != drafts {
                    recipeFormDraftsData = SceneRestoration.encodeDrafts(updated)
                }
            }
        )
    }

    private func pruneToOpenRecipes() {
        let open = openRecipeIds
        let places = SceneRestoration.decodePlaces(recipePlacesData)
        let prunedPlaces = SceneRestoration.prunedPlaces(places, keeping: open)
        if prunedPlaces != places {
            recipePlacesData = SceneRestoration.encodePlaces(prunedPlaces)
        }
        let drafts = SceneRestoration.decodeDrafts(recipeFormDraftsData)
        let prunedDrafts = SceneRestoration.prunedDrafts(drafts, keeping: open)
        if prunedDrafts != drafts {
            recipeFormDraftsData = SceneRestoration.encodeDrafts(prunedDrafts)
        }
    }

    /// A restored stack can name a recipe deleted by sync since, or one from
    /// another account after signing in as someone else; drop it so the user
    /// lands where they opened it from. Checks the local cache only, so it
    /// never waits on the network.
    @MainActor
    private func pruneMissingRecipes() async {
        let checked = openRecipeIds
        guard !checked.isEmpty, let accountKey = AccountScope.currentAccountKey() else { return }
        guard let existing = try? await RecipeCacheStore.shared.existingRecipeIds(
            Array(checked),
            accountKey: accountKey
        ) else {
            return
        }
        for stack in Stack.allCases {
            let current = path(stack)
            // A recipe opened while the cache was being checked wasn't asked
            // about; keep it.
            let pruned = SceneRestoration.prunedPath(current) { !checked.contains($0) || existing.contains($0) }
            if pruned != current {
                setPath(pruned, for: stack)
            }
        }
    }
}

struct RecipesTab: View {
    @EnvironmentObject var appState: AppState
    @Binding var path: [NavigationDestination]

    var body: some View {
        NavigationStack(path: $path) {
            RecipeListView { path.append(.recipe($0)) }
                .navigationDestination(for: NavigationDestination.self) { destination in
                    switch destination {
                    case .recipe(let id):
                        RecipeDetailView(recipeId: id)
                    case .settings:
                        SettingsView()
                    }
                }
        }
        .onAppear { consumePendingRecipeId() }
        .onChange(of: appState.pendingRecipeId) { _ in consumePendingRecipeId() }
    }

    private func consumePendingRecipeId() {
        guard let id = appState.pendingRecipeId else { return }
        path.append(NavigationDestination.recipe(id))
        appState.pendingRecipeId = nil
    }
}

#Preview {
    ContentView()
        .environmentObject(AppState())
}
