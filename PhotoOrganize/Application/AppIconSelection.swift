import Observation
import UIKit

/// Raw values are the Icon Composer document names in the asset catalog.
enum PixortIcon: String, CaseIterable, Identifiable {
    case beacon = "AppIcon"
    case keepsake = "PixortRibbon"
    case silver = "PixortLens"
    case wink = "PixortMuse"
    case shore = "PixortShore"

    static let primary: Self = .beacon
    var id: String { rawValue }
    var sample: String { rawValue + "Preview" }
    var mark: String { self == .shore ? "PrintMark" : sample }
    var alternateName: String? { self == .primary ? nil : rawValue }

    init(alternateName: String?) {
        self = alternateName.flatMap(Self.init(rawValue:)) ?? .primary
    }

    var title: String {
        switch self {
        case .beacon: L("灯塔")
        case .keepsake: L("心迹")
        case .silver: L("银盐")
        case .wink: L("眨眨")
        case .shore: L("月岸")
        }
    }
}

/// Only iOS owns the installed icon. Never write a second preference that
/// might outlive an installation or get out of sync after a system error.
@MainActor @Observable
final class AppIconSelection {
    private(set) var current = PixortIcon(alternateName: UIApplication.shared.alternateIconName)
    private(set) var supported = UIApplication.shared.supportsAlternateIcons
    private(set) var changing = false

    func refresh() {
        current = PixortIcon(alternateName: UIApplication.shared.alternateIconName)
        supported = UIApplication.shared.supportsAlternateIcons
    }

    func apply(_ design: PixortIcon) async throws {
        guard supported, !changing, design != current else { return }
        changing = true
        defer {
            refresh()
            changing = false
        }
        try await UIApplication.shared.setAlternateIconName(design.alternateName)
    }
}
