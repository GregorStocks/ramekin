import AVFoundation
import PhotosUI
import SwiftUI

struct RecipePhotosSection: View {
    @ObservedObject var viewModel: RecipeFormViewModel
    var scanOnOpen = false
    @State private var requestedScan = false
    @State private var showingCamera = false
    @State private var cameraDenied = false

    private var hasText: Bool {
        viewModel.mode == .create && !viewModel.recipeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Section {
            if !viewModel.formData.photoIds.isEmpty {
                photoGrid
            }
            let pickerTitle = viewModel.isUploadingPhoto ? "Uploading…" : "Choose Photos"
            PhotosPicker(
                selection: $viewModel.selectedPhotoItems,
                maxSelectionCount: 5,
                selectionBehavior: .ordered,
                matching: .images
            ) {
                Label(pickerTitle, systemImage: "photo.on.rectangle")
            }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button {
                    requestCamera()
                } label: {
                    Label(viewModel.mode == .create ? "Scan cookbook" : "Take Photo", systemImage: "camera")
                }
            }
            if let photoUploadError = viewModel.photoUploadError {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.red)
                    Text(photoUploadError).foregroundColor(.red)
                }
            }
        } header: {
            Text(viewModel.mode == .create ? "Import from photos" : "Photos")
        } footer: {
            if viewModel.mode == .create {
                Text(hasText ? "Clear the recipe text to import photos." : "Add cookbook pages in reading order, then tap Import.")
            }
        }
        .disabled(hasText || viewModel.isUploadingPhoto || !viewModel.canEditRecipeText)
        .onChange(of: viewModel.selectedPhotoItems) { items in
            if !items.isEmpty {
                Task { await viewModel.uploadSelectedPhotos() }
            }
        }
        .onAppear {
            guard scanOnOpen, !requestedScan, UIImagePickerController.isSourceTypeAvailable(.camera) else { return }
            requestedScan = true
            requestCamera()
        }
        .alert("Camera Access Needed", isPresented: $cameraDenied) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Allow camera access in Settings to photograph recipes, or choose a photo from your library.")
        }
        .fullScreenCover(isPresented: $showingCamera) {
            RecipeCameraView { image in
                showingCamera = false
                if let image { Task { await viewModel.uploadCameraPhoto(image) } }
            }
            .ignoresSafeArea()
        }
    }

    private func requestCamera() {
        Task {
            if await AVCaptureDevice.requestAccess(for: .video) {
                showingCamera = true
            } else {
                cameraDenied = true
            }
        }
    }

    private var photoGrid: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                let photoIds = viewModel.formData.photoIds
                ForEach(Array(photoIds.enumerated()), id: \.element) { index, photoId in
                    let position = "\(index + 1) of \(photoIds.count)"
                    ZStack(alignment: .topTrailing) {
                        RecipeThumbnail(photoId: photoId, size: 80)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Photo \(position)")
                            .accessibilityAddTraits(.isImage)
                        Button { viewModel.removePhoto(id: photoId) } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.white)
                                .background(Circle().fill(Color.black.opacity(0.6)))
                                .frame(width: 44, height: 44, alignment: .topTrailing)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove photo \(position)")
                    }
                }
            }
        }
    }
}

/// Render upright pixels for the importer, including portrait camera captures
/// and HEIC library selections. Bound large camera files and encode off the UI thread.
enum RecipePhotoEncoder {
    static func jpeg(_ image: UIImage) async throws -> Data {
        let size = image.size
        guard size.width > 0, size.height > 0 else { throw PhotoReadError.unreadable }
        let scale = min(image.scale, 3072 / max(size.width, size.height))
        let output = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: output, format: format)
        return renderer.jpegData(withCompressionQuality: 0.9) { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: output))
            image.draw(in: CGRect(origin: .zero, size: output))
        }
    }
}
