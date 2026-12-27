import AVFoundation
import Photos
import PhotosUI
import UIKit

protocol PhotoMediaReading: Sendable {
    func canAccess(_ id: String) -> Bool
    func livePhoto(for id: String, allowNetwork: Bool) async -> PHLivePhoto?
    func video(for id: String, allowNetwork: Bool) async -> AVAsset?
    func resourceFormats(_ id: String) async -> String?
}

protocol PhotoLibraryAccess: PhotoMediaReading {
    var authorization: PHAuthorizationStatus { get }
    func requestAccess() async -> PHAuthorizationStatus
    @MainActor func presentLimitedPicker(from controller: UIViewController)
    func loadPhotos(onInitialLoad: (@MainActor @Sendable ([PhotoItem]) -> Void)?) async -> [PhotoItem]
    func accessibleIDs(_ ids: [String]) -> Set<String>
    func undeletableIDs(_ ids: [String]) -> Set<String>
    func invalidateImageCache(for revision: UUID)
    func preheat(ids: [String], targetSize: CGSize)
    func image(for id: String, targetSize: CGSize, allowNetwork: Bool, revision: UUID?) async -> UIImage?
    func cameraMetadata(for id: String) async -> CameraMetadata?
    func writableAlbums() async -> [PhotoAlbum]
    func file(_ ids: [String], in target: PhotoAlbum?, newName: String) async throws -> AlbumReceipt
    func undoFiling(_ receipt: AlbumReceipt) async throws
    func delete(_ ids: [String]) async throws
}

extension PhotoLibraryService: PhotoLibraryAccess {
    @MainActor func presentLimitedPicker(from controller: UIViewController) {
        guard authorization == .limited, controller.viewIfLoaded?.window != nil,
              controller.presentedViewController == nil else { return }
        // The existing library observer handles both additions and removals.
        // The picker's completion handler returns only newly allowed IDs.
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: controller)
    }
}
