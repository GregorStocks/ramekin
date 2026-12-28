import Foundation

struct RecipeFormViewAPIClient {
    var updateRecipe: (_ id: UUID, _ request: UpdateRecipeRequest) async throws -> Void
    var getRecipe: (_ id: UUID) async throws -> RecipeResponse
    var syncTags: (_ cursor: Int64?) async throws -> SyncTagsResponse
    var uploadPhoto: (_ fileURL: URL) async throws -> UploadPhotoResponse
    /// Starts a text import job; returns its id.
    var importFromText: (_ text: String) async throws -> UUID = {
        try await ImportAPI.importFromText(importFromTextRequest: ImportFromTextRequest(text: $0)).jobId
    }
    var importLink: (String) async throws -> UUID = {
        try await ScrapeAPI.createScrape(createScrapeRequest: CreateScrapeRequest(url: $0)).id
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
