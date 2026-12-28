import UIKit
import XCTest
@testable import Ramekin

@MainActor
final class RecipePhotoImportTests: XCTestCase {
    func testPhotoImportUsesUploadedPagesAndFollowsTheJob() async {
        let photos = [UUID(), UUID()]
        let jobId = UUID()
        let recipeId = UUID()
        var api = RecipeFormViewAPIClient.live
        api.importFromText = { _ in XCTFail("Expected photo import"); return jobId }
        api.getScrape = { id in
            XCTAssertEqual(id, jobId)
            return makeRecipeFormJob(id: id, recipeId: recipeId, status: "normalizing")
        }
        api.importFromPhotos = { ids in
            XCTAssertEqual(ids, photos, "Cookbook pages must keep their reading order")
            return jobId
        }
        let model = RecipeFormViewModel(mode: .create, api: api)
        model.formData.photoIds = photos
        XCTAssertTrue(model.canImport)
        XCTAssertTrue(model.hasUnsavedChanges)
        XCTAssertEqual(model.resumableDraft?.form.photoIds, photos)
        model.isUploadingPhoto = true
        XCTAssertFalse(model.canImport)
        model.isUploadingPhoto = false

        let saved = await model.importRecipe()

        XCTAssertTrue(saved)
        XCTAssertEqual(model.importedRecipeId, recipeId)
        XCTAssertFalse(model.hasUnsavedChanges)
        XCTAssertFalse(model.canImport)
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
