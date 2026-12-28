import SwiftUI

struct RecipeDetailView: View {
    let recipeId: UUID

    @Environment(\.dismiss) var dismiss
    @Environment(\.recipeFormDraftMemory) var draftMemory
    @StateObject var viewModel: RecipeDetailViewModel
    @FocusState var customScaleFocused: Bool
    @State var cooking = false
    @State private var addedItems: Set<UUID> = []
    /// The edit form, and unsaved edits from before the app was terminated
    /// offered for resuming.
    @State var editFlow = RecipeFormDraftFlow.closed

    init(recipeId: UUID) {
        self.recipeId = recipeId
        _viewModel = StateObject(wrappedValue: RecipeDetailViewModel(recipeId: recipeId))
    }

    var isViewingHistoricalVersion: Bool {
        viewModel.isViewingHistoricalVersion
    }

    var actionsDisabledForHistoricalVersion: Bool {
        viewModel.actionsDisabledForHistoricalVersion
    }

    var isAiActionRunning: Bool {
        viewModel.isAiActionRunning
    }

    var canCompareSelectedVersions: Bool {
        viewModel.canCompareSelectedVersions
    }

    /// Separate from body so body stays small enough to type-check.
    private var scrollContent: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if viewModel.isLoading && viewModel.recipe == nil {
                    ProgressView()
                        .padding(.top, 100)
                } else if let error = viewModel.loadError, viewModel.recipe == nil {
                    errorView(message: error)
                } else if let recipe = viewModel.recipe {
                    recipeContent(recipe, proxy: proxy)
                }
            }
            .coordinateSpace(name: RecipeScrollAnchor.coordinateSpace)
            .modifier(RecipeScrollRestorationModifier(recipeId: recipeId, proxy: proxy))
        }
    }

    var body: some View {
        scrollContent
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(viewModel.recipe?.title ?? "Recipe")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let recipe = viewModel.recipe {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            editFlow.openFresh()
                            viewModel.activeSheet = .edit
                        } label: {
                            Label("Edit Recipe", systemImage: "pencil")
                        }
                        .disabled(actionsDisabledForHistoricalVersion)
                        Button {
                            viewModel.activeSheet = .reNormalize
                        } label: {
                            Label("Re-normalize…", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .disabled(actionsDisabledForHistoricalVersion)

                        Button {
                            viewModel.activeSheet = .editWithAI
                        } label: {
                            Label("Edit with AI…", systemImage: "wand.and.stars.inverse")
                        }
                        .disabled(actionsDisabledForHistoricalVersion)

                        Button {
                            Task { await viewModel.generatePhoto() }
                        } label: {
                            Label("Generate AI Photo", systemImage: "photo.badge.plus")
                        }
                        .disabled(actionsDisabledForHistoricalVersion)

                        exportMenu(for: recipe)
                            .disabled(actionsDisabledForHistoricalVersion)
                        Divider()
                        Button(role: .destructive) {
                            viewModel.showingDeleteConfirmation = true
                        } label: {
                            Label("Delete Recipe", systemImage: "trash")
                        }
                        .disabled(actionsDisabledForHistoricalVersion)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("More recipe actions")
                }
            }
        }
        .fullScreenCover(isPresented: $cooking) {
            if let recipe = viewModel.recipe {
                CookingView(recipe: recipe, scale: viewModel.recipeScale)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !addedItems.isEmpty && viewModel.activeSheet == nil {
                HStack {
                    Text("Added \(addedItems.count) to shopping list")
                    Button("Undo") {
                        ShoppingListStore.shared.undoRecipeAddition(addedItems)
                        addedItems = []
                    }
                    .frame(minHeight: 44)
                }
                .padding(.horizontal)
                .background(.regularMaterial, in: Capsule())
                .task(id: addedItems) {
                    try? await Task.sleep(nanoseconds: 8_000_000_000)
                    if !Task.isCancelled { addedItems = [] }
                }
            }
        }
        .sheet(item: $viewModel.activeSheet) { sheet in
            sheetContent(sheet)
        }
        .onChange(of: viewModel.activeSheet) { sheet in
            // However the edit form closes, its draft flow closes with it.
            if sheet != .edit { editFlow.close() }
        }
        .confirmationDialog("Delete Recipe", isPresented: $viewModel.showingDeleteConfirmation) {
            Button("Delete Recipe", role: .destructive) {
                Task {
                    if await viewModel.deleteRecipe() {
                        dismiss()
                    }
                }
            }
        } message: {
            Text("Are you sure you want to delete this recipe? This cannot be undone.")
        }
        .alert(
            viewModel.actionAlert?.title ?? "",
            isPresented: Binding(
                get: { viewModel.actionAlert != nil },
                set: { if !$0 { viewModel.actionAlert = nil } }
            ),
            presenting: viewModel.actionAlert
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { alert in
            Text(alert.message)
        }
        .alert(
            "Revert to this version?",
            isPresented: Binding(
                get: { viewModel.revertCandidate != nil },
                set: { if !$0 { viewModel.revertCandidate = nil } }
            ),
            presenting: viewModel.revertCandidate
        ) { version in
            Button("Cancel", role: .cancel) {
                viewModel.revertCandidate = nil
            }
            Button("Revert") {
                Task { await viewModel.revert(to: version) }
            }
        } message: { version in
            Text(
                "This will create a new current version with the content from "
                    + "\(formatDate(version.createdAt)). "
                    + "The current version will remain in history."
            )
        }
        .modifier(ExportPresentationModifier(
            shareItem: $viewModel.exportShareItem,
            errorMessage: $viewModel.exportError
        ))
        .task {
            editFlow.offer(draftMemory.stored(.edit(recipeId: recipeId)))
            await viewModel.loadRecipe()
        }
        .onChange(of: viewModel.isVersionHistoryExpanded) { isExpanded in
            if isExpanded && viewModel.versionHistory.isEmpty {
                Task { await viewModel.loadVersionHistory(force: true) }
            }
        }
        .modifier(RecipeScaleRestorationModifier(recipeId: recipeId, viewModel: viewModel))
    }

    @ViewBuilder
    private func sheetContent(_ sheet: RecipeDetailSheet) -> some View {
        switch sheet {
        case .addToShoppingList:
            if let recipe = viewModel.recipe {
                AddToShoppingListSheet(
                    recipe: recipe,
                    scale: viewModel.recipeScale,
                    isPresented: isPresented(sheet),
                    onAdded: { addedItems = $0 }
                )
            }
        case .addToMealPlan:
            if let recipe = viewModel.recipe {
                AddToMealPlanSheet(recipe: recipe, isPresented: isPresented(sheet))
            }
        case .editWithAI:
            if let recipe = viewModel.recipe {
                ProposalJobSheet(
                    recipeId: recipeId,
                    mode: .edit(photoIds: recipe.photoIds),
                    isPresented: isPresented(sheet)
                ) {
                    await viewModel.loadRecipe()
                }
            }
        case .reNormalize:
            ProposalJobSheet(recipeId: recipeId, mode: .normalize, isPresented: isPresented(sheet)) {
                await viewModel.loadRecipe()
            }
        case .edit:
            NavigationStack {
                RecipeFormView(
                    mode: .edit(recipeId: recipeId),
                    resuming: editFlow.resumingDraft,
                    onSaved: { Task { await viewModel.loadRecipe() } }
                )
            }
        case .compare:
            RecipeVersionCompareSheet(
                olderVersion: viewModel.comparedOlderVersion,
                newerVersion: viewModel.comparedNewerVersion,
                isLoading: viewModel.isLoadingCompare,
                error: viewModel.compareError,
                onClose: viewModel.closeCompareSheet
            )
        }
    }

    /// Whether `sheet` is the one showing, for sheets that close themselves.
    private func isPresented(_ sheet: RecipeDetailSheet) -> Binding<Bool> {
        Binding(
            get: { viewModel.activeSheet == sheet },
            set: { isShowing in
                if !isShowing && viewModel.activeSheet == sheet { viewModel.activeSheet = nil }
            }
        )
    }

    func resumeEdit() {
        editFlow.resume()
        viewModel.activeSheet = .edit
    }

    func discardResumableEdit() {
        draftMemory.remember(.edit(recipeId: recipeId), nil)
        editFlow.discard()
    }

    func setRecipeScale(_ value: Double) {
        viewModel.setRecipeScale(value)
    }

    func applyCustomScale() {
        customScaleFocused = false
        viewModel.applyCustomScale()
    }
}

/// Seeds the recipe's scale from the scene's restoration state and records
/// changes back. Kept as a ViewModifier so the detail view's body stays small
/// enough to type-check.
private struct RecipeScaleRestorationModifier: ViewModifier {
    let recipeId: UUID
    @ObservedObject var viewModel: RecipeDetailViewModel
    @Environment(\.recipePlaceMemory) private var placeMemory

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard let stored = placeMemory.stored(recipeId) else { return }
                viewModel.customScaleInput = stored.customInput
                viewModel.setRecipeScale(stored.scale)
            }
            .onChange(of: viewModel.recipeScale) { _ in rememberScale() }
            .onChange(of: viewModel.customScaleInput) { _ in rememberScale() }
    }

    private func rememberScale() {
        placeMemory.update(recipeId) { place in
            place.scale = viewModel.recipeScale
            place.customInput = viewModel.customScaleInput
        }
    }
}

/// Ids for the points a recipe's scroll position is restored to.
enum RecipeScrollAnchor {
    static let coordinateSpace = "recipe-detail-scroll"

    static func ingredient(_ index: Int) -> String { "ingredient-\(index)" }
    static func step(_ index: Int) -> String { "step-\(index)" }
}

private struct RecipeScrollAnchorPositionsKey: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]

    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Makes this view a point the recipe's scroll position is remembered by.
    func recipeScrollAnchor(_ id: String) -> some View {
        self.id(id).background(GeometryReader { geometry in
            Color.clear.preference(
                key: RecipeScrollAnchorPositionsKey.self,
                value: [id: geometry.frame(in: .named(RecipeScrollAnchor.coordinateSpace)).minY]
            )
        })
    }
}

/// Scrolls back to the ingredient or step the user left the recipe at, once
/// it has rendered, and records the topmost one in view as they scroll. The
/// iOS 16 target has no scrollPosition(id:), hence anchors and scrollTo.
private struct RecipeScrollRestorationModifier: ViewModifier {
    let recipeId: UUID
    let proxy: ScrollViewProxy
    @Environment(\.recipePlaceMemory) private var placeMemory
    @Environment(\.scenePhase) private var scenePhase
    @State private var hasAppeared = false
    /// Stored anchor still to scroll to; nothing is recorded until then.
    @State private var pendingAnchor: String?
    @State private var topAnchor: String?

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard !hasAppeared else { return }
                hasAppeared = true
                pendingAnchor = placeMemory.stored(recipeId)?.scrollAnchor
            }
            .onPreferenceChange(RecipeScrollAnchorPositionsKey.self) { positions in
                // Empty until the recipe has loaded and rendered.
                guard !positions.isEmpty else { return }
                if let anchor = pendingAnchor {
                    pendingAnchor = nil
                    // A recipe edited since may no longer have the anchor.
                    if positions[anchor] != nil {
                        topAnchor = anchor
                        // Next run loop, once this layout pass is done.
                        DispatchQueue.main.async { proxy.scrollTo(anchor, anchor: .top) }
                        return
                    }
                }
                topAnchor = SceneRestoration.topAnchor(positions)
            }
            // Writing scene storage re-renders every tab, so record only once
            // scrolling settles; leaving the foreground records at once.
            .task(id: topAnchor) {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard !Task.isCancelled else { return }
                rememberAnchor()
            }
            .onChange(of: scenePhase) { phase in
                if phase != .active { rememberAnchor() }
            }
    }

    private func rememberAnchor() {
        guard hasAppeared, pendingAnchor == nil,
              placeMemory.stored(recipeId)?.scrollAnchor != topAnchor else { return }
        placeMemory.update(recipeId) { $0.scrollAnchor = topAnchor }
    }
}

struct PhotoCarouselView: View {
    let photoIds: [UUID]

    var body: some View {
        TabView {
            ForEach(Array(photoIds.enumerated()), id: \.element) { index, photoId in
                AuthenticatedImage(url: photoURL(for: photoId))
                    .clipped()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Recipe photo \(index + 1) of \(photoIds.count)")
                    .accessibilityAddTraits(.isImage)
            }
        }
        .tabViewStyle(.page)
    }

    private func photoURL(for photoId: UUID) -> URL? {
        guard let baseURL = RamekinAPI.shared.serverURL else { return nil }
        return URL(string: "\(baseURL)/api/photos/\(photoId.uuidString)")
    }
}

#Preview {
    NavigationStack {
        RecipeDetailView(recipeId: UUID())
    }
}
