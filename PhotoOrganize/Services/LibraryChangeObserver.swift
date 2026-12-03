import Photos

final class LibraryChangeObserver: NSObject, PHPhotoLibraryChangeObserver {
    private let onChange: @MainActor () -> Void
    init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
        super.init()
        PHPhotoLibrary.shared().register(self)
    }
    func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor [weak self] in self?.onChange() }
    }
    deinit { PHPhotoLibrary.shared().unregisterChangeObserver(self) }
}
