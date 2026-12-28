import SwiftUI

/// The picker's search results. Every load gets a generation token, so only
/// the latest one may publish or clear the spinner: a slow response to an
/// older query can't overwrite a newer one.
@MainActor
final class RecipePickerViewModel: ObservableObject {
    typealias ListRecipes = (_ query: String?) async throws -> [RecipeSummary]

    @Published private(set) var recipes: [RecipeSummary] = []
    @Published private(set) var isLoading = false
    @Published private(set) var error: String?

    private let listRecipes: ListRecipes
    private let freshen: () async -> Void
    private var generation = UUID()
    private var searchTask: Task<Void, Never>?
    private var lastSearchText = ""

    init(
        listRecipes: @escaping ListRecipes = RecipePickerViewModel.searchCachedRecipes,
        freshen: @escaping () async -> Void = RecipePickerViewModel.syncRecipeCache
    ) {
        self.listRecipes = listRecipes
        self.freshen = freshen
    }

    /// Brings the recipe cache up to date, through the same queue as the
    /// recipe list so the two never sync at once. A failure only means the
    /// picker keeps showing what the cache already had.
    static func syncRecipeCache() async {
        guard let accountKey = RecipeCacheStore.shared.currentAccountKey() else { return }
        do {
            try await RecipeSyncQueue.shared.run(
                fromStart: false,
                accountKey: accountKey,
                pageSize: 100,
                api: .live,
                cache: .live
            )
        } catch {
            DebugLogger.shared.log("Picker recipe sync failed: \(error.localizedDescription)", source: "RecipePicker")
        }
    }

    /// Shows what the cache has right away, then syncs it and shows the
    /// result for whatever is being searched by then: the picker can be the
    /// first screen opened after a recipe was added elsewhere.
    func start(searchText: String) async {
        await load(searchText: searchText)
        await freshen()
        guard !Task.isCancelled else { return }
        await load(searchText: lastSearchText)
    }

    /// Searches the synced recipe cache, like the recipe list: relevance
    /// when searching, newest-first when browsing. Only a cache that has
    /// nothing yet (no sync has landed) falls back to asking the server.
    nonisolated static func searchCachedRecipes(_ query: String?) async throws -> [RecipeSummary] {
        let store = RecipeCacheStore.shared
        if let accountKey = store.currentAccountKey() {
            let corpus = try await store.loadSearchCorpus(accountKey: accountKey)
            if !corpus.isEmpty {
                return await Task.detached(priority: .userInitiated) {
                    RecipeSearchSupport.execute(
                        corpus: corpus,
                        parsed: RecipeSearchSupport.parse(query ?? ""),
                        sortBy: nil,
                        sortDir: nil
                    )
                }.value
            }
        }
        return try await RecipesAPI.listRecipes(limit: 50, offset: 0, q: query).recipes
    }

    deinit {
        searchTask?.cancel()
    }

    /// Loads for a search-text change right away: the cache answers in
    /// milliseconds, so there is nothing to debounce.
    func searchTextChanged(_ text: String) {
        searchTask?.cancel()
        searchTask = Task { [weak self] in
            await self?.load(searchText: text)
        }
    }

    func cancelSearch() {
        searchTask?.cancel()
        searchTask = nil
    }

    func load(searchText: String) async {
        let generation = UUID()
        self.generation = generation
        if lastSearchText != searchText { recipes = [] }
        lastSearchText = searchText
        isLoading = true
        error = nil

        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let result = try await listRecipes(query.isEmpty ? nil : query)
            guard self.generation == generation else { return }
            recipes = result
        } catch {
            guard self.generation == generation else { return }
            if !CancellationSupport.isCancellation(error) && !Task.isCancelled {
                self.error = "Could not load recipes."
            }
        }
        isLoading = false
    }
}

struct RecipePickerSheet: View {
    let date: Date
    let mealType: MealType
    let onSelect: (RecipeSummary) throws -> Void

    @State private var failedSelection: RecipeSummary?
    @State private var saveError = ""

    private func select(_ recipe: RecipeSummary) {
        do {
            try onSelect(recipe)
            dismiss()
        } catch {
            failedSelection = recipe
            saveError = error.localizedDescription
        }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    @StateObject private var model = RecipePickerViewModel()

    // As in RecipeListView, .searchable must stay attached to a view that never
    // changes structural identity, or the search bar gets torn down whenever a
    // load/error/empty state swaps the hierarchy. Keep the List permanent and
    // overlay the status views.
    var body: some View {
        NavigationStack {
            List(model.recipes) { recipe in
                Button {
                    select(recipe)
                } label: {
                    RecipeRowView(recipe: recipe)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(recipe.title)
                .accessibilityHint("Adds to \(mealType.displayLabel)")
            }
            .listStyle(.plain)
            .overlay { statusOverlay }
            .safeAreaInset(edge: .bottom) {
                if let recipe = failedSelection {
                    VStack {
                        Text("Couldn’t add \(recipe.title). \(saveError)")
                        Button("Retry") { select(recipe) }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(.regularMaterial)
                }
            }
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Search recipes"
            )
            .onChange(of: searchText) { newValue in
                failedSelection = nil
                model.searchTextChanged(newValue)
            }
            .onDisappear {
                model.cancelSearch()
            }
            .navigationTitle("Add \(mealType.displayLabel)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .task { await model.start(searchText: searchText) }
        }
    }

    @ViewBuilder
    private var statusOverlay: some View {
        if model.isLoading && model.recipes.isEmpty {
            ProgressView("Loading recipes…")
        } else if let error = model.error, model.recipes.isEmpty {
            errorView(message: error)
        } else if model.recipes.isEmpty {
            VStack(spacing: 16) {
                Image(systemName: "magnifyingglass")
                    .scaledIconFont(size: 48)
                    .accessibilityHidden(true)
                    .foregroundColor(.secondary)
                Text("No recipes found")
                    .font(.title2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func errorView(message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .accessibilityHidden(true)
                .font(.largeTitle)
                .foregroundColor(.orange)
            Text(message)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            Button("Retry") {
                Task { await model.load(searchText: searchText) }
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview {
    RecipePickerSheet(date: Date(), mealType: .dinner) { _ in }
}
