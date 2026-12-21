import UIKit

extension AppStore {
    var photoBackdropEnabled: Bool {
        get { backdrop.isEnabled }
        set { backdrop.isEnabled = newValue }
    }
    var ambientFeaturedPhotoID: String? { backdrop.featuredPhotoID }
    var customBackdropImage: UIImage? { backdrop.customImage }
    var customBackdropRevision: UInt64 { backdrop.customRevision }

    var hasFeaturedBackdropCandidates: Bool {
        !backdrop.featuredCandidates(in: photos, protectedIDs: protection.ids(for: source)).isEmpty
    }

    var ambientFeaturedPhoto: PhotoItem? {
        guard let id = backdrop.featuredPhotoID, !isProtected(id) else { return nil }
        return photoIndex[id]
    }

    func pickAmbientFeaturedPhotoIfNeeded() {
        backdrop.syncFeatured(in: photos, protectedIDs: protection.ids(for: source))
    }

    func shuffleAmbientFeaturedPhoto() {
        backdrop.shuffleFeatured(in: photos, protectedIDs: protection.ids(for: source))
    }

    @discardableResult func beginCustomBackdropImport() -> UUID {
        backdrop.beginImport()
    }

    func setCustomBackdrop(imageData: Data) {
        if !backdrop.applyCustom(imageData: imageData) {
            notice = "无法更新背景照片，请稍后重试。"
        }
    }

    func setCustomBackdropAsync(imageData: Data, importID: UUID) async -> Bool {
        let saved = await backdrop.applyCustomAsync(imageData: imageData, importID: importID)
        if !saved { notice = "无法更新背景照片，请稍后重试。" }
        return saved
    }

    func setCustomBackdropAsync(image: UIImage, importID: UUID) async -> Bool {
        let saved = await backdrop.applyCustomAsync(image: image, importID: importID)
        if !saved { notice = "无法更新背景照片，请稍后重试。" }
        return saved
    }

    func clearCustomBackdrop() {
        if !backdrop.clearCustom(photos: photos, protectedIDs: protection.ids(for: source)) {
            notice = "无法更新背景照片，请稍后重试。"
        }
    }
}
