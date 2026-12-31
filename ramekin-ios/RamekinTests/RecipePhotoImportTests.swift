import UIKit
import XCTest
@testable import Ramekin

@MainActor
final class RecipePhotoImportTests: XCTestCase {
    func testLinkDraftResumesAndOpensTheImportedRecipe() async {
        let job = UUID()
        let recipe = UUID()
        var api = RecipeFormViewAPIClient.live
        api.importLink = { link in
            XCTAssertEqual(link, "https://example.com/soup")
            return job
        }
        api.getScrape = { id in
            XCTAssertEqual(id, job)
            return makeRecipeFormJob(id: id, recipeId: recipe, status: "completed")
        }
        let model = RecipeFormViewModel(mode: .create, api: api)
        model.recipeURL = "not a link"
        XCTAssertFalse(model.canImport)
        model.recipeURL = " https://example.com/soup "
        let resumed = RecipeFormViewModel(mode: .create, resuming: model.resumableDraft, api: api)
        XCTAssertTrue(resumed.canImport)
        let saved = await resumed.importRecipe()
        XCTAssertTrue(saved)
        XCTAssertEqual(resumed.importedRecipeId, recipe)
        XCTAssertFalse(resumed.hasUnsavedChanges)
    }

    func testPhotoImportOpensOnSaveAndTracksMatchingUntilCompletion() async {
        let photos = [UUID(), UUID()]
        let jobId = UUID()
        let recipeId = UUID()
        let matching = StepState(hasOutput: false, name: "resolve_ingredient_names", status: .running)
        let matched = StepState(hasOutput: true, name: matching.name, status: .completed, summary: "1 new ingredient name resolved")
        var polls = 0
        var saves = 0
        var api = RecipeFormViewAPIClient.live
        api.importFromText = { _ in XCTFail("Expected photo import"); return jobId }
        api.getScrape = { id in
            XCTAssertEqual(id, jobId)
            polls += 1
            var job = makeRecipeFormJob(id: id, recipeId: recipeId, status: polls == 1 ? "normalizing" : "completed")
            job.steps = [polls == 1 ? matching : matched]
            return job
        }
        api.importFromPhotos = { ids in
            XCTAssertEqual(ids, photos, "Cookbook pages must keep their reading order")
            return jobId
        }
        let model = RecipeFormViewModel(mode: .create, api: api)
        model.pollIntervalNanoseconds = 0
        model.formData.photoIds = photos
        XCTAssertTrue(model.canImport)
        XCTAssertTrue(model.hasUnsavedChanges)
        XCTAssertEqual(model.resumableDraft?.form.photoIds, photos)
        model.isUploadingPhoto = true
        XCTAssertFalse(model.canImport)
        model.isUploadingPhoto = false

        let saved = await model.importRecipe {
            saves += 1
            XCTAssertEqual(polls, 1)
            XCTAssertEqual(model.importedRecipeId, recipeId)
            XCTAssertEqual(model.importSteps, [matching])
            XCTAssertFalse(model.canImport)
        }

        XCTAssertTrue(saved)
        XCTAssertEqual(saves, 1)
        XCTAssertEqual(polls, 2)
        XCTAssertEqual(model.importSteps, [matched])
        XCTAssertFalse(model.isImporting)
        XCTAssertEqual(model.importedRecipeId, recipeId)
        XCTAssertFalse(model.hasUnsavedChanges)
        XCTAssertFalse(model.canImport)
    }

    func testLostProgressAfterSaveKeepsTheRecipeAndExtractionWarnings() async {
        let jobId = UUID()
        let recipeId = UUID()
        let extraction = StepState(hasOutput: true, name: "extract_recipe", status: .completed, summary: "Check quantities")
        var polls = 0
        var api = RecipeFormViewAPIClient.live
        api.importFromPhotos = { _ in jobId }
        api.getScrape = { id in
            polls += 1
            guard polls == 1 else { throw URLError(.networkConnectionLost) }
            var job = makeRecipeFormJob(id: id, recipeId: recipeId, status: "normalizing")
            job.steps = [extraction, StepState(hasOutput: false, name: "resolve_ingredient_names", status: .running)]
            return job
        }
        let model = RecipeFormViewModel(mode: .create, api: api)
        model.pollIntervalNanoseconds = 0
        model.formData.photoIds = [UUID()]

        let saved = await model.importRecipe()

        XCTAssertTrue(saved)
        XCTAssertEqual(polls, 4)
        XCTAssertEqual(model.importedRecipeId, recipeId)
        XCTAssertEqual(model.importSteps.first, extraction)
        XCTAssertFalse(model.isImporting)
        XCTAssertFalse(model.lostTrackOfImport)
        XCTAssertFalse(model.canImport)
        XCTAssertNotNil(model.error)
    }

    func testFailedPhotoImportRetainsPagesForRetry() async {
        let photos = [UUID()]
        var api = RecipeFormViewAPIClient.live
        api.importFromPhotos = { _ in UUID() }
        api.getScrape = { id in
            makeRecipeFormJob(id: id, recipeId: nil, status: "failed", error: "Unreadable page")
        }
        let model = RecipeFormViewModel(mode: .create, api: api)
        model.formData.photoIds = photos

        let saved = await model.importRecipe()

        XCTAssertFalse(saved)
        XCTAssertEqual(model.formData.photoIds, photos)
        XCTAssertTrue(model.hasUnsavedChanges)
        XCTAssertTrue(model.canImport)
        XCTAssertEqual(model.error, "Unreadable page")
    }

    func testCameraUploadSendsJPEGAndCleansTemporaryFile() async throws {
        var uploadedURL: URL?
        let photoId = UUID()
        var api = RecipeFormViewAPIClient.live
        api.uploadPhoto = { url in
            uploadedURL = url
            let bytes = try Data(contentsOf: url)
            XCTAssertEqual(Array(bytes.prefix(2)), [0xff, 0xd8])
            return UploadPhotoResponse(id: photoId)
        }
        let model = RecipeFormViewModel(mode: .create, api: api)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 10, height: 10))
        }
        await model.uploadCameraPhoto(image)

        XCTAssertEqual(model.formData.photoIds, [photoId])
        XCTAssertFalse(model.isUploadingPhoto)
        XCTAssertNil(model.photoUploadError)
        XCTAssertFalse(FileManager.default.fileExists(atPath: try XCTUnwrap(uploadedURL).path))
    }
}
