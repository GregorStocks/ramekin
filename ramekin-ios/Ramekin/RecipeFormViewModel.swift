import Combine
import Foundation
import PhotosUI
import SwiftUI

struct RecipeFormViewAPIClient {
    var updateRecipe: (_ id: UUID, _ request: UpdateRecipeRequest) async throws -> Void
    var getRecipe: (_ id: UUID) async throws -> RecipeResponse
    var syncTags: (_ cursor: Int64?) async throws -> SyncTagsResponse
    var uploadPhoto: (_ fileURL: URL) async throws -> UploadPhotoResponse
    /// Starts a text import job; returns its id.
    var importFromText: (_ text: String) async throws -> UUID = {
        try await ImportAPI.importFromText(importFromTextRequest: ImportFromTextRequest(text: $0)).jobId
    }
    var importFromPhotos: (_ photoIds: [UUID]) async throws -> UUID = {
        try await ImportAPI.importFromPhotos(importFromPhotosRequest: ImportFromPhotosRequest(photoIds: $0)).jobId
    }
    var getScrape: (_ id: UUID) async throws -> ScrapeJobResponse = {
        try await ScrapeAPI.getScrape(id: $0)
    }

    static let live = RecipeFormViewAPIClient(
        updateRecipe: {
            try await RecipesAPI.updateRecipe(id: $0, updateRecipeRequest: $1)
        },
        getRecipe: {
            try await RecipesAPI.getRecipe(id: $0)
        },
        syncTags: {
            try await SyncAPI.syncTags(cursor: $0)
        },
        uploadPhoto: {
            try await PhotosAPI.upload(file: $0)
        }
    )
}

/// Where an edit form is in loading the recipe it edits. The form is only
/// shown, and so only editable, once the recipe has loaded.
enum RecipeFormLoadState: Equatable {
    case loading
    case failed(String)
    case loaded
}

@MainActor
final class RecipeFormViewModel: ObservableObject {
    let mode: RecipeFormMode

    @Published var formData: RecipeFormData
    @Published var availableTags: [SyncTag] = []
    @Published var selectedTagNamespace: String?
    @Published var newTagValue = ""
    @Published var newNamespace = ""
    @Published var isSaving = false
    /// Create forms have nothing to load, so they start loaded.
    @Published private(set) var loadState: RecipeFormLoadState
    /// A failed save or import. Load failures live in `loadState` and
    /// photo upload failures in `photoUploadError`.
    @Published var error: String?
    @Published var photoUploadError: String?
    @Published var selectedPhotoItems: [PhotosPickerItem] = []
    @Published var isUploadingPhoto = false
    @Published var recipeText = ""
    @Published var isImporting = false
    /// The import job, once the server has accepted the text or pages.
    @Published private(set) var importJobId: UUID?
    /// The imported recipe, once the job has saved it.
    @Published private(set) var importedRecipeId: UUID?
    /// Polling the import job failed, so whether it saved the recipe is
    /// unknown: Import follows the same job again, and the input counts as
    /// unsaved until it's accounted for.
    @Published private(set) var lostTrackOfImport = false
    /// The import job's steps, as last polled.
    @Published var importSteps: [StepState] = []
    var pollIntervalNanoseconds: UInt64 = 1_000_000_000
    /// A resumed edit started from an older version than the one now saved,
    /// so saving will replace someone else's changes.
    @Published var resumedOverNewerVersion = false

    /// The form as last loaded, to tell whether the user has
    /// edited anything since.
    private var savedFormData: RecipeFormData
    private let api: RecipeFormViewAPIClient
    /// Set while a resumed edit waits for the saved recipe to compare with.
    private var resumedEditVersionId: UUID?
    private var isResumingEdit = false

    init(mode: RecipeFormMode, resuming resumed: RecipeFormDraft? = nil, api: RecipeFormViewAPIClient = .live) {
        self.mode = mode
        self.api = api
        _loadState = Published(initialValue: mode == .create ? .loaded : .loading)
        // One shared value: each RecipeFormData() starts with a fresh
        // ingredient row id, so two defaults would never compare equal.
        let initialFormData = RecipeFormData()
        _formData = Published(initialValue: resumed?.form ?? initialFormData)
        savedFormData = initialFormData
        if let resumed {
            recipeText = resumed.recipeText
            if let jobId = resumed.lostImportJobId {
                importJobId = jobId
                lostTrackOfImport = true
            }
            if case .edit = mode {
                isResumingEdit = true
                resumedEditVersionId = resumed.form.expectedVersionId
            }
        }
    }
}

extension RecipeFormViewModel {
    /// Whether closing the form would throw away the user's work. In create
    /// mode that's text or pages the server hasn't yet accepted as a job (a
    /// running job saves the recipe without the form); a photo still
    /// uploading counts in either mode.
    var hasUnsavedChanges: Bool {
        if isUploadingPhoto { return true }
        return switch mode {
        case .create:
            (importJobId == nil || lostTrackOfImport)
                && (!recipeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !formData.photoIds.isEmpty)
        case .edit:
            formData != savedFormData
        }
    }

    /// The form to keep if the app is terminated, or nil when there's nothing
    /// to lose. A photo mid-upload isn't kept; photos already added are.
    var resumableDraft: RecipeFormDraft? {
        guard hasUnsavedChanges else { return nil }
        return RecipeFormDraft(
            mode: mode,
            form: formData,
            recipeText: recipeText,
            lostImportJobId: lostTrackOfImport ? importJobId : nil
        )
    }

    /// Only edits save from the form; a new recipe is imported from text or photos.
    var canSave: Bool {
        guard case .edit = mode else { return false }
        return loadState == .loaded
            && !formData.title.trimmingCharacters(in: .whitespaces).isEmpty
            && !formData.instructions.trimmingCharacters(in: .whitespaces).isEmpty
            && formData.expectedVersionId != nil
            && !isSaving
            // Saving mid-upload would drop the photo being uploaded.
            && !isUploadingPhoto
    }

    /// Input is locked while a job runs and after it succeeds. It
    /// stays locked after losing track of a job too: Check Again follows
    /// that job, so edits made now would be silently dropped.
    var canEditRecipeText: Bool {
        !isImporting && importedRecipeId == nil && !lostTrackOfImport
    }

    /// Import starts a job from text or photos; after losing track of one (see
    /// `lostTrackOfImport`) it follows that same job again instead, since a
    /// second job would make a second recipe.
    var canImport: Bool {
        guard !isImporting, !isUploadingPhoto, importedRecipeId == nil else { return false }
        if importJobId != nil { return lostTrackOfImport }
        return !recipeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !formData.photoIds.isEmpty
    }

    /// Imports text or photos as a job and follows it until the recipe is
    /// saved; returns whether it was. Normalize ops may still update the
    /// recipe afterwards, and one failing leaves it saved. The input is kept
    /// when the import fails. After losing track of a job, this follows that
    /// job again rather than starting another.
    func importRecipe() async -> Bool {
        guard canImport else { return false }
        error = nil
        importSteps = []
        isImporting = true
        defer { isImporting = false }
        do {
            let jobId: UUID
            if let existing = importJobId, lostTrackOfImport {
                jobId = existing
            } else {
                if formData.photoIds.isEmpty {
                    jobId = try await api.importFromText(recipeText)
                } else {
                    jobId = try await api.importFromPhotos(formData.photoIds)
                }
                importJobId = jobId
            }
            lostTrackOfImport = false
            // AI can be slow, so there's no client deadline: the server
            // stops a hung step at its deadline and fails the job, which ends
            // this like any other failure (the input is kept, and Import
            // starts over). Closing the form cancels the task, and the job
            // carries on.
            let poller = ScrapeJobPoller(getScrape: api.getScrape, intervalNanoseconds: pollIntervalNanoseconds)
            let result = try await poller.poll(jobId, untilRecipeReady: true) { job in
                importSteps = job.steps
            }
            switch result {
            case .recipeReady(let job), .completed(let job):
                guard let recipeId = job.recipeId else {
                    // An import always saves a recipe before it completes.
                    importJobId = nil
                    error = "The import finished without a recipe. Your input is unchanged; try again."
                    return false
                }
                importedRecipeId = recipeId
                return true
            case .failed(let job):
                importJobId = nil
                error = job.error ?? "The import failed. Your input is unchanged; try again."
                return false
            }
        } catch is CancellationError {
            return false
        } catch {
            // Polling failed with the job still running, so
            // starting another would import the recipe twice: offer to check
            // on this one again, and keep the input until it's accounted for.
            guard importJobId == nil else {
                lostTrackOfImport = true
                self.error = "Lost track of the import. It may still be running; tap Check Again."
                return false
            }
            self.error = APIErrorFormatter.userMessage(
                from: error, fallback: "Could not import the recipe. Your input is unchanged; try again."
            )
            return false
        }
    }

    func start() async {
        if let accountKey = AccountScope.currentAccountKey() {
            availableTags = TagFilterCache.loadAvailableTags(accountKey: accountKey)
        } else {
            availableTags = []
        }
        if case .edit(let recipeId) = mode {
            await loadRecipe(id: recipeId)
        }
        await loadAvailableTags()
    }

    /// Append a blank section heading with one empty ingredient under it and
    /// return the heading's id so the view can focus it.
    func addSection() -> UUID {
        let heading = IngredientEditorRow.newSection("")
        formData.ingredientRows.append(heading)
        formData.ingredientRows.append(.ingredient(.empty()))
        return heading.id
    }

    func addIngredient() {
        formData.ingredientRows.append(.ingredient(.empty()))
    }

    func addIngredient(toSectionWithId sectionId: UUID) {
        guard let sectionIndex = formData.ingredientRows.firstIndex(where: { $0.id == sectionId }) else {
            preconditionFailure("No section row with id \(sectionId)")
        }
        let end = ingredientSectionEndIndex(formData.ingredientRows, sectionIndex: sectionIndex)
        formData.ingredientRows.insert(.ingredient(.empty()), at: end)
    }

    /// Remove an ingredient, or a section heading. Removing a heading keeps its
    /// ingredients; they join the section above.
    func removeIngredientRow(id: UUID) {
        formData.ingredientRows.removeAll { $0.id == id }
    }

    func moveIngredientRows(from source: IndexSet, to destination: Int) {
        formData.ingredientRows.move(fromOffsets: source, toOffset: destination)
    }

    // Row bindings look rows up by id rather than index: SwiftUI can still read
    // a row's binding for a moment after the row is removed or moved. Such a read
    // gets the row's last rendered value, and a write to a removed row is dropped.

    func sectionNameBinding(id: UUID, rendered: String) -> Binding<String> {
        Binding(
            get: { [weak self] in
                guard let row = self?.ingredientRow(id: id), case .section(_, let name) = row else {
                    return rendered
                }
                return name
            },
            set: { [weak self] newValue in
                guard let self, let index = self.ingredientRowIndex(id: id) else { return }
                self.formData.ingredientRows[index] = .section(id: id, name: newValue)
            }
        )
    }

    func ingredientBinding(id: UUID, rendered: EditableIngredient) -> Binding<EditableIngredient> {
        Binding(
            get: { [weak self] in
                guard let row = self?.ingredientRow(id: id), case .ingredient(let ingredient) = row else {
                    return rendered
                }
                return ingredient
            },
            set: { [weak self] newValue in
                guard let self, let index = self.ingredientRowIndex(id: id) else { return }
                self.formData.ingredientRows[index] = .ingredient(newValue)
            }
        )
    }

    private func ingredientRowIndex(id: UUID) -> Int? {
        formData.ingredientRows.firstIndex { $0.id == id }
    }

    private func ingredientRow(id: UUID) -> IngredientEditorRow? {
        ingredientRowIndex(id: id).map { formData.ingredientRows[$0] }
    }

    func removePhoto(id photoId: UUID) {
        formData.photoIds.removeAll { $0 == photoId }
    }

    func addTag() {
        if selectedTagNamespace == nil {
            let parsed = TagHierarchySupport.parse(name: newTagValue)
            if parsed.namespace != nil {
                guard let normalizedTag = TagHierarchySupport.normalizedTypedName(from: newTagValue) else {
                    return
                }
                appendTagIfNeeded(normalizedTag)
                newTagValue = ""
                return
            }
        }

        guard let tag = TagHierarchySupport.formattedName(
            namespace: resolvedSelectedNamespace,
            value: newTagValue
        ) else {
            return
        }

        appendTagIfNeeded(tag)
        newTagValue = ""
        if selectedTagNamespace?.isEmpty == true {
            selectedTagNamespace = resolvedSelectedNamespace
            newNamespace = ""
        }
    }

    func loadAvailableTags() async {
        guard let accountKey = AccountScope.currentAccountKey() else {
            availableTags = []
            return
        }
        do {
            let tags = try await TagSyncSupport.refresh(accountKey: accountKey, fetch: api.syncTags)
            guard AccountScope.currentAccountKey() == accountKey else { return }
            availableTags = tags
        } catch is CancellationError {
            DebugLogger.shared.log("loadAvailableTags cancelled", source: "RecipeForm")
        } catch {
            DebugLogger.shared.log("loadAvailableTags error: \(error.localizedDescription)", source: "RecipeForm")
        }
    }

    func save() async -> Bool {
        guard case .edit(let recipeId) = mode else { return false }
        error = nil
        isSaving = true
        do {
            try await api.updateRecipe(recipeId, try formData.makeUpdateRequest())
            isSaving = false
            return true
        } catch is CancellationError {
            isSaving = false
            return false
        } catch {
            self.error = APIErrorFormatter.code(from: error) == .conflict
                ? "This recipe changed since you opened it. Your edits are still here; reload before saving again."
                : APIErrorFormatter.userMessage(from: error, fallback: "Failed to update recipe")
            isSaving = false
            return false
        }
    }

    /// Loads the recipe again after a failed load.
    func retryLoad() async {
        guard case .edit(let recipeId) = mode, case .failed = loadState else { return }
        await loadRecipe(id: recipeId)
    }

    func loadRecipe(id: UUID) async {
        loadState = .loading
        do {
            let recipe = try await api.getRecipe(id)
            let loaded = RecipeFormData(recipe: recipe)
            if isResumingEdit {
                // Keep the resumed edits; the loaded recipe is what they'd replace.
                isResumingEdit = false
                resumedOverNewerVersion = recipe.versionId != resumedEditVersionId
                formData.expectedVersionId = recipe.versionId
            } else {
                formData = loaded
            }
            savedFormData = loaded
            loadState = .loaded
        } catch is CancellationError {
            // Only leaving the form cancels the load, but offer a retry in
            // case the form is still showing.
            loadState = .failed("Loading the recipe was interrupted.")
        } catch {
            loadState = .failed(
                APIErrorFormatter.code(from: error) == .notFound
                    ? "This recipe no longer exists."
                    : APIErrorFormatter.userMessage(from: error, fallback: "Could not load the recipe.")
            )
        }
    }

    func uploadSelectedPhotos() async {
        let items = selectedPhotoItems
        guard !items.isEmpty else {
            return
        }

        selectedPhotoItems = []
        await uploadPhotos(items)
    }

    func uploadCameraPhoto(_ image: UIImage) async {
        photoUploadError = nil
        isUploadingPhoto = true
        defer { isUploadingPhoto = false }
        do {
            try await uploadPhoto(image)
        } catch {
            photoUploadError = "Photo upload failed: \(error.localizedDescription)"
        }
    }

    private func uploadPhoto(_ image: UIImage) async throws {
        let data = try await RecipePhotoEncoder.jpeg(image)
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        defer { try? FileManager.default.removeItem(at: fileURL) }
        try data.write(to: fileURL)
        let response = try await api.uploadPhoto(fileURL)
        formData.photoIds.append(response.id)
    }

    func uploadPhotos(_ items: [PhotosPickerItem]) async {
        photoUploadError = nil
        isUploadingPhoto = true
        for item in items {
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else {
                    throw PhotoReadError.unreadable
                }
                try await uploadPhoto(image)
            } catch is CancellationError {
                break
            } catch {
                photoUploadError = "Photo upload failed: \(error.localizedDescription)"
            }
        }
        isUploadingPhoto = false
    }
}

private extension RecipeFormViewModel {
    var resolvedSelectedNamespace: String? {
        if let selectedTagNamespace {
            if selectedTagNamespace.isEmpty {
                return TagHierarchySupport.normalizedNamespace(from: newNamespace)
            }
            return selectedTagNamespace
        }
        return nil
    }

    func appendTagIfNeeded(_ name: String) {
        guard !formData.tags.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else {
            return
        }
        formData.tags.append(name)
    }
}

enum PhotoReadError: LocalizedError {
    case unreadable
    var errorDescription: String? { "Could not read the selected photo. Please choose it again." }
}
